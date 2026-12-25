import AmberAudioCore
import CryptoKit
import Foundation
import Security

actor InnertubeClient {
  private struct ActiveResolution: Sendable {
    let id: UUID
    let task: Task<ResolvedStream, Error>
    var consumers: Set<UUID>
  }

  static let shared = InnertubeClient(automaticallyPrewarm: true)
  private static let catalogueDecoding = DispatchQueue(label: "Amber.catalogue-decoding", qos: .utility)
  private let audioResolver = AndroidAudioResolver()
  private var activeResolutions: [String: ActiveResolution] = [:]
  private var refusedProfiles: [String: [String: Date]] = [:]
  private var resolvedAudio: [String: (stream: ResolvedStream, at: Date)] = [:]
  private let musicBase = URL(string: "https://music.youtube.com/youtubei/v1/")!
  private let webVersion = "1.20260707.12.00"
  private let webUA =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"
  private var cookie: String? { accountSession?.cookie ?? sessionCookie() }
  private var visitorData: String?
  private var visitorFetch: Task<String?, Error>?
  private let requestData: @Sendable (URLRequest) async throws -> (Data, URLResponse)
  private let sessionCookie: @Sendable () -> String?
  private let languageTag: @Sendable () -> String
  private let sessionIdentity: @Sendable () -> YouTubeSessionIdentity?
  private let resolveAudio: (@Sendable (String, Set<String>) async throws -> ResolvedStream)?
  private var prewarming: Task<Void, Never>?
  private let automaticallyPrewarm: Bool
  private var configuredCookie: String?
  private var accountSession: YouTubeAccountSession?
  private var accountRevision = 0

  init(requestData: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
    try await URLSession.shared.data(for: $0)
  }, sessionCookie: @escaping @Sendable () -> String? = { nil },
    languageTag: @escaping @Sendable () -> String = {
    Locale.preferredLanguages.first ?? "en"
  }, sessionIdentity: @escaping @Sendable () -> YouTubeSessionIdentity? = { nil },
    resolveAudio: (@Sendable (String, Set<String>) async throws -> ResolvedStream)? = nil,
    automaticallyPrewarm: Bool = false
  ) {
    self.requestData = requestData
    self.sessionCookie = sessionCookie
    self.languageTag = languageTag
    self.sessionIdentity = sessionIdentity
    self.resolveAudio = resolveAudio
    self.automaticallyPrewarm = automaticallyPrewarm
    let stored = automaticallyPrewarm ? YouTubeAccountSession.launchSession : nil
    self.visitorData = stored?.identity.visitorData ?? sessionIdentity()?.visitorData
    self.accountSession = stored
    self.configuredCookie = stored?.cookie ?? sessionCookie()
    PlayerScriptFileCache.shared.install(on: audioResolver)
    WebPoTokenHost.install(on: audioResolver)
    if automaticallyPrewarm { Task { [weak self] in await self?.prewarmAudioResolver() } }
  }

  func setAccountSession(_ value: YouTubeAccountSession?) throws {
    let previous = accountSession
    try YouTubeAccountSession.save(value)
    guard previous != value || configuredCookie != value?.cookie else { return }
    configuredCookie = value?.cookie
    accountSession = value
    accountRevision += 1
    visitorFetch?.cancel()
    visitorFetch = nil
    visitorData = value?.identity.visitorData
    for resolution in activeResolutions.values { resolution.task.cancel() }
    activeResolutions.removeAll()
    resolvedAudio.removeAll()
    refusedProfiles.removeAll()
    audioResolver.clearSession()
    if automaticallyPrewarm { Task { [weak self] in await self?.prewarmAudioResolver() } }
  }

  private func prewarmAudioResolver() {
    prewarming?.cancel()
    prewarming = Task { [weak self] in
      guard let self else { return }
      await self.performPrewarm()
    }
  }

  private func performPrewarm() async {
    _ = try? await ensureVisitorData()
    guard !Task.isCancelled else { return }
    let locale = InnertubeLocale(languageTag())
    audioResolver.prewarm(cookie: cookie, visitorData: visitorData,
      language: locale.language, region: locale.region ?? "US")
  }

  func browse(_ id: String, params: String? = nil, requiresAccount: Bool = false) async throws -> JSON {
    var body: [String: Any] = ["browseId": id]
    if let params { body["params"] = params }
    return try await post(
      base: musicBase, endpoint: "browse", client: webClient, body: body, authenticated: true,
      requiresAccount: requiresAccount, retryTransport: true)
  }
  func browseMobileLyrics(_ id: String, params: String?) async throws -> JSON {
    let client = ClientIdentity(name: "ANDROID_MUSIC", version: "7.21.50", id: "21",
      userAgent: webUA, osName: nil, osVersion: nil, model: nil, origin: "https://music.youtube.com")
    var body: [String: Any] = ["browseId": id]
    body["params"] = params
    return try await post(base: musicBase, endpoint: "browse", client: client, body: body, authenticated: false,
      retryTransport: true)
  }

  func accountMenu() async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "account/account_menu", client: webClient,
      body: [:], authenticated: true, requiresAccount: true, retryTransport: true)
  }
  func continuation(_ token: String, requiresAccount: Bool = false) async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "browse", client: webClient, body: ["continuation": token],
      query: ["ctoken": token, "continuation": token, "type": "next"], authenticated: true,
      requiresAccount: requiresAccount, retryTransport: true)
  }
  func search(_ query: String, filter: SearchFilter) async throws -> JSON {
    var body: [String: Any] = ["query": query]
    if let params = filter.params { body["params"] = params }
    return try await post(
      base: musicBase, endpoint: "search", client: webClient,
      body: body, authenticated: false, retryTransport: true)
  }
  func podcastSearch(_ query: String) async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "search", client: webClient,
      body: ["query": query, "params": "EgWKAQJQAWoKEAkQChAFEAMQBA=="], authenticated: false, retryTransport: true)
  }
  func librarySongActions(query: String) async throws -> JSON {
    try requirePlaylistSession()
    return try await post(base: musicBase, endpoint: "search", client: webClient,
      body: ["query": query], authenticated: true, retryTransport: true)
  }
  func searchContinuation(_ token: String) async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "search", client: webClient,
      body: ["continuation": token],
      query: ["ctoken": token, "continuation": token, "type": "next"], authenticated: false,
      retryTransport: true)
  }
  func transcript(_ videoId: String) async throws -> JSON {
    let bytes = Data([10, UInt8(videoId.utf8.count)]) + Data(videoId.utf8)
    return try await post(
      base: musicBase, endpoint: "get_transcript", client: webClient,
      body: ["params": bytes.base64EncodedString()], authenticated: true, retryTransport: true)
  }
  func suggestions(_ input: String) async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "music/get_search_suggestions", client: webClient,
      body: ["input": input], authenticated: true, retryTransport: true)
  }
  func next(_ videoId: String) async throws -> JSON {
    try await post(
      base: musicBase, endpoint: "next", client: webClient,
      body: ["videoId": videoId, "playlistId": "RDAMVM\(videoId)", "isAudioOnly": true],
      authenticated: true, retryTransport: true)
  }
  func rate(_ videoId: String, status: String) async throws {
    try requirePlaylistSession()
    let endpoint =
      status == "LIKE" ? "like/like" : status == "DISLIKE" ? "like/dislike" : "like/removelike"
    let response = try await post(
      base: musicBase, endpoint: endpoint, client: webClient,
      body: ["target": ["videoId": videoId]], authenticated: true)
    try PlaylistEditRequest.validate(response)
  }
  func ratePlaylist(_ playlistID: String, saved: Bool) async throws {
    try requirePlaylistSession()
    let response = try await post(
      base: musicBase, endpoint: saved ? "like/like" : "like/removelike", client: webClient,
      body: ["target": ["playlistId": PlaylistEditRequest.rawID(playlistID)]], authenticated: true)
    try PlaylistEditRequest.validate(response)
  }
  func sendLibraryFeedback(_ token: String) async throws {
    try requirePlaylistSession()
    let response = try await post(
      base: musicBase, endpoint: "feedback", client: webClient,
      body: ["feedbackTokens": [token]], authenticated: true)
    try PlaylistEditRequest.validate(response)
    if response["feedbackResponses"]?.array?.contains(where: {
      if case .bool(false) = $0["isProcessed"] { return true }
      return false
    }) == true {
      throw NetworkError.unplayable("YouTube Music refused the library change.")
    }
  }
  func createPlaylist(title: String, videoIds: [String]) async throws -> String? {
    try requirePlaylistSession()
    let result = try await post(
      base: musicBase, endpoint: "playlist/create", client: webClient,
      body: ["title": title, "privacyStatus": "PRIVATE", "videoIds": videoIds], authenticated: true)
    guard let id = result["playlistId"]?.string ?? result.firstString(named: "playlistId"),
      !id.isEmpty
    else {
      throw NetworkError.unplayable(
        "The playlist was created but YouTube Music returned no playlist ID.")
    }
    return id
  }
  func addToPlaylist(_ playlistId: String, videoIds: [String]) async throws {
    try await editPlaylist(
      playlistId,
      actions: videoIds.map {
        ["action": "ACTION_ADD_VIDEO", "addedVideoId": $0]
      })
  }
  func removeFromPlaylist(_ playlistID: String, videoID: String, entryID: String) async throws {
    try await editPlaylist(playlistID, actions: [[
      "action": "ACTION_REMOVE_VIDEO", "removedVideoId": videoID, "setVideoId": entryID,
    ]])
  }
  func reorderPlaylist(_ playlistID: String, songs: [Song]) async throws {
    guard songs.count > 1 else { return }
    let entries = songs.compactMap(\.playlistEntryID)
    guard entries.count == songs.count else {
      throw NetworkError.unplayable("YouTube Music did not identify the playlist entries.")
    }
    let actions = stride(from: entries.count - 2, through: 0, by: -1).map { index in
      ["action": "ACTION_MOVE_VIDEO_BEFORE", "setVideoId": entries[index],
        "movedSetVideoIdSuccessor": entries[index + 1]]
    }
    try await editPlaylist(playlistID, actions: actions)
  }
  func renamePlaylist(_ playlistId: String, title: String) async throws {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { throw NetworkError.unplayable("Enter a playlist name.") }
    try await editPlaylist(
      playlistId, actions: [["action": "ACTION_SET_PLAYLIST_NAME", "playlistName": title]])
  }
  func deletePlaylist(_ playlistId: String) async throws {
    try requirePlaylistSession()
    let result = try await post(
      base: musicBase, endpoint: "playlist/delete", client: webClient,
      body: ["playlistId": PlaylistEditRequest.rawID(playlistId)], authenticated: true)
    try PlaylistEditRequest.validate(result)
  }
  private func editPlaylist(_ playlistId: String, actions: [[String: Any]]) async throws {
    try requirePlaylistSession()
    let result = try await post(
      base: musicBase, endpoint: "browse/edit_playlist", client: webClient,
      body: PlaylistEditRequest.body(playlistId, actions: actions), authenticated: true)
    try PlaylistEditRequest.validate(result)
  }
  private func requirePlaylistSession() throws {
    guard let cookie, YouTubeAccountSession.signingCookie(in: cookie) != nil else {
      throw NetworkError.unplayable("Sign in to edit a YouTube Music playlist.")
    }
  }

  func stream(for videoId: String, prepareFirstRange: Bool = false) async throws -> ResolvedStream {
    try Task.checkCancellation()
    #if DEBUG
      let audit = ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency")
      let streamEntered = ContinuousClock.now
      if audit { print("NEXT_STAGE stream-enter id=\(videoId) stamp=\(Date().timeIntervalSince1970)") }
    #endif
    if let cached = resolvedAudio[videoId], Date().timeIntervalSince(cached.at) < 20 * 60 {
      return cached.stream
    }
    let revision = accountRevision
    let consumer = UUID()
    let resolution: ActiveResolution
    if var pending = activeResolutions[videoId] {
      pending.consumers.insert(consumer)
      resolution = pending
    } else {
      let id = UUID()
      let task = Task {
        #if DEBUG
          if audit { print("NEXT_STAGE resolver-dispatch=\(streamEntered.duration(to: .now)) id=\(videoId)") }
        #endif
        defer { if activeResolutions[videoId]?.id == id { activeResolutions[videoId] = nil } }
        return try await resolveStream(videoId, revision: revision, cacheForPlayback: true,
          prepareFirstRange: prepareFirstRange)
      }
      resolution = ActiveResolution(id: id, task: task, consumers: [consumer])
    }
    activeResolutions[videoId] = resolution
    let result = await withTaskCancellationHandler {
      await resolution.task.result
    } onCancel: {
      Task { await self.releaseResolution(videoId, id: resolution.id, consumer: consumer) }
    }
    try Task.checkCancellation()
    guard revision == accountRevision else { throw CancellationError() }
    return try result.get()
  }

  private func releaseResolution(_ videoId: String, id: UUID, consumer: UUID) {
    guard var resolution = activeResolutions[videoId], resolution.id == id else { return }
    resolution.consumers.remove(consumer)
    if resolution.consumers.isEmpty {
      activeResolutions[videoId] = nil
      resolution.task.cancel()
    } else {
      activeResolutions[videoId] = resolution
    }
  }

  func downloadStream(for videoId: String) async throws -> ResolvedStream {
    try await resolveStream(videoId, revision: accountRevision, cacheForPlayback: false)
  }

  private func resolveStream(_ videoId: String, revision: Int, cacheForPlayback: Bool,
    prepareFirstRange: Bool = false) async throws -> ResolvedStream {
    try Task.checkCancellation()
    #if DEBUG
      let audit = ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency")
      let started = ContinuousClock.now
    #endif
    _ = try? await ensureVisitorData()
    #if DEBUG
      let visitorReady = ContinuousClock.now
    #endif
    guard revision == accountRevision else { throw CancellationError() }
    let stillRefused = (refusedProfiles[videoId] ?? [:]).filter { $0.value > .now }
    refusedProfiles[videoId] = stillRefused.isEmpty ? nil : stillRefused
    var excluded = Set(stillRefused.keys)
    var lastProbeFailure: Error?

    for _ in 0..<3 {
      try Task.checkCancellation()
      let stream: ResolvedStream
      do { stream = try await resolveNative(videoId, excluding: excluded, forPlayback: cacheForPlayback) } catch {
        if Task.isCancelled || revision != accountRevision { throw CancellationError() }
        throw lastProbeFailure.map { NetworkError.keepRefusal($0, ifMaskedBy: error) } ?? error
      }
      do {
        #if DEBUG
          let nativeReady = ContinuousClock.now
        #endif
        let playbackStream = try await validateStream(stream, prepareFirstRange: prepareFirstRange)
        #if DEBUG
          if audit {
            print("NEXT_STAGE resolver=\(visitorReady.duration(to: nativeReady)) visitor=\(started.duration(to: visitorReady)) probe=\(nativeReady.duration(to: .now)) id=\(videoId)")
          }
        #endif
        try Task.checkCancellation()
        guard revision == accountRevision else { throw CancellationError() }
        if cacheForPlayback && resolvedAudio.count >= 32,
          let oldest = resolvedAudio.min(by: { $0.value.at < $1.value.at })?.key
        {
          resolvedAudio[oldest] = nil
        }
        if cacheForPlayback { resolvedAudio[videoId] = (stream, .now) }
        return playbackStream
      } catch {
        if Task.isCancelled || revision != accountRevision { throw CancellationError() }
        lastProbeFailure = lastProbeFailure.map { NetworkError.keepRefusal($0, ifMaskedBy: error) } ?? error
        #if DEBUG
        print("Amber audio probe id=\(videoId) profile=\(stream.profileID ?? "unknown") failure=\(error.localizedDescription)")
        #endif
        if let profile = stream.profileID {
          excluded.insert(profile)
        }
      }
    }
    throw lastProbeFailure ?? NetworkError.noAudio
  }

  func onPlaybackRefused(_ stream: ResolvedStream, videoId: String) {
    guard let host = stream.url.host?.lowercased(),
      host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") else { return }
    audioResolver.streamRefused()
    if resolvedAudio[videoId]?.stream.url == stream.url {
      resolvedAudio[videoId] = nil
    }
    if let profile = stream.profileID {
      refusedProfiles[videoId, default: [:]][profile] = Date().addingTimeInterval(10 * 60)
    }
  }

  private func resolveNative(_ videoId: String, excluding profiles: Set<String>,
    forPlayback: Bool) async throws -> ResolvedStream
  {
    if let resolveAudio { return try await resolveAudio(videoId, profiles) }
    let metered = await ConnectionCost.shared.isMetered == true
    let ceiling: Int32 = forPlayback && AmberQuality.isLow(metered: metered) ? 64 : Int32.max
    let request = NativeResolutionRequest()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        let locale = InnertubeLocale(languageTag())
        let resolution = audioResolver.resolveForLocale(
          videoId: videoId, cookie: cookie, visitorData: visitorData, language: locale.language,
          region: locale.region ?? "US", maxKbps: ceiling, requireM4a: true,
          uploaded: false, excludedClients: profiles
        ) { result, error in
          guard let result, let url = URL(string: result.url) else {
            if error == "cancelled" {
              continuation.resume(throwing: CancellationError())
            } else if error == "AGE_RESTRICTED" {
              continuation.resume(throwing: NetworkError.ageRestricted)
            } else {
              continuation.resume(
                throwing: NetworkError.noAudio)
            }
            return
          }
          var stream = ResolvedStream(
            url: url, headers: result.headers, bitrate: Int(result.bitrate),
            mime: result.mimeType,
            contentLength: result.contentLength > 0 ? result.contentLength : nil)
          stream.profileID = result.profileId
          stream.formatID = Int(result.itag)
          stream.rangeChunkSize = result.rangeChunkSizeBytes
          continuation.resume(returning: stream)
        }
        request.set(resolution)
      }
    } onCancel: {
      request.cancel()
    }
  }

  @discardableResult
  func ensureVisitorData() async throws -> String? {
    try Task.checkCancellation()
    if let visitorData, !visitorData.isEmpty { return visitorData }
    let revision = accountRevision
    let task: Task<String?, Error>
    if let visitorFetch {
      task = visitorFetch
    } else {
      task = Task {
        defer { if revision == accountRevision { visitorFetch = nil } }
        let minted = try await fetchVisitorData()
        try Task.checkCancellation()
        guard revision == accountRevision else { throw CancellationError() }
        if let visitorData, !visitorData.isEmpty { return visitorData }
        visitorData = minted
        return minted
      }
      visitorFetch = task
    }
    let result = try await task.value
    try Task.checkCancellation()
    guard revision == accountRevision else { throw CancellationError() }
    return result
  }

  private func fetchVisitorData() async throws -> String? {
    var request = URLRequest(url: URL(string: "https://www.youtube.com/sw.js_data")!)
    request.httpShouldHandleCookies = false
    request.timeoutInterval = 10
    request.setValue(webUA, forHTTPHeaderField: "User-Agent")
    let (data, response) = try await requestData(request)
    guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
      throw NetworkError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
    }




    var payload = data
    if let newline = payload.firstIndex(of: 0x0A) {
      payload = payload.suffix(from: payload.index(after: newline))
    } else if payload.count > 5 {
      payload = payload.dropFirst(5)
    }
    let root = try JSONSerialization.jsonObject(with: payload)
    return findVisitorData(in: root)
  }

  private func findVisitorData(in value: Any) -> String? {
    if let string = value as? String,
      string.range(of: #"^Cg[A-Za-z0-9_%-]{40,}$"#, options: .regularExpression) != nil
    {
      return string
    }
    if let array = value as? [Any] {
      for child in array { if let found = findVisitorData(in: child) { return found } }
    }
    if let object = value as? [String: Any] {
      for child in object.values { if let found = findVisitorData(in: child) { return found } }
    }
    return nil
  }

  func stream(for videoId: String, variant: Int) async throws -> ResolvedStream {
    try await stream(for: videoId)
  }



  static func probeRange(contentLength: Int64?, chunkSize: Int64? = nil) -> ClosedRange<Int64> {
    let boundary: Int64 = 1024 * 1024
    let minimum: Int64 = 16 * 1024
    let window = ResolvedStream.transferWindow(for: chunkSize)
    let start: Int64 = (contentLength ?? 0) > boundary + minimum ? boundary : 0
    let end = min(start + window, contentLength ?? Int64.max) - 1
    return start...max(start, end)
  }

  private func validateStream(_ stream: ResolvedStream, prepareFirstRange: Bool) async throws -> ResolvedStream {
    #if DEBUG
      let parallel = !ProcessInfo.processInfo.arguments.contains("--ui-test-sequential-range")
    #else
      let parallel = true
    #endif
    guard parallel, prepareFirstRange, stream.mime?.hasPrefix("audio/mp4") == true,
      let length = stream.rangeContentLength, length > 1024 * 1024 + 16 * 1024
    else {
      try await probe(stream)
      return stream
    }
    let end = min(length, ResolvedStream.transferWindow(for: stream.rangeChunkSize)) - 1
    let request = stream.rangeRequest(0...end, timeout: 20)
    async let initial = Self.requestInitialRange(request)
    try await probe(stream)
    var playbackStream = stream
    playbackStream.initialRange = await initial
    return playbackStream
  }

  private static func requestInitialRange(_ request: URLRequest) async -> Result<(Data, URLResponse), Error> {
    do { return .success(try await URLSession.shared.data(for: request)) }
    catch { return .failure(error) }
  }

  private func probe(_ stream: ResolvedStream) async throws {
    let length = stream.rangeContentLength
    let range = Self.probeRange(contentLength: length, chunkSize: stream.rangeChunkSize)
    let minimumBytes = min(16 * 1024, range.upperBound - range.lowerBound + 1)
    let request = stream.rangeRequest(range, timeout: 6)
    try await Self.withProbeDeadline(.seconds(6), offset: range.lowerBound) {
      let (bytes, response) = try await URLSession.shared.bytes(for: request)
      let status = (response as? HTTPURLResponse)?.statusCode ?? -1
      guard (200...299).contains(status), response.mimeType?.hasPrefix("audio/") == true else {
        throw NetworkError.download(status, range.lowerBound)
      }
      var received: Int64 = 0
      for try await _ in bytes {
        try Task.checkCancellation()
        received += 1
        if received >= minimumBytes { return }
      }
      throw NetworkError.download(status, range.lowerBound)
    }
  }

  static func withProbeDeadline(
    _ duration: Duration, offset: Int64, read: @escaping @Sendable () async throws -> Void
  ) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: duration)
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { try await read() }
      group.addTask {
        try await clock.sleep(until: deadline)
        throw NetworkError.download(URLError.timedOut.rawValue, offset)
      }
      defer { group.cancelAll() }
      _ = try await group.next()
    }
  }

  private var webClient: ClientIdentity {
    .init(
      name: "WEB_REMIX", version: webVersion, id: "67", userAgent: webUA, osName: nil,
      osVersion: nil, model: nil, origin: "https://music.youtube.com")
  }

  func musicVideoURL(for videoId: String) async -> URL? {
    let client = ClientIdentity(
      name: "IOS", version: "20.10.4", id: "5",
      userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
      osName: "iPhone", osVersion: "18.3.2.22D82", model: "iPhone16,2", make: "Apple")
    guard let base = URL(string: "https://www.youtube.com/youtubei/v1"),
      let json = try? await post(base: base, endpoint: "player", client: client,
        body: ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true], authenticated: false),
      let manifest = json["streamingData"]?["hlsManifestUrl"]?.string
    else { return nil }
    return URL(string: manifest)
  }

  private func post(
    base: URL, endpoint: String, client: ClientIdentity, body: [String: Any],
    query: [String: String] = [:], authenticated: Bool, requiresAccount: Bool = false, retryTransport: Bool = false
  ) async throws -> JSON {
    let locale = InnertubeLocale(languageTag())
    let search = endpoint == "search" || endpoint == "music/get_search_suggestions"
    let session = authenticated ? cookie : nil
    let revision = accountRevision
    if requiresAccount, session.flatMap(YouTubeAccountSession.signingCookie(in:)) == nil {
      throw NetworkError.accountSessionExpired
    }
    let identity = session == nil ? nil : accountSession?.identity ?? sessionIdentity()
    let requestVisitor = identity?.visitorData ?? (authenticated ? visitorData : nil)
    let clientVersion = identity?.clientVersion ?? client.version
    var components = URLComponents(
      url: base.appendingPathComponent(endpoint), resolvingAgainstBaseURL: false)!
    var allQuery = query
    allQuery["prettyPrint"] = "false"
    allQuery["hl"] = locale.language
    components.queryItems = allQuery.map {
      URLQueryItem(name: $0.key, value: $0.value)
    }
    var request = URLRequest(url: components.url!)


    request.httpShouldHandleCookies = false
    request.httpMethod = "POST"
    request.timeoutInterval = 25
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue(client.id, forHTTPHeaderField: "X-YouTube-Client-Name")
    request.setValue(clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
    request.setValue(locale.acceptLanguage, forHTTPHeaderField: "Accept-Language")
    if let requestVisitor { request.setValue(requestVisitor, forHTTPHeaderField: "X-Goog-Visitor-Id") }
    if let origin = client.origin {
      request.setValue(origin, forHTTPHeaderField: "Origin")
      request.setValue(origin, forHTTPHeaderField: "X-Origin")
      request.setValue(origin + "/", forHTTPHeaderField: "Referer")
    }
    if let session {
      request.setValue(session, forHTTPHeaderField: "Cookie")
      request.setValue(identity?.authUser ?? "0", forHTTPHeaderField: "X-Goog-AuthUser")
      request.setValue(identity?.pageID, forHTTPHeaderField: "X-Goog-PageId")
      if let sapisid = YouTubeAccountSession.signingCookie(in: session) {
        let timestamp = Int(Date().timeIntervalSince1970)
        let digest = Insecure.SHA1.hash(
          data: Data("\(timestamp) \(sapisid) https://music.youtube.com".utf8)
        )
        .map { String(format: "%02x", $0) }.joined()
        request.setValue("SAPISIDHASH \(timestamp)_\(digest)", forHTTPHeaderField: "Authorization")
      }
    }
    var clientContext: [String: Any] = [
      "clientName": client.name, "clientVersion": clientVersion, "hl": locale.language,
    ]
    if let region = search ? locale.searchRegion : locale.region { clientContext["gl"] = region }
    if let requestVisitor { clientContext["visitorData"] = requestVisitor }
    if let os = client.osName {
      clientContext["osName"] = os
      clientContext["osVersion"] = client.osVersion
      clientContext["deviceModel"] = client.model
      clientContext["deviceMake"] = client.make
      if let sdk = client.androidSDK { clientContext["androidSdkVersion"] = sdk }
    }
    var payload = body
    var userContext: [String: Any] = ["lockedSafetyMode": false]
    if let id = identity?.dataSyncID { userContext["onBehalfOfUser"] = id }
    payload["context"] = ["client": clientContext, "user": userContext,
      "request": ["useSsl": true]] as [String: Any]
    request.httpBody = try JSONSerialization.data(withJSONObject: payload)
    let (data, response) = try await sendCatalogueRequest(request, retryTransport: retryTransport,
      accountRevision: authenticated ? revision : nil)
    guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
      if requiresAccount, (response as? HTTPURLResponse)?.statusCode == 401 {
        throw NetworkError.accountSessionExpired
      }
      #if DEBUG
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        let reason = (try? JSONSerialization.jsonObject(with: data)).map(JSON.init)?["error"]?["status"]?.string ?? "unspecified"
        print("Amber catalogue endpoint=\(endpoint) HTTP=\(status) reason=\(reason) type=\(response.mimeType ?? "unknown") bytes=\(data.count) session=\(session != nil)")
      #endif
      throw NetworkError.http((response as? HTTPURLResponse)?.statusCode ?? -1)
    }
    try Task.checkCancellation()
    let json = try await Self.decodeCatalogue(data)
    try Task.checkCancellation()
    if requiresAccount {
      guard revision == accountRevision, session == cookie else { throw CancellationError() }
      if case .bool(true)? = json["responseContext"]?["mainAppWebResponseContext"]?["loggedOut"] {
        throw NetworkError.accountSessionExpired
      }
    }
    if authenticated, revision == accountRevision, session == cookie, visitorData == nil,
      let fresh = json["responseContext"]?["visitorData"]?.string, !fresh.isEmpty {
      visitorData = fresh
    }
    return json
  }

  private static func decodeCatalogue(_ data: Data) async throws -> JSON {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-inline-catalogue-json") {
        return JSON(try JSONSerialization.jsonObject(with: data))
      }
    #endif
    return try await withCheckedThrowingContinuation { continuation in
      catalogueDecoding.async {
        continuation.resume(with: Result { JSON(try JSONSerialization.jsonObject(with: data)) })
      }
    }
  }
  private func sendCatalogueRequest(_ request: URLRequest, retryTransport: Bool, accountRevision revision: Int?) async throws
    -> (Data, URLResponse)
  {
    let retryable: Set<URLError.Code> = [.networkConnectionLost, .notConnectedToInternet,
      .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed]
    func send() async throws -> (Data, URLResponse) {
      try Task.checkCancellation()
      guard revision == nil || revision == accountRevision else { throw CancellationError() }
      return try await requestData(request)
    }
    if retryTransport {


      for delay in [Duration.milliseconds(500), .seconds(1)] {
        do {
          return try await send()
        } catch let error as URLError where retryable.contains(error.code) {
          try await Task.sleep(for: delay)
        }
      }
    }
    return try await send()
  }
}

