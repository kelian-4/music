mod mix;
mod vocals;
mod analysis;
mod spotify;
mod spotify_account;
mod webdav;
use std::ffi::{c_char, CStr};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom, Write};
use std::net::{TcpListener, TcpStream};
use std::collections::HashMap;
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::sync::atomic::{AtomicI32, Ordering};

static STREAMS: OnceLock<Mutex<HashMap<i32, i32>>> = OnceLock::new();
type ProgressState = Arc<(Mutex<(u64, bool, bool)>, Condvar)>;
static FILE_STREAMS: OnceLock<Mutex<HashMap<i32, ProgressState>>> = OnceLock::new();
static NEXT_TOKEN: AtomicI32 = AtomicI32::new(100_000);

#[cfg(test)]
mod network_tests {
    use super::*;

    fn mp4_box(kind: &[u8; 4], data: &[u8]) -> Vec<u8> {
        let mut bytes = ((data.len() + 8) as u32).to_be_bytes().to_vec();
        bytes.extend_from_slice(kind);
        bytes.extend_from_slice(data);
        bytes
    }

    #[test]
    fn preview_waits_for_the_complete_media_box_at_every_chunk_boundary() {
        let mut bytes = mp4_box(b"ftyp", b"M4A ");
        bytes.extend(mp4_box(b"moov", b"metadata"));
        bytes.extend(mp4_box(b"moof", b"fragment"));
        bytes.extend(mp4_box(b"mdat", b"encoded audio"));
        for length in 0..bytes.len() {
            assert_eq!(complete_mp4_media_prefix(&bytes[..length]), 0);
        }
        assert_eq!(complete_mp4_media_prefix(&bytes), bytes.len());
    }

    #[test]
    fn preview_excludes_an_incomplete_following_fragment() {
        let mut bytes = mp4_box(b"mdat", b"first complete fragment");
        let first_end = bytes.len();
        bytes.extend(mp4_box(b"moof", b"second fragment"));
        let next = mp4_box(b"mdat", b"second complete fragment");
        let second_start = bytes.len();
        bytes.extend(&next);
        for length in second_start..bytes.len() {
            assert_eq!(complete_mp4_media_prefix(&bytes[..length]), first_end);
        }
        assert_eq!(complete_mp4_media_prefix(&bytes), bytes.len());
    }

    #[test]
    fn preview_handles_extended_box_sizes_and_rejects_incomplete_headers() {
        let mut bytes = 1u32.to_be_bytes().to_vec();
        bytes.extend_from_slice(b"mdat");
        bytes.extend_from_slice(&20u64.to_be_bytes());
        bytes.extend_from_slice(b"data");
        for length in 0..20 { assert_eq!(complete_mp4_media_prefix(&bytes[..length]), 0); }
        assert_eq!(complete_mp4_media_prefix(&bytes), 20);
        bytes[8..16].copy_from_slice(&u64::MAX.to_be_bytes());
        assert_eq!(complete_mp4_media_prefix(&bytes), 0);
        assert_eq!(complete_mp4_media_prefix(&[0; 16]), 0);
    }

    #[test]
    #[ignore = "Requires explicit network access and video IDs"]
    fn reported_audio_previews_decode_as_mp4() {
        let ids = std::env::var("BP_SABR_LIVE_VIDEO_IDS").expect("Set BP_SABR_LIVE_VIDEO_IDS");
        let directory = std::env::temp_dir().join("bp-sabr-live-validation");
        std::fs::create_dir_all(&directory).unwrap();
        for video_id in ids.split(',') {
            assert!(video_id.chars().all(|c| c.is_ascii_alphanumeric() || c == '_' || c == '-'));
            let path = directory.join(format!("{video_id}.m4a"));
            let started = std::time::Instant::now();
            run_preview(video_id, path.to_str().unwrap()).unwrap();
            let bytes = std::fs::read(&path).unwrap();
            assert!(bytes.len() >= 64 * 1024);
            assert!(bytes[..64].windows(4).any(|b| b == b"ftyp"), "missing MP4 header");
            assert_eq!(complete_mp4_media_prefix(&bytes), bytes.len(), "preview ends inside an MP4 fragment");
            eprintln!("LIVE_PREVIEW video={video_id} bytes={} elapsed_ms={} path={}",
                bytes.len(), started.elapsed().as_millis(), path.display());
        }
    }
}

