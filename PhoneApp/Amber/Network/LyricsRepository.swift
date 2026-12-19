import Foundation
import CryptoKit

struct LyricSyllable: Codable, Sendable {
  let start: Double
  let end: Double
  let startCharacter: Int
  let endCharacter: Int
}
struct LyricVocal: Codable, Sendable {
  let time: Double
  let text: String
  let words: [LyricWord]
  let presentationText: String
  let presentationWords: [LyricWord]

  init(time: Double, text: String, words: [LyricWord]) {
    self.time = time
    self.text = text
    self.words = words
    let presentation = Self.presentation(text: text, words: words)
    presentationText = presentation.0
    presentationWords = presentation.1
  }

  private static func presentation(text: String, words: [LyricWord]) -> (String, [LyricWord]) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let pairs: [Character: Character] = ["(": ")", "（": "）"]
    guard let opening = trimmed.first, let closing = pairs[opening], trimmed.last == closing else {
      return (text, words)
    }
    var depth = 0
    for index in trimmed.indices {
      if trimmed[index] == opening { depth += 1 }
      if trimmed[index] == closing { depth -= 1 }
      if depth == 0 && index != trimmed.index(before: trimmed.endIndex) { return (text, words) }
    }
    guard depth == 0 else { return (text, words) }
    let displayed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard !displayed.isEmpty else { return ("", []) }
    let source = text as NSString
    let wrapper = source.range(of: trimmed)
    let content = source.range(
      of: displayed, range: NSRange(location: wrapper.location + 1, length: wrapper.length - 2))
    var searchFrom = 0
    let mapped = words.compactMap { word -> LyricWord? in
      let found = source.range(
        of: word.text, range: NSRange(location: searchFrom, length: source.length - searchFrom))
      guard found.location != NSNotFound else { return word }
      searchFrom = NSMaxRange(found)
      let clipped = NSIntersectionRange(found, content)
      guard clipped.length > 0 else { return nil }
      let kept = NSRange(location: clipped.location - found.location, length: clipped.length)
      let syllables = word.syllables.compactMap { syllable -> LyricSyllable? in
        let part = NSIntersectionRange(
          kept,
          NSRange(
            location: syllable.startCharacter,
            length: syllable.endCharacter - syllable.startCharacter))
        guard part.length > 0 else { return nil }
        return LyricSyllable(
          start: syllable.start, end: syllable.end,
          startCharacter: part.location - kept.location,
          endCharacter: NSMaxRange(part) - kept.location)
      }
      return LyricWord(
        start: word.start, end: word.end, text: source.substring(with: clipped),
        syllables: syllables)
    }
    return (displayed, mapped)
  }
}
struct LyricWord: Codable, Sendable {
  let start: Double
  let end: Double
  let text: String
  var syllables: [LyricSyllable] = []

  func lift(at position: Double) -> Double {
    func smooth(_ value: Double) -> Double {
      let t = min(1, max(0, value))
      return t * t * (3 - 2 * t)
    }
    let held = max(0, end - start)
    let height = 0.25 + 0.75 * smooth((held - 0.15) / 0.75)
    let rising = (position - start) / min(0.7, max(0.25, held))
    let falling = 1 - (position - end) / 0.7
    return height * smooth(min(rising, falling))
  }
  func progress(at position: Double) -> Double {
    if position <= start { return 0 }
    if position >= end { return 1 }
    let length = max(1, (text as NSString).length)
    if syllables.isEmpty { return min(1, max(0, (position - start) / max(0.001, end - start))) }
    for syllable in syllables {
      if position < syllable.start { return Double(syllable.startCharacter) / Double(length) }
      if position < syllable.end {
        let fraction = (position - syllable.start) / max(0.001, syllable.end - syllable.start)
        return
          (Double(syllable.startCharacter) + fraction
          * Double(syllable.endCharacter - syllable.startCharacter)) / Double(length)
      }
    }
    return 1
  }
}
struct LyricLine: Identifiable, Codable, Sendable {
  let id = UUID()
  let time: Double
  let text: String
  var words: [LyricWord] = []
  var background: LyricVocal? = nil
  var alignedEnd = false
  var sungUntil: Double? = nil
  var source: String? = nil
  private enum CodingKeys: String, CodingKey { case time, text, words, background, alignedEnd, sungUntil, source }
  var isGap: Bool { text.isEmpty }
  var isPhraseTimed: Bool { !isGap && words.isEmpty && background?.words.isEmpty != false }
  var hasKnownEnd: Bool { !words.isEmpty || sungUntil != nil }
  var backingEnd: Double? { background?.words.lazy.map(\.end).filter(\.isFinite).max() }
  var end: Double {
    let lead = words.last?.end ?? sungUntil ?? time
    return max(lead, backingEnd ?? background?.time ?? lead)
  }
}

