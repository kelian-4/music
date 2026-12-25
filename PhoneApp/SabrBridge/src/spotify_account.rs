use serde_json::{json, Value};
use std::ffi::{c_char, CString};
use std::time::Duration;

use crate::spotify::{reply, text, track_json, Track, BROWSER_UA};
use crate::webdav::runtime;

const API: &str = "https://api.spotify.com/v1";
const MAX_PAGES: usize = 600;

pub fn token_from_payload(body: &str) -> Option<String> {
    let root: Value = serde_json::from_str(body).ok()?;
    if root.get("isAnonymous").and_then(Value::as_bool).unwrap_or(false) {
        return None;
    }
    root.get("accessToken")
        .or_else(|| root.get("access_token"))
        .and_then(Value::as_str)
        .filter(|token| !token.is_empty())
        .map(str::to_string)
}

fn quoted_after(html: &str, key: &str) -> Option<String> {
    let start = html.find(key)? + key.len();
    let rest = html[start..].trim_start();
    let rest = rest.strip_prefix(':')?.trim_start().strip_prefix('"')?;
    let end = rest.find('"')?;
    Some(rest[..end].to_string())
}

pub fn token_from_home(html: &str) -> Option<String> {
    let token = quoted_after(html, "\"accessToken\"")?;
    let anonymous = html
        .find("\"isAnonymous\"")
        .map(|at| html[at..].trim_start_matches("\"isAnonymous\"").trim_start().starts_with(":true"))
        .unwrap_or(false);
    if anonymous || token.is_empty() {
        None
    } else {
        Some(token)
    }
}

pub fn parse_track(item: &Value) -> Option<Track> {
    let track = item.get("track").unwrap_or(item);
    if track.is_null() || track.get("type").and_then(Value::as_str) == Some("episode") {
        return None;
    }
    let title = track.get("name").and_then(Value::as_str)?.to_string();
    if title.is_empty() {
        return None;
    }
    let artists = track
        .get("artists")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .filter_map(|artist| artist.get("name").and_then(Value::as_str))
                .collect::<Vec<_>>()
                .join(", ")
        })
        .unwrap_or_default();
    Some(Track {
        title,
        artists,
        duration_ms: track.get("duration_ms").and_then(Value::as_i64).unwrap_or(0),
        album: track.get("album").and_then(|a| a.get("name")).and_then(Value::as_str).map(str::to_string),
    })
}

fn client() -> Result<reqwest::Client, String> {
    reqwest::Client::builder()
        .timeout(Duration::from_secs(30))
        .user_agent(BROWSER_UA)
        .build()
        .map_err(|_| "Could not start the connection.".to_string())
}

async fn mint(client: &reqwest::Client, cookie: &str) -> Result<String, String> {
    let cookie_header = format!("sp_dc={cookie}");
    for url in [
        "https://open.spotify.com/get_access_token?reason=transport&productType=web_player",
        "https://open.spotify.com/api/token",
    ] {
        let Ok(response) = client
            .get(url)
            .header("Cookie", &cookie_header)
            .header("Accept", "application/json")
            .send()
            .await
        else {
            continue;
        };
        if !response.status().is_success() {
            continue;
        }
        if let Ok(body) = response.text().await {
            if let Some(token) = token_from_payload(&body) {
                return Ok(token);
            }
        }
    }
    let response = client
        .get("https://open.spotify.com/")
        .header("Cookie", &cookie_header)
        .send()
        .await
        .map_err(|_| "Spotify could not be reached.".to_string())?;
    let html = response.text().await.map_err(|_| "Spotify sent an unreadable page.".to_string())?;
    token_from_home(&html).ok_or_else(|| "Spotify refused the session. Sign in again.".to_string())
}

async fn get(client: &reqwest::Client, token: &str, url: &str) -> Result<Value, String> {
    for attempt in 0..3 {
        let response = client
            .get(url)
            .bearer_auth(token)
            .header("Accept", "application/json")
            .send()
            .await
            .map_err(|_| "Spotify could not be reached.".to_string())?;
        let status = response.status();
        if status.as_u16() == 429 && attempt < 2 {
            let wait = response
                .headers()
                .get("retry-after")
                .and_then(|v| v.to_str().ok())
                .and_then(|v| v.parse::<u64>().ok())
                .unwrap_or(2)
                .min(10);
            tokio::time::sleep(Duration::from_secs(wait)).await;
            continue;
        }
        if status.as_u16() == 401 || status.as_u16() == 403 {
            return Err("Spotify refused the session. Sign in again.".into());
        }
        if !status.is_success() {
            return Err(format!("Spotify answered {}.", status.as_u16()));
        }
        let body = response.text().await.map_err(|_| "Spotify sent an unreadable answer.".to_string())?;
        return serde_json::from_str(&body).map_err(|_| "Spotify sent an unreadable answer.".to_string());
    }
    Err("Spotify is busy. Try again later.".into())
}

