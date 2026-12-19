import Foundation
import OSLog

actor AppleCanvasSource {
  static let shared = AppleCanvasSource()
  private let base = "https://amp-api.music.apple.com/v1/catalog"
  private let agent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
  private let log = Logger(subsystem: "app.amber.Amber", category: "Canvas")
  private var cachedToken: String?
  private var expires = Date.distantPast
  private var retryAfter = Date.distantPast
  private var rejected = Set<String>()
  private var storefront: String {
    let country = Locale.current.region?.identifier.lowercased() ?? "us"
    return country.count == 2 ? country : "us"
  }

  func canvas(for song: Song) async -> CanvasArtwork? {
    guard let bearer = await token(), !Task.isCancelled else { return nil }
    let title = Self.cleaned(song.title)
    let artist = Self.cleaned(song.artist)
    let recording = title.localizedCaseInsensitiveContains(artist) ? title : artist + " " + title
    var term = recording
    if let album = song.albumName, !album.isEmpty, !title.localizedCaseInsensitiveContains(album) {
      term += " " + album
    }
    if let artwork = await searchCanvas(for: song, title: title, artist: artist, term: term, bearer: bearer) {
      return artwork
    }
    guard term != recording, !Task.isCancelled else { return nil }
    return await searchCanvas(for: song, title: title, artist: artist, term: recording, bearer: bearer)
  }

  private func searchCanvas(for song: Song, title: String, artist: String, term: String,
    bearer: String) async -> CanvasArtwork? {
    let endpoint = url(
      "/search",
      query: [
        "term": term, "types": "songs", "limit": "10", "extend": "editorialVideo",
        "include": "albums",
      ])
    guard let data = await get(endpoint, bearer: bearer),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let results = root["results"] as? [String: Any],
      let songs = results["songs"] as? [String: Any],
      let hits = songs["data"] as? [[String: Any]]
    else { return nil }
    let ranked = hits.compactMap { hit -> (Int, [String: Any])? in
      guard let score = Self.score(hit, title: title, artist: artist, album: song.albumName) else {
        return nil
      }
      return (score, hit)
    }.sorted { $0.0 > $1.0 }
    for (score, hit) in ranked {
      guard !Task.isCancelled, score >= 12 else { break }
      guard let attributes = hit["attributes"] as? [String: Any] else { continue }
      if let video = attributes["editorialVideo"] as? [String: Any],
        let artwork = Self.motion(
          video, title: attributes["name"] as? String,
          artist: attributes["artistName"] as? String, album: attributes["albumName"] as? String),
        artwork.matches(song)
      {
        log.info("Apple Music: inline motion artwork selected")
        return artwork
      }
      guard CanvasArtwork.recordingMatches(title: attributes["name"] as? String,
        artist: attributes["artistName"] as? String, album: attributes["albumName"] as? String,
        song: song) else { continue }
      guard let albumID = Self.albumID(hit),
        let data = await get(
          url("/albums/" + albumID, query: ["extend": "editorialVideo"]), bearer: bearer),
        let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let album = (root["data"] as? [[String: Any]])?.first,
        let albumAttributes = album["attributes"] as? [String: Any],
        !Self.isCompilation(albumAttributes["name"] as? String ?? ""),
        let video = albumAttributes["editorialVideo"] as? [String: Any],
        var artwork = Self.motion(
          video, title: attributes["name"] as? String,
          artist: (attributes["artistName"] ?? albumAttributes["artistName"]) as? String,
          album: albumAttributes["name"] as? String),
        artwork.matches(song)
      else { continue }
      artwork.isAlbumArtwork = true
      log.info("Apple Music: album motion artwork selected")
      return artwork
    }
    log.debug("Apple Music: no matching motion artwork")
    return nil
  }

  private func url(_ path: String, query: [String: String]) -> URL {
    var parts = URLComponents(string: base + "/" + storefront + path)!
    parts.queryItems = query.sorted { $0.key < $1.key }.map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    return parts.url!
  }
  private func get(_ url: URL, bearer: String? = nil) async -> Data? {
    var request = URLRequest(url: url, timeoutInterval: 10)
    request.setValue(agent, forHTTPHeaderField: "User-Agent")
    if let bearer {
      request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
      request.setValue("https://music.apple.com", forHTTPHeaderField: "Origin")
      request.setValue("https://music.apple.com/", forHTTPHeaderField: "Referer")
    }
    guard !Task.isCancelled,
      let (data, response) = try? await URLSession.shared.data(for: request),
      let response = response as? HTTPURLResponse
    else { return nil }
    if response.statusCode == 401, let bearer {
      rejected.insert(bearer)
      if cachedToken == bearer {
        cachedToken = nil
        expires = .distantPast
      }
      log.notice("Apple Music: catalog credential rejected; next lookup will refresh")
    }
    return 200..<300 ~= response.statusCode ? data : nil
  }
  private func token() async -> String? {
    if let cachedToken, expires.timeIntervalSinceNow > 60 { return cachedToken }
    guard retryAfter < Date(),
      let data = await get(URL(string: "https://music.apple.com/us/browse")!),
      let html = String(data: data, encoding: .utf8)
    else { return nil }
    let scripts = Self.matches(#"/assets/index(?:-legacy)?[~-][A-Za-z0-9_-]+\.js"#, in: html)
    for path in scripts {
      guard let data = await get(URL(string: "https://music.apple.com" + path)!),
        let script = String(data: data, encoding: .utf8)
      else { continue }
      let candidates = Self.matches(
        #"ey[A-Za-z0-9_-]+\.ey[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#, in: script
      )
      .filter { !rejected.contains($0) }.compactMap { token -> (String, Date, Bool)? in
        let parts = token.split(separator: ".")
        guard parts.count == 3, let payload = Self.decodeJWT(String(parts[1])),
          let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
          let exp = object["exp"] as? Double, Date(timeIntervalSince1970: exp) > Date()
        else { return nil }
        let header =
          Self.decodeJWT(String(parts[0])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let body = String(data: payload, encoding: .utf8) ?? ""
        return (
          token, Date(timeIntervalSince1970: exp),
          header.contains("WebPlayKid") || body.contains("AMPWebPlay")
        )
      }
      if let chosen = candidates.first(where: { $0.2 }) ?? candidates.first {
        cachedToken = chosen.0
        expires = chosen.1
        return chosen.0
      }
    }
    retryAfter = Date().addingTimeInterval(1800)
    return nil
  }
  private static func decodeJWT(_ value: String) -> Data? {
    let base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
      of: "_", with: "/")
    return Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
  }
  private static func matches(_ pattern: String, in text: String) -> [String] {
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
    var seen = Set<String>()
    return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
      guard let range = Range($0.range, in: text) else { return nil }
      let value = String(text[range])
      return seen.insert(value).inserted ? value : nil
    }
  }
  static func motion(
    _ video: [String: Any], title: String? = nil, artist: String? = nil, album: String? = nil
  ) -> CanvasArtwork? {
    func link(_ key: String) -> URL? {
      guard let asset = video[key] as? [String: Any] else { return nil }
      return ["video", "videoUrl", "hlsUrl", "url"].compactMap { asset[$0] as? String }.first(
        where: { !$0.isEmpty }).flatMap(URL.init(string:))
    }
    let square = link("motionDetailSquare") ?? link("motionSquareVideo1x1")
    let raw = link("motionDetailRaw")
    let tall = link("motionDetailTall") ?? link("motionTallVideo3x4")
    guard let primary = square ?? raw ?? tall else { return nil }
    return CanvasArtwork(
      url: primary, fallbackURL: [square, raw, tall].compactMap { $0 }.first { $0 != primary },
      portraitURL: tall ?? raw, title: title, artist: artist, album: album)
  }
  private static func albumID(_ song: [String: Any]) -> String? {
    if let relationships = song["relationships"] as? [String: Any],
      let albums = relationships["albums"] as? [String: Any],
      let id = (albums["data"] as? [[String: Any]])?.first?["id"] as? String
    {
      return id.hasPrefix("pl.") ? nil : id
    }
    guard let attributes = song["attributes"] as? [String: Any],
      let value = attributes["url"] as? String,
      let url = URL(string: value), value.contains("/album/"),
      url.lastPathComponent.allSatisfy(\.isNumber)
    else { return nil }
    return url.lastPathComponent
  }
  static func score(_ song: [String: Any], title: String, artist: String, album: String?) -> Int? {
    guard let attributes = song["attributes"] as? [String: Any] else { return nil }
    let name = attributes["name"] as? String ?? ""
    let credit = attributes["artistName"] as? String ?? ""
    let hitAlbum = attributes["albumName"] as? String ?? ""
    guard !isCompilation(name), !isCompilation(hitAlbum) else { return nil }
    let wanted = artists(artist)
    let credited = artists(credit)
    guard !wanted.isEmpty, !credited.isEmpty, wanted.allSatisfy({ credited.contains($0) }) else {
      return nil
    }
    let want = normalize(title)
    let hit = normalize(name)
    var score = 10 + (want == hit ? 15 : hit.contains(want) || want.contains(hit) ? 7 : -10)
    if let album, !album.isEmpty, !hitAlbum.isEmpty {
      let wanted = normalize(album)
      let got = normalize(hitAlbum)
      score += sameReleaseName(hitAlbum, album) ? 20 : got.contains(wanted) || wanted.contains(got) ? 10 : 0
    }
    for word in ["deluxe", "expanded", "remastered", "remix", "version", "edit", "mix", "bonus"] {
      let desired = title.localizedCaseInsensitiveContains(word)
      let found = name.localizedCaseInsensitiveContains(word)
      score += desired && found ? 5 : found ? -3 : 0
    }
    return score
  }
  private static func isCompilation(_ title: String) -> Bool {
    [
      "playlist", "set list", "essentials", "dj mix", "mixed", "apple music", "today's hits",
      "session",
    ].contains { title.lowercased().contains($0) }
  }
  static func sameReleaseName(_ lhs: String, _ rhs: String) -> Bool {
    let a = normalize(lhs)
    let b = normalize(rhs)
    if a == b { return true }
    let typeSuffix = #"\s+\p{Pd}\s+(?:single|ep)\s*$"#
    func withoutType(_ name: String) -> String {
      normalize(name.replacingOccurrences(of: typeSuffix, with: "", options: [.regularExpression, .caseInsensitive]))
    }
    return (!a.isEmpty && withoutType(rhs) == a) || (!b.isEmpty && withoutType(lhs) == b)
  }

  static func normalize(_ text: String) -> String {
    text.folding(
      options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")
    )
    .lowercased().replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(
      in: .whitespaces)
  }
  static func artists(_ text: String) -> [String] {
    let separated = text.replacingOccurrences(
      of: #"(?:\s*,\s*|\s*&\s*|\s+×\s+|\s+x\s+|\bfeat\.?\b|\bft\.?\b|\bfeaturing\b|\bwith\b)"#,
      with: "|", options: [.regularExpression, .caseInsensitive])
    return separated.components(separatedBy: "|").map(normalize).filter { !$0.isEmpty }
  }
  static func cleaned(_ value: String) -> String {
    value.replacingOccurrences(
      of:
        #"\((?:from|official|lyrical|video|audio)[^)]*\)|\[[^]]*]|\b(?:official (?:video|audio|music video)|lyrical|full song|4k video)\b"#,
      with: " ", options: [.regularExpression, .caseInsensitive]
    )
    .components(separatedBy: " | ").first?.replacingOccurrences(
      of: "\\s+", with: " ", options: .regularExpression
    )
    .trimmingCharacters(in: .whitespacesAndNewlines) ?? value
  }
}
