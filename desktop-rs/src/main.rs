mod catalog;
mod demo;
mod images;
mod player;
mod ui;

use catalog::{Client, Item, Page, Shelf};
use rust_glass::headless::Headless;
use rust_glass::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::{Duration, Instant};

pub const ICONS: [(&str, &str, &[u8]); 10] = [
    ("", "Auto", include_bytes!("../assets/icon-light.png")),
    ("red", "Rouge", include_bytes!("../assets/icon-red.png")),
    ("dark", "Sombre", include_bytes!("../assets/icon-dark.png")),
    ("mono", "Mono", include_bytes!("../assets/icon-mono.png")),
    ("clear", "Verre", include_bytes!("../assets/icon-clear.png")),
    ("clear-dark", "Verre sombre", include_bytes!("../assets/icon-clear-dark.png")),
    ("dark-alt", "Noir", include_bytes!("../assets/icon-dark-alt.png")),
    ("cyan", "Néon cyan", include_bytes!("../assets/icon-cyan.png")),
    ("silver", "Argent", include_bytes!("../assets/icon-silver.png")),
    ("violet", "Violet", include_bytes!("../assets/icon-violet.png")),
];

#[derive(Clone, PartialEq)]
pub enum View {
    Home,
    New,
    Podcasts,
    Search,
    Recent,
    Settings,
    Page(String),
}

impl View {
    pub fn scroll_id(&self) -> &'static str {
        match self {
            View::Home => "page-home",
            View::New => "page-new",
            View::Podcasts => "page-podcasts",
            View::Search => "page-search",
            View::Recent => "page-recent",
            View::Settings => "page-settings",
            View::Page(_) => "page-detail",
        }
    }

    pub fn key(&self) -> String {
        match self {
            View::Home => "home".into(),
            View::New => "new".into(),
            View::Podcasts => "podcasts".into(),
            View::Search => "search".into(),
            View::Recent => "recent".into(),
            View::Settings => "settings".into(),
            View::Page(id) => id.clone(),
        }
    }
}

#[derive(Serialize, Deserialize)]
#[serde(default)]
pub struct State {
    pub dark: bool,
    pub volume: f32,
    pub icon: String,
    pub recent: Vec<Item>,
    #[serde(skip)]
    path: Option<PathBuf>,
}

impl Default for State {
    fn default() -> Self {
        Self { dark: true, volume: 0.8, icon: String::new(), recent: Vec::new(), path: None }
    }
}

impl State {
    fn load(path: Option<PathBuf>) -> Self {
        let mut state: State = path
            .as_deref()
            .and_then(|p| std::fs::read(p).ok())
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        state.path = path;
        state
    }

    pub fn save(&self) {
        let Some(path) = &self.path else { return };
        if let (Some(parent), Ok(bytes)) = (path.parent(), serde_json::to_vec_pretty(self)) {
            let _ = std::fs::create_dir_all(parent);
            let _ = std::fs::write(path, bytes);
        }
    }
}

enum Loaded {
    Feed(String, Result<Vec<Shelf>, String>),
    Page(String, Result<Page, String>),
    Search(String, Result<Vec<Item>, String>),
}

pub struct App {
    pub state: State,
    pub view: View,
    history: Vec<View>,
    pub query: String,
    pub search_due: Option<Instant>,
    searched: String,
    pub results: Vec<Item>,
    pub feeds: HashMap<String, Vec<Shelf>>,
    pub pages: HashMap<String, Page>,
    pub pending: HashSet<String>,
    pub errors: HashMap<String, String>,
    pub images: images::Images,
    pub player: player::Player,
    pub queue_open: bool,
    pub icon_previews: HashMap<&'static str, ImageId>,
    client: Client,
    sender: Sender<Loaded>,
    receiver: Receiver<Loaded>,
    wake: Option<rust_glass::Waker>,
    offline: bool,
}

impl App {
    fn new(state_path: Option<PathBuf>, cache: PathBuf) -> Self {
        let (sender, receiver) = channel();
        let state = State::load(state_path);
        let mut player = player::Player::new(cache);
        player.set_volume(state.volume);
        Self {
            state,
            view: View::Home,
            history: Vec::new(),
            query: String::new(),
            search_due: None,
            searched: String::new(),
            results: Vec::new(),
            feeds: HashMap::new(),
            pages: HashMap::new(),
            pending: HashSet::new(),
            errors: HashMap::new(),
            images: images::Images::new(),
            player,
            queue_open: false,
            icon_previews: HashMap::new(),
            client: Client::new(),
            sender,
            receiver,
            wake: None,
            offline: false,
        }
    }

    pub fn open(&mut self, view: View) {
        if self.view != view {
            self.history.push(std::mem::replace(&mut self.view, view));
            self.history.truncate(50);
        }
        self.ensure();
    }

