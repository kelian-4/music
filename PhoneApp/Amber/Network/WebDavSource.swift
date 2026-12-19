import Foundation
import Observation
import Security

struct WebDavDestination: Hashable {}

struct WebDavAlbum: Identifiable, Hashable, Sendable {
  let id: String
  let name: String
  let artist: String
  let songs: [Song]
}

enum WebDavSource {
  static let sourceID = "webdav"
  private static let urlKey = "webdav.url"
  private static let userKey = "webdav.user"
  private static var keychain: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "app.amber.Amber.webdav",
      kSecAttrAccount as String: "password",
    ]
  }

  static var url: String { UserDefaults.standard.string(forKey: urlKey) ?? "" }
  static var username: String { UserDefaults.standard.string(forKey: userKey) ?? "" }
  static var isConfigured: Bool { !url.isEmpty }

  static var password: String {
    var request = keychain
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return "" }
    return String(decoding: data, as: UTF8.self)
  }

  static func save(url: String, username: String, password: String?) {
    UserDefaults.standard.set(url.trimmingCharacters(in: .whitespacesAndNewlines), forKey: urlKey)
    UserDefaults.standard.set(username, forKey: userKey)
    guard let password else { return }
    SecItemDelete(keychain as CFDictionary)
    guard !password.isEmpty else { return }
    var entry = keychain
    entry[kSecValueData as String] = Data(password.utf8)
    entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(entry as CFDictionary, nil)
  }

  static func forget() {
    UserDefaults.standard.removeObject(forKey: urlKey)
    UserDefaults.standard.removeObject(forKey: userKey)
    SecItemDelete(keychain as CFDictionary)
  }

  private static var authorization: [String: String] {
    let user = username
    let secret = password
    guard !user.isEmpty || !secret.isEmpty else { return [:] }
    let token = Data("\(user):\(secret)".utf8).base64EncodedString()
    return ["Authorization": "Basic " + token]
  }

  static func stream(_ key: SourceTrackKey) throws -> ResolvedStream {
    guard var url = URL(string: Self.url), url.host != nil else { throw AddonError.invalidAddress }
    for part in key.trackID.split(separator: "/") { url.appendPathComponent(String(part)) }
    return ResolvedStream(url: url, headers: authorization, bitrate: 0, mime: nil, contentLength: nil)
  }

  private struct Listing: Decodable {
    struct File: Decodable { let path: String; let size: Int64 }
    let files: [File]?
    let error: String?
  }

  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  static func fetch() async throws -> [Song] {
    let base = url
    let user = username
    let secret = password
    let json: String = await Task.detached(priority: .userInitiated) {
      guard let pointer = amber_webdav_list(base, user, secret) else { return "" }
      defer { amber_webdav_free(pointer) }
      return String(cString: pointer)
    }.value
    guard let listing = try? JSONDecoder().decode(Listing.self, from: Data(json.utf8)) else {
      throw Failure(message: "The server sent an unreadable answer.")
    }
    if let error = listing.error { throw Failure(message: error) }
    return (listing.files ?? []).map { song(path: $0.path) }
  }

  static func song(path: String) -> Song {
    let parts = path.split(separator: "/").map(String.init)
    let file = parts.last ?? path
    var title = (file as NSString).deletingPathExtension
    if let range = title.range(of: #"^\d{1,3}\s*[-._]?\s+"#, options: .regularExpression) {
      let rest = String(title[range.upperBound...])
      if !rest.isEmpty { title = rest }
    }
    let album = parts.count >= 2 ? parts[parts.count - 2] : nil
    let artist = parts.count >= 3 ? parts[parts.count - 3] : ""
    return Song(
      videoId: SourceTrackKey(sourceID: sourceID, trackID: path).rawValue,
      title: title, artist: artist, albumName: album)
  }

  static func group(_ songs: [Song]) -> [WebDavAlbum] {
    var order: [String] = []
    var buckets: [String: [Song]] = [:]
    for song in songs {
      let key = SourceTrackKey(song.videoId)?.trackID.split(separator: "/").dropLast().joined(separator: "/") ?? ""
      if buckets[key] == nil { order.append(key) }
      buckets[key, default: []].append(song)
    }
    return order.compactMap { key in
      guard let items = buckets[key]?.sorted(by: {
        $0.videoId.localizedStandardCompare($1.videoId) == .orderedAscending
      }) else { return nil }
      let name = key.split(separator: "/").last.map(String.init) ?? ""
      return WebDavAlbum(id: key, name: name, artist: items.first?.artist ?? "", songs: items)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }
}

@MainActor
@Observable
final class WebDavStore {
  static let shared = WebDavStore()
  enum State: Equatable { case notConfigured, loading, empty, loaded, failed(String) }
  private(set) var state: State = .notConfigured
  private(set) var albums: [WebDavAlbum] = []
  private(set) var trackCount = 0

  func load(force: Bool = false) async {
    guard WebDavSource.isConfigured else {
      state = .notConfigured
      albums = []
      trackCount = 0
      return
    }
    if !force {
      if case .loading = state { return }
      if case .loaded = state { return }
    }
    state = .loading
    do {
      let songs = try await WebDavSource.fetch()
      guard !Task.isCancelled else { return }
      albums = WebDavSource.group(songs)
      trackCount = songs.count
      state = songs.isEmpty ? .empty : .loaded
    } catch {
      guard !Task.isCancelled else { return }
      albums = []
      trackCount = 0
      state = .failed(error.localizedDescription)
    }
  }

  func save(url: String, username: String, password: String?) {
    WebDavSource.save(url: url, username: username, password: password)
    state = .notConfigured
  }

  func forget() {
    WebDavSource.forget()
    state = .notConfigured
    albums = []
    trackCount = 0
  }
}
