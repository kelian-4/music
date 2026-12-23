import Foundation

struct SpotifyTrack: Decodable, Sendable, Hashable {
  let title: String
  let artists: String
  let durationMs: Int64
  let album: String?
}

struct SpotifyPlaylist: Decodable, Sendable {
  let id: String
  let name: String
  let tracks: [SpotifyTrack]
  let error: String?
}

struct SpotifyMatch: Decodable, Sendable {
  let status: String
  let videoId: String?
  let title: String?
  let artist: String?
  let durationText: String?
  let thumbnailUrl: String?
  let confidence: Double
}

enum SpotifyImport {
  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  private static func call(_ input: String, _ function: @escaping @Sendable (UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?) async -> Data {
    await Task.detached(priority: .userInitiated) {
      guard let pointer = input.withCString({ function($0) }) else { return Data() }
      defer { amber_spotify_free(pointer) }
      return Data(String(cString: pointer).utf8)
    }.value
  }

  static func playlist(_ input: String) async throws -> SpotifyPlaylist {
    let data = await call(input) { amber_spotify_playlist($0) }
    guard let value = try? JSONDecoder().decode(SpotifyPlaylist.self, from: data) else {
      throw Failure(message: "That playlist could not be read.")
    }
    if let error = value.error { throw Failure(message: error) }
    return value
  }

  private static let unmatched = SpotifyMatch(
    status: "missing", videoId: nil, title: nil, artist: nil, durationText: nil, thumbnailUrl: nil, confidence: 0)

  private static func plain(_ title: String) -> String {
    var text = title.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
    text = text.components(separatedBy: " - ").first ?? text
    text = text.replacingOccurrences(of: #"(?i)\s+(feat|ft)\.?\s.*$"#, with: "", options: .regularExpression)
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? title : trimmed
  }

  private static func lead(_ artists: String) -> String {
    let first = artists.replacingOccurrences(of: #"(?i)\s*(,|&|;|/| x | feat\.? | ft\.? ).*$"#, with: "", options: .regularExpression)
    return first.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func search(_ query: String, _ filter: SearchFilter) async -> [Song] {
    for attempt in 0..<3 {
      if let results = try? await MusicRepository.shared.search(query, filter: filter) {
        return results.compactMap(\.track)
      }
      try? await Task.sleep(for: .seconds(Double(attempt + 1)))
      if Task.isCancelled { break }
    }
    return []
  }

  private static func score(_ track: SpotifyTrack, _ songs: [Song]) async -> SpotifyMatch {
    let candidates: [[String: Any]] = songs.map {
      [
        "videoId": $0.videoId, "title": $0.title, "artist": $0.artist,
        "durationText": $0.durationText ?? "", "thumbnailUrl": $0.thumbnailURL?.absoluteString ?? "",
      ]
    }
    let request: [String: Any] = [
      "track": ["title": track.title, "artists": track.artists, "durationMs": track.durationMs],
      "candidates": candidates,
    ]
    guard let body = try? JSONSerialization.data(withJSONObject: request),
      let text = String(data: body, encoding: .utf8)
    else { return unmatched }
    let data = await call(text) { amber_spotify_match($0) }
    return (try? JSONDecoder().decode(SpotifyMatch.self, from: data)) ?? unmatched
  }

  static func match(_ track: SpotifyTrack) async -> (SpotifyMatch, Song?) {
    let full = [track.title, track.artists].filter { !$0.isEmpty }.joined(separator: " ")
    let short = [plain(track.title), lead(track.artists)].filter { !$0.isEmpty }.joined(separator: " ")
    let attempts: [(String, SearchFilter)] = [(full, .songs), (short, .songs), (plain(track.title), .songs), (short, .videos)]
    var seen = Set<String>()
    var tried = Set<String>()
    var songs: [Song] = []
    var best = unmatched
    for (query, filter) in attempts where tried.insert("\(filter.rawValue)|\(query)").inserted {
      songs += await search(query, filter).filter { seen.insert($0.videoId).inserted }
      best = await score(track, songs)
      if best.status == "matched" || Task.isCancelled { break }
    }
    return (best, songs.first { $0.videoId == best.videoId })
  }
}
