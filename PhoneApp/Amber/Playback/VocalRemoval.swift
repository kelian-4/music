import AVFAudio
import CryptoKit
import Foundation
import Observation
import os

struct DownloadableModel: Sendable {
  let file: String
  let digest: String
  let remote: URL

  static let vocals = DownloadableModel(
    file: "vocals_umxhq_int8.onnx",
    digest: "7eba6bebce0cc2e2d3b5c0e490a8074e66ce27f64170c6802b245740dcaf21ef",
    remote: URL(string: "https://github.com/bagumamartin/BitChord/releases/download/model-umxhq-vocals-v1/vocals_umxhq_int8.onnx")!)
  static let beat = DownloadableModel(
    file: "beat_this_full_int8.onnx",
    digest: "9f10e5efa37d3e120da2121141825fe54b23b487b32dd25a54f89039fd8f85cb",
    remote: URL(string: "https://github.com/bagumamartin/BitChord/releases/download/model-beat-this-final0-v1/beat_this_full_int8.onnx")!)

  var location: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Models", isDirectory: true)
      .appendingPathComponent(file)
  }

  var installed: Bool { FileManager.default.fileExists(atPath: location.path) }
}

@MainActor @Observable
final class ModelStore {
  static let vocals = ModelStore(.vocals)
  static let beat = ModelStore(.beat)

  enum State: Equatable { case missing, downloading, ready, failed }

  private(set) var state: State = .missing
  @ObservationIgnored private let model: DownloadableModel

  private init(_ model: DownloadableModel) {
    self.model = model
    state = model.installed ? .ready : .missing
  }

  func download() {
    guard state != .downloading else { return }
    state = .downloading
    let model = model
    Task {
      do {
        let (temporary, response) = try await URLSession.shared.download(from: model.remote)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try await Self.install(temporary, model)
        state = .ready
      } catch {
        state = .failed
      }
    }
  }

  func remove() {
    try? FileManager.default.removeItem(at: model.location)
    if model.file == DownloadableModel.vocals.file { InstrumentalRenderer.clear() }
    state = .missing
  }

  @concurrent nonisolated private static func install(_ temporary: URL, _ model: DownloadableModel) async throws {
    defer { try? FileManager.default.removeItem(at: temporary) }
    let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
    let found = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard found == model.digest else { throw URLError(.cannotDecodeContentData) }
    var target = model.location
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.copyItem(at: temporary, to: target)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? target.setResourceValues(values)
  }
}

enum InstrumentalRenderer {
  nonisolated static var directory: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Instrumentals", isDirectory: true)
  }

  static func target(for source: URL) -> URL {
    directory.appendingPathComponent(AudioFileKey.make(source) + "-v2.m4a")
  }

  static func existing(for source: URL) -> URL? {
    let url = target(for: source)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  static func contains(_ url: URL) -> Bool {
    url.deletingLastPathComponent().lastPathComponent == "Instrumentals"
  }

  static func clear() {
    try? FileManager.default.removeItem(at: directory)
  }

  private static let queue = DispatchQueue(label: "Amber.vocal-removal", qos: .userInitiated)

  private static let generation = OSAllocatedUnfairLock(initialState: 0)

  static func cancel() {
    generation.withLock { $0 += 1 }
    amber_vocals_cancel()
  }

  static func render(_ source: URL) async -> URL? {
    cancel()
    let wanted = generation.withLock { $0 }
    return await withCheckedContinuation { continuation in
      queue.async {
        guard generation.withLock({ $0 }) == wanted else {
          continuation.resume(returning: nil)
          return
        }
        continuation.resume(returning: renderNow(source))
      }
    }
  }

  private static func renderNow(_ source: URL) -> URL? {
    if let ready = existing(for: source) { return ready }
    guard DownloadableModel.vocals.installed, let samples = stereo(source) else { return nil }
    var left = [Float](repeating: 0, count: samples.left.count)
    var right = [Float](repeating: 0, count: samples.right.count)
    let status = DownloadableModel.vocals.location.path.withCString { model in
      amber_vocals_remove(model, samples.left, samples.right, samples.left.count, &left, &right)
    }
    guard status == 0 else {
      Task { @MainActor in CrashDiagnostics.shared.note("karaoke: vocal removal failed with code \(status)") }
      return nil
    }
    let output = target(for: source)
    let partial = directory.appendingPathComponent("partial.m4a")
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try? FileManager.default.removeItem(at: partial)
      try write(left, right, to: partial)
      try FileManager.default.moveItem(at: partial, to: output)
    } catch {
      return nil
    }
    trim(keeping: output)
    return output
  }

  private static func stereo(_ source: URL) -> (left: [Float], right: [Float])? {
    guard let file = try? AVAudioFile(forReading: source),
      file.length > 0, Double(file.length) / file.processingFormat.sampleRate < 1_200,
      let output = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2),
      let converter = AVAudioConverter(from: file.processingFormat, to: output),
      let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_384),
      let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 16_384)
    else { return nil }
    var left: [Float] = []
    var right: [Float] = []
    let reader = ConverterInput(file: file, buffer: input)
    while true {
      var failure: NSError?
      let status = converter.convert(to: converted, error: &failure) { _, state in reader.next(state) }
      if status == .error { return nil }
      if let channels = converted.floatChannelData, converted.frameLength > 0 {
        let count = Int(converted.frameLength)
        left.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: count))
        right.append(contentsOf: UnsafeBufferPointer(start: channels[1], count: count))
      }
      if status == .endOfStream || converted.frameLength == 0 { break }
    }
    return left.isEmpty ? nil : (left, right)
  }

  private static func write(_ left: [Float], _ right: [Float], to url: URL) throws {
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100.0,
      AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 256_000,
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_384),
      let channels = buffer.floatChannelData else { throw CocoaError(.fileWriteUnknown) }
    var offset = 0
    while offset < left.count {
      let count = min(16_384, left.count - offset)
      for index in 0..<count {
        channels[0][index] = left[offset + index]
        channels[1][index] = right[offset + index]
      }
      buffer.frameLength = AVAudioFrameCount(count)
      try file.write(from: buffer)
      offset += count
    }
  }

  private static func trim(keeping: URL) {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey]
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: Array(keys)) else { return }
    let ordered = files.sorted {
      let a = (try? $0.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
      let b = (try? $1.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
      return a > b
    }
    for url in ordered.dropFirst(10) where url.lastPathComponent != keeping.lastPathComponent {
      try? FileManager.default.removeItem(at: url)
    }
  }
}

private final class ConverterInput: @unchecked Sendable {
  private let file: AVAudioFile
  private let buffer: AVAudioPCMBuffer

  init(file: AVAudioFile, buffer: AVAudioPCMBuffer) {
    self.file = file
    self.buffer = buffer
  }

  func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
    guard file.framePosition < file.length, (try? file.read(into: buffer)) != nil,
      buffer.frameLength > 0 else {
      status.pointee = .endOfStream
      return nil
    }
    status.pointee = .haveData
    return buffer
  }
}
