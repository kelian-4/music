import Foundation
import Network
import Observation
import AVFoundation
import ImageIO


@MainActor @Observable
final class ConnectionCost {
  static let shared = ConnectionCost()
  private(set) var isMetered: Bool?
  private(set) var isAvailable: Bool?
  private(set) var reconnectionCount = 0
  private let monitor = NWPathMonitor()

  private init() {
    monitor.pathUpdateHandler = { [weak self] path in
      let available = path.status == .satisfied
      let metered: Bool? = available ? path.isExpensive : nil
      Task { @MainActor [weak self] in
        guard let self else { return }
        if self.isAvailable == false && available { self.reconnectionCount += 1 }
        self.isAvailable = available
        self.isMetered = metered
      }
    }
    monitor.start(queue: DispatchQueue(label: "Amber.connection-cost"))
  }
  deinit { monitor.cancel() }
}

enum NetworkAudioDownloader {
  static func isStorageFull(_ error: Error) -> Bool {
    var cause: NSError? = error as NSError
    for _ in 0..<4 {
      guard let current = cause else { return false }
      if current.domain == NSCocoaErrorDomain && current.code == CocoaError.fileWriteOutOfSpace.rawValue { return true }
      if current.domain == NSPOSIXErrorDomain && [Int(ENOSPC), Int(EDQUOT)].contains(current.code) { return true }
      cause = current.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return false
  }

  static func downloadRecording(
    _ song: Song, progress: @escaping @Sendable (Double) -> Void,
    preferredSong: @Sendable (Song) async throws -> Song = { try await MusicRepository.shared.preferredPlaybackSong($0) },
    resolve: @Sendable (String) async throws -> ResolvedStream = { try await MusicRepository.shared.downloadStream($0) },
    transfer: @Sendable (ResolvedStream, String, @escaping @Sendable (Double) -> Void) async throws -> URL = {
      try await download($0, videoId: $1, progress: $2)
    },
    fallback: @Sendable (String) async throws -> URL = { try await downloadSABR($0) }
  ) async throws -> URL {

    let selected = try await preferredSong(song)
    try Task.checkCancellation()
    let stream: ResolvedStream
    do { stream = try await resolve(selected.id) }
    catch NetworkError.ageRestricted { throw NetworkError.ageRestricted }
    catch {
      try Task.checkCancellation()
      let resolutionFailure = error
      do {
        let output = try await fallback(selected.id)
        progress(1)
        return output
      } catch {
        throw NetworkError.keepRefusal(resolutionFailure, ifMaskedBy: error)
      }
    }

    return try await transfer(stream, selected.id, progress)
  }
  static func downloadAddon(
    _ stream: ResolvedStream, progress: (@Sendable (Double) -> Void)? = nil,
    send: @Sendable (URLRequest) async throws -> (URL, URLResponse) = {
      try await URLSession.shared.download(for: $0)
    }
  ) async throws -> URL {
    guard stream.mime?.contains("mpegurl") != true,
      stream.mime?.contains("dash") != true
    else {
      throw AddonError.unsupported("Offline downloads of addon playlists are not available on iOS yet.")
    }
    var request = URLRequest(url: stream.url)
    request.timeoutInterval = 60
    stream.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
    let temporary: URL
    let response: URLResponse
    do { (temporary, response) = try await send(request) }
    catch is CancellationError { throw CancellationError() }
    catch {
      try Task.checkCancellation()
      throw AddonError.transport
    }
    defer { try? FileManager.default.removeItem(at: temporary) }
    try Task.checkCancellation()
    guard let http = response as? HTTPURLResponse else { throw AddonError.invalidResponse }
    guard http.statusCode == 200 else {
      if http.statusCode == 404 { throw AddonError.notFound }
      if http.statusCode >= 500 { throw AddonError.unavailable(http.statusCode) }
      throw AddonError.rejected(http.statusCode)
    }
    let count = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard count > 0, response.expectedContentLength <= 0 || Int64(count) == response.expectedContentLength
    else { throw AddonError.invalidResponse }
    let ext = audioExtension(mime: stream.mime ?? response.mimeType, url: stream.url)
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(ext)
    try FileManager.default.moveItem(at: temporary, to: output)
    progress?(1)
    return output
  }
  static func audioExtension(mime: String?, url: URL? = nil) -> String {
    let mime = mime?.lowercased() ?? ""
    if mime.contains("flac") { return "flac" }
    if mime.contains("mpeg") { return "mp3" }
    if mime.contains("mp4") { return "m4a" }
    if mime.contains("aac") { return "aac" }
    if mime.contains("wav") { return "wav" }
    if mime.contains("aiff") { return "aiff" }
    if mime.contains("webm") { return "webm" }
    if let ext = url?.pathExtension.lowercased(),
      ["m4a", "mp3", "flac", "wav", "aac", "aif", "aiff", "caf", "webm", "opus", "ogg"].contains(ext)
    { return ext }
    return "audio"
  }
  struct ProgressiveSABR: Sendable {
    let url: URL
    let output: URL
    let port: Int32
  }

  static func startProgressiveSABR(_ videoId: String) throws -> ProgressiveSABR {
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    let port = videoId.withCString { video in
      output.path.withCString { path in amber_sabr_stream(video, path) }
    }
    guard port > 0, let url = URL(string: "http://127.0.0.1:\(port)/audio.m4a") else {
      throw NetworkError.download(Int(port), 0)
    }
    return .init(url: url, output: output, port: port)
  }

  static func startDirectProgressive(_ stream: ResolvedStream) throws -> ProgressiveSABR {
    guard let length = stream.contentLength, length > 0 else { throw NetworkError.noAudio }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    let agent = stream.headers["User-Agent"] ?? "Amber"
    let port = stream.url.absoluteString.withCString { url in
      agent.withCString { userAgent in
        output.path.withCString { path in
          amber_direct_stream(url, userAgent, path, length)
        }
      }
    }
    guard port > 0, let url = URL(string: "http://127.0.0.1:\(port)/audio.m4a") else {
      throw NetworkError.download(Int(port), 0)
    }
    return .init(url: url, output: output, port: port)
  }

  static func startFileProgressive(_ stream: ResolvedStream) throws -> ProgressiveSABR {
    guard let length = stream.contentLength, length > 0 else { throw NetworkError.noAudio }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    let port = output.path.withCString { path in
      amber_file_stream_start(path, length)
    }
    guard port > 0, let url = URL(string: "http://127.0.0.1:\(port)/audio.m4a") else {
      throw NetworkError.download(Int(port), 0)
    }
    return .init(url: url, output: output, port: port)
  }

  static func pump(_ stream: ResolvedStream, into progressive: ProgressiveSABR) async throws {
    guard let expected = stream.contentLength, expected > 0 else { throw NetworkError.noAudio }
    var request = URLRequest(url: stream.url)
    request.timeoutInterval = 60
    stream.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    let (bytes, response) = try await URLSession.shared.bytes(for: request)
    guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
      amber_file_stream_update(progressive.port, 0, -1)
      throw NetworkError.download((response as? HTTPURLResponse)?.statusCode ?? -1, 0)
    }
    let handle = try FileHandle(forWritingTo: progressive.output)
    var buffer = Data(capacity: 64 * 1024)
    var written: Int64 = 0
    do {
      for try await byte in bytes {
        buffer.append(byte)
        if buffer.count >= 64 * 1024 {
          try handle.write(contentsOf: buffer)
          written += Int64(buffer.count)
          buffer.removeAll(keepingCapacity: true)
          amber_file_stream_update(progressive.port, written, 0)
          try Task.checkCancellation()
        }
      }
      if !buffer.isEmpty {
        try handle.write(contentsOf: buffer)
        written += Int64(buffer.count)
      }
      try handle.close()
      guard written == expected else {
        amber_file_stream_update(progressive.port, written, -1)
        throw NetworkError.download(-1, written)
      }
      amber_file_stream_update(progressive.port, written, 1)
    } catch {
      try? handle.close()
      amber_file_stream_update(progressive.port, written, -1)
      throw error
    }
  }