fn streams() -> &'static Mutex<HashMap<i32, i32>> {
    STREAMS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn file_streams() -> &'static Mutex<HashMap<i32, ProgressState>> {
    FILE_STREAMS.get_or_init(|| Mutex::new(HashMap::new()))
}

#[no_mangle]
pub unsafe extern "C" fn amber_file_stream_start(
    output: *const c_char, content_length: i64,
) -> i32 {
    if output.is_null() || content_length <= 0 { return -1; }
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -2; };
    let path = path.to_owned();
    if File::create(&path).is_err() { return -3; }
    let Ok(listener) = TcpListener::bind("127.0.0.1:0") else { return -4; };
    let Ok(address) = listener.local_addr() else { return -5; };
    let port = i32::from(address.port());
    let state: ProgressState = Arc::new((Mutex::new((0, false, false)), Condvar::new()));
    file_streams().lock().unwrap().insert(port, Arc::clone(&state));
    streams().lock().unwrap().insert(port, 0);
    std::thread::spawn(move || {
        let _ = serve_progressive(listener, &path, content_length as u64, state);
    });
    port
}

#[no_mangle]
pub extern "C" fn amber_file_stream_update(
    port: i32, available: i64, finished: i32,
) {
    let state = file_streams().lock().unwrap().get(&port).cloned();
    if let Some(state) = state {
        let (lock, ready) = &*state;
        let mut progress = lock.lock().unwrap();
        progress.0 = available.max(0) as u64;
        progress.1 = finished == 1;
        progress.2 = finished < 0;
        ready.notify_all();
        if finished != 0 {
            streams().lock().unwrap().insert(port, finished.signum());
        }
    }
}

fn run_controlled(video_id: &str, output: &str, token: Option<i32>) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
    runtime.block_on(async {
        let client = reqwest::Client::builder().build()?;
        let (_info, mut chunks) = sabr_rs::stream_audio(&client, video_id).await?;
        let mut file = File::create(output)?;
        let mut written = 0usize;
        let mut consecutive_timeouts = 0u8;
        loop {
            if let Some(token) = token {
                if *streams().lock().unwrap().get(&token).unwrap_or(&-3) == -3 {
                    return Err("SABR download cancelled".into());
                }
            }
            match tokio::time::timeout(std::time::Duration::from_secs(10), chunks.recv()).await {
                Ok(Some(chunk)) => {
                    let chunk = chunk?;
                    consecutive_timeouts = 0;
                    file.write_all(&chunk)?;
                    file.flush()?;
                    written += chunk.len();
                }
                Ok(None) => break,
                Err(_) => {
                    consecutive_timeouts += 1;
                    if consecutive_timeouts >= 6 {
                        return Err("SABR stalled before the complete audio arrived".into());
                    }
                }
            }
        }
        file.flush()?;
        if written < 1024 { return Err("SABR returned no audio".into()); }
        Ok(())
    })
}

fn run(video_id: &str, output: &str) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    run_controlled(video_id, output, None)
}

fn complete_mp4_media_prefix(bytes: &[u8]) -> usize {
    let mut offset = 0usize;
    let mut complete_media = 0usize;
    while bytes.len() - offset >= 8 {
        let size32 = u32::from_be_bytes(bytes[offset..offset + 4].try_into().unwrap());
        let (size, header_length) = if size32 == 1 {
            if bytes.len() - offset < 16 { break; }
            (u64::from_be_bytes(bytes[offset + 8..offset + 16].try_into().unwrap()), 16)
        } else {
            (u64::from(size32), 8)
        };
        if size < header_length || size > (bytes.len() - offset) as u64 { break; }
        let end = offset + size as usize;
        if &bytes[offset + 4..offset + 8] == b"mdat" { complete_media = end; }
        offset = end;
    }
    complete_media
}

