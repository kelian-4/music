use serde_json::{json, Value};
use std::ffi::{c_char, CStr, CString};
use std::time::Duration;

use crate::webdav::runtime;

const EMBED_LIMIT: usize = 100;
const PAGE: usize = 100;
const PATHFINDER: &str = "https://api-partner.spotify.com/pathfinder/v1/query";
const FETCH_HASH: &str = "19ff1327c29e99c208c86d7a9d8f1929cfdf3d3202a0ff4253c821f1901aa94d";
pub(crate) const BROWSER_UA: &str = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15";
const MATCH_CONFIDENCE: f64 = 0.78;
const PLAUSIBLE_CONFIDENCE: f64 = 0.50;
const TITLE_CONFIDENCE: f64 = 0.80;
const TIE_MARGIN: f64 = 0.04;
const VERSION_WORDS: [&str; 14] = [
    "live", "remix", "remixed", "acoustic", "instrumental", "demo", "edit", "mix", "radio",
    "extended", "mono", "stereo", "sped", "slowed",
];

#[derive(Debug, Clone, PartialEq)]
pub struct Track {
    pub title: String,
    pub artists: String,
    pub duration_ms: i64,
    pub album: Option<String>,
}

fn is_id(text: &str) -> bool {
    text.len() == 22 && text.chars().all(|c| c.is_ascii_alphanumeric())
}

pub fn playlist_id(input: &str) -> Option<String> {
    let value = input.trim();
    if value.is_empty() {
        return None;
    }
    if let Some(position) = value.to_ascii_lowercase().find("spotify:playlist:") {
        let id: String = value[position + 17..].chars().take(22).collect();
        if is_id(&id) {
            return Some(id);
        }
    }
    if let Some(position) = value.to_ascii_lowercase().find("open.spotify.com/") {
        let rest = &value[position + 17..];
        let marker = rest.to_ascii_lowercase().find("playlist/")?;
        let id: String = rest[marker + 9..].chars().take(22).collect();
        if is_id(&id) {
            return Some(id);
        }
        return None;
    }
    is_id(value).then(|| value.to_string())
}

fn find_entity(value: &Value) -> Option<&Value> {
    match value {
        Value::Object(map) => {
            if map.contains_key("trackList") {
                return Some(value);
            }
            map.values().find_map(find_entity)
        }
        Value::Array(items) => items.iter().find_map(find_entity),
        _ => None,
    }
}

fn str_of<'a>(value: &'a Value, key: &str) -> Option<&'a str> {
    value.get(key).and_then(Value::as_str)
}

pub fn embed_tracks(root: &Value) -> Option<(String, Vec<Track>)> {
    let entity = find_entity(root)?;
    let name = str_of(entity, "name")
        .filter(|text| !text.trim().is_empty())
        .unwrap_or("Spotify playlist")
        .to_string();
    let tracks = entity
        .get("trackList")?
        .as_array()?
        .iter()
        .filter_map(|item| {
            let title = str_of(item, "title")?.trim().to_string();
            if title.is_empty() {
                return None;
            }
            Some(Track {
                title,
                artists: str_of(item, "subtitle").unwrap_or("").to_string(),
                duration_ms: item.get("duration").and_then(Value::as_i64).unwrap_or(0),
                album: None,
            })
        })
        .collect();
    Some((name, tracks))
}

fn session_token(root: &Value) -> Option<String> {
    root.pointer("/props/pageProps/state/settings/session/accessToken")
        .and_then(Value::as_str)
        .filter(|text| !text.is_empty())
        .map(str::to_string)
}

