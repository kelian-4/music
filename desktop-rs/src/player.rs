use crate::catalog::Item;
use native_core::{LoadRequest, PlaybackState, PlayerEngine, TrackEndReason};
use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Mutex};
use std::time::Duration;

pub enum Event {
    Ready(u64, PathBuf),
    Failed(u64, String),
    Ended,
    State(PlaybackState),
}

struct Callback {
    events: Mutex<Sender<Event>>,
}

impl native_core::EngineCallback for Callback {
    fn on_state_changed(&self, state: PlaybackState) {
        let _ = self.events.lock().map(|e| e.send(Event::State(state)));
    }
    fn on_track_ended(&self, reason: TrackEndReason, _: String) {
        if reason == TrackEndReason::Natural {
            let _ = self.events.lock().map(|e| e.send(Event::Ended));
        }
    }
    fn on_error(&self, message: String) {
        let _ = self.events.lock().map(|e| e.send(Event::Failed(0, message)));
    }
    fn on_handoff(&self, _: native_core::TrackInfoRec) {}
    fn on_duration_changed(&self, _: f64) {}
}

#[derive(Clone, Copy, PartialEq)]
pub enum Repeat {
    Off,
    All,
    One,
}

pub struct Player {
    engine: Arc<PlayerEngine>,
    sender: Sender<Event>,
    events: Receiver<Event>,
    wanted: Arc<AtomicU64>,
    cache: PathBuf,
    pub queue: Vec<Item>,
    pub index: usize,
    pub playing: bool,
    pub loading: bool,
    pub shuffle: bool,
    pub repeat: Repeat,
    pub error: Option<String>,
    pub wake: Option<rust_glass::Waker>,
    loaded: bool,
}

fn seconds(text: Option<&str>) -> Option<f64> {
    text?.split(':').try_fold(0.0, |total, part| part.parse::<f64>().ok().map(|n| total * 60.0 + n))
}

fn marker(path: &Path, suffix: &str) -> PathBuf {
    let mut name = path.as_os_str().to_owned();
    name.push(suffix);
    PathBuf::from(name)
}

fn download(
    video_id: &str,
    path: &Path,
    ticket: u64,
    wanted: &AtomicU64,
    sender: &Sender<Event>,
    wake: &Option<rust_glass::Waker>,
) -> Result<(), String> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| e.to_string())?;
    runtime.block_on(async {
        let client = reqwest::Client::new();
        let (_, mut chunks) = sabr_rs::stream_audio(&client, video_id).await.map_err(|e| e.to_string())?;
        let mut file = File::create(path).map_err(|e| e.to_string())?;
        let mut written = 0usize;
        let mut announced = false;
        loop {
            if wanted.load(Ordering::Relaxed) != ticket {
                return Err("annulé".into());
            }
            let next = tokio::time::timeout(Duration::from_secs(45), chunks.recv())
                .await
                .map_err(|_| "le flux s'est arrêté".to_owned())?;
            let Some(chunk) = next else { break };
            let chunk = chunk.map_err(|e| e.to_string())?;
            file.write_all(&chunk).map_err(|e| e.to_string())?;
            written += chunk.len();
            if !announced && written >= 256 * 1024 {
                announced = true;
                let _ = sender.send(Event::Ready(ticket, path.to_owned()));
                if let Some(wake) = wake {
                    wake.wake();
                }
            }
        }
        if written < 1024 {
            return Err("aucun audio reçu".into());
        }
        File::create(marker(path, ".complete")).map_err(|e| e.to_string())?;
        if !announced {
            let _ = sender.send(Event::Ready(ticket, path.to_owned()));
        }
        Ok(())
    })
}

impl Player {
    pub fn new(cache: PathBuf) -> Self {
        let (sender, events) = channel();
        let engine = PlayerEngine::new();
        engine.register_callback(Box::new(Callback { events: Mutex::new(sender.clone()) }));
        Self {
            engine,
            sender,
            events,
            wanted: Arc::new(AtomicU64::new(0)),
            cache,
            queue: Vec::new(),
            index: 0,
            playing: false,
            loading: false,
            shuffle: false,
            repeat: Repeat::Off,
            error: None,
            wake: None,
            loaded: false,
        }
    }

    pub fn current(&self) -> Option<&Item> {
        self.queue.get(self.index)
    }

    pub fn play_list(&mut self, items: Vec<Item>, start: usize) {
        self.queue = items;
        self.index = start.min(self.queue.len().saturating_sub(1));
        self.load();
    }