fn run_preview(video_id: &str, output: &str) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
    runtime.block_on(async {
        let client = reqwest::Client::builder().build()?;
        let (info, mut chunks) = sabr_rs::stream_audio(&client, video_id).await?;
        let mut file = File::create(output)?;
        let is_mp4 = info.mime_type.contains("mp4");
        let mut bytes = Vec::with_capacity(384 * 1024);
        loop {
            match tokio::time::timeout(std::time::Duration::from_secs(8), chunks.recv()).await {
                Ok(Some(chunk)) => {
                    let chunk = chunk?;
                    if bytes.len().saturating_add(chunk.len()) > 4 * 1024 * 1024 {
                        return Err("SABR preview exceeded the bounded fragment buffer".into());
                    }
                    bytes.extend_from_slice(&chunk);
                    let complete = if is_mp4 { complete_mp4_media_prefix(&bytes) } else { bytes.len() };
                    if complete >= 256 * 1024 { break; }
                }
                Ok(None) => break,
                Err(_) if bytes.len() >= 64 * 1024 => break,
                Err(_) => return Err("SABR preview timed out".into()),
            }
        }
        let complete = if is_mp4 { complete_mp4_media_prefix(&bytes) } else { bytes.len() };
        if complete < 64 * 1024 { return Err("SABR preview returned too little complete audio".into()); }
        file.write_all(&bytes[..complete])?;
        file.flush()?;
        Ok(())
    })
}

#[no_mangle]
pub unsafe extern "C" fn amber_sabr_preview(video_id: *const c_char, output: *const c_char) -> i32 {
    if video_id.is_null() || output.is_null() { return -1; }
    let Ok(video) = CStr::from_ptr(video_id).to_str() else { return -2; };
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -3; };
    match run_preview(video, path) {
        Ok(()) => 0,
        Err(error) => { eprintln!("Amber SABR preview error: {error}"); -4 }
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_sabr_download_start(video_id: *const c_char, output: *const c_char) -> i32 {
    if video_id.is_null() || output.is_null() { return -1; }
    let Ok(video) = CStr::from_ptr(video_id).to_str() else { return -2; };
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -3; };
    let video = video.to_owned();
    let path = path.to_owned();
    let token = NEXT_TOKEN.fetch_add(1, Ordering::Relaxed);
    streams().lock().unwrap().insert(token, 0);
    std::thread::spawn(move || {
        let outcome = run_controlled(&video, &path, Some(token));
        streams().lock().unwrap().insert(token, if outcome.is_ok() { 1 } else { -1 });
        if let Err(error) = outcome { eprintln!("Amber SABR async error: {error}"); }
    });
    token
}

