use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::HashSet;
use std::time::Duration;

const BASE: &str = "https://music.youtube.com/youtubei/v1/";
const VERSION: &str = "1.20260707.12.00";
const AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36";

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Item {
    pub title: String,
    pub subtitle: String,
    pub art: Option<String>,
    pub video_id: Option<String>,
    pub browse_id: Option<String>,
    pub duration: Option<String>,
}

#[derive(Clone, Debug, Default)]
pub struct Shelf {
    pub title: String,
    pub items: Vec<Item>,
}

#[derive(Clone, Debug, Default)]
pub struct Page {
    pub title: String,
    pub subtitle: String,
    pub art: Option<String>,
    pub tracks: Vec<Item>,
    pub shelves: Vec<Shelf>,
}

fn find<'a>(value: &'a Value, name: &str, out: &mut Vec<&'a Value>) {
    match value {
        Value::Object(map) => {
            for (key, child) in map {
                if key == name {
                    out.push(child);
                } else {
                    find(child, name, out);
                }
            }
        }
        Value::Array(list) => list.iter().for_each(|child| find(child, name, out)),
        _ => {}
    }
}

fn all<'a>(value: &'a Value, name: &str) -> Vec<&'a Value> {
    let mut out = Vec::new();
    find(value, name, &mut out);
    out
}

fn text(value: &Value) -> Option<String> {
    let joined = match value.get("runs").and_then(Value::as_array) {
        Some(runs) => runs.iter().filter_map(|run| run["text"].as_str()).collect::<String>(),
        None => value.get("simpleText").and_then(Value::as_str)?.to_owned(),
    };
    (!joined.is_empty()).then_some(joined)
}

fn art(value: &Value) -> Option<String> {
    let url = all(value, "thumbnails")
        .first()
        .and_then(|list| list.as_array())
        .and_then(|list| list.last())
        .and_then(|last| last["url"].as_str())?;
    Some(if url.starts_with("//") { format!("https:{url}") } else { url.to_owned() })
}

fn is_duration(part: &str) -> bool {
    part.contains(':') && part.len() <= 8 && part.chars().all(|c| c.is_ascii_digit() || c == ':')
}

fn columns(row: &Value, list: &str, renderer: &str) -> Vec<String> {
    row[list]
        .as_array()
        .map(|cols| cols.iter().filter_map(|col| text(&col[renderer]["text"])).collect())
        .unwrap_or_default()
}

fn video_id(renderer: &Value) -> Option<String> {
    renderer["playlistItemData"]["videoId"]
        .as_str()
        .or_else(|| renderer["onTap"]["watchEndpoint"]["videoId"].as_str())
        .or_else(|| renderer["navigationEndpoint"]["watchEndpoint"]["videoId"].as_str())
        .map(str::to_owned)
        .or_else(|| {
            if renderer["navigationEndpoint"]["browseEndpoint"].is_object() {
                return None;
            }
            all(renderer, "watchEndpoint").iter().find_map(|w| w["videoId"].as_str().map(str::to_owned))
        })
}

fn item(renderer: &Value) -> Option<Item> {
    let flex = columns(renderer, "flexColumns", "musicResponsiveListItemFlexColumnRenderer");
    let fixed = columns(renderer, "fixedColumns", "musicResponsiveListItemFixedColumnRenderer");
    let title = flex.first().cloned().or_else(|| text(&renderer["title"]))?;
    let subtitle = flex.get(1).cloned().or_else(|| text(&renderer["subtitle"])).unwrap_or_default();
    let browse_id = renderer["navigationEndpoint"]["browseEndpoint"]["browseId"]
        .as_str()
        .or_else(|| renderer["onTap"]["browseEndpoint"]["browseId"].as_str())
        .map(str::to_owned);
    let video_id = if browse_id.is_some() { None } else { video_id(renderer) };
    if browse_id.is_none() && video_id.is_none() {
        return None;
    }
    let duration = fixed
        .iter()
        .chain(flex.iter().skip(1))
        .flat_map(|column| column.split(" • "))
        .map(str::trim)
        .find(|part| is_duration(part))
        .map(str::to_owned);
    Some(Item { title, subtitle, art: art(renderer), video_id, browse_id, duration })
}

fn entry(value: &Value) -> Option<Item> {
    ["musicTwoRowItemRenderer", "musicResponsiveListItemRenderer"]
        .iter()
        .find_map(|key| value.get(*key))
        .and_then(item)
        .or_else(|| value.get("musicMultiRowListItemRenderer").and_then(episode))
}

fn episode(row: &Value) -> Option<Item> {
    Some(Item {
        title: text(&row["title"])?,
        subtitle: text(&row["subtitle"]).unwrap_or_default(),
        art: art(row),
        video_id: Some(row["onTap"]["watchEndpoint"]["videoId"].as_str()?.to_owned()),
        browse_id: None,
        duration: None,
    })
}

fn unique(items: impl IntoIterator<Item = Item>) -> Vec<Item> {
    let mut seen = HashSet::new();
    items
        .into_iter()
        .filter(|i| seen.insert(i.video_id.clone().or_else(|| i.browse_id.clone())))
        .collect()
}

pub fn shelves(root: &Value) -> Vec<Shelf> {
    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for key in ["musicCarouselShelfRenderer", "musicShelfRenderer", "gridRenderer"] {
        for renderer in all(root, key) {
            let header = &renderer["header"];
            let title = text(&header["musicCarouselShelfBasicHeaderRenderer"]["title"])
                .or_else(|| text(&header["gridHeaderRenderer"]["title"]))
                .or_else(|| text(&renderer["title"]))
                .unwrap_or_else(|| "Musique".into());
            let contents = renderer["contents"].as_array().or_else(|| renderer["items"].as_array());
            let items = unique(contents.into_iter().flatten().filter_map(entry));
            if !items.is_empty() && seen.insert(title.to_lowercase()) {
                out.push(Shelf { title, items });
            }
        }
    }
    out
}

