import Foundation

struct ImportEntry: Identifiable, Sendable {
  let id: String
  let name: String
  let count: Int
  let load: @Sendable () async throws -> SpotifyPlaylist
}

private let browserAgent =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

enum SpotifyAccount {
  static let service = "app.amber.import"
  static let key = "spotify.sp_dc"
  static var cookie: String { SecretStore.read(service: service, account: key) ?? "" }
  static var signedIn: Bool { !cookie.isEmpty }
  static func store(_ value: String?) { SecretStore.write(value, service: service, account: key) }

  private static func call(_ request: [String: Any]) async throws -> Data {
    guard let body = try? JSONSerialization.data(withJSONObject: request),
      let text = String(data: body, encoding: .utf8)
    else { throw SpotifyImport.Failure(message: "That playlist could not be read.") }
    let data = await Task.detached(priority: .userInitiated) { () -> Data in
      guard let pointer = text.withCString({ amber_spotify_account($0) }) else { return Data() }
      defer { amber_spotify_free(pointer) }
      return Data(String(cString: pointer).utf8)
    }.value
    if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let message = root["error"] as? String {
      throw SpotifyImport.Failure(message: message)
    }
    return data
  }

  static func canvas(title: String, artist: String) async -> URL? {
    let cookie = Self.cookie
    guard !cookie.isEmpty,
      let data = try? await call(["cookie": cookie, "action": "canvas", "title": title, "artist": artist]),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let value = root["url"] as? String
    else { return nil }
    return URL(string: value)
  }

  private static func fetch(_ cookie: String, action: String, id: String? = nil) async throws -> SpotifyPlaylist {
    var request: [String: Any] = ["cookie": cookie, "action": action]
    if let id { request["id"] = id }
    let data = try await call(request)
    guard let value = try? JSONDecoder().decode(SpotifyPlaylist.self, from: data) else {
      throw SpotifyImport.Failure(message: "That playlist could not be read.")
    }
    return value
  }

  static func entries() async throws -> [ImportEntry] {
    let cookie = self.cookie
    struct Item: Decodable { let id: String; let name: String; let count: Int }
    struct Reply: Decodable { let playlists: [Item] }
    let data = try await call(["cookie": cookie, "action": "playlists"])
    guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else {
      throw SpotifyImport.Failure(message: "That playlist could not be read.")
    }
    var list = [
      ImportEntry(id: "liked", name: String(localized: "Liked Songs"), count: 0) {
        try await fetch(cookie, action: "liked")
      }
    ]
    for item in reply.playlists {
      let id = item.id
      list.append(ImportEntry(id: id, name: item.name, count: item.count) {
        try await fetch(cookie, action: "playlist", id: id)
      })
    }
    return list
  }
}

enum AppleMusicAccount {
  static let key = "applemusic.media-user-token"
  static var token: String { SecretStore.read(service: SpotifyAccount.service, account: key) ?? "" }
  static var signedIn: Bool { !token.isEmpty }
  static func store(_ value: String?) { SecretStore.write(value, service: SpotifyAccount.service, account: key) }

  private static let base = "https://amp-api.music.apple.com"

  private static func get(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
    var request = URLRequest(url: url)
    request.timeoutInterval = 30
    request.setValue(browserAgent, forHTTPHeaderField: "User-Agent")
    for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    if status == 401 || status == 403 {
      throw SpotifyImport.Failure(message: "Apple Music refused the session. Sign in again.")
    }
    guard (200..<300).contains(status) else {
      throw SpotifyImport.Failure(message: "Apple Music answered \(status).")
    }
    return data
  }

