import Foundation

enum LyricsProviderState {
  case notFetched, fetching, found, notFound
}


enum LyricsSource: String, CaseIterable, Identifiable, Codable, Sendable {
  case red = "LRC_RED"
  case bini = "BINI_LYRICS"
  case better = "BETTER_LYRICS"
  case portato = "BETTER_LYRICS_PORTATO"
  case plus = "LYRICS_PLUS"
  case unison = "UNISON"
  case transcript = "YOUTUBE_TRANSCRIPT"
  case youtube = "YOUTUBE_MUSIC"
  case kugou = "KUGOU"
  case lrc = "LRCLIB"
  case genius = "GENIUS"
  var id: String { rawValue }
  var label: String {
    switch self {
    case .red: "lrc.red"
    case .bini: "BiniLyrics"
    case .better: "BetterLyrics"
    case .portato: "BetterLyrics Portato"
    case .plus: "LyricsPlus"
    case .unison: "Unison"
    case .transcript: "YouTube captions"
    case .youtube: "YouTube Music"
    case .kugou: "KuGou"
    case .lrc: "LRCLIB"
    case .genius: "Genius"
    }
  }
  static func ordered(_ stored: [String]?, enabled: [String]?) -> [LyricsSource] {
    let allowed = Set(enabled?.compactMap(Self.init(rawValue:)) ?? allCases)
    let priority = stored?.compactMap(Self.init(rawValue:)) ?? allCases
    var seen = Set<LyricsSource>()
    return (priority + allCases).filter { allowed.contains($0) && seen.insert($0).inserted }
  }
}
