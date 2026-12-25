import AVFAudio
import CryptoKit
import Foundation
import Observation

struct TrackAnalysis: Codable, Sendable {
  var duration: Double
  var lufs: Double?
  var peak: Double?
  var start: Double
  var end: Double
  var silences: [[Double]]

  var gainDecibels: Double {
    guard let lufs else { return 0 }
    let wanted = min(max(-14 - lufs, -15), 15)
    guard let peak else { return wanted }
    return min(wanted, -0.5 - peak)
  }
}

enum AudioFileKey {
  static func make(_ url: URL) -> String {
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    let digest = SHA256.hash(data: Data("\(url.lastPathComponent)|\(size)".utf8))
    return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
  }
}

enum AlbumLoudness {
  private static let key = "album_track_gains"

  static func gain(album: String, song: String, analysis: TrackAnalysis) -> Double {
    var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Double]] ?? [:]
    var tracks = all[album] ?? [:]
    if analysis.lufs != nil, tracks[song] != analysis.gainDecibels {
      tracks[song] = analysis.gainDecibels
      all[album] = tracks
      UserDefaults.standard.set(all, forKey: key)
    }
    guard !tracks.isEmpty else { return analysis.gainDecibels }
    let power = tracks.values.reduce(0) { $0 + pow(10, -$1 / 10) } / Double(tracks.count)
    let shared = -10 * log10(power)
    guard let peak = analysis.peak else { return shared }
    return min(shared, -0.5 - peak)
  }
}

actor TrackAnalyzer {
  static let shared = TrackAnalyzer()
  private let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Analysis", isDirectory: true)

  func analysis(for url: URL) -> TrackAnalysis? {
    let target = root.appendingPathComponent(AudioFileKey.make(url) + ".json")
    if let data = try? Data(contentsOf: target),
      let value = try? JSONDecoder().decode(TrackAnalysis.self, from: data) { return value }
    guard let value = Self.measure(url) else { return nil }
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try? JSONEncoder().encode(value).write(to: target, options: .atomic)
    return value
  }

  private static func measure(_ url: URL) -> TrackAnalysis? {
    guard let file = try? AVAudioFile(forReading: url) else { return nil }
    let format = file.processingFormat
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384),
      let handle = amber_analysis_new(UInt32(format.sampleRate)) else { return nil }
    var interleaved = [Float](repeating: 0, count: 32_768)
    while file.framePosition < file.length {
      guard (try? file.read(into: buffer)) != nil, buffer.frameLength > 0,
        let channels = buffer.floatChannelData else { break }
      let frames = Int(buffer.frameLength)
      let right = format.channelCount > 1 ? channels[1] : channels[0]
      for index in 0..<frames {
        interleaved[index * 2] = channels[0][index]
        interleaved[index * 2 + 1] = right[index]
      }
      interleaved.withUnsafeBufferPointer { amber_analysis_push(handle, $0.baseAddress, frames) }
    }
    guard let text = amber_analysis_finish(handle) else { return nil }
    defer { amber_analysis_free(text) }
    return try? JSONDecoder().decode(TrackAnalysis.self, from: Data(String(cString: text).utf8))
  }
}

enum NonMusicSegments {
  private struct Entry: Decodable { let segment: [Double] }

  static func fetch(_ videoId: String) async -> [[Double]] {
    var components = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments")!
    components.queryItems = [
      URLQueryItem(name: "videoID", value: videoId),
      URLQueryItem(name: "category", value: "music_offtopic"),
    ]
    guard let url = components.url,
      let (data, response) = try? await URLSession.shared.data(from: url),
      (response as? HTTPURLResponse)?.statusCode == 200,
      let entries = try? JSONDecoder().decode([Entry].self, from: data)
    else { return [] }
    return entries.map(\.segment).filter { $0.count == 2 && $0[1] > $0[0] }
  }
}