struct YouTubeSessionIdentity: Codable, Equatable, Sendable {
  let pageID: String?
  let dataSyncID: String?
  let authUser: String?
  let visitorData: String?
  let clientVersion: String?

  init(pageID: String?, dataSyncID: String?, authUser: String?, visitorData: String?,
    clientVersion: String?
  ) {
    self.pageID = pageID
    let scopes = dataSyncID?.components(separatedBy: "||") ?? []
    let delegated = scopes.dropFirst().joined(separator: "||")
    self.dataSyncID = pageID ?? (delegated.isEmpty ? scopes.first.flatMap { $0.isEmpty ? nil : $0 } : delegated)
    self.authUser = authUser
    self.visitorData = visitorData
    self.clientVersion = clientVersion
  }
}

struct YouTubeAccountSession: Codable, Equatable, Sendable {
  static let launchSession = current
  let cookie: String
  let identity: YouTubeSessionIdentity

  var canSignRequests: Bool { Self.signingCookie(in: cookie) != nil }

  static func signingCookie(in header: String) -> String? {
    let fields = header.split(separator: ";").compactMap { field -> (String, String)? in
      let parts = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      guard parts.count == 2 else { return nil }
      let value = parts[1].trimmingCharacters(in: .whitespaces)
      return value.isEmpty ? nil : (parts[0].trimmingCharacters(in: .whitespaces), value)
    }
    return ["SAPISID", "__Secure-3PAPISID", "__Secure-1PAPISID"].lazy.compactMap { name in
      fields.first { $0.0 == name }?.1
    }.first
  }