    pub fn back(&mut self) {
        self.view = self.history.pop().unwrap_or(View::Home);
        self.ensure();
    }

    pub fn retry(&mut self, key: &str) {
        self.errors.remove(key);
        if key == "search" {
            self.searched.clear();
            self.search_now();
        } else {
            self.ensure();
        }
    }

    fn fetch(&mut self, key: String, job: impl FnOnce(Client) -> Loaded + Send + 'static) {
        self.pending.insert(key);
        let (client, sender, wake) = (self.client.clone(), self.sender.clone(), self.wake.clone());
        std::thread::spawn(move || {
            let _ = sender.send(job(client));
            if let Some(wake) = wake {
                wake.wake();
            }
        });
    }

    fn ensure(&mut self) {
        let key = self.view.key();
        if self.offline || self.pending.contains(&key) || self.errors.contains_key(&key) {
            return;
        }
        let ids: &'static [&'static str] = match self.view {
            View::Home => &["FEmusic_home"],
            View::New => &["FEmusic_explore", "FEmusic_new_releases_albums"],
            View::Podcasts => &["FEmusic_non_music_audio", "FEmusic_podcasts"],
            View::Page(_) => {
                if !self.pages.contains_key(&key) {
                    let id = key.clone();
                    self.fetch(key, move |c| Loaded::Page(id.clone(), c.page(&id)));
                }
                return;
            }
            _ => return,
        };
        if !self.feeds.contains_key(&key) {
            let id = key.clone();
            self.fetch(key, move |c| Loaded::Feed(id, c.feed(ids)));
        }
    }

    pub fn search_now(&mut self) {
        self.search_due = None;
        let query = self.query.trim().to_owned();
        self.open(View::Search);
        if self.offline || query.is_empty() || query == self.searched {
            return;
        }
        self.searched = query.clone();
        self.errors.remove("search");
        self.fetch("search".into(), move |c| Loaded::Search(query.clone(), c.search(&query)));
    }

    pub fn activate(&mut self, item: &Item, siblings: &[Item]) {
        if let Some(id) = &item.browse_id {
            self.open(View::Page(id.clone()));
        } else {
            let tracks: Vec<Item> = siblings.iter().filter(|i| i.video_id.is_some()).cloned().collect();
            let start = tracks.iter().position(|t| t.video_id == item.video_id).unwrap_or(0);
            self.play(tracks, start);
        }
    }

    pub fn play(&mut self, tracks: Vec<Item>, start: usize) {
        if self.offline {
            return;
        }
        if let Some(track) = tracks.get(start) {
            self.state.recent.retain(|r| r.video_id != track.video_id);
            self.state.recent.insert(0, track.clone());
            self.state.recent.truncate(100);
            self.state.save();
        }
        self.player.play_list(tracks, start);
    }

    fn poll(&mut self, ctx: &mut Context) {
        while let Ok(loaded) = self.receiver.try_recv() {
            match loaded {
                Loaded::Feed(key, result) => {
                    self.pending.remove(&key);
                    match result {
                        Ok(shelves) => {
                            self.feeds.insert(key, shelves);
                        }
                        Err(error) => {
                            self.errors.insert(key, error);
                        }
                    }
                }
                Loaded::Page(key, result) => {
                    self.pending.remove(&key);
                    match result {
                        Ok(page) => {
                            self.pages.insert(key, page);
                        }
                        Err(error) => {
                            self.errors.insert(key, error);
                        }
                    }
                }
                Loaded::Search(query, result) => {
                    if query != self.searched {
                        continue;
                    }
                    self.pending.remove("search");
                    match result {
                        Ok(items) => self.results = items,
                        Err(error) => {
                            self.errors.insert("search".into(), error);
                        }
                    }
                }
            }
        }
        self.images.poll(ctx);
        self.player.poll();
        if let Some(due) = self.search_due {
            if Instant::now() >= due {
                self.search_now();
            } else {
                ctx.request_repaint_after(due - Instant::now());
            }
        }
        if self.player.playing {
            ctx.request_repaint_after(Duration::from_millis(250));
        }
    }

    fn load_previews(&mut self, ctx: &mut Context) {
        for (key, _, bytes) in ICONS {
            if let Some((w, h, rgba)) = images::decode(bytes, 160) {
                self.icon_previews.insert(key, ctx.add_image(w, h, rgba));
            }
        }
    }
}

impl rust_glass::App for App {
    fn setup(&mut self, ctx: &mut Context) {
        self.wake = ctx.waker();
        self.player.wake = self.wake.clone();
        self.load_previews(ctx);
        self.ensure();
    }