pub fn search_results(root: &Value) -> Vec<Item> {
    unique(all(root, "musicResponsiveListItemRenderer").into_iter().filter_map(item))
}

pub fn page(root: &Value, browse_id: &str) -> Page {
    let header = [
        "musicResponsiveHeaderRenderer",
        "musicDetailHeaderRenderer",
        "musicImmersiveHeaderRenderer",
        "musicVisualHeaderRenderer",
        "musicHeaderRenderer",
    ]
    .iter()
    .find_map(|key| all(root, key).first().copied());
    let title = header.and_then(|h| text(&h["title"])).unwrap_or_else(|| "Musique".into());
    let mut lines = Vec::new();
    for key in ["straplineTextOne", "subtitle"] {
        if let Some(line) = header.and_then(|h| text(&h[key])) {
            lines.push(line);
        }
    }
    let cover = header.and_then(art);
    let scope = all(root, "musicPlaylistShelfRenderer").first().copied().unwrap_or(root);
    let mut tracks: Vec<Item> = all(scope, "musicResponsiveListItemRenderer")
        .into_iter()
        .filter_map(item)
        .filter(|i| i.video_id.is_some())
        .collect();
    tracks.extend(all(root, "musicMultiRowListItemRenderer").into_iter().filter_map(episode));
    let mut tracks = unique(tracks);
    let artist = header.and_then(|h| text(&h["straplineTextOne"]));
    for track in &mut tracks {
        if track.art.is_none() {
            track.art = cover.clone();
        }
        if browse_id.starts_with("MPRE") && (track.subtitle.is_empty() || track.subtitle.contains("plays")) {
            track.subtitle = artist.clone().unwrap_or_default();
        }
    }
    let shelves = shelves(root)
        .into_iter()
        .filter(|s| s.items.iter().any(|i| i.browse_id.is_some()))
        .collect();
    Page { title, subtitle: lines.join(" • "), art: cover, tracks, shelves }
}

#[derive(Clone)]
pub struct Client {
    http: reqwest::blocking::Client,
}

impl Client {
    pub fn new() -> Self {
        let http = reqwest::blocking::Client::builder()
            .user_agent(AGENT)
            .timeout(Duration::from_secs(25))
            .build()
            .unwrap_or_default();
        Self { http }
    }

    fn post(&self, endpoint: &str, mut body: Value) -> Result<Value, String> {
        let language = std::env::var("LANG").ok().and_then(|l| l.get(..2).map(str::to_owned));
        let language = language.filter(|l| l.chars().all(|c| c.is_ascii_lowercase()));
        body["context"] = json!({ "client": {
            "clientName": "WEB_REMIX",
            "clientVersion": VERSION,
            "hl": language.unwrap_or_else(|| "en".into()),
        }});
        let response = self
            .http
            .post(format!("{BASE}{endpoint}?prettyPrint=false"))
            .header("Origin", "https://music.youtube.com")
            .header("X-YouTube-Client-Name", "67")
            .header("X-YouTube-Client-Version", VERSION)
            .json(&body)
            .send()
            .map_err(|e| e.without_url().to_string())?;
        if !response.status().is_success() {
            return Err(format!("HTTP {}", response.status().as_u16()));
        }
        response.json().map_err(|e| e.without_url().to_string())
    }

    pub fn browse(&self, id: &str) -> Result<Value, String> {
        self.post("browse", json!({ "browseId": id }))
    }

    pub fn feed(&self, ids: &[&str]) -> Result<Vec<Shelf>, String> {
        let mut out: Vec<Shelf> = Vec::new();
        let mut failure = None;
        for id in ids {
            match self.browse(id) {
                Ok(root) => {
                    for shelf in shelves(&root) {
                        if !out.iter().any(|s| s.title == shelf.title) {
                            out.push(shelf);
                        }
                    }
                }
                Err(error) => failure = Some(error),
            }
        }
        match failure {
            Some(error) if out.is_empty() => Err(error),
            _ => Ok(out),
        }
    }

    pub fn search(&self, query: &str) -> Result<Vec<Item>, String> {
        Ok(search_results(&self.post("search", json!({ "query": query }))?))
    }

    pub fn page(&self, browse_id: &str) -> Result<Page, String> {
        Ok(page(&self.browse(browse_id)?, browse_id))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(title: &str, video: &str) -> Value {
        json!({ "musicResponsiveListItemRenderer": {
            "playlistItemData": { "videoId": video },
            "flexColumns": [
                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": title }] } } },
                { "musicResponsiveListItemFlexColumnRenderer": { "text": { "runs": [{ "text": "Artiste" }] } } }
            ],
            "fixedColumns": [
                { "musicResponsiveListItemFixedColumnRenderer": { "text": { "runs": [{ "text": "3:21" }] } } }
            ]
        }})
    }

    #[test]
    fn reads_shelves_and_tracks() {
        let root = json!({ "contents": [{ "musicCarouselShelfRenderer": {
            "header": { "musicCarouselShelfBasicHeaderRenderer": { "title": { "runs": [{ "text": "Titres" }] } } },
            "contents": [row("Un", "a"), row("Un", "a"), row("Deux", "b")]
        }}]});
        let found = shelves(&root);
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].items.len(), 2);
        assert_eq!(found[0].items[0].duration.as_deref(), Some("3:21"));
        let page = page(&root, "MPREx");
        assert_eq!(page.tracks.len(), 2);
        assert_eq!(page.tracks[1].video_id.as_deref(), Some("b"));
    }
}
