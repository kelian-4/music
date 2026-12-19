import Foundation

enum KaraokeLyrics {
  static func parse(_ raw: String) -> [LyricLine] {
    let source =
      LyricsRepository.firstMatch(#"LyricContent\s*=\s*\"([^\"]*)\""#, in: raw).map(
        LyricsRepository.decodeEntities) ?? raw
    let line = try! NSRegularExpression(pattern: #"^\[(\d{1,8}),(\d{1,8})\](.*)$"#)
    let prefix = try! NSRegularExpression(pattern: #"\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)([^()]*)"#)
    let suffix = try! NSRegularExpression(pattern: #"([^()]*)\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)"#)
    return source.components(separatedBy: .newlines).compactMap { raw -> LyricLine? in
      let ns = raw.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
      guard
        let match = line.firstMatch(
          in: ns as String, range: NSRange(location: 0, length: ns.length)),
        let start = Double(ns.substring(with: match.range(at: 1))),
        let duration = Double(ns.substring(with: match.range(at: 2)))
      else { return nil }
      let body = ns.substring(with: match.range(at: 3)) as NSString
      func runs(_ regex: NSRegularExpression, textIndex: Int, startIndex: Int, durationIndex: Int)
        -> [TimedLyricRun]
      {
        regex.matches(in: body as String, range: NSRange(location: 0, length: body.length))
          .compactMap { word in
            guard let begin = Double(body.substring(with: word.range(at: startIndex))),
              let length = Double(body.substring(with: word.range(at: durationIndex)))
            else { return nil }
            return TimedLyricRun(
              start: begin / 1000, end: (begin + length) / 1000,
              raw: LyricsRepository.decodeEntities(body.substring(with: word.range(at: textIndex))))
          }
      }
      let prefixed = LyricTiming.words(runs(prefix, textIndex: 3, startIndex: 1, durationIndex: 2))
      let suffixed = LyricTiming.words(runs(suffix, textIndex: 1, startIndex: 2, durationIndex: 3))
      let words =
        prefixed.map(\.text).joined().count >= suffixed.map(\.text).joined().count
        ? prefixed : suffixed
      guard !words.isEmpty else { return nil }
      let text = LyricsRepository.decodeEntities(
        (body as String).replacingOccurrences(
          of: #"\(\d{1,8},\d{1,8}(?:,\d{1,8})?\)"#, with: "", options: .regularExpression)
      ).trimmingCharacters(in: .whitespacesAndNewlines)
      return LyricLine(
        time: min(start / 1000, words[0].start), text: text, words: words,
        sungUntil: duration > 0 ? (start + duration) / 1000 : nil)
    }.sorted { $0.time < $1.time }
  }
}