  private static var key: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "app.amber.Amber.youtube-music",
      kSecAttrAccount as String: "active-session"]
  }

  static var current: Self? {
    var query = key
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecSuccess, let data = result as? Data {
      return try? JSONDecoder().decode(Self.self, from: data)
    }
    guard status == errSecItemNotFound,
      let cookie = UserDefaults.standard.string(forKey: "yt_cookie") else { return nil }
    let legacy = Self(cookie: cookie, identity: .init(pageID: nil, dataSyncID: nil,
      authUser: nil, visitorData: nil, clientVersion: nil))
    guard legacy.canSignRequests else { return nil }
    try? save(legacy)
    return legacy
  }

  static func save(_ session: Self?) throws {
    let status: OSStatus
    if let session {
      guard session.canSignRequests else {
        throw NetworkError.unplayable("YouTube Music did not return a signed-in session.")
      }
      let data = try JSONEncoder().encode(session)
      let changes = [kSecValueData as String: data]
      let updated = SecItemUpdate(key as CFDictionary, changes as CFDictionary)
      if updated == errSecItemNotFound {
        var entry = key
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        status = SecItemAdd(entry as CFDictionary, nil)
      } else { status = updated }
    } else {
      status = SecItemDelete(key as CFDictionary)
    }
    guard status == errSecSuccess || (session == nil && status == errSecItemNotFound) else {
      throw NetworkError.unplayable("The YouTube Music session could not be saved on this device.")
    }
    UserDefaults.standard.removeObject(forKey: "yt_cookie")
  }
}

