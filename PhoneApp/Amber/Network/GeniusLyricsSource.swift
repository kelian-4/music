import Foundation

actor GeniusLyricsSource {
  static let shared = GeniusLyricsSource()
  func lyrics(_ song: Song) async -> [LyricLine] {
    let cleanTitle = Self.clean(song.title)
    let cleanArtist = Self.clean(song.artist)
    let separator = try! NSRegularExpression(pattern: #"\s*[\p{Pd}:]\s*"#)
    let ns = cleanTitle as NSString
    let split = separator.firstMatch(in: cleanTitle, range: NSRange(location: 0, length: ns.length))
    let parts = split.map {
      [
        ns.substring(to: $0.range.location),
        ns.substring(from: $0.range.location + $0.range.length),
      ]
    }
    var title = cleanTitle
    var artist = cleanArtist
    if let parts {
      if parts[0].caseInsensitiveCompare(cleanArtist) == .orderedSame {
        title = parts[1]
      } else if parts[1].caseInsensitiveCompare(cleanArtist) == .orderedSame {
        title = parts[0]
      } else if !parts[0].isEmpty && !parts[1].isEmpty {
        title = parts[1]
      }
      if cleanArtist.isEmpty { artist = parts[0] }
    }
    let noBrackets = title.replacingOccurrences(
      of: #"\s*[\(\[].*?[\)\]]"#, with: " ", options: .regularExpression
    )
    .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
    .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(
      in: .whitespacesAndNewlines)
    var attempts: [(String, String, String)] = []
    if !artist.isEmpty && !title.isEmpty { attempts.append((artist + " " + title, title, artist)) }
    if !artist.isEmpty && !noBrackets.isEmpty && noBrackets != title {
      attempts.append((artist + " " + noBrackets, noBrackets, artist))
    }
    if cleanTitle != title {
      attempts.append((cleanArtist + " " + cleanTitle, cleanTitle, cleanArtist))
      attempts.append((cleanTitle, title, artist))
    }
    if !noBrackets.isEmpty {
      attempts.append((noBrackets, noBrackets, artist))
    } else if !title.isEmpty {
      attempts.append((title, title, artist))
    }
    var seen = Set<String>()
    for attempt in attempts where seen.insert(attempt.0).inserted {
      guard !Task.isCancelled else { return [] }
      var url = URLComponents(string: "https://genius.com/api/search/multi")!
      url.queryItems = [.init(name: "q", value: attempt.0)]
      guard let data = await get(url.url!),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let response = root["response"] as? [String: Any],
        let sections = response["sections"] as? [[String: Any]],
        let section = sections.first(where: { $0["type"] as? String == "song" }),
        let hits = section["hits"] as? [[String: Any]]
      else { continue }
      let candidates = hits.compactMap { $0["result"] as? [String: Any] }
      let scored = candidates.compactMap { candidate -> (Int, String)? in
        guard let url = candidate["url"] as? String else { return nil }
        let score = Self.score(candidate, title: attempt.1, artist: attempt.2)
        return score > 0 ? (score, url) : nil
      }
      guard let best = scored.max(by: { $0.0 < $1.0 }), let pageURL = URL(string: best.1),
        let page = await get(pageURL), let html = String(data: page, encoding: .utf8)
      else { continue }
      let lines = Self.parseHTML(html)
      if !lines.isEmpty { return lines }
    }
    return []
  }
  private func get(_ url: URL) async -> Data? {
    guard !Task.isCancelled else { return nil }
    var request = URLRequest(url: url, timeoutInterval: 8)
    request.setValue("Amber", forHTTPHeaderField: "User-Agent")
    request.setValue(
      "text/html,application/xhtml+xml,application/xml;q=0.9,application/json,*/*;q=0.8",
      forHTTPHeaderField: "Accept")
    request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) == true, !Task.isCancelled
    else { return nil }
    return data
  }
  nonisolated private static func score(_ item: [String: Any], title: String, artist: String) -> Int
  {
    let name = (item["title"] as? String ?? "").lowercased()
    let credit = (item["artist_names"] as? String ?? "").lowercased()
    let wantedTitle = title.lowercased()
    let wantedArtist = artist.lowercased()
    let titleMatches =
      !wantedTitle.isEmpty
      && (name == wantedTitle || name.contains(wantedTitle) || wantedTitle.contains(name))
    let artistMatches =
      !wantedArtist.isEmpty
      && (credit == wantedArtist || credit.contains(wantedArtist) || wantedArtist.contains(credit))
    guard titleMatches || artistMatches else { return 0 }
    var result = name == wantedTitle ? 50 : titleMatches ? 25 : 0
    if artistMatches { result += credit == wantedArtist ? 40 : 20 }
    let path = (item["path"] as? String ?? "").lowercased()
    if path.contains("translation") && !wantedTitle.contains("translation") { result -= 30 }
    if path.contains("türkçe") || path.contains("polskie-tlumaczenie") { result -= 40 }
    if path.contains("tracklist") || path.contains("album-art") { result -= 50 }
    return result
  }
  nonisolated private static func clean(_ raw: String) -> String {
    let result =
      raw.replacingOccurrences(of: #"[♪♫★☆【】《》「」~_]"#, with: " ", options: .regularExpression)
      .replacingOccurrences(
        of:
          #"\s*[(\[]\s*(?:from|feat\.?|ft\.?|featuring|with|prod\.?|produced by|official|lyrical|video|audio|remix|music video|visualizer|mv|hd|4k|hq|full song)[^)\]]*[)\]]|\s*\b(?:official\s+(?:music\s+)?(?:video|audio)|lyrical(?:\s+video)?|full\s+song|4k\s+video|hd\s+video|music\s+video)\b"#,
        with: " ", options: [.regularExpression, .caseInsensitive]
      )
      .replacingOccurrences(
        of: #"\b(?:prod(?:uced)?\.?(?:\s+by)?)\s+.*$"#, with: " ",
        options: [.regularExpression, .caseInsensitive]
      )
      .components(separatedBy: " | ").first?.replacingOccurrences(
        of: #"\s+"#, with: " ", options: .regularExpression
      ).trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return result.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : result
  }
  nonisolated static func parseHTML(_ html: String) -> [LyricLine] {

    guard html.utf8.count <= 8 * 1024 * 1024 else { return [] }
    let root = HTMLNode("root")
    let tokens = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->|<[^>]+>|[^<]+"#)
    var stack = [root]
    let attributes = try! NSRegularExpression(
      pattern: #"([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#)
    let voids: Set<String> = [
      "br", "hr", "img", "input", "meta", "link", "wbr", "source", "area", "base", "embed", "param",
      "track", "col",
    ]
    for match in tokens.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
      guard let range = Range(match.range, in: html) else { continue }
      let token = String(html[range])
      if token.hasPrefix("<!--") || token.hasPrefix("<!") { continue }
      if token.hasPrefix("</") {
        let name = token.dropFirst(2).prefix { !$0.isWhitespace && $0 != ">" }.lowercased()
        if let index = stack.lastIndex(where: { $0.name == name }), index > 0 {
          stack.removeSubrange(index...)
        }
      } else if token.hasPrefix("<") {
        let name = token.dropFirst().prefix { !$0.isWhitespace && $0 != ">" && $0 != "/" }
          .lowercased()
        let node = HTMLNode(name)
        for attribute in attributes.matches(
          in: token, range: NSRange(token.startIndex..., in: token))
        {
          guard let keyRange = Range(attribute.range(at: 1), in: token) else { continue }
          for group in 2...4 {
            if let valueRange = Range(attribute.range(at: group), in: token) {
              node.attributes[String(token[keyRange]).lowercased()] = String(token[valueRange])
              break
            }
          }
        }
        stack.last?.children.append(node)
        if !voids.contains(name) && !token.hasSuffix("/>") && stack.count < 128 {
          stack.append(node)
        }
      } else {
        let node = HTMLNode("#text")
        node.value = token
        stack.last?.children.append(node)
      }
    }
    let all = root.descendants()
    let modern = all.filter { $0.name == "div" && $0.attributes["data-lyrics-container"] == "true" }
    let containers =
      modern.isEmpty
      ? all.filter {
        $0.name == "div" && ($0.attributes["class"] ?? "").split(separator: " ").contains("lyrics")
      } : modern
    var text = containers.map(\.lyricsText).joined(separator: "\n")
    text = LyricsRepository.decodeEntities(text).replacingOccurrences(of: "\u{00a0}", with: " ")
      .replacingOccurrences(of: "\u{200b}", with: " ").replacingOccurrences(
        of: "\u{feff}", with: " "
      )
      .replacingOccurrences(
        of: #"\d*You might also like"#, with: "", options: [.regularExpression, .caseInsensitive]
      )
      .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
        of: #"\d*Embed\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    var lines: [LyricLine] = []
    var lastGap = false
    for raw in text.components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
        of: #"\d*Embed\s*$"#, with: "", options: [.regularExpression, .caseInsensitive]
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty {
        if !lastGap && !lines.isEmpty {
          lines.append(LyricLine(time: -1, text: "", source: "Genius"))
          lastGap = true
        }
      } else {
        lines.append(LyricLine(time: -1, text: line, source: "Genius"))
        lastGap = false
      }
    }
    while lines.last?.text.isEmpty == true { lines.removeLast() }
    return lines
  }
  private final class HTMLNode {
    let name: String
    var value = ""
    var attributes: [String: String] = [:]
    var children: [HTMLNode] = []
    init(_ name: String) { self.name = name }
    func descendants() -> [HTMLNode] { children.flatMap { [$0] + $0.descendants() } }
    var lyricsText: String {
      let classes = attributes["class"] ?? ""
      if attributes["data-exclude-from-selection"] == "true"
        || ["LyricsHeader__Container", "SongBioPreview__Container", "InreadAd__Container"].contains(
          where: classes.contains)
        || ["button", "script", "style"].contains(name)
      {
        return ""
      }
      if name == "#text" { return value }
      if name == "br" { return "\n" }
      return (name == "p" ? "\n" : "") + children.map(\.lyricsText).joined()
    }
  }
}
