import ActivityKit
import Foundation

struct LyricsActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var artist: String
    var line: String
    var nextLine: String
    var previousLine: String = ""
    var laterLine: String = ""
    var isPlaying: Bool
    var progressStart: Date? = nil
    var progressEnd: Date? = nil
  }
  var name: String
}