struct InnertubeLocale: Sendable {
  let tag: String
  init(_ raw: String) {
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "-").lowercased()
    if value.hasPrefix("zh") {
      if value.contains("hant") { tag = "zh-Hant" }
      else if value.contains("hans") { tag = "zh-Hans" }
      else if value.split(separator: "-").contains(where: { ["tw", "hk", "mo"].contains(String($0)) }) { tag = "zh-Hant" }
      else { tag = "zh-Hans" }
    } else {
      let base = value.split(separator: "-").first.map(String.init) ?? "en"
      tag = ["iw": "he", "in": "id", "ji": "yi"][base] ?? base
    }
  }
  var language: String { tag == "zh-Hant" ? "zh-TW" : tag == "zh-Hans" ? "zh-CN" : tag }
  var region: String? { tag == "zh-Hant" ? "TW" : tag == "zh-Hans" ? "SG" : "US" }
  var searchRegion: String? { tag.hasPrefix("zh-") ? region : nil }
  var acceptLanguage: String {
    switch tag {
    case "zh-Hant": "zh-TW,zh-Hant;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6"
    case "zh-Hans": "zh-CN,zh-Hans;q=0.9,zh;q=0.8,en-US;q=0.7,en;q=0.6"
    case "en": "en-US,en;q=0.9"
    default: "\(tag),en-US;q=0.8,en;q=0.7"
    }
  }
}

