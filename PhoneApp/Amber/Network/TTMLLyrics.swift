import Foundation



enum TTMLLyrics {
  static func parse(_ text: String) -> [LyricLine] {
    guard !text.localizedCaseInsensitiveContains("<!DOCTYPE"), let data = text.data(using: .utf8)
    else { return [] }
    let reader = Reader()
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = false
    parser.shouldResolveExternalEntities = false
    parser.delegate = reader
    guard parser.parse(), let root = reader.root else { return [] }
    let paragraphs = root.descendants(named: "p")
    var lines = paragraphs.compactMap { paragraph -> (LyricLine, String?)? in
      var lead: [Piece] = []
      var backing: [Piece] = []
      collect(paragraph, lead: &lead, backing: &backing)
      let words = merge(lead)
      let backWords = merge(backing)
      let begin = time(paragraph.attributes["begin"])
      var line: LyricLine
      if words.isEmpty {
        guard let begin else { return nil }
        let text = paragraph.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        line = LyricLine(time: begin, text: text, sungUntil: time(paragraph.attributes["end"]))
      } else {
        line = LyricLine(
          time: min(begin ?? words[0].start, words[0].start),
          text: words.map(\.text).joined(separator: " "), words: words)
        if !backWords.isEmpty {
          line.background = LyricVocal(
            time: backWords[0].start, text: backWords.map(\.text).joined(separator: " "),
            words: backWords)
        }
      }
      return (line, paragraph.attribute("agent"))
    }.sorted { $0.0.time < $1.0.time }
    let agents = root.descendants(named: "agent").reduce(into: [String: String]()) { result, node in
      if let id = node.attribute("id"), let type = node.attributes["type"] { result[id] = type }
    }
    var left = true
    var lastVoice: String?
    var rightward = 0
    var placed = 0
    for index in lines.indices {
      guard let singer = lines[index].1, !singer.isEmpty else { continue }
      let type =
        agents[singer] ?? (singer == "v1000" ? "group" : singer == "v2000" ? "other" : "person")
      placed += 1
      guard type != "group" else { continue }
      if lastVoice == nil { left = type != "other" } else if singer != lastVoice { left.toggle() }
      lastVoice = singer
      lines[index].0.alignedEnd = !left
      if !left { rightward += 1 }
    }
    if placed > 0 && Double(rightward) / Double(placed) >= 0.85 {
      for index in lines.indices { lines[index].0.alignedEnd.toggle() }
    }
    return lines.map(\.0)
  }
  static func time(_ value: String?) -> Double? {
    guard let value else { return nil }
    let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if raw.hasSuffix("ms") { return Double(raw.dropLast(2)).map { $0 / 1000 } }
    let stripped = raw.hasSuffix("s") ? String(raw.dropLast()) : raw
    let parts = stripped.split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count) else { return nil }
    var seconds = 0.0
    for part in parts {
      guard let number = Double(part) else { return nil }
      seconds = seconds * 60 + number
    }
    return seconds
  }
  private struct Piece {
    let text: String
    var start: Double? = nil
    var end: Double? = nil
  }
  private static func collect(_ node: Node, lead: inout [Piece], backing: inout [Piece]) {
    for child in node.children {
      if child.name == "#text" {
        lead.append(Piece(text: child.value))
        continue
      }
      let role = child.attribute("role")
      if role == "x-translation" || role == "x-roman" { continue }
      var pieces: [Piece] = []
      var nestedBacking: [Piece] = []
      if let begin = time(child.attributes["begin"]), let end = time(child.attributes["end"]),
        !child.hasTimedChild
      {
        pieces.append(Piece(text: child.text, start: begin, end: end))
      } else {
        collect(child, lead: &pieces, backing: &nestedBacking)
      }
      if role == "x-bg" { backing += pieces } else { lead += pieces }
      backing += nestedBacking
    }
  }
  private static func merge(_ pieces: [Piece]) -> [LyricWord] {
    var words: [LyricWord] = []
    var syllables: [LyricSyllable] = []
    var current = ""
    var start = 0.0
    var end = 0.0
    var timed = false
    func flush() {
      let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty && timed {
        let length = (text as NSString).length
        let normalized = syllables.enumerated().map { index, part in
          LyricSyllable(
            start: part.start, end: max(part.start, part.end),
            startCharacter: index == 0 ? 0 : part.startCharacter,
            endCharacter: index + 1 < syllables.count ? syllables[index + 1].startCharacter : length
          )
        }
        words.append(
          LyricWord(
            start: start, end: end, text: text, syllables: normalized.count >= 2 ? normalized : []))
      }
      current = ""
      syllables = []
      timed = false
    }
    for piece in pieces {
      if let begin = piece.start, let until = piece.end {
        guard !piece.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
        if piece.text.first?.isWhitespace == true { flush() }
        if current.isEmpty { start = begin }
        let from = (current as NSString).length
        current += piece.text.trimmingCharacters(in: .whitespacesAndNewlines)
        syllables.append(
          LyricSyllable(
            start: begin, end: until, startCharacter: from,
            endCharacter: (current as NSString).length))
        end = until
        timed = true
        if piece.text.last?.isWhitespace == true { flush() }
      } else if piece.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        flush()
      } else if timed {
        current += piece.text
      }
    }
    flush()
    return words
  }
  private final class Node {
    let name: String
    let attributes: [String: String]
    var value = ""
    var children: [Node] = []
    init(_ name: String, _ attributes: [String: String] = [:]) {
      self.name = name
      self.attributes = attributes
    }
    var text: String { name == "#text" ? value : children.map(\.text).joined() }
    var hasTimedChild: Bool {
      children.contains { $0.attributes["begin"] != nil || $0.hasTimedChild }
    }
    func attribute(_ local: String) -> String? {
      attributes[local] ?? attributes.first { $0.key.hasSuffix(":" + local) }?.value
    }
    func descendants(named local: String) -> [Node] {
      children.flatMap { node in
        (node.name.split(separator: ":").last == Substring(local) ? [node] : [])
          + node.descendants(named: local)
      }
    }
  }
  private final class Reader: NSObject, XMLParserDelegate {
    var root: Node?
    var stack: [Node] = []
    func parser(
      _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?, attributes attributeDict: [String: String]
    ) {
      let node = Node(elementName, attributeDict)
      if let parent = stack.last { parent.children.append(node) } else { root = node }
      stack.append(node)
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
      guard let parent = stack.last else { return }
      if let last = parent.children.last, last.name == "#text" {
        last.value += string
      } else {
        let node = Node("#text")
        node.value = string
        parent.children.append(node)
      }
    }
    func parser(
      _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?
    ) { if !stack.isEmpty { stack.removeLast() } }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?)
      -> Data?
    { nil }
  }
}
