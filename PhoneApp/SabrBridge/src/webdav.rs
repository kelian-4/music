use std::collections::VecDeque;
use std::ffi::{c_char, CStr, CString};
use std::sync::OnceLock;
use std::time::Duration;

const AUDIO: [&str; 12] = [
    "mp3", "flac", "m4a", "aac", "wav", "ogg", "opus", "alac", "aiff", "aif", "caf", "wma",
];
const MAX_FILES: usize = 20_000;
const MAX_FOLDERS: usize = 4_000;
const MAX_DEPTH: usize = 12;

pub(crate) fn runtime() -> &'static tokio::runtime::Runtime {
    static RT: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RT.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .expect("runtime")
    })
}

#[derive(Debug, PartialEq)]
pub struct Entry {
    pub href: String,
    pub folder: bool,
    pub size: u64,
}

fn unescape(text: &str) -> String {
    text.replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
        .replace("&amp;", "&")
}

fn local(name: &str) -> &str {
    name.rsplit(':').next().unwrap_or(name)
}

fn blocks(xml: &str) -> Vec<&str> {
    let mut found = Vec::new();
    let mut rest = xml;
    loop {
        let Some(open) = rest.find("<") else { break };
        let tail = &rest[open..];
        let Some(end) = tail.find('>') else { break };
        let tag = &tail[1..end];
        let name = tag.split_whitespace().next().unwrap_or("");
        if !tag.starts_with('/') && !tag.ends_with('/') && local(name) == "response" {
            let close = tail[end..].find("response>").map(|index| end + index);
            match close {
                Some(close) => {
                    found.push(&tail[end + 1..close]);
                    rest = &tail[close..];
                    continue;
                }
                None => break,
            }
        }
        rest = &tail[end + 1..];
    }
    found
}

fn element<'a>(block: &'a str, wanted: &str) -> Option<&'a str> {
    let mut rest = block;
    while let Some(open) = rest.find('<') {
        let tail = &rest[open..];
        let end = tail.find('>')?;
        let tag = &tail[1..end];
        let name = tag.split_whitespace().next().unwrap_or("");
        if !tag.starts_with('/') && !tag.ends_with('/') && local(name) == wanted {
            let inner = &tail[end + 1..];
            let close = inner.find("</")?;
            return Some(&inner[..close]);
        }
        rest = &tail[end + 1..];
    }
    None
}

fn has_collection(block: &str) -> bool {
    let mut rest = block;
    while let Some(open) = rest.find('<') {
        let tail = &rest[open..];
        let Some(end) = tail.find('>') else { return false };
        let tag = tail[1..end].trim_end_matches('/');
        let name = tag.split_whitespace().next().unwrap_or("");
        if local(name) == "collection" {
            return true;
        }
        rest = &tail[end + 1..];
    }
    false
}

pub fn parse(xml: &str) -> Vec<Entry> {
    blocks(xml)
        .into_iter()
        .filter_map(|block| {
            let href = unescape(element(block, "href")?.trim());
            let size = element(block, "getcontentlength")
                .and_then(|value| value.trim().parse().ok())
                .unwrap_or(0);
            Some(Entry { href, folder: has_collection(block), size })
        })
        .collect()
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' && index + 2 < bytes.len() {
            let pair = [bytes[index + 1], bytes[index + 2]];
            if let Ok(hex) = std::str::from_utf8(&pair) {
                if let Ok(value) = u8::from_str_radix(hex, 16) {
                    out.push(value);
                    index += 3;
                    continue;
                }
            }
        }
        out.push(bytes[index]);
        index += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn path_of(href: &str) -> String {
    let without_scheme = match href.find("://") {
        Some(position) => {
            let rest = &href[position + 3..];
            match rest.find('/') {
                Some(slash) => &rest[slash..],
                None => "/",
            }
        }
        None => href,
    };
    percent_decode(without_scheme)
}

fn is_audio(path: &str) -> bool {
    match path.rsplit_once('.') {
        Some((_, extension)) => AUDIO.contains(&extension.to_ascii_lowercase().as_str()),
        None => false,
    }
}