private struct ClientIdentity {
  let name: String, version: String, id: String, userAgent: String, osName: String?,
    osVersion: String?, model: String?
  var make: String? = nil
  var androidSDK: Int? = nil
  var origin: String? = nil
}
struct ResolvedStream: Sendable {
  let url: URL
  let headers: [String: String]
  let bitrate: Int
  let mime: String?
  let contentLength: Int64?
  var profileID: String? = nil
  var formatID: Int? = nil
  var rangeChunkSize: Int64? = nil
  var initialRange: Result<(Data, URLResponse), Error>? = nil

  var rangeContentLength: Int64? {
    contentLength ?? URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .queryItems?.first { $0.name == "clen" }?.value.flatMap(Int64.init)
  }

  static func transferWindow(for chunkSize: Int64?) -> Int64 {
    max(1, min(chunkSize ?? 1024 * 1024, 2 * 1024 * 1024))
  }

  func rangeRequest(_ range: ClosedRange<Int64>, timeout: TimeInterval) -> URLRequest {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.httpShouldHandleCookies = false
    headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
    request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    return request
  }
}

private final class NativeResolutionRequest: @unchecked Sendable {
  private let lock = NSLock()
  private var resolution: AudioResolution?
  private var cancelled = false
  func set(_ resolution: AudioResolution) {
    let shouldCancel = lock.withLock {
      self.resolution = resolution
      return cancelled
    }
    if shouldCancel { resolution.cancel() }
  }
  func cancel() {
    let request = lock.withLock {
      cancelled = true
      return resolution
    }
    request?.cancel()
  }
}
enum NetworkError: LocalizedError, Equatable {
  case http(Int)
  case download(Int, Int64)
  case ageRestricted
  case libraryUnavailable
  case accountSessionExpired
  case unplayable(String)
  case noAudio

