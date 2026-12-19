import Foundation

actor ScrobbleService {
  static let shared = ScrobbleService()
  private let send: @Sendable (URLRequest) async throws -> (Data, URLResponse)
  private var nextRequestAt = Date.distantPast

  init(
    send: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    }
  ) {
    self.send = send
  }

  func submit(
    _ song: Song, token: String, playingNow: Bool, startedAt: Date = .now,
    endedAt: Date = .now, position: Double = 0, duration: Double? = nil,
    primaryArtistOnly: Bool = false
  ) async throws {
    guard
      let request = try ListenBrainzRequest.make(
        song, token: token, playingNow: playingNow, startedAt: startedAt, endedAt: endedAt,
        position: position, duration: duration, primaryArtistOnly: primaryArtistOnly)
    else { return }

    let scheduled = max(Date.now, nextRequestAt)
    nextRequestAt = scheduled.addingTimeInterval(1)
    let delay = scheduled.timeIntervalSinceNow
    if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
    try Task.checkCancellation()
    let (_, response) = try await send(request)
    guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
      throw NetworkError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
    }
  }
}


enum ListenBrainzRequest {
  static func primaryArtist(_ credit: String) -> String {
    let separator = #"\s*,\s*|\s+&\s+|\s+＆\s+"#
    let end =
      credit.range(of: separator, options: .regularExpression)?.lowerBound ?? credit.endIndex
    let first = String(credit[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    return first.isEmpty ? credit : first
  }

  static func make(
    _ song: Song, token: String, playingNow: Bool, startedAt: Date, endedAt: Date,
    position: Double, duration: Double?, primaryArtistOnly: Bool
  ) throws -> URLRequest? {
    let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !token.isEmpty else { return nil }
    var info: [String: Any] = ["submission_client": "Amber"]
    let seconds = duration ?? song.durationSeconds

    if seconds.isFinite, seconds > 0, seconds * 1000 < Double(Int.max) {
      info["duration_ms"] = Int(seconds * 1000)
    }
    if playingNow {
      info["position_ms"] = milliseconds(position)
    } else {
      info["start_ms"] = milliseconds(startedAt.timeIntervalSince1970)
      info["end_ms"] = milliseconds(endedAt.timeIntervalSince1970)
    }
    var metadata: [String: Any] = [
      "artist_name": primaryArtistOnly ? primaryArtist(song.artist) : song.artist,
      "track_name": song.title, "additional_info": info,
    ]
    if let album = song.albumName, !album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      metadata["release_name"] = album
    }
    var entry: [String: Any] = ["track_metadata": metadata]
    if !playingNow {
      let timestamp = startedAt.timeIntervalSince1970
      entry["listened_at"] = Int(
        timestamp.isFinite && timestamp >= 1_033_430_400 && timestamp < Double(Int.max)
          ? timestamp : Date.now.timeIntervalSince1970)
    }
    let payload: [String: Any] = [
      "listen_type": playingNow ? "playing_now" : "single", "payload": [entry],
    ]
    var request = URLRequest(url: URL(string: "https://api.listenbrainz.org/1/submit-listens")!)
    request.httpMethod = "POST"
    request.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: payload)
    return request
  }
  private static func milliseconds(_ seconds: Double) -> Int {
    guard seconds.isFinite, seconds >= 0, seconds * 1000 < Double(Int.max) else { return 0 }
    return Int(seconds * 1000)
  }
}


struct ListenBrainzPlaybackSession {
  struct Event {
    let song: Song
    let playingNow: Bool
    let startedAt: Date
    let endedAt: Date
    let position: Double
    let duration: Double?
  }
  private var song: Song?
  private var startedAt: Date?
  private var duration: Double?
  private var audible = false

  mutating func observe(
    _ current: Song?, audible: Bool, position: Double, duration: Double, now: Date = .now
  ) -> Event? {
    guard let current else {
      discard()
      return nil
    }
    if song?.id != current.id { discard() }
    if duration.isFinite && duration > 0 { self.duration = duration }
    guard audible else {
      self.audible = false
      return nil
    }
    song = current
    if startedAt == nil { startedAt = now }
    guard !self.audible else { return nil }
    self.audible = true
    return Event(
      song: current, playingNow: true, startedAt: startedAt!, endedAt: now,
      position: position, duration: self.duration)
  }
  mutating func pause() { audible = false }
  mutating func discard() {
    song = nil
    startedAt = nil
    duration = nil
    audible = false
  }
  mutating func finish(position: Double, duration: Double, now: Date = .now) -> Event? {
    defer { discard() }
    guard let song, let startedAt else { return nil }
    return Event(
      song: song, playingNow: false, startedAt: startedAt, endedAt: now,
      position: position, duration: duration.isFinite && duration > 0 ? duration : self.duration)
  }
}