pub fn pathfinder_page(body: &Value) -> (Vec<Track>, usize, Option<usize>) {
    let Some(content) = body.pointer("/data/playlistV2/content") else {
        return (Vec::new(), 0, None);
    };
    let items = content.get("items").and_then(Value::as_array).cloned().unwrap_or_default();
    let tracks = items
        .iter()
        .filter_map(|item| {
            let data = item.pointer("/itemV2/data")?;
            let title = str_of(data, "name")?.trim().to_string();
            if title.is_empty() {
                return None;
            }
            let artists = data
                .pointer("/artists/items")
                .and_then(Value::as_array)
                .map(|list| {
                    list.iter()
                        .filter_map(|artist| artist.pointer("/profile/name").and_then(Value::as_str))
                        .collect::<Vec<_>>()
                        .join(", ")
                })
                .unwrap_or_default();
            Some(Track {
                title,
                artists,
                duration_ms: data
                    .pointer("/trackDuration/totalMilliseconds")
                    .and_then(Value::as_i64)
                    .unwrap_or(0),
                album: data.pointer("/albumOfTrack/name").and_then(Value::as_str).map(str::to_string),
            })
        })
        .collect();
    let total = content.get("totalCount").and_then(Value::as_u64).map(|count| count as usize);
    (tracks, items.len(), total)
}

pub(crate) fn track_json(track: &Track) -> Value {
    json!({"title": track.title, "artists": track.artists, "durationMs": track.duration_ms, "album": track.album})
}

async fn load(id: &str) -> Result<Value, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(30))
        .user_agent(BROWSER_UA)
        .build()
        .map_err(|_| "Could not start the connection.".to_string())?;
    let response = client
        .get(format!("https://open.spotify.com/embed/playlist/{id}"))
        .header("Accept", "text/html")
        .send()
        .await
        .map_err(|_| "Spotify could not be reached.".to_string())?;
    if !response.status().is_success() {
        return Err("That playlist could not be read. It may be private.".into());
    }
    let html = response.text().await.map_err(|_| "Spotify sent an unreadable page.".to_string())?;
    let open = "<script id=\"__NEXT_DATA__\" type=\"application/json\">";
    let start = html.find(open).ok_or("Spotify’s page did not contain a track list.")? + open.len();
    let end = html[start..].find("</script>").ok_or("Spotify’s page did not contain a track list.")? + start;
    let root: Value = serde_json::from_str(&html[start..end])
        .map_err(|_| "Spotify’s page did not contain a track list.".to_string())?;
    let (name, mut tracks) =
        embed_tracks(&root).ok_or("That link is not a public Spotify playlist.")?;
    if tracks.len() >= EMBED_LIMIT {
        if let Some(token) = session_token(&root) {
            let mut offset = tracks.len();
            loop {
                let variables = format!(
                    "{{\"uri\":\"spotify:playlist:{id}\",\"offset\":{offset},\"limit\":{PAGE},\"enableWatchFeedEntrypoint\":false}}"
                );
                let extensions = format!(
                    "{{\"persistedQuery\":{{\"version\":1,\"sha256Hash\":\"{FETCH_HASH}\"}}}}"
                );
                let Ok(response) = client
                    .get(PATHFINDER)
                    .bearer_auth(&token)
                    .header("App-platform", "WebPlayer")
                    .header("Accept", "application/json")
                    .query(&[
                        ("operationName", "fetchPlaylist"),
                        ("variables", variables.as_str()),
                        ("extensions", extensions.as_str()),
                    ])
                    .send()
                    .await
                else {
                    break;
                };
                if !response.status().is_success() {
                    break;
                }
                let Ok(raw) = response.text().await else { break };
                let Ok(body) = serde_json::from_str::<Value>(&raw) else { break };
                let (page, read, total) = pathfinder_page(&body);
                tracks.extend(page);
                offset += read;
                if read == 0 || total.map_or(true, |count| offset >= count) {
                    break;
                }
            }
        }
    }
    Ok(json!({
        "id": id,
        "name": name,
        "tracks": tracks.iter().map(track_json).collect::<Vec<_>>(),
    }))
}