  static func keepRefusal(_ original: Error, ifMaskedBy failure: Error) -> Error {
    guard case .download(let status, _) = original as? Self,
      [403, 404, 410].contains(status), let masked = failure as? Self else { return failure }
    switch masked {
    case .noAudio: return original
    case .download(let code, _) where code < 0: return original
    default: return failure
    }
  }

  var errorDescription: String? {
    switch self {
    case .http(let c): "Network error \(c)"
    case .download(let c, let offset): "Audio download error \(c) at byte \(offset)"
    case .libraryUnavailable: "YouTube Music did not return a library action for this song."
    case .accountSessionExpired: String(localized: "Sign in to YouTube Music again to update your library.")
    case .ageRestricted: String(localized: "YouTube requires age verification for this track.")
    case .unplayable(let r): r
    case .noAudio: "No playable audio stream"
    }
  }
}
extension JSON {
  var numberValue: Double? { if case .number(let n) = self { n } else { nil } }
}


enum PlaylistEditRequest {
  static func rawID(_ id: String) -> String { id.hasPrefix("VL") ? String(id.dropFirst(2)) : id }
  static func body(_ id: String, actions: [[String: Any]]) -> [String: Any] {
    ["playlistId": rawID(id), "actions": actions]
  }
  static func validate(_ response: JSON) throws {
    if let status = response["status"]?.string, status != "STATUS_SUCCEEDED" {
      throw NetworkError.unplayable("YouTube Music refused the edit (\(status)).")
    }
  }
}