#[no_mangle]
pub unsafe extern "C" fn amber_sabr_download(video_id: *const c_char, output: *const c_char) -> i32 {
    if video_id.is_null() || output.is_null() { return -1; }
    let Ok(video) = CStr::from_ptr(video_id).to_str() else { return -2; };
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -3; };
    match run(video, path) {
        Ok(()) => 0,
        Err(error) => { eprintln!("Amber SABR error: {error}"); -4 }
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_sabr_stream(video_id: *const c_char, output: *const c_char) -> i32 {
    if video_id.is_null() || output.is_null() { return -1; }
    let Ok(video) = CStr::from_ptr(video_id).to_str() else { return -2; };
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -3; };
    let video = video.to_owned();
    let path = path.to_owned();
    let Ok(listener) = TcpListener::bind("127.0.0.1:0") else { return -4; };
    let Ok(address) = listener.local_addr() else { return -5; };
    let port = i32::from(address.port());
    streams().lock().unwrap().insert(port, 0);
    std::thread::spawn(move || {
        let outcome = (|| -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
            let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
            runtime.block_on(async {
                let client = reqwest::Client::builder().build()?;
                let (info, mut chunks) = sabr_rs::stream_audio(&client, &video).await?;
                let length = if info.content_length > 0 { info.content_length } else {
                    (info.duration_secs * 256_000 / 8).max(1)
                };
                let mut file = File::create(&path)?;
                let state = Arc::new((Mutex::new((0u64, false, false)), Condvar::new()));
                file_streams().lock().unwrap().insert(port, Arc::clone(&state));
                let server_state = Arc::clone(&state);
                let server_path = path.clone();
                std::thread::spawn(move || {
                    let _ = serve_progressive(listener, &server_path, length, server_state);
                });
                let mut written = 0usize;
                loop {
                    if *streams().lock().unwrap().get(&port).unwrap_or(&-3) == -3 {
                        return Err("SABR stream cancelled".into());
                    }
                    match tokio::time::timeout(std::time::Duration::from_secs(10), chunks.recv()).await {
                        Ok(Some(chunk)) => {
                            let chunk = chunk?;
                            file.write_all(&chunk)?;
                            file.flush()?;
                            written += chunk.len();
                            let (lock, ready) = &*state;
                            lock.lock().unwrap().0 = written as u64;
                            ready.notify_all();
                        }
                        Ok(None) => break,
                        Err(_) if written >= 1024 => break,
                        Err(_) => return Err("SABR timed out before audio".into()),
                    }
                }
                file.flush()?;
                if written < 1024 { return Err("SABR returned no audio".into()); }
                let (lock, ready) = &*state;
                lock.lock().unwrap().1 = true;
                ready.notify_all();
                Ok::<(), Box<dyn std::error::Error + Send + Sync>>(())
            })
        })();
        streams().lock().unwrap().insert(port, if outcome.is_ok() { 1 } else { -1 });
        if let Err(error) = outcome { eprintln!("Amber SABR stream error: {error}"); }
    });
    port
}

#[no_mangle]
pub unsafe extern "C" fn amber_direct_stream(
    media_url: *const c_char,
    user_agent: *const c_char,
    output: *const c_char,
    content_length: i64,
) -> i32 {
    if media_url.is_null() || user_agent.is_null() || output.is_null() || content_length <= 0 {
        return -1;
    }
    let Ok(url) = CStr::from_ptr(media_url).to_str() else { return -2; };
    let Ok(agent) = CStr::from_ptr(user_agent).to_str() else { return -3; };
    let Ok(path) = CStr::from_ptr(output).to_str() else { return -4; };
    let (url, agent, path) = (url.to_owned(), agent.to_owned(), path.to_owned());
    let Ok(listener) = TcpListener::bind("127.0.0.1:0") else { return -5; };
    let Ok(address) = listener.local_addr() else { return -6; };
    let port = i32::from(address.port());
    streams().lock().unwrap().insert(port, 0);
    std::thread::spawn(move || {
        let outcome = (|| -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
            let state = Arc::new((Mutex::new((0u64, false, false)), Condvar::new()));
            let server_state = Arc::clone(&state);
            let server_path = path.clone();
            std::thread::spawn(move || {
                let _ = serve_progressive(
                    listener, &server_path, content_length as u64, server_state);
            });
            let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
            runtime.block_on(async {
                let client = reqwest::Client::builder().build()?;
                let response = client.get(url)
                    .header("User-Agent", agent)
                    .header("Range", "bytes=0-")
                    .header("Accept-Encoding", "identity")
                    .send().await?;
                if !response.status().is_success() {
                    return Err(format!("direct stream HTTP {}", response.status()).into());
                }
                let mut file = File::create(&path)?;
                let mut source = response.bytes_stream();
                let mut written = 0u64;
                use futures_util::StreamExt;
                while let Some(chunk) = source.next().await {
                    if *streams().lock().unwrap().get(&port).unwrap_or(&-3) == -3 {
                        return Err("direct stream cancelled".into());
                    }
                    let chunk = chunk?;
                    file.write_all(&chunk)?;
                    file.flush()?;
                    written += chunk.len() as u64;
                    let (lock, ready) = &*state;
                    lock.lock().unwrap().0 = written;
                    ready.notify_all();
                    if written >= content_length as u64 { break; }
                }
                let (lock, ready) = &*state;
                let mut progress = lock.lock().unwrap();
                progress.1 = written >= content_length as u64;
                progress.2 = !progress.1;
                ready.notify_all();
                if !progress.1 {
                    return Err(format!("direct stream ended at {written}/{content_length}").into());
                }
                Ok::<(), Box<dyn std::error::Error + Send + Sync>>(())
            })
        })();
        streams().lock().unwrap().insert(port, if outcome.is_ok() { 1 } else { -1 });
        if let Err(error) = outcome { eprintln!("Amber direct stream error: {error}"); }
    });
    port
}

