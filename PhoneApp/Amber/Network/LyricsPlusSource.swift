import Foundation

extension LyricsRepository {
  func lyricsPlusLyrics(_ song: Song, isrc: String?) async -> [LyricLine] {
    let mirrors = [
      "https://lyricsplus.prjktla.my.id", "https://lyricsplus.atomix.one",
      "https://lyricsplus.binimum.org", "https://lyricsplus.prjktla.workers.dev",
      "https://lyricsplus-seven.vercel.app", "https://lyrics-plus-backend.vercel.app",
    ]
    let hosts = lastGoodLyricsHost.map { good in [good] + mirrors.filter { $0 != good } } ?? mirrors
    return await withTaskGroup(of: (String, [LyricLine]).self) { group in
      for host in hosts {
        group.addTask { (host, await self.fetchLyricsPlus(host: host, song: song, isrc: isrc)) }
      }
      while let (host, lines) = await group.next() {
        if !lines.isEmpty {
          lastGoodLyricsHost = host
          group.cancelAll()
          return lines
        }
      }
      return []
    }
  }
  private func fetchLyricsPlus(host: String, song: Song, isrc: String?) async -> [LyricLine] {
    var url = URLComponents(string: host + "/v2/lyrics/get")!
    url.queryItems = [
      .init(name: "title", value: Self.titleForSearch(song.title)),
      .init(name: "artist", value: Self.artistForSearch(song.artist)),
    ]
    if song.durationSeconds > 0 {
      url.queryItems?.append(.init(name: "duration", value: String(Int(song.durationSeconds))))
    }
    if let album = song.albumName, !album.isEmpty {
      url.queryItems?.append(.init(name: "album", value: album))
    }
    if let isrc, !isrc.isEmpty { url.queryItems?.append(.init(name: "isrc", value: isrc)) }
    guard let data = await providerGet(url.url!) else { return [] }
    return Self.parseLyricsPlus(data)
  }
  nonisolated static func parseLyricsPlus(_ data: Data) -> [LyricLine] {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rows = root["lyrics"] as? [[String: Any]]
    else { return [] }
    var agents: [String: String] = [:]
    if let metadata = root["metadata"] as? [String: Any],
      let rawAgents = metadata["agents"] as? [String: [String: Any]]
    {
      for (id, agent) in rawAgents {
        if let type = agent["type"] as? String { agents[agent["alias"] as? String ?? id] = type }
      }
    }
    var built = rows.compactMap { row -> (LyricLine, String?)? in
      guard let time = (row["time"] as? NSNumber)?.doubleValue else { return nil }
      let runs = (row["syllabus"] as? [[String: Any]] ?? []).compactMap {
        syllable -> (run: TimedLyricRun, isBackground: Bool)? in
        guard let text = syllable["text"] as? String,
          let start = (syllable["time"] as? NSNumber)?.doubleValue
        else { return nil }
        let duration = (syllable["duration"] as? NSNumber)?.doubleValue ?? 0
        return (TimedLyricRun(start: start / 1000, end: (start + duration) / 1000, raw: text),
          syllable["isBackground"] as? Bool == true)
      }
      let lead = runs.filter { !$0.isBackground }.map(\.run)
      let backing = runs.filter(\.isBackground).map(\.run)
      let words = LyricTiming.words(lead.isEmpty ? backing : lead, spacingExplicit: true)
      let backingWords = lead.isEmpty ? [] : LyricTiming.words(backing, spacingExplicit: true)
      let background = backingWords.first.map {
        LyricVocal(time: $0.start, text: backingWords.map(\.text).joined(separator: " "), words: backingWords)
      }
      let text =
        words.isEmpty
        ? (row["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        : words.map(\.text).joined(separator: " ")
      guard !text.isEmpty else { return nil }
      let duration = (row["duration"] as? NSNumber)?.doubleValue
      let tags = row["element"] as? [String] ?? []
      let singer = (row["element"] as? [String: Any])?["singer"] as? String
      return (
        LyricLine(
          time: min(time / 1000, words.first?.start ?? time / 1000), text: text, words: words,
          background: background, alignedEnd: tags.contains("opposite") || tags.contains("right"),
          sungUntil: duration.flatMap { $0 > 0 ? (time + $0) / 1000 : nil }, source: "LyricsPlus"),
        singer
      )
    }.sorted { $0.0.time < $1.0.time }
    var left = true
    var lastVoice: String?
    var placed = 0
    var rightward = 0
    var sides = [Bool](repeating: false, count: built.count)
    for index in built.indices {
      guard let singer = built[index].1, !singer.isEmpty else { continue }
      placed += 1
      let type =
        agents[singer] ?? (singer == "v1000" ? "group" : singer == "v2000" ? "other" : "person")
      if type == "group" { continue }
      if lastVoice == nil { left = type != "other" } else if singer != lastVoice { left.toggle() }
      lastVoice = singer
      sides[index] = !left
      if !left { rightward += 1 }
    }
    if placed > 0 && Double(rightward) / Double(placed) >= 0.85 { sides = sides.map { !$0 } }
    for index in built.indices {
      built[index].0.alignedEnd = built[index].0.alignedEnd || sides[index]
    }
    return built.map(\.0)
  }
}
