import Foundation

struct ArtistArtwork: Equatable, Sendable {
  let artistID: String
  let name: String
  let pageURL: URL
  let stillURL: URL?
  let logoURL: URL?
  let logoAspectRatio: Double?
  let videoURL: URL?
  let backgroundHex: String?
  var wideStillURL: URL? = nil
  var wideVideoURL: URL? = nil
}

struct ArtistArtworkIdentity: Hashable {
  let browseID: String
  let name: String
  let titles: Set<String>

  init(_ page: DetailPage) {
    browseID = page.browseId
    name = page.title
    titles = Set(page.songs.map(\.title))
  }
}

actor ArtistArtworkRepository {
  static let shared = ArtistArtworkRepository()
  typealias Request = @Sendable (URL) async throws -> Data
  private let request: Request
  private let country: String
  private struct Entry { let value: ArtistArtwork? }
  private var cache: [ArtistArtworkIdentity: Entry] = [:]
  private var pending: [ArtistArtworkIdentity: Task<ArtistArtwork?, Error>] = [:]

  init(country: String = Locale.current.region?.identifier.lowercased() ?? "us",
       request: @escaping Request = { url in
         let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
         guard let response = response as? HTTPURLResponse, 200..<300 ~= response.statusCode else {
           throw URLError(.badServerResponse)
         }
         return data
       }) {
    self.country = country.count == 2 ? country.lowercased() : "us"
    self.request = request
  }

  func artwork(for page: DetailPage) async -> ArtistArtwork? {
    guard page.kind == .artist, !page.songs.isEmpty else { return nil }
    let key = ArtistArtworkIdentity(page)
    if let cached = cache[key] { return cached.value }
    if let task = pending[key] { return try? await task.value }
    let country = country, request = request
    let task = Task { try await Self.lookup(page: page, country: country, request: request) }
    pending[key] = task
    defer { pending[key] = nil }
    do {
      let result = try await task.value
      if cache.count >= 64 { cache.removeAll() }
      cache[key] = Entry(value: result)
      return result
    } catch { return nil }
  }

  private static func lookup(page: DetailPage, country: String, request: Request) async throws -> ArtistArtwork? {
    var search = URLComponents(string: "https://itunes.apple.com/search")!
    search.queryItems = [URLQueryItem(name: "term", value: page.title),
      URLQueryItem(name: "entity", value: "musicArtist"), URLQueryItem(name: "country", value: country),
      URLQueryItem(name: "limit", value: "20")]
    guard let url = search.url else { return nil }
    let data = try await request(url)
    let object = try JSONSerialization.jsonObject(with: data)
    try Task.checkCancellation()
    let hits = JSON(object)["results"]?.array ?? []
    for hit in hits.filter({ identity($0["artistName"]?.string ?? "") == identity(page.title) }).prefix(3) {
      guard let idValue = hit["artistId"], case .number(let number) = idValue,
        number > 0, number.isFinite, number < Double(Int64.max),
        let link = hit["artistLinkUrl"]?.string, var components = URLComponents(string: link),
        components.scheme == "https", components.host == "music.apple.com" else { continue }
      let id = String(Int64(number))
      guard components.path.split(separator: "/").last.map(String.init) == id else { continue }
      components.query = nil
      guard let pageURL = components.url else { continue }
      let html = try await request(pageURL)
      try Task.checkCancellation()
      guard let text = String(data: html, encoding: .utf8) else { continue }
      if let artwork = parse(text, artistID: id, name: page.title, pageURL: pageURL,
        songTitles: page.songs.map(\.title)) { return artwork }
    }
    return nil
  }

  static func identity(_ value: String) -> String {
    value.precomposedStringWithCanonicalMapping
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func parse(_ html: String, artistID: String, name: String, pageURL: URL,
                    songTitles: [String]) -> ArtistArtwork? {
    guard let regex = try? NSRegularExpression(pattern: #"<script\b[^>]*>([\s\S]*?)</script>"#,
      options: .caseInsensitive) else { return nil }
    for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
      guard let range = Range(match.range(at: 1), in: html),
        let object = try? JSONSerialization.jsonObject(with: Data(html[range].utf8)) else { continue }
      let root = JSON(object)
      for sections in root.values(named: "sections").compactMap(\.array) {
        guard let header = sections.first(where: { $0["itemKind"]?.string == "artistDetailHeader" })?["items"]?.array?.first,
          header["id"]?.string == artistID, identity(header["title"]?.string ?? "") == identity(name) else { continue }
        let wanted = Set(songTitles.map { AppleCanvasSource.normalize(AppleCanvasSource.cleaned($0)) }.filter { !$0.isEmpty })
        let tracks = sections.flatMap { $0["items"]?.array ?? [] }.flatMap { $0["tracks"]?.array ?? [] }
        let credited = Set(tracks.compactMap { $0["title"]?.string }.map(AppleCanvasSource.normalize))
        guard !wanted.isEmpty, wanted.intersection(credited).count >= min(2, wanted.count) else { continue }
        let video = header["videoArtwork"]?["dictionary"]?["motionArtistSquare1x1"]
        let art = video?["previewFrame"] ?? header["artwork"]?["dictionary"]
        let wideVideos = header["wideVideoArtwork"]?["dictionary"]
        let wideVideo = wideVideos?["motionArtistFullscreen16x9"] ?? wideVideos?["motionArtistWide16x9"]
        let wideArt = wideVideo?["previewFrame"] ?? header["wideArtwork"]?["dictionary"]
        let logo = header["artistLogo"]?["dictionary"]
        var logoRatio: Double?
        if case .number(let width) = logo?["width"], case .number(let height) = logo?["height"],
          width > 0, height > 0 { logoRatio = width / height }
        return ArtistArtwork(artistID: artistID, name: name, pageURL: pageURL,
          stillURL: imageURL(art, width: 1200, height: 1200),
          logoURL: imageURL(logo, width: 1200, height: Int(1200 / max(0.1, logoRatio ?? 3))),
          logoAspectRatio: logoRatio, videoURL: assetURL(video?["video"]?.string, suffix: "itunes.apple.com"),
          backgroundHex: art?["bgColor"]?.string,
          wideStillURL: imageURL(wideArt, width: 1600, height: 900),
          wideVideoURL: assetURL(wideVideo?["video"]?.string, suffix: "itunes.apple.com"))
      }
    }
    return nil
  }

  private static func imageURL(_ value: JSON?, width: Int, height: Int) -> URL? {
    guard let template = value?["url"]?.string else { return nil }
    let rendered = template.replacingOccurrences(of: "{w}", with: String(width))
      .replacingOccurrences(of: "{h}", with: String(height)).replacingOccurrences(of: "{c}", with: "bb")
      .replacingOccurrences(of: "{f}", with: "png")
    return assetURL(rendered, suffix: "mzstatic.com")
  }
  private static func assetURL(_ text: String?, suffix: String) -> URL? {
    guard let text, let url = URL(string: text), url.scheme == "https", let host = url.host,
      host == suffix || host.hasSuffix("." + suffix) else { return nil }
    return url
  }
}