final class PlayerScriptFileCache: @unchecked Sendable {
  static let shared = PlayerScriptFileCache()
  private let root: URL
  private let defaults: UserDefaults
  private let limit: Int
  private let lock = NSLock()
  private var prepared = false

  init(root: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("InnertubeScripts", isDirectory: true),
    defaults: UserDefaults = .standard, limit: Int = 16 * 1024 * 1024) {
    self.root = root
    self.defaults = defaults
    self.limit = limit
  }

  func install(on resolver: AndroidAudioResolver) {
    resolver.setScriptCacheHost(read: { [self] key in read(key) }, write: { [self] key, value in
      KotlinBoolean(bool: write(key, value: value))
    })
  }

  private func file(_ key: String) -> URL {
    let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    return root.appendingPathComponent(digest + ".js")
  }

  private func store(_ key: String, value: String) throws {
    let data = Data(value.utf8)
    guard data.count <= limit else { throw CocoaError(.fileWriteOutOfSpace) }
    try data.write(to: file(key), options: .atomic)
  }

  private func prepare() throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    guard !prepared else { return }
    let legacy = defaults.dictionaryRepresentation().filter {
      $0.key.hasPrefix("audio_script_") && $0.key != "audio_script_keys"
    }
    let indexed = defaults.stringArray(forKey: "audio_script_keys") ?? []
    let orphaned = legacy.keys.map { String($0.dropFirst("audio_script_".count)) }
      .filter { !indexed.contains($0) }.sorted()
    let newest = Array((orphaned + indexed).suffix(3))
    for key in newest {
      if let value = legacy["audio_script_" + key] as? String,
        value.utf8.count <= limit, !FileManager.default.fileExists(atPath: file(key).path) {
        try store(key, value: value)
      }
    }
    for key in legacy.keys { defaults.removeObject(forKey: key) }
    defaults.removeObject(forKey: "audio_script_keys")
    prepared = true
    prune()
  }

  private func prune() {
    let files = (try? FileManager.default.contentsOfDirectory(at: root,
      includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
    let ordered = files.filter { $0.pathExtension == "js" }.sorted {
      let left = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      let right = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
      return left > right
    }
    for url in ordered.dropFirst(3) { try? FileManager.default.removeItem(at: url) }
  }

  func read(_ key: String) -> String? {
    lock.lock()
    defer { lock.unlock() }
    do {
      try prepare()
      let url = file(key)
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard size <= limit else { try? FileManager.default.removeItem(at: url); return nil }
      let data = try Data(contentsOf: url)
      guard let result = String(data: data, encoding: .utf8) else {
        try? FileManager.default.removeItem(at: url)
        return nil
      }
      return result
    } catch {
      return defaults.string(forKey: "audio_script_" + key)
    }
  }

  @discardableResult func write(_ key: String, value: String?) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    do {
      try prepare()
      if let value {
        try store(key, value: value)
      } else if FileManager.default.fileExists(atPath: file(key).path) {
        try FileManager.default.removeItem(at: file(key))
      }
      prune()
      return true
    } catch { return false }
  }
}
