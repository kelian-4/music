import AuthenticationServices
import CryptoKit
import Security
import Foundation
import UIKit

@MainActor
private final class OAuthPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    return scene?.keyWindow ?? ASPresentationAnchor()
  }
}

enum SpotifyOAuth {
  private struct Tokens: Codable {
    var access: String
    var refresh: String
    var expires: Date
  }

  private static let redirect = "amber://spotify-callback"
  private static let scopes = "playlist-read-private playlist-read-collaborative user-library-read"
  private static let clientKey = "spotify.client_id"

  static var clientID: String {
    get {
      let stored = UserDefaults.standard.string(forKey: clientKey) ?? ""
      if !stored.isEmpty { return stored }
      return (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String) ?? ""
    }
    set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: clientKey) }
  }

  private static var tokens: Tokens? {
    get {
      guard let text = SecretStore.read(service: SpotifyAccount.service, account: "spotify.oauth"),
        let data = text.data(using: .utf8)
      else { return nil }
      return try? JSONDecoder().decode(Tokens.self, from: data)
    }
    set {
      let text = newValue.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }
      SecretStore.write(text, service: SpotifyAccount.service, account: "spotify.oauth")
    }
  }

  static var signedIn: Bool { tokens != nil }
  static func signOut() { tokens = nil }

  private static func base64url(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  @MainActor private static var presenter = OAuthPresenter()

  @MainActor
  static func signIn() async throws {
    let id = clientID
    guard !id.isEmpty else { throw SpotifyImport.Failure(message: String(localized: "Enter the Spotify Client ID first.")) }
    var bytes = [UInt8](repeating: 0, count: 48)
    _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    let verifier = base64url(Data(bytes))
    let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
    var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
    components.queryItems = [
      .init(name: "client_id", value: id), .init(name: "response_type", value: "code"),
      .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: scopes),
      .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge),
    ]
    let callback: URL = try await withCheckedThrowingContinuation { continuation in
      let session = ASWebAuthenticationSession(url: components.url!, callbackURLScheme: "amber") { url, error in
        if let url { continuation.resume(returning: url) } else {
          continuation.resume(throwing: error ?? SpotifyImport.Failure(message: "Sign-in cancelled."))
        }
      }
      session.presentationContextProvider = presenter
      session.prefersEphemeralWebBrowserSession = false
      session.start()
    }
    guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value
    else { throw SpotifyImport.Failure(message: "Spotify did not return a code.") }
    try await requestToken(["grant_type": "authorization_code", "code": code, "redirect_uri": redirect, "client_id": id, "code_verifier": verifier])
  }

  private static func requestToken(_ form: [String: String]) async throws {
    var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "+&=")
    request.httpBody = form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $1)" }.joined(separator: "&").data(using: .utf8)
    let (data, _) = try await URLSession.shared.data(for: request)
    struct Reply: Decodable {
      let access_token: String?
      let refresh_token: String?
      let expires_in: Double?
      let error_description: String?
    }
    guard let reply = try? JSONDecoder().decode(Reply.self, from: data), let access = reply.access_token else {
      let message = (try? JSONDecoder().decode(Reply.self, from: data))?.error_description
      throw SpotifyImport.Failure(message: message ?? "Spotify refused the sign-in.")
    }
    let refresh = reply.refresh_token ?? tokens?.refresh ?? ""
    tokens = Tokens(access: access, refresh: refresh, expires: Date().addingTimeInterval((reply.expires_in ?? 3600) - 60))
  }

  private static func accessToken() async throws -> String {
    guard let current = tokens else { throw SpotifyImport.Failure(message: String(localized: "Sign in to Spotify first.")) }
    if current.expires > Date() { return current.access }
    try await requestToken(["grant_type": "refresh_token", "refresh_token": current.refresh, "client_id": clientID])
    return tokens?.access ?? current.access
  }

  private static func get(_ path: String) async throws -> [String: Any] {
    let url = path.hasPrefix("http") ? URL(string: path)! : URL(string: "https://api.spotify.com/v1" + path)!
    var request = URLRequest(url: url)
    request.setValue("Bearer " + (try await accessToken()), forHTTPHeaderField: "Authorization")
    var attempts = 0
    while true {
      let (data, response) = try await URLSession.shared.data(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      if status == 429, attempts < 3 {
        attempts += 1
        let wait = Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 2
        try await Task.sleep(for: .seconds(min(wait, 10)))
        continue
      }
      guard status == 200, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw SpotifyImport.Failure(message: String(format: String(localized: "Spotify answered with an error (%lld)."), status))
      }
      return root
    }
  }

  private static func track(_ object: [String: Any]?) -> SpotifyTrack? {
    guard let object, let title = object["name"] as? String, !title.isEmpty else { return nil }
    let artists = (object["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ") ?? ""
    let album = (object["album"] as? [String: Any])?["name"] as? String
    return SpotifyTrack(title: title, artists: artists, durationMs: Int64((object["duration_ms"] as? Double) ?? 0), album: album)
  }

  private static func pages(_ first: String, key: String) async throws -> [SpotifyTrack] {
    var next: String? = first
    var result: [SpotifyTrack] = []
    while let url = next {
      let root = try await get(url)
      for item in root["items"] as? [[String: Any]] ?? [] {
        if let value = track((item["track"] ?? item["item"]) as? [String: Any]) { result.append(value) }
      }
      next = root["next"] as? String
    }
    return result
  }

  static func entries() async throws -> [ImportEntry] {
    var list = [
      ImportEntry(id: "liked", name: String(localized: "Liked Songs"), count: 0) {
        SpotifyPlaylist(id: "liked", name: String(localized: "Liked Songs"), tracks: try await pages("/me/tracks?limit=50", key: "track"), error: nil)
      }
    ]
    var next: String? = "/me/playlists?limit=50"
    while let url = next {
      let root = try await get(url)
      for item in root["items"] as? [[String: Any]] ?? [] {
        guard let id = item["id"] as? String, let name = item["name"] as? String else { continue }
        let count = ((item["tracks"] ?? item["items"]) as? [String: Any])?["total"] as? Int ?? 0
        list.append(
          ImportEntry(id: id, name: name, count: count) {
            let tracks: [SpotifyTrack]
            do {
              tracks = try await pages("/playlists/\(id)/tracks?limit=100", key: "track")
            } catch {
              tracks = try await pages("/playlists/\(id)/items?limit=100", key: "track")
            }
            return SpotifyPlaylist(id: id, name: name, tracks: tracks, error: nil)
          })
      }
      next = root["next"] as? String
    }
    return list
  }
}
