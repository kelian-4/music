import Foundation

enum AppleMusicImport {
  private static func collect(_ node: Any, into tracks: inout [SpotifyTrack], seen: inout Set<String>) {
    if let dict = node as? [String: Any] {
      if let title = dict["title"] as? String, let artist = dict["artistName"] as? String,
        !title.isEmpty, let duration = dict["duration"] as? Double ?? (dict["duration"] as? Int).map(Double.init)
      {
        let key = title + "\u{1}" + artist
        if seen.insert(key).inserted {
          let album = (dict["tertiaryLinks"] as? [[String: Any]])?.first?["title"] as? String
          tracks.append(SpotifyTrack(title: title, artists: artist, durationMs: Int64(duration), album: album))
        }
        return
      }
      for value in dict.values { collect(value, into: &tracks, seen: &seen) }
    } else if let array = node as? [Any] {
      for value in array { collect(value, into: &tracks, seen: &seen) }
    }
  }

  private static func scripts(_ html: String, marker: String) -> [String] {
    var result: [String] = []
    var cursor = html.startIndex
    while let range = html.range(of: marker, range: cursor..<html.endIndex),
      let open = html.range(of: ">", range: range.upperBound..<html.endIndex),
      let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex)
    {
      result.append(String(html[open.upperBound..<close.lowerBound]))
      cursor = close.upperBound
    }
    return result
  }

  private static func isoDuration(_ value: String) -> Int64 {
    var total = 0.0
    var number = ""
    for character in value.dropFirst() {
      if character.isNumber || character == "." { number.append(character); continue }
      let amount = Double(number) ?? 0
      number = ""
      switch character {
      case "H": total += amount * 3600
      case "M": total += amount * 60
      case "S": total += amount
      default: break
      }
    }
    return Int64(total * 1000)
  }

  private static func pageTitle(_ html: String) -> String {
    guard let range = html.range(of: "property=\"og:title\" content=\""),
      let end = html.range(of: "\"", range: range.upperBound..<html.endIndex)
    else { return "Apple Music" }
    var title = String(html[range.upperBound..<end.lowerBound])
    for (entity, value) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")] {
      title = title.replacingOccurrences(of: entity, with: value)
    }
    if let by = title.range(of: " by ", options: .backwards) { title = String(title[..<by.lowerBound]) }
    return title.isEmpty ? "Apple Music" : title
  }

  static func playlist(_ input: String) async throws -> SpotifyPlaylist {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: text), let host = url.host, host.hasSuffix("music.apple.com") else {
      throw SpotifyImport.Failure(message: "That is not an Apple Music link.")
    }
    var request = URLRequest(url: url)
    request.timeoutInterval = 20
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
      forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200, let html = String(data: data, encoding: .utf8) else {
      throw SpotifyImport.Failure(message: "That playlist could not be read.")
    }
    var tracks: [SpotifyTrack] = []
    var seen = Set<String>()
    for body in scripts(html, marker: "id=\"serialized-server-data\"") {
      if let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) { collect(json, into: &tracks, seen: &seen) }
    }
    if tracks.isEmpty {
      for body in scripts(html, marker: "application/ld+json") {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
          let list = json["track"] as? [[String: Any]]
        else { continue }
        for item in list {
          guard let name = item["name"] as? String else { continue }
          let artist = (item["byArtist"] as? [String: Any])?["name"] as? String
            ?? (item["byArtist"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
          tracks.append(
            SpotifyTrack(
              title: name, artists: artist, durationMs: isoDuration(item["duration"] as? String ?? ""),
              album: (item["inAlbum"] as? [String: Any])?["name"] as? String))
        }
      }
    }
    guard !tracks.isEmpty else {
      throw SpotifyImport.Failure(message: "That playlist could not be read.")
    }
    return SpotifyPlaylist(id: url.lastPathComponent, name: pageTitle(html), tracks: tracks, error: nil)
  }
}
