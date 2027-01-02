use rust_glass::{Context, ImageId, Waker};
use std::collections::HashMap;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::time::Duration;

type Pixels = (u32, u32, Vec<u8>);

pub struct Images {
    loaded: HashMap<String, Option<ImageId>>,
    sender: Sender<(String, Option<Pixels>)>,
    receiver: Receiver<(String, Option<Pixels>)>,
    http: reqwest::blocking::Client,
    active: usize,
}

pub fn decode(bytes: &[u8], side: u32) -> Option<Pixels> {
    let picture = image::load_from_memory(bytes).ok()?.thumbnail(side, side).to_rgba8();
    Some((picture.width(), picture.height(), picture.into_raw()))
}

impl Images {
    pub fn new() -> Self {
        let (sender, receiver) = channel();
        let http = reqwest::blocking::Client::builder()
            .timeout(Duration::from_secs(20))
            .build()
            .unwrap_or_default();
        Self { loaded: HashMap::new(), sender, receiver, http, active: 0 }
    }

    pub fn insert(&mut self, url: &str, id: ImageId) {
        self.loaded.insert(url.to_owned(), Some(id));
    }

    pub fn reset(&mut self) {
        self.loaded.clear();
    }

    pub fn get(&mut self, url: Option<&str>, wake: Option<Waker>) -> Option<ImageId> {
        let url = url?;
        if let Some(found) = self.loaded.get(url) {
            return *found;
        }
        if self.active >= 8 || !url.starts_with("https://") {
            return None;
        }
        self.active += 1;
        self.loaded.insert(url.to_owned(), None);
        let (url, sender, http) = (url.to_owned(), self.sender.clone(), self.http.clone());
        std::thread::spawn(move || {
            let pixels = http
                .get(&url)
                .send()
                .and_then(|r| r.error_for_status())
                .and_then(|r| r.bytes())
                .ok()
                .and_then(|bytes| decode(&bytes, 420));
            let _ = sender.send((url, pixels));
            if let Some(wake) = wake {
                wake.wake();
            }
        });
        None
    }

    pub fn poll(&mut self, ctx: &mut Context) {
        while let Ok((url, pixels)) = self.receiver.try_recv() {
            self.active = self.active.saturating_sub(1);
            if let Some((width, height, rgba)) = pixels {
                self.loaded.insert(url, Some(ctx.add_image(width, height, rgba)));
            }
        }
    }
}