    fn images_lost(&mut self, ctx: &mut Context) {
        self.images.reset();
        self.load_previews(ctx);
    }

    fn update(&mut self, ctx: &mut Context, _: &FrameInfo) {
        ctx.theme.dark = self.state.dark;
        ctx.theme.accent = Color::hex(0xfa2d48);
        self.poll(ctx);
        let screen = ctx.screen.expand(64.0);
        let (top, bottom) = if self.state.dark {
            (Color::hex(0x2c1222), Color::hex(0x0e101c))
        } else {
            (Color::hex(0xffe8ee), Color::hex(0xe8eefc))
        };
        ctx.background().gradient(screen, 0.0, top, bottom, vec2(0.6, 0.8));
        ui::content(self, ctx);
        ui::sidebar(self, ctx);
        ui::queue(self, ctx);
        ui::player_bar(self, ctx);
    }
}

fn save_png(h: &Headless, path: &Path, width: u32, height: u32) -> Result<(), String> {
    image::save_buffer(path, &h.pixels(), width, height, image::ColorType::Rgba8).map_err(|e| e.to_string())
}

fn screenshots(folder: &Path) -> Result<(), String> {
    std::fs::create_dir_all(folder).map_err(|e| e.to_string())?;
    let (width, height) = (1280u32, 820u32);
    let mut app = App::new(None, std::env::temp_dir().join("amber-shots"));
    app.offline = true;
    let mut h = Headless::new(width, height, 1.0)?;
    rust_glass::App::setup(&mut app, &mut h.ctx);
    demo::fill(&mut app, &mut h.ctx);
    let shots: [(&str, View, bool, bool); 6] = [
        ("01-accueil", View::Home, true, false),
        ("02-album", View::Page("demo".into()), true, false),
        ("03-file", View::Page("demo".into()), true, true),
        ("04-podcasts", View::Podcasts, true, false),
        ("05-reglages", View::Settings, true, false),
        ("06-clair", View::Home, false, false),
    ];
    for (name, view, dark, queue) in shots {
        app.view = view;
        app.state.dark = dark;
        app.queue_open = queue;
        h.settle(&mut app, 2.0);
        save_png(&h, &folder.join(format!("{name}.png")), width, height)?;
    }
    Ok(())
}

fn smoke() -> Result<(), String> {
    let client = Client::new();
    let home = client.feed(&["FEmusic_home"])?;
    println!("home: {} sections", home.len());
    let results = client.search("Daft Punk One More Time")?;
    println!("search: {} results", results.len());
    let album = results.iter().find_map(|r| r.browse_id.clone());
    if let Some(id) = album {
        let page = client.page(&id)?;
        println!("page: {} tracks, {} sections", page.tracks.len(), page.shelves.len());
    }
    let track = results.iter().find_map(|r| r.video_id.clone()).ok_or("no playable result")?;
    let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().map_err(|e| e.to_string())?;
    runtime.block_on(async {
        let http = reqwest::Client::new();
        let (info, mut chunks) = sabr_rs::stream_audio(&http, &track).await.map_err(|e| e.to_string())?;
        let mut received = 0;
        while received < 128 * 1024 {
            match tokio::time::timeout(Duration::from_secs(30), chunks.recv()).await {
                Ok(Some(chunk)) => received += chunk.map_err(|e| e.to_string())?.len(),
                _ => break,
            }
        }
        println!("audio: {} ({received} bytes)", info.mime_type);
        if received == 0 { Err("no audio".to_owned()) } else { Ok(()) }
    })
}

fn main() -> Result<(), String> {
    let arguments: Vec<String> = std::env::args().collect();
    match arguments.get(1).map(String::as_str) {
        Some("--screenshots") => {
            return screenshots(Path::new(arguments.get(2).map_or("shots", String::as_str)));
        }
        Some("--smoke") => return smoke(),
        _ => {}
    }
    let config = dirs::config_dir().map(|d| d.join("amber-rs/state.json"));
    let cache = dirs::cache_dir().unwrap_or_else(std::env::temp_dir).join("amber-rs/audio");
    let app = App::new(config, cache);
    let chosen = if app.state.icon.is_empty() && app.state.dark { "dark" } else { app.state.icon.as_str() };
    let icon = ICONS
        .iter()
        .find(|(key, _, _)| *key == chosen)
        .map_or(ICONS[0].2, |(_, _, bytes)| *bytes);
    let icon = images::decode(icon, 256).map(|(width, height, rgba)| rust_glass::WindowIcon { width, height, rgba });
    let options = Options {
        title: "Amber".into(),
        size: (1280.0, 820.0),
        min_size: Some((920.0, 600.0)),
        icon,
        ..Default::default()
    };
    rust_glass::run(options, app)
}