  static func developerToken() async throws -> String {
    let pattern = try NSRegularExpression(pattern: "eyJ[A-Za-z0-9_\\-]+\\.eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+")
    let scripts = try NSRegularExpression(pattern: "(?:src|href)=\"((?:https://music\\.apple\\.com)?/[^\"]+\\.js)\"")
    guard let home = URL(string: "https://music.apple.com/us/browse") else { throw URLError(.badURL) }
    let html = String(decoding: try await get(home), as: UTF8.self)
    let whole = NSRange(html.startIndex..., in: html)
    var fallback: String?
    var seen = Set<String>()
    for match in scripts.matches(in: html, range: whole) {
      guard let range = Range(match.range(at: 1), in: html) else { continue }
      let path = String(html[range])
      guard seen.insert(path).inserted, seen.count <= 12,
        let url = URL(string: path.hasPrefix("http") ? path : "https://music.apple.com" + path),
        let data = try? await get(url)
      else { continue }
      let source = String(decoding: data, as: UTF8.self)
      for found in pattern.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
        guard let tokenRange = Range(found.range, in: source) else { continue }
        let token = String(source[tokenRange])
        if issuer(token) == "AMPWebPlay" { return token }
        if fallback == nil { fallback = token }
      }
    }
    if let fallback { return fallback }
    throw SpotifyImport.Failure(message: "Apple Music could not be reached.")
  }

  private static func issuer(_ token: String) -> String? {
    let parts = token.split(separator: ".")
    guard parts.count == 3 else { return nil }
    var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while body.count % 4 != 0 { body += "=" }
    guard let data = Data(base64Encoded: body),
      let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return claims["iss"] as? String
  }

  private static func headers(_ developer: String, _ user: String) -> [String: String] {
    [
      "Authorization": "Bearer " + developer,
      "media-user-token": user,
      "Origin": "https://music.apple.com",
      "Referer": "https://music.apple.com/",
      "Accept": "application/json",
    ]
  }

  private static func pages(_ path: String, _ developer: String, _ user: String) async throws -> [[String: Any]] {
    var items: [[String: Any]] = []
    var next: String? = path
    var count = 0
    while let current = next, count < 400, let url = URL(string: base + current) {
      count += 1
      let data = try await get(url, headers: headers(developer, user))
      guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { break }
      items += (root["data"] as? [[String: Any]]) ?? []
      next = root["next"] as? String
    }
    return items
  }

  private static func tracks(_ items: [[String: Any]]) -> [SpotifyTrack] {
    items.compactMap { item in
      guard let attributes = item["attributes"] as? [String: Any], let name = attributes["name"] as? String,
        !name.isEmpty
      else { return nil }
      let duration = (attributes["durationInMillis"] as? NSNumber)?.int64Value ?? 0
      return SpotifyTrack(
        title: name, artists: attributes["artistName"] as? String ?? "", durationMs: duration,
        album: attributes["albumName"] as? String)
    }
  }

  static func entries() async throws -> [ImportEntry] {
    let user = token
    let developer = try await developerToken()
    let playlists = try await pages("/v1/me/library/playlists?limit=100", developer, user)
    var list = [
      ImportEntry(id: "library", name: String(localized: "Library Songs"), count: 0) {
        let items = try await pages("/v1/me/library/songs?limit=100", developer, user)
        return SpotifyPlaylist(id: "library", name: String(localized: "Library Songs"), tracks: tracks(items), error: nil)
      }
    ]
    for playlist in playlists {
      guard let id = playlist["id"] as? String,
        let name = (playlist["attributes"] as? [String: Any])?["name"] as? String
      else { continue }
      list.append(ImportEntry(id: id, name: name, count: 0) {
        let items = try await pages("/v1/me/library/playlists/\(id)/tracks?limit=100", developer, user)
        return SpotifyPlaylist(id: id, name: name, tracks: tracks(items), error: nil)
      })
    }
    return list
  }
}

enum LibraryFileImport {
  private static func norm(_ value: String) -> String { value.lowercased().filter { $0.isLetter || $0.isNumber } }

