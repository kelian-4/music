import Foundation

extension LyricsRepository {
  func kugouLyrics(_ song: Song) async -> [LyricLine] {
    func stripped(_ text: String) -> String {
      let cleaned = text.replacingOccurrences(
        of: #"[(（].*?[)）]"#, with: "", options: .regularExpression
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      return cleaned.isEmpty ? text : cleaned
    }
    var keyword =
      stripped(Self.titleForSearch(song.title)) + " - "
      + stripped(Self.artistForSearch(song.artist))
    if let album = song.albumName, !album.isEmpty { keyword += " " + album }
    let seconds = song.durationSeconds
    var candidate: [String: Any]?
    if let root = await kugouJSON(
      "https://mobileservice.kugou.com/api/v3/search/song",
      ["version": "9108", "plat": "0", "pagesize": "8", "showtype": "0", "keyword": keyword]),
      let data = root["data"] as? [String: Any], let songs = data["info"] as? [[String: Any]]
    {
      let ranked = songs.filter {
        seconds <= 0 || abs((($0["duration"] as? NSNumber)?.doubleValue ?? -1) - seconds) <= 8
      }
      .sorted {
        abs((($0["duration"] as? NSNumber)?.doubleValue ?? -1) - seconds)
          < abs((($1["duration"] as? NSNumber)?.doubleValue ?? -1) - seconds)
      }
      for song in ranked {
        guard !Task.isCancelled else { return [] }
        if let hash = song["hash"] as? String,
          let result = await kugouJSON(
            "https://lyrics.kugou.com/search",
            ["ver": "1", "man": "yes", "client": "pc", "hash": hash]),
          let first = (result["candidates"] as? [[String: Any]])?.first
        {
          candidate = first
          break
        }
      }
    }
    if candidate == nil {
      var query = ["ver": "1", "man": "yes", "client": "pc", "keyword": keyword]
      if seconds > 0 { query["duration"] = String(Int(seconds) * 1000) }
      candidate =
        (await kugouJSON("https://lyrics.kugou.com/search", query))?["candidates"].flatMap {
          $0 as? [[String: Any]]
        }?.first
    }
    guard let candidate,
      let id = (candidate["id"] as? String) ?? (candidate["id"] as? NSNumber)?.stringValue,
      let access = candidate["accesskey"] as? String,
      let result = await kugouJSON(
        "https://lyrics.kugou.com/download",
        [
          "fmt": "lrc", "charset": "utf8", "client": "pc", "ver": "1", "id": id,
          "accesskey": access,
        ]),
      let content = result["content"] as? String, let data = Data(base64Encoded: content),
      let text = String(data: data, encoding: .utf8)
    else { return [] }
    return parseSynced(Self.stripKuGouCredits(text)).map {
      var line = $0
      line.source = "KuGou"
      return line
    }
  }
  private func kugouJSON(_ base: String, _ query: [String: String]) async -> [String: Any]? {
    var parts = URLComponents(string: base)!
    parts.queryItems = query.sorted { $0.key < $1.key }.map { .init(name: $0.key, value: $0.value) }
    guard let data = await providerGet(parts.url!) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  }
  nonisolated static func stripKuGouCredits(_ text: String) -> String {
    let lines = text.components(separatedBy: .newlines).filter {
      $0.range(of: #"^\[\d{2}:\d{2}\.\d{2,3}\].*$"#, options: .regularExpression) != nil
    }
    guard !lines.isEmpty else { return "" }
    func credit(_ line: String) -> Bool {
      line.range(of: #"^.+\][^\[]+[:：].+$"#, options: .regularExpression) != nil
    }
    let head =
      (0...min(30, lines.count - 1)).reversed().first { credit(lines[$0]) }.map { $0 + 1 } ?? 0
    let body = Array(lines.dropFirst(head))
    guard !body.isEmpty else { return "" }
    let tail =
      (0...min(30, body.count - 1)).first { credit(body[body.count - 1 - $0]) }.map { $0 + 1 } ?? 0
    return body.dropLast(tail).joined(separator: "\n")
  }
}