fn serve_progressive(
    listener: TcpListener,
    path: &str,
    total: u64,
    state: Arc<(Mutex<(u64, bool, bool)>, Condvar)>,
) -> std::io::Result<()> {
    for incoming in listener.incoming() {
        let mut socket = incoming?;
        if let Err(error) = serve_progressive_request(&mut socket, path, total, &state) {
            if !matches!(error.kind(), std::io::ErrorKind::BrokenPipe | std::io::ErrorKind::ConnectionReset) {
                return Err(error);
            }
        }
        let (_, _, failed) = *state.0.lock().unwrap();

        if failed { break; }
    }
    Ok(())
}

fn serve_progressive_request(
    socket: &mut TcpStream,
    path: &str,
    total: u64,
    state: &Arc<(Mutex<(u64, bool, bool)>, Condvar)>,
) -> std::io::Result<()> {
    socket.set_nodelay(true)?;
    let mut request = [0u8; 8192];
    let count = socket.read(&mut request)?;
    let text = String::from_utf8_lossy(&request[..count]);
    let is_head = text.starts_with("HEAD ");
    let range = text.lines().find_map(|line| {
        line.strip_prefix("Range: bytes=").or_else(|| line.strip_prefix("range: bytes="))
    });
    let (start, end, partial) = if let Some(range) = range {
        let mut parts = range.trim().splitn(2, '-');
        let start = parts.next().and_then(|value| value.parse::<u64>().ok()).unwrap_or(0);
        let end = parts.next().and_then(|value| value.parse::<u64>().ok())
            .unwrap_or(total.saturating_sub(1)).min(total.saturating_sub(1));
        (start, end, true)
    } else {
        (0, total.saturating_sub(1), false)
    };
    let content_length = end.saturating_sub(start).saturating_add(1);
    let status = if partial { "206 Partial Content" } else { "200 OK" };
    let content_range = if partial {
        format!("Content-Range: bytes {}-{}/{}\r\n", start, end, total)
    } else { String::new() };
    socket.write_all(format!(
        "HTTP/1.1 {}\r\nContent-Type: audio/mp4\r\nContent-Length: {}\r\n{}Accept-Ranges: bytes\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n",
        status, content_length, content_range
    ).as_bytes())?;
    if is_head { return Ok(()); }

    let mut file = File::open(path)?;
    file.seek(SeekFrom::Start(start))?;
    let mut position = start;
    let mut buffer = vec![0u8; 64 * 1024];
    while position <= end {
        let (lock, ready) = &**state;
        let mut progress = lock.lock().unwrap();
        while progress.0 <= position && !progress.1 && !progress.2 {
            progress = ready.wait(progress).unwrap();
        }
        let available = progress.0;
        let done = progress.1 || progress.2;
        drop(progress);
        if available <= position {
            if done { break; }
            continue;
        }
        let count = ((available - position).min(end - position + 1) as usize).min(buffer.len());
        let read = file.read(&mut buffer[..count])?;
        if read == 0 {
            if done { break; }
            continue;
        }
        socket.write_all(&buffer[..read])?;
        socket.flush()?;
        position += read as u64;
    }
    Ok(())
}

#[no_mangle]
pub extern "C" fn amber_sabr_stream_status(port: i32) -> i32 {
    *streams().lock().unwrap().get(&port).unwrap_or(&-2)
}

#[no_mangle]
pub extern "C" fn amber_sabr_stream_cancel(token: i32) {
    streams().lock().unwrap().insert(token, -3);
    if let Some(state) = file_streams().lock().unwrap().remove(&token) {
        let (lock, ready) = &*state;
        lock.lock().unwrap().2 = true;
        ready.notify_all();
    }
}