  static func progressiveStatus(_ stream: ProgressiveSABR) -> Int32 {
    amber_sabr_stream_status(stream.port)
  }

  static func cancel(_ stream: ProgressiveSABR) {
    amber_sabr_stream_cancel(stream.port)
    try? FileManager.default.removeItem(at: stream.output)
  }

  static func startGrowingSABR(_ videoId: String) throws -> ProgressiveSABR {
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    let token = videoId.withCString { video in
      output.path.withCString { path in amber_sabr_download_start(video, path) }
    }
    guard token > 0 else { throw NetworkError.download(Int(token), 0) }
    return .init(url: output, output: output, port: token)
  }

  static func download(
    _ stream: ResolvedStream, videoId: String? = nil, progress: (@Sendable (Double) -> Void)? = nil
  )
    async throws -> URL
  {
    if let videoId {
      do {
        return try await downloadAndroidRanges(
          stream, videoId: videoId, progress: progress, resolve: { try await MusicRepository.shared.downloadStream($0) })
      } catch is CancellationError {
        throw CancellationError()
      } catch NetworkError.ageRestricted {
        throw NetworkError.ageRestricted
      } catch {
        try Task.checkCancellation()
        if isStorageFull(error) { throw CocoaError(.fileWriteOutOfSpace) }
        let transferFailure = error
        do {
          let output = try await downloadSABR(videoId)
          progress?(1)
          return output
        } catch {
          throw NetworkError.keepRefusal(transferFailure, ifMaskedBy: error)
        }
      }
    }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(stream.mime?.contains("mp4") == true ? "m4a" : "webm")
    do {
      if let total = stream.contentLength
        ?? URLComponents(url: stream.url, resolvingAgainstBaseURL: false)?.queryItems?
        .first(where: { $0.name == "clen" })?.value.flatMap(Int64.init), total > 0
      {


        let chunk: Int64 = 1024 * 1024
        let ranges = stride(from: Int64(0), to: total, by: Int(chunk)).enumerated().map {
          (index: $0.offset, start: $0.element, end: min(total - 1, $0.element + chunk - 1))
        }
        var pieces: [(Int, Data)] = []




        for range in ranges {
          var request = URLRequest(url: stream.url)
          request.timeoutInterval = 20
          stream.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
          request.setValue("bytes=\(range.start)-\(range.end)", forHTTPHeaderField: "Range")
          request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
          let (data, response) = try await URLSession.shared.data(for: request)
          guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode),
            data.count == Int(range.end - range.start + 1)
          else {
            throw NetworkError.download(
              (response as? HTTPURLResponse)?.statusCode ?? -1, range.start)
          }
          pieces.append((range.index, data))
          progress?(min(1, Double(pieces.reduce(0) { $0 + $1.1.count }) / Double(total)))
        }
        pieces.sort { $0.0 < $1.0 }
        var complete = Data(capacity: Int(total))
        for (_, data) in pieces { complete.append(data) }
        try complete.write(to: output, options: .atomic)
        progress?(1)
        return output
      }
      var request = URLRequest(url: stream.url)
      request.timeoutInterval = 20
      stream.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
      let (temporary, response) = try await URLSession.shared.download(for: request)
      try Task.checkCancellation()
      guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
        throw NetworkError.download((response as? HTTPURLResponse)?.statusCode ?? -1, 0)
      }
      try FileManager.default.moveItem(at: temporary, to: output)
      progress?(1)
      return output
    } catch {
      #if DEBUG
        print("Amber fast download failed: \(error)")
      #endif
      try? FileManager.default.removeItem(at: output)
      throw error
    }
  }



  static func replayExcerpt(_ stream: ResolvedStream) async throws -> URL {
    guard stream.mime?.hasPrefix("audio/mp4") == true, let total = stream.rangeContentLength, total > 0
    else { throw NetworkError.noAudio }
    let size = min(total, ResolvedStream.transferWindow(for: stream.rangeChunkSize))
    let data: Data
    let response: URLResponse
    if let prepared = stream.initialRange {
      (data, response) = try prepared.get()
    } else {
      let request = stream.rangeRequest(0...(size - 1), timeout: 8)
      (data, response) = try await URLSession.shared.data(for: request)
    }
    try validateAudioRange(data, response: response, position: 0, wanted: size, total: total)
    try Task.checkCancellation()
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    try data.write(to: output, options: .atomic)
    return output
  }

  static func downloadAndroidRanges(
    _ initial: ResolvedStream, videoId: String, progress: (@Sendable (Double) -> Void)?,
    firstChunk: (@Sendable (Data) async throws -> Void)? = nil,
    send: @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
      try await URLSession.shared.data(for: $0)
    },
    reportRefusal: @Sendable (ResolvedStream, String) async -> Void = {
      await InnertubeClient.shared.onPlaybackRefused($0, videoId: $1)
    },
    resolve: @Sendable (String) async throws -> ResolvedStream = {
      try await MusicRepository.shared.stream($0)
    }
  ) async throws -> URL {
    guard let total = initial.rangeContentLength, total > 0
    else { throw NetworkError.noAudio }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(initial.mime?.contains("mp4") == true ? "m4a" : "webm")
    var source = initial
    var position: Int64 = 0
    var reResolved = false

    do {
      guard FileManager.default.createFile(atPath: output.path, contents: nil) else {
        throw CocoaError(.fileWriteUnknown)
      }
      let file = try FileHandle(forWritingTo: output)
      defer { try? file.close() }
      while position < total {
        try Task.checkCancellation()
        let chunk = ResolvedStream.transferWindow(for: source.rangeChunkSize)
        let wanted = min(chunk, total - position)
        let request = source.rangeRequest(position...(position + wanted - 1), timeout: 20)
        let (data, response): (Data, URLResponse)
        if position == 0, let initialRange = source.initialRange {
          (data, response) = try initialRange.get()
          source.initialRange = nil
        } else {
          (data, response) = try await send(request)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        if [403, 404, 410].contains(status) {
          await reportRefusal(source, videoId)
          let refusal = NetworkError.download(status, position)
          guard !reResolved else { throw refusal }
          reResolved = true
          do {
            source = try await resolve(videoId)
          } catch {
            throw NetworkError.keepRefusal(refusal, ifMaskedBy: error)
          }
          guard let formatID = initial.formatID, source.contentLength == total,
            source.formatID == formatID, source.mime == initial.mime
          else {
            throw refusal
          }
          continue
        }
        try validateAudioRange(data, response: response, position: position, wanted: wanted, total: total)
        try Task.checkCancellation()
        try file.write(contentsOf: data)
        if position == 0, Int64(data.count) < total, data.count >= min(wanted, 128 * 1024) {
          try await firstChunk?(data)
        }
        position += Int64(data.count)
        progress?(min(1, Double(position) / Double(total)))
      }
      return output
    } catch {
      try? FileManager.default.removeItem(at: output)
      throw error
    }
  }

  private static func validateAudioRange(_ data: Data, response: URLResponse,
    position: Int64, wanted: Int64, total: Int64) throws {
    let http = response as? HTTPURLResponse
    let status = http?.statusCode ?? -1
    guard !data.isEmpty else { throw NetworkError.download(status, position) }
    if status == 200 && position == 0 && Int64(data.count) == total { return }
    let range = "bytes \(position)-\(position + Int64(data.count) - 1)/\(total)"
    guard status == 206, Int64(data.count) <= wanted,
      http?.value(forHTTPHeaderField: "Content-Range")?.caseInsensitiveCompare(range) == .orderedSame
    else { throw NetworkError.download(status, position) }
  }

  private static func downloadRefreshingSignedURL(
    _ initial: ResolvedStream, videoId: String, progress: (@Sendable (Double) -> Void)?
  ) async throws -> URL {
    guard
      let total = initial.contentLength
        ?? URLComponents(url: initial.url, resolvingAgainstBaseURL: false)?.queryItems?
        .first(where: { $0.name == "clen" })?.value.flatMap(Int64.init), total > 0
    else { return try await download(initial, progress: progress) }
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(initial.mime?.contains("mp4") == true ? "m4a" : "webm")



    let chunk: Int64 = 1024 * 1024
    let ranges = stride(from: Int64(0), to: total, by: Int(chunk)).enumerated().map {
      (index: $0.offset, start: $0.element, end: min(total - 1, $0.element + chunk - 1))
    }
    guard ranges.count <= 6 else { throw NetworkError.download(-1, 0) }
    var pieces: [(Int, Data)] = []
    for range in ranges {
      try Task.checkCancellation()
      var accepted: Data?
      var lastStatus = -1
      for attempt in 0..<6 where accepted == nil {
        let source: ResolvedStream
        do {
          source =
            range.index == 0 && attempt == 0
            ? initial : try await MusicRepository.shared.stream(videoId, variant: attempt)
        } catch { continue }
        guard source.contentLength == nil || source.contentLength == total,
          source.mime == nil || source.mime?.contains("audio/mp4") == true
        else { continue }
        var components = URLComponents(url: source.url, resolvingAgainstBaseURL: false)!
        var query = components.queryItems ?? []
        query.removeAll { $0.name == "range" || $0.name == "rn" || $0.name == "rbuf" }
        query.append(.init(name: "range", value: "\(range.start)-\(range.end)"))
        query.append(.init(name: "rn", value: "\(range.index)"))
        query.append(.init(name: "rbuf", value: "0"))
        components.queryItems = query
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 12
        source.headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        do {
          let (data, response) = try await URLSession.shared.data(for: request)
          lastStatus = (response as? HTTPURLResponse)?.statusCode ?? -1
          if [200, 206].contains(lastStatus), data.count == Int(range.end - range.start + 1) {
            accepted = data
          }
        } catch { continue }
      }
      guard let accepted else { throw NetworkError.download(lastStatus, range.start) }
      pieces.append((range.index, accepted))
      progress?(min(1, Double(pieces.reduce(0) { $0 + $1.1.count }) / Double(total)))
    }
    var complete = Data(capacity: Int(total))
    pieces.forEach { complete.append($0.1) }
    guard complete.count == Int(total) else {
      throw NetworkError.download(-1, Int64(complete.count))
    }
    try complete.write(to: output, options: .atomic)
    progress?(1)
    return output
  }
  static func downloadSABR(_ videoId: String) async throws -> URL {
    let stream = try startGrowingSABR(videoId)
    do {
      while progressiveStatus(stream) == 0 {
        try await Task.sleep(for: .milliseconds(100))
        try Task.checkCancellation()
      }
    } catch {
      cancel(stream)
      throw error
    }
    let status = progressiveStatus(stream)
    guard status == 1, FileManager.default.fileExists(atPath: stream.output.path) else {
      try? FileManager.default.removeItem(at: stream.output)
      throw NetworkError.download(Int(status), 0)
    }
    return stream.output
  }

  static func downloadSABRPreview(_ videoId: String) async throws -> URL {
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    let status = await Task.detached(priority: .userInitiated) {
      videoId.withCString { video in
        output.path.withCString { path in amber_sabr_preview(video, path) }
      }
    }.value
    guard status == 0, FileManager.default.fileExists(atPath: output.path) else {
      try? FileManager.default.removeItem(at: output)
      throw NetworkError.download(Int(status), 0)
    }
    return output
  }
  private static func contentLength(_ response: HTTPURLResponse) -> Int64? {
    guard let value = response.value(forHTTPHeaderField: "Content-Range"),
      let tail = value.split(separator: "/").last, tail != "*"
    else { return nil }
    return Int64(tail)
  }
}

