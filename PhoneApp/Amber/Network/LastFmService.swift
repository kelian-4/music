import CryptoKit
import Foundation

enum LastFmAccount {
  static let service = "app.amber.lastfm"
  static func read(_ key: String) -> String { SecretStore.read(service: service, account: key) ?? "" }
  static func write(_ value: String?, _ key: String) { SecretStore.write(value, service: service, account: key) }
  static var enabled: Bool { UserDefaults.standard.bool(forKey: "lastfm_enabled") }
  static var signedIn: Bool { !read("session").isEmpty }
  static var ready: Bool { enabled && signedIn && !read("key").isEmpty && !read("secret").isEmpty }
}

actor LastFmService {
  static let shared = LastFmService()
  private var lastNowPlayingID = ""

  private func sign(_ params: [String: String], secret: String) -> String {
    let joined = params.keys.sorted().map { $0 + (params[$0] ?? "") }.joined() + secret
    return Insecure.MD5.hash(data: Data(joined.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private func call(_ method: String, _ extra: [String: String], key: String, secret: String, session: String? = nil) async throws -> [String: Any] {
    var params = extra
    params["method"] = method
    params["api_key"] = key
    if let session { params["sk"] = session }
    let signature = sign(params, secret: secret)
    params["api_sig"] = signature
    params["format"] = "json"
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "+&=")
    var request = URLRequest(url: URL(string: "https://ws.audioscrobbler.com/2.0/")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = params.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $1)" }
      .joined(separator: "&").data(using: .utf8)
    let (data, _) = try await URLSession.shared.data(for: request)
    let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    if let message = root["message"] as? String, root["error"] != nil {
      throw SpotifyImport.Failure(message: message)
    }
    return root
  }

  func signIn(username: String, password: String, key: String, secret: String) async throws {
    let root = try await call(
      "auth.getMobileSession", ["username": username, "password": password], key: key, secret: secret)
    guard let session = (root["session"] as? [String: Any])?["key"] as? String else {
      throw SpotifyImport.Failure(message: String(localized: "Last.fm refused the sign-in."))
    }
    LastFmAccount.write(key, "key")
    LastFmAccount.write(secret, "secret")
    LastFmAccount.write(session, "session")
    LastFmAccount.write(username, "username")
  }

  func submit(_ song: Song, playingNow: Bool, startedAt: Date, duration: Double?, primaryOnly: Bool) async {
    guard LastFmAccount.ready else { return }
    let key = LastFmAccount.read("key")
    let secret = LastFmAccount.read("secret")
    let session = LastFmAccount.read("session")
    var params = [
      "artist": primaryOnly ? ListenBrainzRequest.primaryArtist(song.artist) : song.artist,
      "track": song.title,
    ]
    if let album = song.albumName, !album.isEmpty { params["album"] = album }
    let seconds = duration ?? song.durationSeconds
    if seconds.isFinite, seconds > 0 { params["duration"] = String(Int(seconds)) }
    if playingNow {
      guard lastNowPlayingID != song.id else { return }
      lastNowPlayingID = song.id
      _ = try? await call("track.updateNowPlaying", params, key: key, secret: secret, session: session)
    } else {
      params["timestamp"] = String(Int(startedAt.timeIntervalSince1970))
      _ = try? await call("track.scrobble", params, key: key, secret: secret, session: session)
      lastNowPlayingID = ""
    }
  }
}
