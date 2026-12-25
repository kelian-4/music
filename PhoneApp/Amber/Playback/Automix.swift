import Foundation

final class AutomixPlan: @unchecked Sendable {
  private let handle: OpaquePointer
  let fade: Double
  let cue: Double
  let end: Double
  let rate: Double
  let glide: Double
  let bridge: Double
  let hasEffect: Bool

  init(_ handle: OpaquePointer) {
    self.handle = handle
    var values = [Double](repeating: 0, count: 7)
    amber_mix_info(handle, &values)
    fade = values[0]
    cue = values[1]
    end = values[2]
    rate = min(max(values[3], 0.9), 1.1)
    glide = values[4]
    bridge = values[5]
    hasEffect = values[6] > 0.5
  }

  var needsTail: Bool { hasEffect || bridge > 0 }

  func renderTail(outgoing: URL, blendStart: Double) async -> URL? {
    await withCheckedContinuation { continuation in
      AutomixPlanner.queue.async {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("Automix", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appendingPathComponent(UUID().uuidString + ".wav")
        let done = amber_mix_render_tail(self.handle, outgoing.path, blendStart, output.path)
        continuation.resume(returning: done ? output : nil)
      }
    }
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
  let performance: UInt32
  let phraseBars: UInt32
  let albumSequential: Bool
  let outgoingSeconds: Double
  let incomingSeconds: Double
  let allowEffects: Bool
}

struct AutomixResult: Sendable {
  let plan: AutomixPlan
  let tail: URL?
  let blendStart: Double
}

enum AutomixPlanner {
  fileprivate static let queue = DispatchQueue(label: "Amber.automix", qos: .utility)
  nonisolated(unsafe) private static var configured: String?

  static func prepare(_ request: AutomixRequest) async -> AutomixResult? {
    let found: AutomixPlan? = await withCheckedContinuation { continuation in
      queue.async { continuation.resume(returning: planNow(request)) }
    }
    guard let plan = found else { return nil }
    let end = plan.end > 0 ? plan.end : request.outgoingSeconds
    let blendStart = max(0, end - plan.fade)
    guard plan.needsTail else { return AutomixResult(plan: plan, tail: nil, blendStart: blendStart) }
    guard end - plan.bridge <= request.outgoingSeconds + 0.5,
      let tail = await plan.renderTail(outgoing: request.outgoing, blendStart: blendStart)
    else { return nil }
    return AutomixResult(plan: plan, tail: tail, blendStart: blendStart)
  }

  static func best(current: String, candidates: String, currentText: String, texts: String,
    count: Int, fade: Double) async -> Int? {
    await withCheckedContinuation { continuation in
      queue.async {
        var order = [UInt32](repeating: 0, count: count)
        let found = amber_mix_rank(current, candidates, currentText, texts, fade, &order, count)
        continuation.resume(returning: found > 0 ? Int(order[0]) : nil)
      }
    }
  }

  private static func planNow(_ request: AutomixRequest) -> AutomixPlan? {
    let beat = DownloadableModel.beat.installed ? DownloadableModel.beat.location.path : ""
    let vocals = request.performance != 0 && DownloadableModel.vocals.installed ? DownloadableModel.vocals.location.path : ""
    if configured != beat + "|" + vocals {
      _ = amber_mix_configure(beat, vocals)
      configured = beat + "|" + vocals
    }
    guard let handle = amber_mix_plan(
      request.outgoing.path, request.incoming.path, request.outgoingText, request.incomingText,
      request.albumSequential, request.outgoingSeconds, request.incomingSeconds, request.allowEffects,
      request.performance, request.phraseBars)
    else { return nil }
    let plan = AutomixPlan(handle)
    return plan.fade > 0.5 ? plan : nil
  }
}
