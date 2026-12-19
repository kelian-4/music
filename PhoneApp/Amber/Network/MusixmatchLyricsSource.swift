import CryptoKit
import Foundation

actor MusixmatchLyricsSource {
  static let shared = MusixmatchLyricsSource()
  private let base = "https://apic.musixmatch.com/ws/1.1"
  private let browserAgent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
  private let fallbackSecret = ""
  private let guid = UUID().uuidString.lowercased()
  private var secret: String?
  private var token: String?

  func lyrics(_ song: Song) async -> [LyricLine] {
    let title = LyricsRepository.titleForSearch(song.title)
    let artist = LyricsRepository.artistForSearch(song.artist)
    guard
      let response = await signedGet(
        "track.search",
        [
          ("q_track", title), ("q_artist", artist), ("f_has_lyrics", "1"),
          ("s_track_rating", "desc"), ("quorum_factor", "1"), ("page_size", "10"), ("page", "1"),
        ]),
      let body = Self.body(response), let list = body["track_list"] as? [[String: Any]]
    else { return [] }
    let tracks = list.compactMap { $0["track"] as? [String: Any] }
    guard
      let track = tracks.max(by: {
        Self.score($0, title: title, artist: artist, duration: song.durationSeconds)
          < Self.score($1, title: title, artist: artist, duration: song.durationSeconds)
      }),
      let id = (track["track_id"] as? NSNumber)?.stringValue ?? track["track_id"] as? String
    else { return [] }
    if (track["has_richsync"] as? NSNumber)?.intValue != 0,
      let response = await signedGet("track.richsync.get", [("track_id", id)]),
      let content = (Self.body(response)?["richsync"] as? [String: Any])?["richsync_body"]
        as? String
    {
      let lines = Self.parseRich(content)
      if lines.contains(where: { !$0.words.isEmpty }) { return lines }
    }
    guard (track["has_subtitles"] as? NSNumber)?.intValue != 0,
      let response = await signedGet(
        "track.subtitle.get", [("track_id", id), ("subtitle_format", "mxm")]),
      let content = (Self.body(response)?["subtitle"] as? [String: Any])?["subtitle_body"]
        as? String,
      let data = content.data(using: .utf8),
      let lines = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return [] }
    return lines.compactMap { row in
      guard let text = row["text"] as? String,
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        let time = (row["time"] as? [String: Any])?["total"] as? NSNumber
      else { return nil }
      return LyricLine(time: time.doubleValue, text: text, source: "Musixmatch")
    }
  }
  nonisolated static func parseRich(_ raw: String) -> [LyricLine] {
    guard let data = raw.data(using: .utf8),
      let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return [] }
    return entries.compactMap { row -> LyricLine? in
      guard let start = (row["ts"] as? NSNumber)?.doubleValue,
        let end = (row["te"] as? NSNumber)?.doubleValue
      else { return nil }
      let lineEnd = max(start, end)
      let fragments = row["l"] as? [[String: Any]] ?? []
      var previous = start
      let runs = fragments.enumerated().compactMap { index, fragment -> TimedLyricRun? in
        guard let text = fragment["c"] as? String, !text.isEmpty else { return nil }
        let begin = max(
          start, max(previous, start + ((fragment["o"] as? NSNumber)?.doubleValue ?? 0)))
        let next =
          index + 1 < fragments.count
          ? start + ((fragments[index + 1]["o"] as? NSNumber)?.doubleValue ?? 0) : lineEnd
        previous = begin
        return TimedLyricRun(start: begin, end: max(begin, min(lineEnd, next)), raw: text)
      }
      let words = LyricTiming.words(runs, spacingExplicit: true)
      let given = (row["x"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      let text = given.isEmpty ? words.map(\.text).joined(separator: " ") : given
      guard !text.isEmpty else { return nil }
      return LyricLine(
        time: min(start, words.first?.start ?? start), text: text, words: words,
        sungUntil: lineEnd > start ? lineEnd : nil, source: "Musixmatch")
    }.sorted { $0.time < $1.time }
  }
  private func signedGet(_ path: String, _ pairs: [(String, String)]) async -> Data? {
    for attempt in 0..<2 {
      if attempt == 1 {
        secret = nil
        token = nil
      }
      let signingKey = await getSecret()
      guard !signingKey.isEmpty, let credential = await getToken(signingKey), !Task.isCancelled else { return nil }
      let url = makeURL(
        base + "/" + path,
        [("app_id", "mobile-app-v1.0"), ("format", "json")] + pairs + [("usertoken", credential)])
      if let signed = Self.signedURL(url.absoluteString, secret: signingKey),
        let data = await request(signed, accept: "application/json, text/plain, */*"),
        !Self.unauthorized(data)
      {
        return data
      }
    }
    return nil
  }
  private func getToken(_ secret: String) async -> String? {
    if let token { return token }
    let url = makeURL(
      base + "/token.get", [("app_id", "mobile-app-v1.0"), ("guid", guid), ("format", "json")])
    guard let signed = Self.signedURL(url.absoluteString, secret: secret),
      let data = await request(signed, accept: "application/json, text/plain, */*"),
      let value = Self.body(data)?["user_token"] as? String
    else { return nil }
    token = value
    return value
  }
  private func getSecret() async -> String {
    if let secret { return secret }
    var result = fallbackSecret
    if let page = await request(
      URL(string: "https://www.musixmatch.com/search")!, accept: "text/html,application/xhtml+xml",
      cookie: "mxm_bab=AB"), let html = String(data: page, encoding: .utf8),
      let path = LyricsRepository.firstMatch(
        #"src=["']([^"']*/_next/static/chunks/pages/_app-[^"']+\.js)["']"#, in: html),
      let url = URL(string: path, relativeTo: URL(string: "https://www.musixmatch.com/search")!)?
        .absoluteURL,
      let data = await request(url, accept: "*/*", cookie: "mxm_bab=AB"),
      let javascript = String(data: data, encoding: .utf8),
      let encoded = LyricsRepository.firstMatch(
        #"from\(\s*["']([^"']+)["']\s*\.split"#, in: javascript),
      let decoded = Data(base64Encoded: String(encoded.reversed())),
      let value = String(data: decoded, encoding: .utf8), !value.isEmpty
    {
      result = value
    }
    secret = result
    return result
  }
  nonisolated static func signedURL(_ url: String, secret: String, date: Date = Date()) -> URL? {
    let normalized = url.replacingOccurrences(of: "%20", with: "+").replacingOccurrences(
      of: " ", with: "+")
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyyMMdd"
    let signature = Data(
      HMAC<SHA256>.authenticationCode(
        for: Data((normalized + formatter.string(from: date)).utf8),
        using: SymmetricKey(data: Data(secret.utf8)))
    ).base64EncodedString()
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    guard let escaped = signature.addingPercentEncoding(withAllowedCharacters: allowed) else {
      return nil
    }
    return URL(string: normalized + "&signature=" + escaped + "&signature_protocol=sha256")
  }
  private func makeURL(_ base: String, _ query: [(String, String)]) -> URL {
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    return URL(
      string: base + "?"
        + query.map {
          ($0.0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "="
            + ($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&"))!
  }
  private func request(_ url: URL, accept: String, cookie: String? = nil) async -> Data? {
    guard !Task.isCancelled else { return nil }
    var request = URLRequest(url: url, timeoutInterval: 8)
    request.setValue(browserAgent, forHTTPHeaderField: "User-Agent")
    request.setValue(accept, forHTTPHeaderField: "Accept")
    request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
    if let cookie { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) == true, !Task.isCancelled
    else { return nil }
    return data
  }
  nonisolated private static func body(_ data: Data) -> [String: Any]? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let message = root["message"] as? [String: Any]
    else { return nil }
    return message["body"] as? [String: Any]
  }
  nonisolated private static func unauthorized(_ data: Data) -> Bool {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let message = root["message"] as? [String: Any],
      let header = message["header"] as? [String: Any], let code = header["status_code"] as? Int
    else { return false }
    return code == 401 || code == 402
  }
  nonisolated private static func score(
    _ track: [String: Any], title: String, artist: String, duration: Double
  ) -> Int {
    let name = (track["track_name"] as? String ?? "").trimmingCharacters(
      in: .whitespacesAndNewlines
    ).lowercased()
    let target = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var score = name == target ? 80 : name.contains(target) || target.contains(name) ? 40 : 0
    if (track["artist_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased().contains(artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    {
      score += 40
    }
    if let length = (track["track_length"] as? NSNumber)?.doubleValue {
      let delta = abs(length - duration)
      score += delta <= 2 ? 30 : delta <= 5 ? 15 : delta <= 10 ? 5 : -20
    }
    return score
  }
}
