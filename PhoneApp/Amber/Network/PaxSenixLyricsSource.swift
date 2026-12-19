import Foundation

actor PaxSenixLyricsSource {
  static let shared = PaxSenixLyricsSource()
  private var appleToken: String?
  private let idKeys = ["id", "trackId", "track_id", "realId"]
  private let titleKeys = ["name", "title", "trackName", "track_name"]
  private let artistKeys = ["artistName", "artist_name"]
  private let durationKeys = ["durationInMillis", "durationMs", "duration_ms", "duration"]
  enum Route: String, Sendable {
    case apple = "PaxSenix"
    case spotify = "PaxSenix: Spotify"
    case musixmatch = "PaxSenix: Musixmatch"
  }

  func lyrics(_ song: Song, route: Route) async -> [LyricLine] {
    let title = LyricsRepository.titleForSearch(song.title)
    let artist = LyricsRepository.artistForSearch(song.artist)
    var key =
      UserDefaults.standard.string(forKey: "paxsenix_api_key")?.trimmingCharacters(
        in: .whitespacesAndNewlines) ?? ""
    if key.lowercased().hasPrefix("bearer ") {
      key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var data: Data?
    switch route {
    case .apple:
      guard let token = await token() else { return [] }
      let search = url(
        "https://amp-api.music.apple.com/v1/catalog/us/search",
        ["term": title + " " + artist, "types": "songs", "limit": "10", "l": "en-US"])
      guard let response = await request(search, bearer: token, apple: true),
        let root = try? JSONSerialization.jsonObject(with: response),
        let candidate = bestCandidate(root, song: song)
      else { return [] }
      data = await request(
        url("https://lyrics.paxsenix.org/apple-music/lyrics", ["id": candidate.id, "ttml": "true"]))
    case .spotify:
      guard !key.isEmpty else { return [] }
      if let response = await request(
        url("https://api.paxsenix.org/spotify/search", ["q": title + " " + artist]), bearer: key),
        let root = try? JSONSerialization.jsonObject(with: response),
        let candidate = bestCandidate(root, song: song)
      {
        data = await request(
          url("https://api.paxsenix.org/lyrics/spotify", ["id": candidate.id]), bearer: key)
      }
    case .musixmatch:
      guard !key.isEmpty else { return [] }
      data = await request(
        url(
          "https://api.paxsenix.org/lyrics/musixmatch",
          ["t": title, "a": artist, "d": String(Int(song.durationSeconds))]), bearer: key)
    }
    if let data, let text = String(data: data, encoding: .utf8) {
      let lines = Self.parseResponse(text)
      if !lines.isEmpty {
        return lines.map {
          var line = $0
          line.source = route.rawValue
          return line
        }
      }
    }
    guard route != .apple, !key.isEmpty,
      let data = await request(
        url("https://api.paxsenix.org/lyrics/lrcget", ["q": title + " " + artist]), bearer: key),
      let raw = String(data: data, encoding: .utf8)
    else { return [] }
    let lines = parseGeneral(raw, song: song)
    return lines.map {
      var line = $0
      line.source = route.rawValue
      return line
    }
  }
  private func token() async -> String? {
    if let appleToken { return appleToken }
    guard let data = await request(URL(string: "https://music.apple.com/us/new")!),
      let html = String(data: data, encoding: .utf8),
      let path = LyricsRepository.firstMatch(#"(/assets/index~[^\"]+\.js)"#, in: html),
      let scriptData = await request(URL(string: "https://music.apple.com" + path)!),
      let script = String(data: scriptData, encoding: .utf8),
      let token = LyricsRepository.firstMatch(
        #"(eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)"#, in: script)
    else { return nil }
    appleToken = token
    return token
  }
  private func request(_ url: URL, bearer: String? = nil, apple: Bool = false) async -> Data? {
    guard !Task.isCancelled else { return nil }
    var request = URLRequest(url: url, timeoutInterval: bearer != nil && !apple ? 15 : 6)
    request.setValue("Amber", forHTTPHeaderField: "User-Agent")
    request.setValue(
      bearer != nil && !apple ? "application/json, text/plain, */*" : "application/json",
      forHTTPHeaderField: "Accept")
    if let bearer { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
    if apple {
      request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
      request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
    }
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) == true, !Task.isCancelled
    else { return nil }
    return data
  }
  private func url(_ base: String, _ query: [String: String]) -> URL {
    var parts = URLComponents(string: base)!
    parts.queryItems = query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
    return parts.url!
  }
  private struct Candidate {
    let id: String
    let title: String
    let artist: String
    let duration: Double
  }
  private func candidate(_ object: [String: Any]) -> Candidate? {
    let details = object["attributes"] as? [String: Any] ?? object
    func string(_ source: [String: Any], _ keys: [String]) -> String? {
      keys.compactMap { key in (source[key] as? String) ?? (source[key] as? NSNumber)?.stringValue }
        .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    guard let id = string(object, idKeys) ?? string(details, idKeys),
      let title = string(details, titleKeys)
    else { return nil }
    let artist =
      string(details, artistKeys) ?? Self.artistNames(details["artists"] ?? details["artist"])
    let raw =
      durationKeys.compactMap {
        (details[$0] as? NSNumber)?.doubleValue ?? (details[$0] as? String).flatMap(Double.init)
      }.first ?? 0
    return Candidate(
      id: id, title: title, artist: artist, duration: raw > 0 && raw < 10000 ? raw : raw / 1000)
  }
  nonisolated private static func artistNames(_ value: Any?) -> String {
    if let string = value as? String { return string }
    if let array = value as? [Any] {
      return array.map { artistNames($0) }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
    if let object = value as? [String: Any] {
      return ["name", "artistName", "title"].compactMap { object[$0] as? String }.first ?? ""
    }
    return ""
  }
  private func score(_ candidate: Candidate, song: Song) -> Int {
    func text(_ candidate: String, _ wanted: String, exact: Int, partial: Int) -> Int {
      if candidate.isEmpty || wanted.isEmpty { return 0 }
      if candidate.caseInsensitiveCompare(wanted) == .orderedSame { return exact }
      return candidate.localizedCaseInsensitiveContains(wanted)
        || wanted.localizedCaseInsensitiveContains(candidate) ? partial : 0
    }
    var result =
      text(candidate.title, LyricsRepository.titleForSearch(song.title), exact: 20, partial: 10)
      + text(candidate.artist, LyricsRepository.artistForSearch(song.artist), exact: 15, partial: 5)
    if song.durationSeconds > 0 && candidate.duration > 0 {
      let difference = abs(song.durationSeconds - candidate.duration)
      result += difference < 3 ? 10 : difference < 10 ? 5 : 0
    }
    return result
  }
  private func bestCandidate(_ root: Any, song: Song) -> Candidate? {
    var found: [Candidate] = []
    func walk(_ value: Any) {
      if let object = value as? [String: Any] {
        if let item = candidate(object) { found.append(item) }
        object.values.forEach(walk)
      } else if let array = value as? [Any] {
        array.forEach(walk)
      }
    }
    walk(root)
    guard let best = found.max(by: { score($0, song: song) < score($1, song: song) }),
      score(best, song: song) >= 10
    else { return nil }
    return best
  }
  nonisolated static func parseResponse(_ raw: String) -> [LyricLine] {
    if let data = raw.data(using: .utf8), let root = try? JSONSerialization.jsonObject(with: data),
      let rows = timedContent(root)
    {
      let lines = rows.enumerated().compactMap { index, row -> LyricLine? in
        guard let start = number(row["timestamp"]), let wordRows = row["text"] as? [[String: Any]]
        else { return nil }
        let nextLine = index + 1 < rows.count ? number(rows[index + 1]["timestamp"]) : nil
        let texts = wordRows.compactMap { $0["text"] as? String }
        let runs = wordRows.enumerated().compactMap { wordIndex, word -> TimedLyricRun? in
          guard let text = word["text"] as? String,
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let begin = number(word["timestamp"])
          else { return nil }
          let next =
            wordIndex + 1 < wordRows.count ? number(wordRows[wordIndex + 1]["timestamp"]) : nil
          let until = number(word["endtime"]) ?? next ?? nextLine ?? (begin + 800)
          return TimedLyricRun(
            start: begin / 1000, end: until / 1000,
            raw: word["part"] as? Bool == true
              ? text.trimmingCharacters(in: .whitespacesAndNewlines)
              : text.trimmingCharacters(in: .whitespacesAndNewlines) + " ")
        }
        let words = LyricTiming.words(runs, spacingExplicit: true)
        let untimed =
          runs.count
          != texts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        let text =
          untimed
          ? texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
          : words.map(\.text).joined(separator: " ")
        return text.isEmpty
          ? nil
          : LyricLine(
            time: min(start / 1000, words.first?.start ?? start / 1000), text: text,
            words: untimed ? [] : words, sungUntil: nextLine.map { $0 / 1000 })
      }
      if !lines.isEmpty { return lines }
    }
    return LyricsRepository.parseProviderDocument(raw)
  }
  nonisolated private static func number(_ value: Any?) -> Double? {
    (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap(Double.init)
  }
  nonisolated private static func timedContent(_ value: Any) -> [[String: Any]]? {
    if let object = value as? [String: Any] {
      if let content = object["content"] as? [[String: Any]],
        content.contains(where: { $0["timestamp"] != nil })
      {
        return content
      }
      return object.values.compactMap(timedContent).first
    }
    if let array = value as? [Any] { return array.compactMap(timedContent).first }
    return nil
  }
  private func parseGeneral(_ raw: String, song: Song) -> [LyricLine] {
    guard let data = raw.data(using: .utf8),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let documents = root["lyrics"] as? [[String: Any]], !documents.isEmpty
    else { return Self.parseResponse(raw) }
    return documents.compactMap { object -> (Int, Double, [LyricLine])? in
      guard let data = try? JSONSerialization.data(withJSONObject: object),
        let raw = String(data: data, encoding: .utf8)
      else { return nil }
      let lines = Self.parseResponse(raw)
      guard !lines.isEmpty else { return nil }
      let score = candidate(object).map { self.score($0, song: song) } ?? 0
      let last =
        lines.map { max($0.time, max($0.sungUntil ?? 0, $0.words.map(\.end).max() ?? 0)) }.max()
        ?? 0
      return (score, song.durationSeconds > 0 ? abs(last - song.durationSeconds) : 0, lines)
    }.max { lhs, rhs in
      if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
      if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
      let leftTimed = lhs.2.filter { $0.time > 0 }.count
      let rightTimed = rhs.2.filter { $0.time > 0 }.count
      if leftTimed != rightTimed { return leftTimed < rightTimed }
      return lhs.2.filter { !$0.words.isEmpty }.count < rhs.2.filter { !$0.words.isEmpty }.count
    }?.2 ?? []
  }
}
