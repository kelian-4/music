import Foundation
import OSLog

struct SourceTrackKey: Equatable, Sendable {
  let sourceID: String
  let trackID: String
  var rawValue: String { "src:" + sourceID + "::" + trackID }
  init(sourceID: String, trackID: String) {
    self.sourceID = sourceID
    self.trackID = trackID
  }
  init?(_ raw: String) {
    guard raw.hasPrefix("src:"), let cut = raw.dropFirst(4).range(of: "::"),
      cut.lowerBound > raw.index(raw.startIndex, offsetBy: 4)
    else { return nil }
    sourceID = String(raw[raw.index(raw.startIndex, offsetBy: 4)..<cut.lowerBound])
    trackID = String(raw[cut.upperBound...])
  }
}

enum AddonError: Error, LocalizedError, Equatable {
  case invalidAddress, invalidManifest, invalidResponse, notFound
  case unavailable(Int)
  case rejected(Int)
  case rateLimited, transport
  case unsupported(String)
  var errorDescription: String? {
    switch self {
    case .invalidAddress: "Enter a valid HTTP or HTTPS source address."
    case .invalidManifest: "That address did not return a searchable audio source."
    case .invalidResponse: "The source returned an unreadable response."
    case .notFound: "This source does not have that recording."
    case .unavailable(let status): "The source is temporarily unavailable (HTTP \(status))."
    case .rejected(let status):
      "The source refused the request (HTTP \(status)). Check its address and access token."
    case .rateLimited:
      "This source is asking for too many requests to be delayed. Try again shortly."
    case .transport: "The source could not be reached."
    case .unsupported(let reason): reason
    }
  }
}

struct AddonManifest: Sendable {
  struct Setting: Sendable {
    let key: String
    let value: String?
    let options: [String]
  }
  let id: String
  let name: String
  let resources: [String]
  let settings: [Setting]
  let allowDownloads: Bool
  let checkValidLossless: Bool
  init(_ json: JSON) throws {
    guard let id = json["id"]?.string, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw AddonError.invalidManifest }
    self.id = id
    name = json["name"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? id
    resources = json["resources"]?.array?.compactMap(\.string) ?? []
    guard
      resources.isEmpty
        || resources.contains(where: { $0.caseInsensitiveCompare("search") == .orderedSame })
    else { throw AddonError.invalidManifest }
    settings = (json["settings"]?.array ?? []).compactMap { item in
      guard let key = item["key"]?.string, !key.isEmpty else { return nil }
      return Setting(
        key: key, value: Self.queryValue(item["default"]),
        options: (item["options"]?.array ?? []).compactMap { Self.queryValue($0["value"]) })
    }
    allowDownloads = Self.flag(json["allowDownloads"]) ?? true
    checkValidLossless = Self.flag(json["checkValidLossless"]) ?? false
  }
  static func queryValue(_ json: JSON?) -> String? {
    switch json {
    case .string(let value): value
    case .bool(let value): String(value)
    case .number(let value):
      value.isFinite
        ? (value.rounded() == value && abs(value) < Double(Int64.max)
          ? String(Int64(value)) : String(value)) : nil
    default: nil
    }
  }
  static func flag(_ json: JSON?) -> Bool? {
    guard let value = queryValue(json)?.lowercased() else { return nil }
    if ["true", "1"].contains(value) { return true }
    if ["false", "0"].contains(value) { return false }
    return nil
  }
  func parameters(tier: String, atmos: Bool) -> [String: String] {
    var result: [String: String] = [:]
    for setting in settings { if let value = setting.value { result[setting.key] = value } }
    if !tier.isEmpty {
      let options = settings.first { $0.key == "quality" }?.options ?? []
      result["quality"] = Self.matchTier(tier, options: options) ?? tier
    }
    if atmos && result["atmos"] == nil { result["atmos"] = "auto" }
    return result
  }
  static func matchTier(_ tier: String, options: [String]) -> String? {
    guard !options.isEmpty else { return nil }
    if let exact = options.first(where: { $0.caseInsensitiveCompare(tier) == .orderedSame }) {
      return exact
    }
    let words: [String]
    switch tier.uppercased() {
    case "LOSSLESS": words = ["lossless", "flac", "hifi", "hi-res", "hires", "max", "best"]
    case "LOW": words = ["low", "96", "128", "min"]
    default: words = ["high", "320", "normal", "standard"]
    }
    return options.first { option in words.contains { option.lowercased().contains($0) } }
      ?? options.first
  }
}