async fn pages(client: &reqwest::Client, token: &str, first: String) -> Result<Vec<Value>, String> {
    let mut items = Vec::new();
    let mut next = Some(first);
    let mut count = 0;
    while let Some(url) = next {
        count += 1;
        if count > MAX_PAGES {
            break;
        }
        let page = get(client, token, &url).await?;
        if let Some(list) = page.get("items").and_then(Value::as_array) {
            items.extend(list.iter().cloned());
        }
        next = page.get("next").and_then(Value::as_str).map(str::to_string);
    }
    Ok(items)
}

async fn run(request: &Value) -> Result<Value, String> {
    let cookie = request.get("cookie").and_then(Value::as_str).unwrap_or("").trim().to_string();
    if cookie.is_empty() {
        return Err("Sign in to Spotify first.".into());
    }
    let client = client()?;
    let token = mint(&client, &cookie).await?;
    match request.get("action").and_then(Value::as_str).unwrap_or("") {
        "playlists" => {
            let items = pages(&client, &token, format!("{API}/me/playlists?limit=50")).await?;
            let list: Vec<Value> = items
                .iter()
                .filter_map(|entry| {
                    let id = entry.get("id").and_then(Value::as_str)?;
                    let name = entry.get("name").and_then(Value::as_str)?;
                    let count = entry
                        .get("tracks")
                        .or_else(|| entry.get("items"))
                        .and_then(|t| t.get("total"))
                        .and_then(Value::as_i64)
                        .unwrap_or(0);
                    Some(json!({"id": id, "name": name, "count": count}))
                })
                .collect();
            Ok(json!({"playlists": list}))
        }
        "liked" => {
            let items = pages(&client, &token, format!("{API}/me/tracks?limit=50")).await?;
            let tracks: Vec<Value> = items.iter().filter_map(parse_track).map(|t| track_json(&t)).collect();
            Ok(json!({"id": "liked", "name": "Liked Songs", "tracks": tracks}))
        }
        "playlist" => {
            let id = request.get("id").and_then(Value::as_str).unwrap_or("");
            if id.is_empty() || !id.chars().all(|c| c.is_ascii_alphanumeric()) {
                return Err("That playlist could not be read.".into());
            }
            let meta = get(&client, &token, &format!("{API}/playlists/{id}?fields=name")).await?;
            let name = meta.get("name").and_then(Value::as_str).unwrap_or("Spotify playlist").to_string();
            let items = pages(&client, &token, format!("{API}/playlists/{id}/tracks?limit=100")).await?;
            let tracks: Vec<Value> = items.iter().filter_map(parse_track).map(|t| track_json(&t)).collect();
            Ok(json!({"id": id, "name": name, "tracks": tracks}))
        }
        "canvas" => {
            let title = request.get("title").and_then(Value::as_str).unwrap_or("");
            let artist = request.get("artist").and_then(Value::as_str).unwrap_or("");
            canvas(&client, &token, title, artist).await
        }
        _ => Err("Unknown request.".into()),
    }
}

fn same(a: &str, b: &str) -> bool {
    let plain = |value: &str| -> String {
        value.to_lowercase().chars().filter(|c| c.is_alphanumeric()).collect()
    };
    let (a, b) = (plain(a), plain(b));
    !a.is_empty() && !b.is_empty() && (a.starts_with(&b) || b.starts_with(&a))
}

fn canvas_request(uri: &str) -> Vec<u8> {
    fn field(value: &[u8]) -> Vec<u8> {
        let mut out = vec![0x0a];
        let mut length = value.len();
        while length >= 0x80 {
            out.push((length as u8 & 0x7f) | 0x80);
            length >>= 7;
        }
        out.push(length as u8);
        out.extend_from_slice(value);
        out
    }
    field(&field(uri.as_bytes()))
}