extension Array where Element == LyricLine {

  func withInstrumentalGaps() -> [LyricLine] {
    guard let first else { return self }
    var result: [LyricLine] = []
    if first.time >= 4 { result.append(LyricLine(time: 0, text: "", source: first.source)) }
    for (index, line) in enumerated() {
      result.append(line)
      guard index + 1 < count, line.hasKnownEnd, line.end > line.time,
        self[index + 1].time - line.end >= 4
      else { continue }
      result.append(LyricLine(time: line.end, text: "", source: line.source))
    }
    return result
  }
}
actor LyricsRepository {
  static let shared = LyricsRepository()
  private struct Recording: Sendable {
    let document: URL?
    let isrc: String?
  }
  var lastGoodLyricsHost: String?
  private var recordings: [String: Recording] = [:]
  private let agent = "Amber"
  private let offline: OfflineLyricsStore
  init(offline: OfflineLyricsStore = .shared) { self.offline = offline }
  func lyrics(
    for song: Song, preferSynced: Bool = true, sources: [LyricsSource] = LyricsSource.allCases,
    prioritizeSyllables: Bool = false,
    providerOverride: (@Sendable (LyricsSource) async -> [LyricLine])? = nil,
    onProviderResult: (@Sendable (LyricsSource, [LyricLine]?) async -> Void)? = nil
  ) async throws -> [LyricLine] {
    guard !sources.isEmpty else { return [] }
    let cached = providerOverride == nil ? await offline.cached(song) : nil
    let saved = cached?.sources ?? [:]
    let recording = saved.isEmpty && (sources.contains(.bini) || sources.contains(.red)) && providerOverride == nil ? await identify(song) : nil
    try Task.checkCancellation()
    let selected = try await withThrowingTaskGroup(of: (Int, [LyricLine]).self) { group in
      for (index, source) in sources.enumerated() where source != .genius {
        group.addTask {
          await onProviderResult?(source, nil)
          let rows: [LyricLine]
          if let providerOverride {
            rows = await providerOverride(source)
          } else if source == .plus, cached?.needsLyricsPlusRefresh == true {
            let refreshed = await self.fetch(source, song: song, recording: recording)
            if !refreshed.isEmpty, !Task.isCancelled {
              await self.offline.replaceLyricsPlus(refreshed, for: song)
            }
            rows = refreshed.isEmpty ? saved[source] ?? [] : refreshed
          } else if !saved.isEmpty {
            rows = saved[source] ?? []
          } else {
            rows = await self.fetch(source, song: song, recording: recording)
          }
          let named = rows.map { row in
            var row = row
            row.source = source.label
            return row
          }
          if !Task.isCancelled { await onProviderResult?(source, named.withInstrumentalGaps()) }
          return (index, named)
        }
      }
      defer { group.cancelAll() }
      var completed: [Int: [LyricLine]] = [:]
      var fallback: [LyricLine]?
      for (index, source) in sources.enumerated() {
        if source == .genius {
          if fallback != nil { continue }
          group.addTask {
            await onProviderResult?(.genius, nil)
            let rows: [LyricLine]
            if let providerOverride {
              rows = await providerOverride(.genius)
            } else if !saved.isEmpty {
              rows = saved[.genius] ?? []
            } else {
              rows = await GeniusLyricsSource.shared.lyrics(song)
            }
            if !Task.isCancelled { await onProviderResult?(.genius, rows.withInstrumentalGaps()) }
            return (index, rows)
          }
        }
        while completed[index] == nil {
          try Task.checkCancellation()
          guard let result = try await group.next() else { break }
          completed[result.0] = result.1
        }
        guard let found = completed.removeValue(forKey: index), !found.isEmpty else { continue }
        if found.contains(where: { !$0.words.isEmpty }) { return found }
        if !prioritizeSyllables && found.contains(where: { $0.time > 0 }) { return found }
        if fallback == nil { fallback = found }
      }
      return fallback ?? []
    }
    return selected.withInstrumentalGaps()
  }
  func downloadAllSources(for song: Song,
    providerOverride: (@Sendable (LyricsSource) async -> [LyricLine])? = nil
  ) async throws {
    let recording = providerOverride == nil ? await identify(song) : nil
    try Task.checkCancellation()
    try await offline.download(song, provider: { source in
      if let providerOverride { return await providerOverride(source) }
      return await self.fetch(source, song: song, recording: recording)
    })
  }
  private func fetch(_ source: LyricsSource, song: Song, recording: Recording?) async -> [LyricLine]
  {
    guard !Task.isCancelled else { return [] }
    switch source {
    case .red: return await redLyrics(song, knownISRC: recording?.isrc)
    case .bini: return await timedDocument(recording?.document)
    case .better: return await betterLyrics(song, portato: false)
    case .portato: return await betterLyrics(song, portato: true)
    case .plus: return await lyricsPlusLyrics(song, isrc: recording?.isrc)
    case .unison: return await unisonLyrics(song)
    case .transcript: return await youtubeTranscript(song)
    case .youtube: return await youtubeMusicLyrics(song)
    case .kugou: return await kugouLyrics(song)
    case .lrc: return await optionalLRC(song)
    case .genius: return await GeniusLyricsSource.shared.lyrics(song)
    }
  }
  private func optionalSimp(_ song: Song) async -> [LyricLine] {
    (try? await simpMusic(song))?.map {
      var line = $0
      line.source = "SimpMusic"
      return line
    } ?? []
  }
  private func optionalLRC(_ song: Song) async -> [LyricLine] {
    (try? await lrcLib(song, preferSynced: true))?.map {
      var line = $0
      line.source = "LRCLIB"
      return line
    } ?? []
  }
  private func identify(_ song: Song) async -> Recording? {
    let cacheKey =
      song.videoId + ":" + Self.titleForSearch(song.title) + ":"
      + Self.artistForSearch(song.artist) + ":" + (song.albumName ?? "") + ":"
      + String(Int(song.durationSeconds))
    if let cached = recordings[cacheKey] { return cached }
    var url = URLComponents(string: "https://lyrics-api.binimum.org/")!
    url.queryItems = [
      .init(name: "track", value: Self.titleForSearch(song.title)),
      .init(name: "artist", value: Self.artistForSearch(song.artist)),
    ]
    if let album = song.albumName, !album.isEmpty {
      url.queryItems?.append(.init(name: "album", value: album))
    }
    if song.durationSeconds > 0 {
      url.queryItems?.append(.init(name: "duration", value: String(Int(song.durationSeconds))))
    }
    guard let data = await providerGet(url.url!),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let hit = (root["results"] as? [[String: Any]])?.first(where: {
        Self.recordingMatches($0, song: song)
      })
    else { return nil }
    #if DEBUG
      print(
        "LYRICS_RECORDING_MATCH requestedDuration=\(song.durationSeconds) title=\(hit["track_name"] as? String ?? "nil") artist=\(hit["artist_name"] as? String ?? "nil") album=\(hit["album_name"] as? String ?? "nil") duration=\(hit["duration"] as? Int ?? -1)"
      )
    #endif
    let result = Recording(
      document: (hit["lyricsUrl"] as? String).flatMap(URL.init(string:)),
      isrc: hit["isrc"] as? String)
    if recordings.count >= 64 { recordings.removeAll() }
    recordings[cacheKey] = result
    return result
  }
  nonisolated static func recordingMatches(_ hit: [String: Any], song: Song) -> Bool {
    if let title = hit["track_name"] as? String,
      AppleCanvasSource.normalize(Self.titleForSearch(title))
        != AppleCanvasSource.normalize(Self.titleForSearch(song.title))
    {
      return false
    }
    if let artist = hit["artist_name"] as? String {
      let wanted = Set(AppleCanvasSource.artists(Self.artistForSearch(song.artist)))
      let found = Set(AppleCanvasSource.artists(Self.artistForSearch(artist)))
      if !wanted.isEmpty && wanted != found { return false }
    }
    if let duration = hit["duration"] as? NSNumber, song.durationSeconds > 0,
      abs(duration.doubleValue - song.durationSeconds) > 10
    {
      return false
    }
    return true
  }
  private var pendingDocuments: [URL: Task<[LyricLine], Never>] = [:]

  private func timedDocument(_ url: URL?) async -> [LyricLine] {
    guard let url, url.scheme?.lowercased() == "https" else { return [] }
    if let pending = pendingDocuments[url] { return await pending.value }
    let pending = Task {
      guard let data = await providerGet(url, accept: "application/ttml+xml, application/xml, text/xml, */*;q=0.1"),
        let text = String(data: data, encoding: .utf8) else { return [LyricLine]() }
      return TTMLLyrics.parse(text)
    }
    pendingDocuments[url] = pending
    defer { pendingDocuments[url] = nil }
    return await pending.value
  }

  private func redLyrics(_ song: Song, knownISRC: String?) async -> [LyricLine] {
    func document(_ code: String?) -> URL? {
      guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
        code.count == 12, code.range(of: #"^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$"#, options: .regularExpression) != nil
      else { return nil }
      return URL(string: "https://lrc.red/s/\(code).ttml")
    }
    let known = document(knownISRC)
    if let known {
      let rows = await timedDocument(known)
      if !rows.isEmpty { return rows }
    }
    let title = Self.titleForSearch(song.title), artist = Self.artistForSearch(song.artist)
    var search = URLComponents(string: "https://lrc.red/search.json")!
    search.queryItems = [.init(name: "q", value: title + " " + artist)]
    guard !Task.isCancelled, let url = search.url, let data = await providerGet(url),
      let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let hits = result["hits"] as? [[String: Any]]
    else { return [] }
    func normalized(_ value: String) -> String {
      value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { !$0.isEmpty }.joined(separator: " ")
    }
    func credits(_ value: String) -> Set<String> {
      let separated = value.replacingOccurrences(of: #"(?i),|&|;|/|\s+(and|x|with|feat\.?|ft\.?)\s+"#,
        with: "|", options: .regularExpression)
      return Set(separated.components(separatedBy: "|").map(normalized).filter { !$0.isEmpty })
    }
    let wantedTitle = normalized(title), wantedArtists = credits(artist)
    guard !wantedTitle.isEmpty else { return [] }
    let matching = hits.compactMap { hit -> (url: URL, distance: Double)? in
      guard let candidate = hit["title"] as? String, let credit = hit["artist"] as? String,
        normalized(Self.titleForSearch(candidate)) == wantedTitle,
        wantedArtists.isEmpty || !wantedArtists.isDisjoint(with: credits(credit)),
        let url = document(hit["isrc"] as? String), url != known else { return nil }
      let distance = (hit["duration"] as? Double).map { song.durationSeconds > 0 ? abs($0 - song.durationSeconds) : 0 } ?? 0
      return distance <= 3 ? (url, distance) : nil
    }
    return await timedDocument(matching.min { $0.distance < $1.distance }?.url)
  }
  private func betterLyrics(_ song: Song, portato: Bool) async -> [LyricLine] {
    var url = URLComponents(
      string: portato
        ? "https://lyrics-api.boidu.dev/qq/getLyrics" : "https://lyrics-api.boidu.dev/getLyrics")!
    url.queryItems = [
      .init(name: "s", value: Self.titleForSearch(song.title)),
      .init(name: "a", value: Self.artistForSearch(song.artist)),
    ]
    if song.durationSeconds > 0 {
      url.queryItems?.append(.init(name: "d", value: String(Int(song.durationSeconds))))
    }
    if let album = song.albumName, !album.isEmpty {
      url.queryItems?.append(.init(name: "al", value: album))
    }
    guard let data = await providerGet(url.url!), let raw = String(data: data, encoding: .utf8),
      let text = Self.providerContent(raw)
    else { return [] }
    let parsed = Self.parseProviderDocument(text)
    return parsed.map {
      var line = $0
      line.source = portato ? "BetterLyrics Portato" : "BetterLyrics"
      return line
    }
  }
  func providerGet(_ url: URL, timeout: TimeInterval = 6, accept: String = "application/json") async -> Data? {
    guard !Task.isCancelled, url.scheme == "https" || url.scheme == "http" else { return nil }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue(agent, forHTTPHeaderField: "User-Agent")
    request.setValue(accept, forHTTPHeaderField: "Accept")
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) == true, !Task.isCancelled
    else { return nil }
    return data
  }
  nonisolated static func parseProviderDocument(_ raw: String) -> [LyricLine] {
    guard let text = providerContent(raw) else { return [] }
    if text.range(of: #"<tt(?:\s|>)"#, options: [.regularExpression, .caseInsensitive]) != nil
      || text.contains("http://www.w3.org/ns/ttml")
    {
      return TTMLLyrics.parse(text)
    }
    let karaoke = KaraokeLyrics.parse(text)
    if !karaoke.isEmpty { return karaoke }
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") else { return [] }
    let enhanced = shared.parseEnhanced(text)
    if !enhanced.isEmpty { return enhanced }
    let lines = shared.parseSynced(text)
    if !lines.isEmpty { return lines }
    guard
      text.range(
        of: #"\b(?:lyrics? (?:not found|unavailable)|error)\b"#,
        options: [.regularExpression, .caseInsensitive]) == nil
    else { return [] }
    return shared.parsePlain(text).filter {
      $0.text.range(of: #"^\[[A-Za-z]+:.*\]$"#, options: .regularExpression) == nil
    }
  }
  nonisolated static func providerContent(_ raw: String) -> String? {
    let keys = [
      "ttml", "ttmlContent", "lyrics", "lrc", "content", "text", "plainLyrics", "syncedLyrics",
      "line", "lines", "lyric", "data", "result", "response",
    ]
    func extract(_ value: Any, depth: Int = 0) -> String? {
      guard depth < 12 else { return nil }
      if let text = value as? String {
        if let data = text.data(using: .utf8),
          let nested = try? JSONSerialization.jsonObject(with: data),
          nested is [String: Any] || nested is [Any]
        {
          return extract(nested, depth: depth + 1)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
      }
      if let array = value as? [Any] {
        return array.compactMap { extract($0, depth: depth + 1) }.joined(separator: "\n")
      }
      if let object = value as? [String: Any] {
        if object["isError"] as? Bool == true || object["ok"] as? Bool == false { return nil }
        for key in keys {
          if let item = object[key], let text = extract(item, depth: depth + 1) { return text }
        }
      }
      return nil
    }
    let result: String?
    if let data = raw.data(using: .utf8),
      let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    {
      result = extract(json)
    } else {
      result = raw
    }
    guard let result else { return nil }
    return result.contains("&lt;tt") ? decodeEntities(result) : result
  }
  private func simpMusic(_ song: Song) async throws -> [LyricLine] {
    guard !song.videoId.isEmpty, song.isYouTube, !song.videoId.hasPrefix("local:") else { return [] }
    var request = URLRequest(
      url: URL(string: "https://api-lyrics.simpmusic.org/v1/\(song.videoId)")!)
    request.setValue("Amber/1.0", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
      root["success"] as? Bool == true, let tracks = root["data"] as? [[String: Any]]
    else { return [] }
    let duration = song.durationSeconds
    let candidates = tracks.filter {
      duration <= 0 || abs((($0["duration"] as? NSNumber)?.doubleValue ?? 0) - duration) <= 10
    }
    guard
      let track = candidates.min(by: {
        abs((($0["duration"] as? NSNumber)?.doubleValue ?? duration) - duration)
          < abs((($1["duration"] as? NSNumber)?.doubleValue ?? duration) - duration)
      })
    else { return [] }
    let synced = (track["syncedLyrics"] as? String) ?? ""
    let rich = (track["richSyncLyrics"] as? String) ?? ""
    let words = parseEnhanced(rich)
    return words.isEmpty ? parseSynced(synced) : words
  }
  private func lrcLib(_ s: Song, preferSynced: Bool) async throws -> [LyricLine] {
    var c = URLComponents(string: "https://lrclib.net/api/get")!
    c.queryItems = [
      .init(name: "track_name", value: clean(s.title)),
      .init(name: "artist_name", value: Self.artistForSearch(s.artist)),
      .init(name: "album_name", value: s.albumName),
      .init(name: "duration", value: String(Int(s.durationSeconds))),
    ]
    var r = URLRequest(url: c.url!)
    r.setValue("Amber/1.0", forHTTPHeaderField: "User-Agent")
    let (d, res) = try await URLSession.shared.data(for: r)
    var o: [String: Any]?
    if (res as? HTTPURLResponse)?.statusCode == 200 {
      o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    if o == nil {
      var search = URLComponents(string: "https://lrclib.net/api/search")!
      search.queryItems = [
        .init(name: "track_name", value: clean(s.title)),
        .init(name: "artist_name", value: Self.artistForSearch(s.artist)),
      ]
      var request = URLRequest(url: search.url!)
      request.setValue("Amber/1.0", forHTTPHeaderField: "User-Agent")
      let (data, response) = try await URLSession.shared.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200,
        let matches = try JSONSerialization.jsonObject(with: data) as? [[String: Any]]
      else { return [] }
      o = matches.min { left, right in
        abs((left["duration"] as? Double ?? s.durationSeconds) - s.durationSeconds)
          < abs((right["duration"] as? Double ?? s.durationSeconds) - s.durationSeconds)
      }
    }
    let synced = (o?["syncedLyrics"] as? String) ?? ""
    let plain = (o?["plainLyrics"] as? String) ?? ""
    if preferSynced {
      let timed = parseSynced(synced)
      if !timed.isEmpty { return timed }
    }
    let untimed = parsePlain(plain)
    return untimed.isEmpty ? parseSynced(synced) : untimed
  }
  nonisolated func parseEnhanced(_ text: String) -> [LyricLine] {
    let linePattern = try! NSRegularExpression(
      pattern: #"^\[(\d{1,3}):(\d{2})[.:](\d{2,3})\](.*)$"#)
    let wordPattern = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})[.:](\d{2,3})>([^<]*)"#)
    func stamp(_ match: NSTextCheckingResult, _ source: NSString) -> Double {
      let fraction = source.substring(with: match.range(at: 3))
      return (Double(source.substring(with: match.range(at: 1))) ?? 0) * 60
        + (Double(source.substring(with: match.range(at: 2))) ?? 0)
        + (Double(fraction) ?? 0) / (fraction.count == 3 ? 1000 : 100)
    }
    let rows = text.components(separatedBy: .newlines).compactMap {
      raw -> (Double, [(Double, String)])? in
      let source = raw.trimmingCharacters(in: .whitespaces) as NSString
      guard
        let match = linePattern.firstMatch(
          in: source as String, range: NSRange(location: 0, length: source.length))
      else { return nil }
      let body = source.substring(with: match.range(at: 4)) as NSString
      let runs = wordPattern.matches(
        in: body as String, range: NSRange(location: 0, length: body.length)
      ).map {
        (stamp($0, body), Self.decodeEntities(body.substring(with: $0.range(at: 4))))
      }
      return (stamp(match, source), runs)
    }.sorted { $0.0 < $1.0 }
    return rows.enumerated().compactMap { index, row in
      guard !row.1.isEmpty else { return nil }
      let end = index + 1 < rows.count ? rows[index + 1].0 : (row.1.last!.0 + 0.8)
      let runs = row.1.enumerated().map { index, run in
        TimedLyricRun(
          start: run.0, end: index + 1 < row.1.count ? row.1[index + 1].0 : end, raw: run.1)
      }
      let words = LyricTiming.words(runs)
      guard !words.isEmpty else { return nil }
      return LyricLine(
        time: min(row.0, words[0].start), text: words.map(\.text).joined(separator: " "),
        words: words)
    }
  }
  nonisolated static func decodeEntities(_ text: String) -> String {
    var result = text
    for pattern in [#"&#x([0-9a-fA-F]+);"#, #"&#(\d+);"#] {
      let regex = try! NSRegularExpression(pattern: pattern)
      for match in regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
        .reversed()
      {
        guard let digits = Range(match.range(at: 1), in: result),
          let range = Range(match.range, in: result),
          let value = UInt32(result[digits], radix: pattern.contains("#x") ? 16 : 10),
          let scalar = UnicodeScalar(value)
        else { continue }
        result.replaceSubrange(range, with: String(scalar))
      }
    }
    for (entity, value) in [
      ("&apos;", "'"), ("&quot;", "\""), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"),
      ("&amp;", "&"),
    ] { result = result.replacingOccurrences(of: entity, with: value) }
    return result
  }

  nonisolated func parseSynced(_ text: String) -> [LyricLine] {
    let regex = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
    var result: [LyricLine] = []
    for raw in text.components(separatedBy: .newlines) {
      let matches = regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
      guard !matches.isEmpty else { continue }
      let lyricStart = matches.last!.range.location + matches.last!.range.length

      guard
        let lyricRange = Range(
          NSRange(location: lyricStart, length: (raw as NSString).length - lyricStart), in: raw)
      else { continue }
      let start = lyricRange.lowerBound
      let lyric = Self.decodeEntities(String(raw[start...])).trimmingCharacters(in: .whitespaces)
      guard !lyric.isEmpty else { continue }
      for match in matches {
        guard let minutes = Range(match.range(at: 1), in: raw),
          let seconds = Range(match.range(at: 2), in: raw)
        else { continue }
        result.append(
          LyricLine(
            time: (Double(raw[minutes]) ?? 0) * 60 + (Double(raw[seconds]) ?? 0), text: lyric))
      }
    }
    return result.sorted { $0.time < $1.time }
  }
  nonisolated func parsePlain(_ text: String) -> [LyricLine] {
    text.components(separatedBy: .newlines).compactMap { raw in
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      return line.isEmpty ? nil : LyricLine(time: -1, text: line)
    }
  }
  private func clean(_ value: String) -> String { Self.titleForSearch(value) }

  nonisolated static func titleForSearch(_ value: String) -> String {
    let patterns = [
      #"\s*[(\[]\s*(feat|ft|featuring|with)\b[^)\]]*[)\]]"#,
      #"\s+(feat|ft|featuring)\.?\s+.*$"#,
      #"\s*[(\[]\s*(official\s*)?(music\s*)?(video|audio|visuali[sz]er|lyrics?\s*video|lyrics?|m/?v|hd|hq|4k|full\s*song)\s*[)\]]"#,
      #"\s*[(\[]\s*official\s*[)\]]"#,
    ]
    var name = value
    for pattern in patterns {
      name = name.replacingOccurrences(
        of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
    }
    name = name.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"^[,\p{Pd}]+|[,\p{Pd}]+$"#, with: "", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return name.isEmpty ? value.trimmingCharacters(in: .whitespacesAndNewlines) : name
  }
  nonisolated static func artistForSearch(_ value: String) -> String {
    let name = value.hasSuffix(" - Topic") ? String(value.dropLast(8)) : value
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? value.trimmingCharacters(in: .whitespacesAndNewlines) : trimmed
  }
}

actor OfflineLyricsStore {
  static let shared = OfflineLyricsStore()
  private struct Document: Codable {
    let recordingKey: String
    var sources: [String: [LyricLine]]
    var lyricsPlusFormat: Int?
  }
  struct CachedLyrics: Sendable {
    let sources: [LyricsSource: [LyricLine]]
    let needsLyricsPlusRefresh: Bool
  }
  private static let lyricsPlusFormat = 2
  let root: URL
  private var active = Set<String>()
  init(root: URL? = nil) {
    self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("OfflineLyrics", isDirectory: true)
  }
  private func file(_ song: Song) -> URL {
    let digest = SHA256.hash(data: Data(song.lyricsRecordingKey.utf8))
      .map { String(format: "%02x", $0) }.joined()
    return root.appendingPathComponent(digest + ".json")
  }
  func load(_ song: Song) -> [LyricsSource: [LyricLine]] {
    cached(song)?.sources ?? [:]
  }
  func cached(_ song: Song) -> CachedLyrics? {
    guard let data = try? Data(contentsOf: file(song)), data.count <= 8 * 1024 * 1024,
      let document = try? JSONDecoder().decode(Document.self, from: data),
      document.recordingKey == song.lyricsRecordingKey else { return nil }
    let sources = Dictionary(uniqueKeysWithValues: document.sources.compactMap { key, rows -> (LyricsSource, [LyricLine])? in
      guard let source = LyricsSource(rawValue: key), !rows.isEmpty else { return nil }
      return (source, rows)
    })
    return CachedLyrics(sources: sources, needsLyricsPlusRefresh: sources[.plus] != nil
      && (document.lyricsPlusFormat ?? 0) < Self.lyricsPlusFormat)
  }
  func replaceLyricsPlus(_ rows: [LyricLine], for song: Song) {
    guard !rows.isEmpty, !active.contains(song.lyricsRecordingKey),
      let existing = cached(song), existing.needsLyricsPlusRefresh else { return }
    var sources = existing.sources
    sources[.plus] = rows
    try? save(sources, for: song, lyricsPlusFormat: Self.lyricsPlusFormat)
  }
  private func save(_ rows: [LyricsSource: [LyricLine]], for song: Song, lyricsPlusFormat: Int?) throws {
    let document = Document(recordingKey: song.lyricsRecordingKey,
      sources: Dictionary(uniqueKeysWithValues: rows.map { ($0.key.rawValue, $0.value) }),
      lyricsPlusFormat: lyricsPlusFormat)
    let data = try JSONEncoder().encode(document)
    guard data.count <= 8 * 1024 * 1024 else { throw CocoaError(.fileWriteOutOfSpace) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try data.write(to: file(song), options: .atomic)
    var directory = root
    var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
    try? directory.setResourceValues(attributes)
  }
  func download(_ song: Song, provider: @escaping @Sendable (LyricsSource) async -> [LyricLine]) async throws {
    let key = song.lyricsRecordingKey
    while active.count >= 2 || active.contains(key) {
      try await Task.sleep(for: .milliseconds(100))
    }
    try Task.checkCancellation()
    active.insert(key)
    defer { active.remove(key) }
    let existing = cached(song)
    var saved = existing?.sources ?? [:]
    var needsLyricsPlusRefresh = existing?.needsLyricsPlusRefresh == true
    let remaining = LyricsSource.allCases.filter { saved[$0] == nil || ($0 == .plus && needsLyricsPlusRefresh) }
    try await withThrowingTaskGroup(of: (LyricsSource, [LyricLine]).self) { group in
      var next = 0
      func enqueue() {
        guard next < remaining.count else { return }
        let source = remaining[next]; next += 1
        group.addTask { (source, await provider(source)) }
      }
      enqueue(); enqueue()
      while let (source, rows) = try await group.next() {
        try Task.checkCancellation()
        if !rows.isEmpty {
          saved[source] = rows.map { row in var named = row; named.source = source.label; return named }
          if source == .plus { needsLyricsPlusRefresh = false }
          try save(saved, for: song, lyricsPlusFormat: needsLyricsPlusRefresh ? nil : Self.lyricsPlusFormat)
        }
        enqueue()
      }
    }
  }
}