struct AddonTrack: Sendable {
  let id: String
  let title: String
  let artist: String
  let album: String?
  let duration: Double?
  let artwork: URL?
  let streamURL: URL?
  let format: String
  init?(_ json: JSON) {
    guard let id = json["id"]?.string, !id.isEmpty, let title = json["title"]?.string,
      !title.isEmpty
    else { return nil }
    self.id = id
    self.title = title
    artist = json["artist"]?.string ?? ""
    album = json["album"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    if case .number(let seconds) = json["duration"], seconds.isFinite, seconds > 0 {
      duration = seconds
    } else {
      duration = nil
    }
    let rawArtwork =
      json["artworkURL"]?.string.flatMap { $0.isEmpty ? nil : $0 }
      ?? json["albumArtworkURL"]?.string
    artwork = rawArtwork.flatMap(URL.init(string:))
    streamURL = json["streamURL"]?.string.flatMap(URL.init(string:))
    format = json["format"]?.string ?? ""
  }
  func song(sourceID: String) -> Song {
    let seconds = duration.flatMap { $0 < Double(Int.max) ? Int($0) : nil }
    return Song(
      videoId: SourceTrackKey(sourceID: sourceID, trackID: id).rawValue, title: title,
      artist: artist,
      thumbnailURL: artwork,
      durationText: seconds.map { "\($0 / 60):" + String(format: "%02d", $0 % 60) },
      albumName: album)
  }
}

struct AddonStream: Sendable {
  let url: URL
  let mime: String?
  let bitrate: Int
  let transport: String?
  func resolved() throws -> ResolvedStream {
    guard transport != "dash" else {
      throw AddonError.unsupported("This source returned a DASH manifest. DASH addon playback is not available on iOS yet.")
    }
    return ResolvedStream(url: url, headers: [:], bitrate: bitrate, mime: mime, contentLength: nil)
  }
  init(_ json: JSON) throws {
    let encrypted = AddonManifest.queryValue(json["encrypted"])?.lowercased() ?? ""
    guard encrypted.isEmpty || ["false", "none"].contains(encrypted) else {
      throw AddonError.unsupported("This source returned encrypted audio, which was not requested.")
    }
    guard let raw = json["url"]?.string, let url = URL(string: raw),
      ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil,
      !raw.contains("https://https://"), !raw.contains("http://http://")
    else { throw AddonError.notFound }
    self.url = url
    let format = json["format"]?.string ?? ""
    let declaredTransport = json["manifest"]?.string ?? json["mediaType"]?.string ?? format
    let lower = declaredTransport.lowercased()
    transport =
      ["hls", "m3u8"].contains(lower) || url.pathExtension.lowercased() == "m3u8"
      ? "hls"
      : (["dash", "mpd"].contains(lower) || url.pathExtension.lowercased() == "mpd" ? "dash" : nil)
    let codec = json["codec"]?.string ?? json["fileCodec"]?.string ?? format
    mime = json["mimeType"]?.string ?? Self.mime(codec: codec, transport: transport, url: url)
    if case .number(let value) = json["bitrate"], value.isFinite, value > 0, value < Double(Int.max)
    {
      bitrate = Int(value)
    } else {
      bitrate = 0
    }
  }
  private static func mime(codec: String, transport: String?, url: URL) -> String? {
    if transport == "hls" { return "application/vnd.apple.mpegurl" }
    if transport == "dash" { return "application/dash+xml" }
    let format = codec.isEmpty ? url.pathExtension.lowercased() : codec.lowercased()
    if format.contains("flac") { return "audio/flac" }
    if ["mp3", "mpeg"].contains(format) { return "audio/mpeg" }
    if ["aac", "m4a", "mp4", "alac"].contains(format) { return "audio/mp4" }
    if ["wav", "pcm"].contains(format) { return "audio/wav" }
    if ["opus", "ogg"].contains(format) { return "audio/ogg" }
    return nil
  }
}


actor AddonSourceClient {
  let baseURL: URL
  private let send: @Sendable (URLRequest) async throws -> (Data, URLResponse)
  private let sleep: @Sendable (Duration) async throws -> Void
  private let log = Logger(subsystem: "app.amber.Amber", category: "Audio sources")
  private var cached: [String: (value: JSON, expires: ContinuousClock.Instant)] = [:]
  private struct PendingDocument {
    let id = UUID()
    let task: Task<JSON, Error>
    var readers: Set<UUID>
  }
  private var pending: [String: PendingDocument] = [:]
  private var generation = 0
  private var quietUntil = ContinuousClock.now
  private static let session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.timeoutIntervalForResource = 20
    return URLSession(configuration: config)
  }()
  init(
    baseURL: String,
    send: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await AddonSourceClient.session.data(for: $0)
    },
    sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
  ) throws {
    self.baseURL = try Self.normalizedURL(baseURL)
    self.send = send
    self.sleep = sleep
  }
  static func normalizedURL(_ raw: String) throws -> URL {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    while text.hasSuffix("/") { text.removeLast() }
    guard var parts = URLComponents(string: text),
      ["http", "https"].contains(parts.scheme?.lowercased() ?? ""), parts.host?.isEmpty == false
    else { throw AddonError.invalidAddress }
    if parts.percentEncodedPath.lowercased().hasSuffix(".json"), let slash = parts.percentEncodedPath.lastIndex(of: "/") {
      parts.percentEncodedPath = String(parts.percentEncodedPath[..<slash])
    }
    while parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath.removeLast() }
    parts.scheme = parts.scheme?.lowercased()
    parts.host = parts.host?.lowercased()
    if (parts.scheme == "https" && parts.port == 443) || (parts.scheme == "http" && parts.port == 80) { parts.port = nil }
    parts.fragment = nil
    guard let url = parts.url else { throw AddonError.invalidAddress }
    return url
  }
  static func endpoint(_ base: URL, segments: [String], parameters: [String: String] = [:]) throws
    -> URL
  {
    guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
      throw AddonError.invalidAddress
    }
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    parts.percentEncodedPath += segments.map {
      "/" + ($0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
    }.joined()
    let query =
      (parts.queryItems ?? [])
      + parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    if !query.isEmpty { parts.queryItems = query }
    guard let url = parts.url else { throw AddonError.invalidAddress }
    return url
  }
  func manifest() async throws -> AddonManifest {
    let url = try Self.endpoint(baseURL, segments: ["manifest.json"])
    return try AddonManifest(await document(url, ttl: .seconds(600)))
  }
  func search(_ query: String, tier: String = "LOSSLESS", atmos: Bool = false) async throws
    -> [AddonTrack]
  {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    let manifest = try? await manifest()
    var parameters = manifest?.parameters(tier: tier, atmos: atmos) ?? ["quality": tier]
    parameters["q"] = query
    let json = try await document(
      Self.endpoint(baseURL, segments: ["search"], parameters: parameters), ttl: .seconds(600))
    guard json.object != nil else { throw AddonError.invalidResponse }
    return (json["tracks"]?.array ?? []).compactMap(AddonTrack.init)
  }
  func probeSearch() async throws {
    let json = try await document(
      Self.endpoint(baseURL, segments: ["search"], parameters: ["q": "test"]), ttl: .seconds(600))
    guard json["tracks"]?.array != nil else { throw AddonError.invalidManifest }
  }
  func stream(_ id: String, tier: String = "LOSSLESS", atmos: Bool = false) async throws
    -> AddonStream
  {
    let manifest = try? await manifest()
    let parameters = manifest?.parameters(tier: tier, atmos: atmos) ?? ["quality": tier]
    return try AddonStream(
      await document(
        Self.endpoint(baseURL, segments: ["stream", id], parameters: parameters), ttl: .seconds(300)
      ))
  }
  func clearCompletedTrackCalls() {
    let manifestKey = try? Self.endpoint(baseURL, segments: ["manifest.json"]).absoluteString
    cached = cached.filter { $0.key == manifestKey }
  }
  func release() {
    generation += 1
    cached.removeAll()
    pending.values.forEach { $0.task.cancel() }
    pending.removeAll()
    quietUntil = .now
  }
  private func document(_ url: URL, ttl: Duration) async throws -> JSON {
    try Task.checkCancellation()
    let key = url.absoluteString
    if let hit = cached[key], hit.expires > .now { return hit.value }
    let reader = UUID()
    let revision = generation
    var document = pending[key] ?? PendingDocument(task: Task { try await fetch(url) }, readers: [])
    document.readers.insert(reader)
    pending[key] = document
    let task = document.task
    let requestID = document.id
    defer { releaseReader(reader, requestID: requestID, key: key) }
    let result = try await withTaskCancellationHandler {
      try await task.value
    } onCancel: {
      Task { await self.releaseReader(reader, requestID: requestID, key: key) }
    }
    try Task.checkCancellation()
    guard generation == revision else { throw CancellationError() }
    if pending[key]?.id == requestID {
      pending[key] = nil
      if cached.count >= 128 { cached.removeAll() }
      cached[key] = (result, ContinuousClock.now.advanced(by: ttl))
    }
    return result
  }
  private func releaseReader(_ reader: UUID, requestID: UUID, key: String) {
    guard var document = pending[key], document.id == requestID else { return }
    document.readers.remove(reader)
    if document.readers.isEmpty {
      pending[key] = nil
      document.task.cancel()
    } else {
      pending[key] = document
    }
  }
  private func fetch(_ url: URL) async throws -> JSON {
    var attempts = 0
    while true {
      try Task.checkCancellation()
      if quietUntil > .now { try await sleep(ContinuousClock.now.duration(to: quietUntil)) }
      var request = URLRequest(url: url)
      request.timeoutInterval = 20
      request.setValue("application/json", forHTTPHeaderField: "Accept")
      request.setValue(
        "Amber/"
          + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"),
        forHTTPHeaderField: "User-Agent")
      let data: Data
      let response: URLResponse
      do { (data, response) = try await send(request) } catch is CancellationError {
        throw CancellationError()
      } catch {
        if Task.isCancelled { throw CancellationError() }
        log.error("Source transport failed at \(self.baseURL.host ?? "", privacy: .private)")
        throw AddonError.transport
      }
      guard let http = response as? HTTPURLResponse else { throw AddonError.invalidResponse }
      switch http.statusCode {
      case 200..<300:
        guard !data.isEmpty, let value = try? JSONSerialization.jsonObject(with: data) else {
          throw AddonError.invalidResponse
        }
        return JSON(value)
      case 404: throw AddonError.notFound
      case 429:
        guard attempts < 2 else { throw AddonError.rateLimited }
        let stated = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
        let seconds = min(
          8, max(0.5, stated?.isFinite == true ? stated! : 0.5 * pow(2, Double(attempts))))
        quietUntil = ContinuousClock.now.advanced(by: .seconds(seconds))
        attempts += 1
      case 500...: throw AddonError.unavailable(http.statusCode)
      default: throw AddonError.rejected(http.statusCode)
      }
    }
  }
}