fn json_string(text: &str) -> String {
    let mut out = String::with_capacity(text.len() + 2);
    out.push('"');
    for character in text.chars() {
        match character {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn failure(message: &str) -> String {
    format!("{{\"error\":{}}}", json_string(message))
}

fn status_message(status: u16) -> String {
    match status {
        401 | 403 => "The server refused the username or password.".into(),
        404 => "The server has nothing at that address.".into(),
        405 | 501 => "That address is not a WebDAV share.".into(),
        500..=599 => format!("The server is having a problem (HTTP {status})."),
        _ => format!("The server answered with HTTP {status}."),
    }
}

async fn propfind(
    client: &reqwest::Client,
    url: &str,
    user: &str,
    password: &str,
) -> Result<Vec<Entry>, String> {
    let method = reqwest::Method::from_bytes(b"PROPFIND").map_err(|_| "Invalid request.".to_string())?;
    let mut request = client
        .request(method, url)
        .header("Depth", "1")
        .header("Content-Type", "application/xml")
        .body("<?xml version=\"1.0\"?><propfind xmlns=\"DAV:\"><prop><getcontentlength/><resourcetype/></prop></propfind>");
    if !user.is_empty() || !password.is_empty() {
        request = request.basic_auth(user, Some(password));
    }
    let response = request.send().await.map_err(|error| {
        if error.is_timeout() {
            "The server took too long to answer.".to_string()
        } else {
            "The server could not be reached.".to_string()
        }
    })?;
    let status = response.status().as_u16();
    if status != 207 && status != 200 {
        return Err(status_message(status));
    }
    let text = response.text().await.map_err(|_| "The server sent an unreadable answer.".to_string())?;
    Ok(parse(&text))
}

async fn walk(base: &str, user: &str, password: &str) -> Result<String, String> {
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(|_| "Could not start the connection.".to_string())?;
    let base_url = reqwest::Url::parse(base).map_err(|_| "Enter a valid HTTP or HTTPS address.".to_string())?;
    if base_url.scheme() != "http" && base_url.scheme() != "https" {
        return Err("Enter a valid HTTP or HTTPS address.".into());
    }
    let root = {
        let path = percent_decode(base_url.path());
        if path.ends_with('/') { path } else { format!("{path}/") }
    };
    let mut queue: VecDeque<(String, usize)> = VecDeque::new();
    queue.push_back((root.clone(), 0));
    let mut files: Vec<(String, u64)> = Vec::new();
    let mut seen: Vec<String> = vec![root.clone()];
    let mut folders = 0usize;
    let mut first = true;
    while let Some((path, depth)) = queue.pop_front() {
        if files.len() >= MAX_FILES || folders >= MAX_FOLDERS {
            break;
        }
        folders += 1;
        let mut target = base_url.clone();
        target.set_path(&path);
        let entries = match propfind(&client, target.as_str(), user, password).await {
            Ok(entries) => entries,
            Err(message) if first => return Err(message),
            Err(_) => continue,
        };
        first = false;
        for entry in entries {
            let child = path_of(&entry.href);
            let normal = child.trim_end_matches('/');
            if normal == path.trim_end_matches('/') {
                continue;
            }
            if entry.folder {
                let folder = format!("{normal}/");
                if depth < MAX_DEPTH && !seen.contains(&folder) {
                    seen.push(folder.clone());
                    queue.push_back((folder, depth + 1));
                }
            } else if is_audio(&child) {
                if files.len() < MAX_FILES {
                    let relative = child.strip_prefix(root.trim_end_matches('/')).unwrap_or(&child);
                    files.push((relative.trim_start_matches('/').to_string(), entry.size));
                }
            }
        }
    }
    let rows: Vec<String> = files
        .iter()
        .map(|(path, size)| format!("{{\"path\":{},\"size\":{}}}", json_string(path), size))
        .collect();
    Ok(format!("{{\"files\":[{}]}}", rows.join(",")))
}

unsafe fn text(pointer: *const c_char) -> String {
    if pointer.is_null() {
        return String::new();
    }
    CStr::from_ptr(pointer).to_string_lossy().into_owned()
}

#[no_mangle]
pub unsafe extern "C" fn amber_webdav_list(
    base: *const c_char,
    user: *const c_char,
    password: *const c_char,
) -> *mut c_char {
    let (base, user, password) = (text(base), text(user), text(password));
    let result = runtime().block_on(walk(&base, &user, &password));
    let json = result.unwrap_or_else(|message| failure(&message));
    CString::new(json.replace('\0', "")).map(CString::into_raw).unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub unsafe extern "C" fn amber_webdav_free(pointer: *mut c_char) {
    if !pointer.is_null() {
        drop(CString::from_raw(pointer));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_a_multistatus_listing() {
        let xml = r#"<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">
<d:response><d:href>/music/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/music/A%20B/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/music/t%26k.flac</d:href><d:propstat><d:prop><d:getcontentlength>1234</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>
</d:multistatus>"#;
        let entries = parse(xml);
        assert_eq!(entries.len(), 3);
        assert!(entries[0].folder && entries[1].folder);
        assert_eq!(entries[2], Entry { href: "/music/t%26k.flac".into(), folder: false, size: 1234 });
        assert_eq!(path_of("http://h/music/A%20B/x.mp3"), "/music/A B/x.mp3");
    }

    #[test]
    fn filters_audio_extensions() {
        assert!(is_audio("/a/b.FLAC"));
        assert!(!is_audio("/a/cover.jpg"));
        assert!(!is_audio("/a/noext"));
    }
}