fn canvas_url(body: &[u8]) -> Option<String> {
    let text: String = body.iter().map(|&b| if (0x21..0x7f).contains(&b) { b as char } else { ' ' }).collect();
    text.split(' ').find_map(|word| {
        let start = word.find("https://")?;
        let end = word[start..].find(".cnvs.mp4")? + ".cnvs.mp4".len();
        Some(word[start..start + end].to_string())
    })
}

async fn canvas(client: &reqwest::Client, token: &str, title: &str, artist: &str) -> Result<Value, String> {
    let url = reqwest::Url::parse_with_params(
        &format!("{API}/search"),
        &[("q", format!("{title} {artist}").as_str()), ("type", "track"), ("limit", "10")],
    )
    .map_err(|_| "Unreadable request.".to_string())?;
    let found = get(client, token, url.as_str()).await?;
    let uri = found
        .pointer("/tracks/items")
        .and_then(Value::as_array)
        .and_then(|items| {
            items.iter().find(|item| {
                let name = item.get("name").and_then(Value::as_str).unwrap_or("");
                let credited = item
                    .get("artists")
                    .and_then(Value::as_array)
                    .map(|list| {
                        list.iter()
                            .filter_map(|a| a.get("name").and_then(Value::as_str))
                            .any(|a| artist.to_lowercase().contains(&a.to_lowercase()))
                    })
                    .unwrap_or(false);
                same(name, title) && credited
            })
        })
        .and_then(|item| item.get("uri").and_then(Value::as_str));
    let Some(uri) = uri else {
        return Ok(json!({}));
    };
    let response = client
        .post("https://spclient.wg.spotify.com/canvaz-cache/v0/canvases")
        .bearer_auth(token)
        .header("Accept", "application/protobuf")
        .header("Content-Type", "application/protobuf")
        .body(canvas_request(uri))
        .send()
        .await
        .map_err(|_| "Spotify could not be reached.".to_string())?;
    let body = response.bytes().await.map_err(|_| "Spotify sent an unreadable answer.".to_string())?;
    Ok(canvas_url(&body).map(|url| json!({"url": url})).unwrap_or_else(|| json!({})))
}

#[no_mangle]
pub unsafe extern "C" fn amber_spotify_account(request: *const c_char) -> *mut c_char {
    let Ok(root) = serde_json::from_str::<Value>(&text(request)) else {
        return reply(json!({"error": "Unreadable request."}));
    };
    match runtime().block_on(run(&root)) {
        Ok(value) => reply(value),
        Err(message) => reply(json!({"error": message})),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn payload_token_and_anonymous() {
        assert_eq!(token_from_payload(r#"{"accessToken":"abc","isAnonymous":false}"#), Some("abc".into()));
        assert_eq!(token_from_payload(r#"{"access_token":"xyz"}"#), Some("xyz".into()));
        assert_eq!(token_from_payload(r#"{"accessToken":"abc","isAnonymous":true}"#), None);
        assert_eq!(token_from_payload("nope"), None);
    }

    #[test]
    fn canvas_wire_format() {
        assert_eq!(canvas_request("ab"), vec![0x0a, 4, 0x0a, 2, b'a', b'b']);
        let body = b"\x0a\x40\x12\x2ahttps://canvaz.scdn.co/x/y.cnvs.mp4\x2a\x01";
        assert_eq!(canvas_url(body), Some("https://canvaz.scdn.co/x/y.cnvs.mp4".into()));
        assert_eq!(canvas_url(b"nothing"), None);
    }

    #[test]
    fn home_token() {
        let html = r#"..."isAnonymous":false,"accessToken":"tok123","x":1"#;
        assert_eq!(token_from_home(html), Some("tok123".into()));
        let anon = r#""accessToken": "t","isAnonymous":true"#;
        assert_eq!(token_from_home(anon), None);
    }

    #[test]
    fn tracks_skip_episodes_and_nulls() {
        let song = json!({"track": {"name": "Song", "artists": [{"name": "A"}, {"name": "B"}], "duration_ms": 1000, "album": {"name": "Alb"}}});
        let episode = json!({"track": {"name": "Ep", "type": "episode"}});
        let gone = json!({"track": null});
        let t = parse_track(&song).unwrap();
        assert_eq!((t.title.as_str(), t.artists.as_str(), t.duration_ms), ("Song", "A, B", 1000));
        assert!(parse_track(&episode).is_none());
        assert!(parse_track(&gone).is_none());
    }
}
