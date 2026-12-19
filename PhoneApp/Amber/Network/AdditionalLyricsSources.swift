import Foundation

extension LyricsRepository {
  func unisonLyrics(_ song: Song) async -> [LyricLine] {
    var url = URLComponents(string: "https://unison.boidu.dev/lyrics")!
    url.queryItems = [
      .init(name: "song", value: Self.titleForSearch(song.title)),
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
      root["success"] as? Bool == true,
      let entry = root["data"] as? [String: Any], let text = entry["lyrics"] as? String
    else { return [] }
    let lines: [LyricLine]
    if (entry["format"] as? String)?.lowercased() == "ttml" {
      lines = TTMLLyrics.parse(text)
    } else if (entry["syncType"] as? String)?.lowercased() == "plain" {
      lines = parsePlain(text)
    } else {
      let rich = parseEnhanced(text)
      lines = rich.isEmpty ? parseSynced(text) : rich
    }
    return lines.map {
      var line = $0
      line.source = "Unison"
      return line
    }
  }
  func youtubeMusicLyrics(_ song: Song) async -> [LyricLine] {
    guard Self.isYouTubeID(song.videoId),
      let next = try? await InnertubeClient.shared.next(song.videoId)
    else { return [] }
    let tabs = next.values(named: "tabRenderer")
    let tab = tabs.first {
      $0["title"]?.string?.lowercased() == "lyrics" || $0["title"]?.text()?.lowercased() == "lyrics"
    }
    let endpoint =
      tab?.values(named: "browseEndpoint").first
      ?? tabs.dropFirst().compactMap { $0.values(named: "browseEndpoint").first }.first
    guard let endpoint, let id = endpoint["browseId"]?.string else { return [] }
    let params = endpoint["params"]?.string
    if let mobile = try? await InnertubeClient.shared.browseMobileLyrics(id, params: params) {
      let timed = Self.timedYouTubeLyrics(mobile)
      if !timed.isEmpty { return timed }
      let plain = plainYouTubeLyrics(mobile)
      if !plain.isEmpty { return plain }
    }
    guard !Task.isCancelled, let web = try? await InnertubeClient.shared.browse(id, params: params) else { return [] }
    return plainYouTubeLyrics(web)
  }

  nonisolated static func timedYouTubeLyrics(_ page: JSON) -> [LyricLine] {
    guard let data = page.values(named: "timedLyricsData").first?.array else { return [] }
    return data.compactMap { row -> LyricLine? in
      guard let text = row["lyricLine"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
        !text.isEmpty, let cue = row["cueRange"],
        let start = cue["startTimeMilliseconds"]?.numberValue ?? cue["startTimeMilliseconds"]?.string.flatMap(Double.init),
        start.isFinite, start >= 0 else { return nil }
      let end = cue["endTimeMilliseconds"]?.numberValue ?? cue["endTimeMilliseconds"]?.string.flatMap(Double.init)
      return LyricLine(time: start / 1000, text: text,
        sungUntil: end.flatMap { $0.isFinite && $0 > start ? $0 / 1000 : nil }, source: "YouTube Music")
    }.sorted { $0.time < $1.time }
  }

  private func plainYouTubeLyrics(_ page: JSON) -> [LyricLine] {
    guard let description = page.values(named: "musicDescriptionShelfRenderer").first?["description"]?.text() else { return [] }
    return parsePlain(description).map {
      var line = $0
      line.source = "YouTube Music"
      return line
    }
  }
  func youtubeTranscript(_ song: Song) async -> [LyricLine] {
    guard Self.isYouTubeID(song.videoId),
      let response = try? await InnertubeClient.shared.transcript(song.videoId)
    else { return [] }
    return response.values(named: "transcriptCueRenderer").compactMap { cue -> LyricLine? in
      guard
        let start = cue["startOffsetMs"]?.numberValue
          ?? cue["startOffsetMs"]?.string.flatMap(Double.init),
        let raw = cue["cue"]?.text()
      else { return nil }
      let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \n♪"))
      return text.isEmpty
        ? nil : LyricLine(time: start / 1000, text: text, source: "YouTube captions")
    }.sorted { $0.time < $1.time }
  }
  func megalobizLyrics(_ song: Song) async -> [LyricLine] {
    let base = "https://www.megalobiz.com"
    var url = URLComponents(string: base + "/searchall")!
    url.queryItems = [
      .init(
        name: "qry",
        value: Self.artistForSearch(song.artist) + " " + Self.titleForSearch(song.title))
    ]
    guard let data = await providerGet(url.url!), let text = String(data: data, encoding: .utf8),
      let path = Self.firstMatch(#"href=[\"'](/lrc/maker/download/[^\"']+)[\"']"#, in: text),
      let target = URL(string: base + path.replacingOccurrences(of: "&amp;", with: "&")),
      let page = await providerGet(target), let html = String(data: page, encoding: .utf8),
      let body = Self.firstMatch(#"id=[\"']lrc_[^\"']*_details[\"'][^>]*>(.*?)</span>"#, in: html)
    else { return [] }
    let lrc = body.replacingOccurrences(
      of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression
    )
    .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
    return parseSynced(Self.decodeEntities(lrc)).map {
      var line = $0
      line.source = "Megalobiz"
      return line
    }
  }
  nonisolated static func firstMatch(_ pattern: String, in text: String) -> String? {
    guard
      let regex = try? NSRegularExpression(
        pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
      let range = Range(match.range(at: 1), in: text)
    else { return nil }
    return String(text[range])
  }
  nonisolated private static func isYouTubeID(_ id: String) -> Bool {
    id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil
  }
}