enum DownloadAudioMetadata {
  static let version = 1

  static func fileName(song: Song, extension ext: String, directory: URL) -> String {
    func clean(_ value: String) -> String {
      let disallowed = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\"))
      let text = value.components(separatedBy: disallowed).joined(separator: " ")
        .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
      var shortened = ""
      for character in text {
        guard shortened.utf8.count + String(character).utf8.count <= 90 else { break }
        shortened.append(character)
      }
      return shortened
    }
    let title = clean(song.title)
    let artist = clean(song.artist)
    let stem = [artist, title.isEmpty ? "Audio" : title].filter { !$0.isEmpty }.joined(separator: " - ")
    var name = stem + "." + ext
    var suffix = 2
    while FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path) {
      name = stem + " (\(suffix))." + ext
      suffix += 1
    }
    return name
  }

  static func install(_ source: URL, song: Song, extension ext: String, directory: URL) throws -> URL {
    while true {
      let target = directory.appendingPathComponent(fileName(song: song, extension: ext, directory: directory))
      if renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 { return target }
      let code = errno
      if code == EEXIST { continue }
      throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
  }

  static func prepare(_ source: URL, song: Song) async throws -> URL {
    try Task.checkCancellation()
    let artwork = await artworkData(song.thumbnailURL)
    if source.pathExtension.lowercased() == "mp3" {
      return try await Task.detached(priority: .utility) {
        try writeMP3(source, song: song, artwork: artwork)
      }.value
    }
    let asset = AVURLAsset(url: source)
    guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    let types = await session.compatibleFileTypes
    guard types.contains(.m4a) else { throw CocoaError(.fileReadUnsupportedScheme) }
    var metadata = (try? await asset.load(.metadata)) ?? []
    let identifiers: Set<AVMetadataIdentifier> = [.commonIdentifierTitle, .commonIdentifierArtist,
      .commonIdentifierAlbumName, .commonIdentifierArtwork, .iTunesMetadataSongName,
      .iTunesMetadataArtist, .iTunesMetadataAlbum, .iTunesMetadataCoverArt]
    metadata.removeAll { $0.identifier.map { identifiers.contains($0) } ?? false }
    func text(_ identifier: AVMetadataIdentifier, _ value: String?) {
      guard let value, !value.isEmpty else { return }
      let item = AVMutableMetadataItem()
      item.identifier = identifier
      item.value = value as NSString
      item.dataType = kCMMetadataBaseDataType_UTF8 as String
      metadata.append(item)
    }
    text(.iTunesMetadataSongName, song.title)
    text(.iTunesMetadataArtist, song.artist)
    text(.iTunesMetadataAlbum, song.albumName)
    if let artwork {
      let item = AVMutableMetadataItem()
      item.identifier = .iTunesMetadataCoverArt
      item.dataType = kCMMetadataBaseDataType_JPEG as String
      item.value = artwork as NSData
      metadata.append(item)
    }
    session.metadata = metadata
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
    do {
      try await session.export(to: output, as: .m4a)
      try Task.checkCancellation()
      return output
    } catch {
      try? FileManager.default.removeItem(at: output)
      throw error
    }
  }

  private static func artworkData(_ url: URL?) async -> Data? {
    guard let url else { return nil }
    let data: Data?
    if url.isFileURL {
      data = await Task.detached(priority: .utility) {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
          size <= 20 * 1024 * 1024 else { return Data?.none }
        return try? Data(contentsOf: url)
      }.value
    } else {
      var request = URLRequest(url: url)
      request.timeoutInterval = 20
      if let (bytes, response) = try? await URLSession.shared.data(for: request),
        (response as? HTTPURLResponse)?.statusCode == 200, bytes.count <= 20 * 1024 * 1024 {
        data = bytes
      } else { data = nil }
    }
    guard let data else { return nil }
    return await Task.detached(priority: .utility) {
      guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 800,
          kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return Data?.none }
      let result = NSMutableData()
      guard let destination = CGImageDestinationCreateWithData(result, "public.jpeg" as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
      return CGImageDestinationFinalize(destination) ? result as Data : nil
    }.value
  }

  private static func writeMP3(_ source: URL, song: Song, artwork: Data?) throws -> URL {
    func integer(_ value: Int, syncsafe: Bool = false) -> Data {
      if syncsafe { return Data([21, 14, 7, 0].map { UInt8((value >> $0) & 127) }) }
      return Data([24, 16, 8, 0].map { UInt8((value >> $0) & 255) })
    }
    func frame(_ id: String, _ payload: Data) -> Data {
      Data(id.utf8) + integer(payload.count) + Data([0, 0]) + payload
    }
    func text(_ id: String, _ value: String?) -> Data {
      guard let value, !value.isEmpty else { return Data() }
      return frame(id, Data([1, 255, 254]) + (value.data(using: .utf16LittleEndian) ?? Data()) + Data([0, 0]))
    }
    var tags = text("TIT2", song.title) + text("TPE1", song.artist) + text("TALB", song.albumName)
    if let artwork { tags += frame("APIC", Data([0]) + Data("image/jpeg".utf8) + Data([0, 3, 0]) + artwork) }
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    let header = try input.read(upToCount: 10) ?? Data()
    var skip: UInt64 = 0
    if header.count == 10, header.prefix(3) == Data("ID3".utf8),
      header[6...9].allSatisfy({ $0 < 128 }) {
      skip = 10 + header[6...9].reduce(UInt64(0)) { ($0 << 7) | UInt64($1) }
      if header[3] == 4 && header[5] & 16 != 0 { skip += 10 }
    }
    try input.seek(toOffset: skip)
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
    FileManager.default.createFile(atPath: output.path, contents: nil)
    do {
      let writer = try FileHandle(forWritingTo: output)
      defer { try? writer.close() }
      try writer.write(contentsOf: Data("ID3".utf8) + Data([3, 0, 0]) + integer(tags.count, syncsafe: true) + tags)
      while let chunk = try input.read(upToCount: 256 * 1024), !chunk.isEmpty {
        try Task.checkCancellation()
        try writer.write(contentsOf: chunk)
      }
      return output
    } catch {
      try? FileManager.default.removeItem(at: output)
      throw error
    }
  }
}