fn fold(character: char) -> char {
    match character {
        'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' | 'æ' => 'a',
        'è' | 'é' | 'ê' | 'ë' => 'e',
        'ì' | 'í' | 'î' | 'ï' => 'i',
        'ò' | 'ó' | 'ô' | 'õ' | 'ö' | 'ø' | 'œ' => 'o',
        'ù' | 'ú' | 'û' | 'ü' => 'u',
        'ñ' => 'n',
        'ç' => 'c',
        'ß' => 's',
        other => other,
    }
}

fn normalized(value: &str) -> String {
    value
        .to_lowercase()
        .chars()
        .map(fold)
        .map(|c| if c.is_alphanumeric() { c } else { ' ' })
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn is_open(c: char) -> bool {
    matches!(c, '(' | '[' | '{')
}

fn is_close(c: char) -> bool {
    matches!(c, ')' | ']' | '}')
}

fn bracketed(title: &str) -> (String, Vec<String>) {
    let mut outside = String::new();
    let mut inside = Vec::new();
    let chars: Vec<char> = title.chars().collect();
    let mut index = 0;
    while index < chars.len() {
        if is_open(chars[index]) {
            if let Some(offset) = chars[index + 1..].iter().position(|c| is_close(*c)) {
                let end = index + 1 + offset;
                inside.push(chars[index..=end].iter().collect());
                outside.push(' ');
                index = end + 1;
                continue;
            }
        }
        outside.push(chars[index]);
        index += 1;
    }
    (outside, inside)
}

fn core(title: &str) -> String {
    let (outside, _) = bracketed(title);
    let head = outside.split(" - ").next().unwrap_or("");
    let cleaned = normalized(head);
    if cleaned.is_empty() { normalized(title) } else { cleaned }
}

fn version(title: &str) -> Vec<String> {
    let (_, inside) = bracketed(title);
    let tail = title.split_once(" - ").map(|(_, rest)| rest).unwrap_or("");
    let extras = format!("{} {}", inside.join(" "), tail);
    let mut found: Vec<String> = normalized(&extras)
        .split(' ')
        .filter(|word| VERSION_WORDS.contains(word))
        .map(str::to_string)
        .collect();
    found.sort();
    found.dedup();
    found
}

fn artist_parts(value: &str) -> Vec<String> {
    let mut parts = Vec::new();
    for chunk in value.split([',', '&', '/']) {
        let mut current: Vec<&str> = Vec::new();
        for word in chunk.split_whitespace() {
            let bare = word.trim_matches('.').to_lowercase();
            if bare == "feat" || bare == "ft" || bare == "with" {
                parts.push(current.join(" "));
                current.clear();
            } else {
                current.push(word);
            }
        }
        parts.push(current.join(" "));
    }
    let mut cleaned: Vec<String> =
        parts.iter().map(|part| normalized(part)).filter(|part| part.chars().count() > 1).collect();
    cleaned.sort();
    cleaned.dedup();
    cleaned
}

fn title_score(wanted: &str, candidate: &str) -> f64 {
    let a = core(wanted);
    let b = core(candidate);
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    if a == b {
        return if version(wanted) == version(candidate) { 1.0 } else { 0.6 };
    }
    let at: std::collections::HashSet<&str> = a.split(' ').collect();
    let bt: std::collections::HashSet<&str> = b.split(' ').collect();
    let common = at.intersection(&bt).count() as f64;
    common / at.len().max(bt.len()) as f64 * 0.9
}

fn artist_score(wanted: &str, candidate: &str) -> f64 {
    let wanted_parts = artist_parts(wanted);
    if wanted_parts.is_empty() {
        return 0.6;
    }
    let candidate_parts = artist_parts(candidate);
    if candidate_parts.is_empty() {
        return 0.0;
    }
    let near = |a: &str, b: &str| {
        a == b || (a.len().min(b.len()) >= 4 && (a.contains(b) || b.contains(a)))
    };
    if wanted_parts.iter().any(|part| candidate_parts.iter().any(|other| near(part, other))) { 1.0 } else { 0.0 }
}

fn seconds(text: Option<&str>) -> Option<f64> {
    let text = text?.trim();
    if text.is_empty() {
        return None;
    }
    let parts: Option<Vec<f64>> = text.split(':').map(|p| p.trim().parse::<u32>().ok().map(f64::from)).collect();
    match parts?.as_slice() {
        [m, s] => Some(m * 60.0 + s),
        [h, m, s] => Some(h * 3600.0 + m * 60.0 + s),
        _ => None,
    }
}

fn duration_score(wanted_ms: i64, candidate: Option<f64>) -> f64 {
    let Some(candidate) = candidate else { return 0.6 };
    if wanted_ms <= 0 || candidate <= 0.0 {
        return 0.6;
    }
    let delta = (wanted_ms as f64 / 1000.0 - candidate).abs();
    if delta <= 2.0 {
        1.0
    } else if delta <= 5.0 {
        0.7
    } else if delta <= 10.0 {
        0.4
    } else {
        0.0
    }
}

pub fn best_match(track: &Track, candidates: &[Value]) -> Value {
    let missing = json!({"status": "missing", "confidence": 0.0});
    struct Scored<'a> {
        candidate: &'a Value,
        title: f64,
        artist: f64,
        duration: f64,
        confidence: f64,
    }
    let mut scored: Vec<Scored> = candidates
        .iter()
        .map(|candidate| {
            let title = title_score(&track.title, str_of(candidate, "title").unwrap_or(""));
            let artist = artist_score(&track.artists, str_of(candidate, "artist").unwrap_or(""));
            let duration =
                duration_score(track.duration_ms, seconds(str_of(candidate, "durationText")));
            Scored {
                candidate,
                title,
                artist,
                duration,
                confidence: 0.55 * title + 0.30 * artist + 0.15 * duration,
            }
        })
        .collect();
    if scored.is_empty() {
        return missing;
    }
    scored.sort_by(|a, b| b.confidence.partial_cmp(&a.confidence).unwrap_or(std::cmp::Ordering::Equal));
    let best = &scored[0];
    let tied = scored.get(1).is_some_and(|next| {
        best.confidence - next.confidence < TIE_MARGIN && next.confidence >= MATCH_CONFIDENCE
    });
    let disagree = track.duration_ms > 0
        && seconds(str_of(best.candidate, "durationText")).is_some()
        && best.duration <= 0.0;
    let build = |status: &str| {
        json!({
            "status": status,
            "videoId": best.candidate.get("videoId"),
            "title": best.candidate.get("title"),
            "artist": best.candidate.get("artist"),
            "durationText": best.candidate.get("durationText"),
            "thumbnailUrl": best.candidate.get("thumbnailUrl"),
            "confidence": best.confidence,
        })
    };
    if best.confidence >= MATCH_CONFIDENCE && best.title >= TITLE_CONFIDENCE && !tied && !disagree {
        build("matched")
    } else if best.confidence >= PLAUSIBLE_CONFIDENCE || tied || disagree {
        build("ambiguous")
    } else {
        missing
    }
}