  private static func normalized(_ dictionary: [String: Any]) -> [String: Any] {
    Dictionary(dictionary.map { (norm($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
  }

  private static func text(_ value: Any?) -> String? {
    if let string = value as? String {
      let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.isEmpty ? nil : trimmed
    }
    if let dictionary = value as? [String: Any] { return text(normalized(dictionary)["name"]) }
    if let array = value as? [Any] {
      let parts = array.compactMap { text($0) }
      return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
    return nil
  }

  private static func number(_ value: Any?) -> Double? {
    if let number = value as? NSNumber { return number.doubleValue }
    if let string = value as? String { return Double(string.trimmingCharacters(in: .whitespaces)) }
    return nil
  }

  static func parseTrack(_ node: Any) -> SpotifyTrack? {
    guard let dictionary = node as? [String: Any] else { return nil }
    var fields = normalized(dictionary)
    if let inner = fields["track"] as? [String: Any] ?? fields["item"] as? [String: Any] {
      fields = normalized(inner)
    } else if let attributes = fields["attributes"] as? [String: Any] {
      fields = normalized(attributes)
    }
    let artist =
      text(fields["artistname"]) ?? text(fields["artist"]) ?? text(fields["artists"]) ?? text(fields["artistnames"])
      ?? text(fields["albumartist"])
    var title = text(fields["trackname"]) ?? text(fields["songname"]) ?? text(fields["title"])
    if title == nil, let track = fields["track"] as? String { title = text(track) }
    if title == nil, artist != nil { title = text(fields["name"]) }
    guard let title else { return nil }
    var duration =
      number(fields["durationms"]) ?? number(fields["durationinmillis"]) ?? number(fields["trackduration"])
      ?? number(fields["duration"]) ?? 0
    if duration > 0, duration < 10_000 { duration *= 1000 }
    return SpotifyTrack(
      title: title, artists: artist ?? "", durationMs: Int64(duration),
      album: text(fields["albumname"]) ?? text(fields["album"]))
  }

  private static func trackList(_ array: [Any]) -> [SpotifyTrack] { array.compactMap(parseTrack) }

  private static func collections(_ node: Any, fallback: String) -> [(String, [SpotifyTrack])] {
    if let dictionary = node as? [String: Any] {
      let fields = normalized(dictionary)
      if let name = fields["name"] as? String {
        for key in ["items", "tracks", "songs"] {
          if let array = fields[key] as? [Any] {
            let tracks = trackList(array)
            if !tracks.isEmpty { return [(name, tracks)] }
          }
        }
      }
      return dictionary.values.flatMap { collections($0, fallback: fallback) }
    }
    if let array = node as? [Any] {
      let tracks = trackList(array)
      if !tracks.isEmpty, tracks.count * 2 >= array.count { return [(fallback, tracks)] }
      return array.flatMap { collections($0, fallback: fallback) }
    }
    return []
  }

  private static func rows(_ text: String) -> [[String]] {
    var result: [[String]] = []
    var row: [String] = []
    var field = ""
    var quoted = false
    var characters = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))
    if characters.first == "\u{FEFF}" { characters.removeFirst() }
    let firstLine = characters.prefix { $0 != "\n" }
    let delimiter: Character = [",", ";", "\t"].max { left, right in
      firstLine.filter { $0 == left }.count < firstLine.filter { $0 == right }.count
    } ?? ","
    var index = 0
    while index < characters.count {
      let character = characters[index]
      if quoted {
        if character == "\"" {
          if index + 1 < characters.count, characters[index + 1] == "\"" {
            field.append("\"")
            index += 1
          } else {
            quoted = false
          }
        } else {
          field.append(character)
        }
      } else if character == "\"" {
        quoted = true
      } else if character == delimiter {
        row.append(field)
        field = ""
      } else if character == "\n" {
        row.append(field)
        field = ""
        if !row.allSatisfy(\.isEmpty) { result.append(row) }
        row = []
      } else {
        field.append(character)
      }
      index += 1
    }
    row.append(field)
    if !row.allSatisfy(\.isEmpty) { result.append(row) }
    return result
  }

  private static func csv(_ content: String, fallback: String) -> [(String, [SpotifyTrack])] {
    let table = rows(content)
    guard let header = table.first else { return [] }
    let keys = header.map(norm)
    var groups: [String: [SpotifyTrack]] = [:]
    var order: [String] = []
    for row in table.dropFirst() {
      var dictionary: [String: Any] = [:]
      for (column, value) in row.enumerated() where column < keys.count { dictionary[keys[column]] = value }
      guard let track = parseTrack(dictionary) else { continue }
      let group =
        ["playlistname", "playlist", "containertitle", "playlisttitle"].lazy
        .compactMap { text(dictionary[$0]) }.first ?? fallback
      if groups[group] == nil { order.append(group) }
      groups[group, default: []].append(track)
    }
    return order.map { ($0, groups[$0] ?? []) }
  }

  static func parse(data: Data, fileName: String) -> [(String, [SpotifyTrack])] {
    let base = (fileName as NSString).deletingPathExtension
    let fallback = base.lowercased().contains("library") ? String(localized: "Liked Songs") : base
    if fileName.lowercased().hasSuffix(".csv") || fileName.lowercased().hasSuffix(".txt") {
      return csv(String(decoding: data, as: UTF8.self), fallback: fallback)
    }
    guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
    return collections(json, fallback: fallback)
  }

  static func entries(from urls: [URL]) throws -> [ImportEntry] {
    var found: [(String, [SpotifyTrack])] = []
    for url in urls {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let data = try Data(contentsOf: url)
      found += parse(data: data, fileName: url.lastPathComponent)
    }
    var seen: [String: Int] = [:]
    var list: [ImportEntry] = []
    for (name, tracks) in found where !tracks.isEmpty {
      seen[name, default: 0] += 1
      let unique = seen[name] == 1 ? name : "\(name) (\(seen[name] ?? 1))"
      let id = "file-\(list.count)"
      list.append(ImportEntry(id: id, name: unique, count: tracks.count) {
        SpotifyPlaylist(id: id, name: unique, tracks: tracks, error: nil)
      })
    }
    guard !list.isEmpty else { throw SpotifyImport.Failure(message: "No tracks were found in that file.") }
    return list
  }
}
