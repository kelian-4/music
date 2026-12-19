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

  static func match(_ track: SpotifyTrack) async -> (SpotifyMatch, Song?) {
    let query = [track.title, track.artists].filter { !$0.isEmpty }.joined(separator: " ")
    guard let results = try? await MusicRepository.shared.search(query, filter: .songs) else {
      return (SpotifyMatch(status: "missing", videoId: nil, title: nil, artist: nil, durationText: nil, thumbnailUrl: nil, confidence: 0), nil)
    }
    var seen = Set<String>()
    let songs = results.compactMap(\.track).filter { seen.insert($0.videoId).inserted }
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
    else {
      return (SpotifyMatch(status: "missing", videoId: nil, title: nil, artist: nil, durationText: nil, thumbnailUrl: nil, confidence: 0), nil)
    }
    let data = await call(text) { amber_spotify_match($0) }
    guard let value = try? JSONDecoder().decode(SpotifyMatch.self, from: data) else {
      return (SpotifyMatch(status: "missing", videoId: nil, title: nil, artist: nil, durationText: nil, thumbnailUrl: nil, confidence: 0), nil)
    }
    return (value, songs.first { $0.videoId == value.videoId })
  }
}
