import ActivityKit
import Foundation

struct LyricsActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var title: String
    var artist: String
    var line: String
    var nextLine: String
    var isPlaying: Bool
  }
  var name: String
}

struct DownloadsActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var completed: Int
    var total: Int
    var fraction: Double
    var current: String
    var failed: Int
    var finished: Bool
  }
  var name: String
}