    fn load(&mut self) {
        let Some(id) = self.current().and_then(|i| i.video_id.clone()) else { return };
        let ticket = self.wanted.fetch_add(1, Ordering::Relaxed) + 1;
        self.error = None;
        self.loaded = false;
        self.playing = false;
        let _ = self.engine.stop();
        if !id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_') {
            self.error = Some("identifiant de titre invalide".into());
            return;
        }
        let path = self.cache.join(format!("{id}.webm"));
        if marker(&path, ".complete").exists() {
            self.start(path);
            return;
        }
        self.loading = true;
        let _ = std::fs::create_dir_all(&self.cache);
        let _ = File::create(marker(&path, ".grow"));
        let (wanted, sender, wake) = (self.wanted.clone(), self.sender.clone(), self.wake.clone());
        std::thread::spawn(move || {
            if let Err(error) = download(&id, &path, ticket, &wanted, &sender, &wake) {
                let _ = std::fs::remove_file(&path);
                let _ = sender.send(Event::Failed(ticket, error));
            }
            if let Some(wake) = wake {
                wake.wake();
            }
        });
    }

    fn start(&mut self, path: PathBuf) {
        self.loading = false;
        let Some(track) = self.current().cloned() else { return };
        let outcome = self.engine.start(None, None).and_then(|_| {
            self.engine.load_track(LoadRequest {
                source: path.to_string_lossy().into_owned(),
                title: track.title.clone(),
                artist: track.subtitle.clone(),
                start_seconds: 0.0,
                plan: None,
                headers: None,
                claimed_kbps: None,
                loudness_db: None,
                duration_seconds: seconds(track.duration.as_deref()),
            })?;
            self.engine.play()
        });
        match outcome {
            Ok(()) => {
                self.loaded = true;
                self.playing = true;
            }
            Err(error) => self.error = Some(error.to_string()),
        }
    }

    pub fn toggle(&mut self) {
        if !self.loaded {
            if !self.loading {
                self.load();
            }
            return;
        }
        let outcome = if self.playing { self.engine.pause() } else { self.engine.play() };
        if outcome.is_ok() {
            self.playing = !self.playing;
        }
    }

    pub fn jump(&mut self, index: usize) {
        if index < self.queue.len() {
            self.index = index;
            self.load();
        }
    }

    pub fn next(&mut self, finished: bool) {
        if self.queue.is_empty() {
            return;
        }
        if finished && self.repeat == Repeat::One {
            self.load();
        } else if self.shuffle && self.queue.len() > 1 {
            let nanos = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.subsec_nanos() as usize)
                .unwrap_or(0);
            self.jump((self.index + 1 + nanos % (self.queue.len() - 1)) % self.queue.len());
        } else if self.index + 1 < self.queue.len() {
            self.jump(self.index + 1);
        } else if self.repeat == Repeat::All {
            self.jump(0);
        } else {
            self.playing = false;
            self.loaded = false;
        }
    }

    pub fn previous(&mut self) {
        if self.position() > 3.0 || self.index == 0 {
            self.seek(0.0);
        } else {
            self.jump(self.index - 1);
        }
    }

    pub fn position(&self) -> f64 {
        if self.loaded { self.engine.position_seconds() } else { 0.0 }
    }

    pub fn duration(&self) -> f64 {
        let engine = if self.loaded { self.engine.duration_seconds() } else { 0.0 };
        if engine > 0.0 {
            return engine;
        }
        seconds(self.current().and_then(|c| c.duration.as_deref())).unwrap_or(0.0)
    }

    pub fn seek(&mut self, to: f64) {
        if self.loaded {
            self.engine.seek(to);
        }
    }

    pub fn set_volume(&mut self, gain: f32) {
        self.engine.set_volume(gain.clamp(0.0, 1.0));
    }

    pub fn poll(&mut self) {
        while let Ok(event) = self.events.try_recv() {
            let latest = self.wanted.load(Ordering::Relaxed);
            match event {
                Event::Ready(ticket, path) if ticket == latest => self.start(path),
                Event::Failed(ticket, error) if ticket == latest || ticket == 0 => {
                    self.loading = false;
                    self.playing = false;
                    self.error = Some(error);
                }
                Event::Ended => self.next(true),
                Event::State(PlaybackState::Playing) => self.playing = true,
                Event::State(PlaybackState::Paused) => self.playing = false,
                _ => {}
            }
        }
    }
}
