import Foundation

final class AutomixPlan: @unchecked Sendable {
  private let handle: OpaquePointer
  let fade: Double
  let cue: Double
  let end: Double
  let rate: Double
  let glide: Double

  init(_ handle: OpaquePointer) {
    self.handle = handle
    var values = [Double](repeating: 0, count: 5)
    amber_mix_info(handle, &values)
    fade = values[0]
    cue = values[1]
    end = values[2]
    rate = min(max(values[3], 0.9), 1.1)
    glide = values[4]
  }

  deinit { amber_mix_free(handle) }

  func frame(_ progress: Double) -> (outGain: Float, inGain: Float, outLow: Float, outHigh: Float, inLow: Float, inHigh: Float) {
    var values = [Float](repeating: 0, count: 6)
    amber_mix_frame(handle, progress, fade, &values)
    return (values[0], values[1], values[2], values[3], values[4], values[5])
  }
}

struct AutomixRequest: Equatable, Sendable {
  let outgoing: URL
  let incoming: URL
  let outgoingText: String
  let incomingText: String
  let albumSequential: Bool
  let outgoingSeconds: Double
  let incomingSeconds: Double
}

enum AutomixPlanner {
  private static let queue = DispatchQueue(label: "Amber.automix", qos: .utility)
  nonisolated(unsafe) private static var configured: String?

  static func plan(_ request: AutomixRequest) async -> AutomixPlan? {
    await withCheckedContinuation { continuation in
      queue.async { continuation.resume(returning: planNow(request)) }
    }
  }

  private static func planNow(_ request: AutomixRequest) -> AutomixPlan? {
    let beat = DownloadableModel.beat.installed ? DownloadableModel.beat.location.path : ""
    let vocals = DownloadableModel.vocals.installed ? DownloadableModel.vocals.location.path : ""
    if configured != beat + "|" + vocals {
      _ = amber_mix_configure(beat, vocals)
      configured = beat + "|" + vocals
    }
    guard let handle = amber_mix_plan(
      request.outgoing.path, request.incoming.path, request.outgoingText, request.incomingText,
      request.albumSequential, request.outgoingSeconds, request.incomingSeconds)
    else { return nil }
    let plan = AutomixPlan(handle)
    return plan.fade > 0.5 ? plan : nil
  }
}