pub(crate) unsafe fn text(pointer: *const c_char) -> String {
    if pointer.is_null() {
        return String::new();
    }
    CStr::from_ptr(pointer).to_string_lossy().into_owned()
}

pub(crate) fn reply(value: Value) -> *mut c_char {
    CString::new(value.to_string().replace('\0', "")).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn amber_spotify_playlist(input: *const c_char) -> *mut c_char {
    let input = text(input);
    let Some(id) = playlist_id(&input) else {
        return reply(json!({"error": "That is not a Spotify playlist link."}));
    };
    match runtime().block_on(load(&id)) {
        Ok(value) => reply(value),
        Err(message) => reply(json!({"error": message})),
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_spotify_match(request: *const c_char) -> *mut c_char {
    let Ok(root) = serde_json::from_str::<Value>(&text(request)) else {
        return reply(json!({"status": "missing", "confidence": 0.0}));
    };
    let track = Track {
        title: str_of(&root["track"], "title").unwrap_or("").to_string(),
        artists: str_of(&root["track"], "artists").unwrap_or("").to_string(),
        duration_ms: root["track"].get("durationMs").and_then(Value::as_i64).unwrap_or(0),
        album: None,
    };
    let candidates = root.get("candidates").and_then(Value::as_array).cloned().unwrap_or_default();
    reply(best_match(&track, &candidates))
}

#[no_mangle]
pub unsafe extern "C" fn amber_spotify_free(pointer: *mut c_char) {
    if !pointer.is_null() {
        drop(CString::from_raw(pointer));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn track(title: &str, artists: &str, ms: i64) -> Track {
        Track { title: title.into(), artists: artists.into(), duration_ms: ms, album: None }
    }

    fn candidate(id: &str, title: &str, artist: &str, duration: &str) -> Value {
        json!({"videoId": id, "title": title, "artist": artist, "durationText": duration})
    }

    #[test]
    fn reads_playlist_ids() {
        let id = "37i9dQZF1DXcBWIGoYBM5M";
        assert_eq!(playlist_id(&format!("https://open.spotify.com/playlist/{id}?si=x")), Some(id.into()));
        assert_eq!(playlist_id(&format!("https://open.spotify.com/intl-fr/playlist/{id}")), Some(id.into()));
        assert_eq!(playlist_id(&format!("spotify:playlist:{id}")), Some(id.into()));
        assert_eq!(playlist_id(id), Some(id.into()));
        assert_eq!(playlist_id("https://open.spotify.com/album/0123456789012345678901"), None);
        assert_eq!(playlist_id(""), None);
    }

    #[test]
    fn matches_an_exact_track() {
        let found = best_match(
            &track("Song (Remastered 2011)", "Band, Guest", 225_000),
            &[
                candidate("a", "Song", "Band", "3:46"),
                candidate("b", "Song (Live)", "Band", "5:10"),
            ],
        );
        assert_eq!(found["status"], "matched");
        assert_eq!(found["videoId"], "a");
    }

    #[test]
    fn rejects_other_lengths_and_empty_results() {
        let cover = best_match(&track("Song", "Band", 225_000), &[candidate("c", "Song", "Band", "9:59")]);
        assert_eq!(cover["status"], "ambiguous");
        assert_eq!(best_match(&track("Song", "Band", 0), &[])["status"], "missing");
        let other = best_match(&track("Song", "Band", 0), &[candidate("d", "Completely Else", "Nobody", "1:00")]);
        assert_eq!(other["status"], "missing");
    }

    #[test]
    fn parses_embed_and_pathfinder_payloads() {
        let root: Value = serde_json::from_str(
            r#"{"props":{"pageProps":{"state":{"settings":{"session":{"accessToken":"tok"}},"data":{"entity":{"name":"Mix","trackList":[{"title":"A","subtitle":"X, Y","duration":1000},{"title":"","subtitle":"Z"}]}}}}}}"#,
        )
        .unwrap();
        let (name, tracks) = embed_tracks(&root).unwrap();
        assert_eq!(name, "Mix");
        assert_eq!(tracks, vec![track("A", "X, Y", 1000)]);
        assert_eq!(session_token(&root).as_deref(), Some("tok"));
        let page: Value = serde_json::from_str(
            r#"{"data":{"playlistV2":{"content":{"totalCount":2,"items":[{"itemV2":{"data":{"name":"T","artists":{"items":[{"profile":{"name":"P"}}]},"trackDuration":{"totalMilliseconds":5},"albumOfTrack":{"name":"Al"}}}}]}}}}"#,
        )
        .unwrap();
        let (tracks, read, total) = pathfinder_page(&page);
        assert_eq!((read, total), (1, Some(2)));
        assert_eq!(tracks[0].artists, "P");
    }
}
