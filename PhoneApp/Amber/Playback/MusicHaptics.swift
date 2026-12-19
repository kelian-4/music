import AVFoundation
import CoreHaptics
import Observation
import QuartzCore

struct MusicHapticFrame: Sendable, Equatable {
  var intensity: Float
  var sharpness: Float
  var transient: Float
  static let silent = Self(intensity: 0, sharpness: 0, transient: 0)
}

struct MusicHapticTimeline: Sendable {
  static let interval = 0.02
  let frames: [MusicHapticFrame]
  let duration: Double

  func sample(at position: Double) -> MusicHapticFrame {
    guard position.isFinite, position >= 0, position < duration, !frames.isEmpty else { return .silent }
    let coordinate = position / Self.interval
    let index = min(Int(coordinate), frames.count - 1)
    let next = min(index + 1, frames.count - 1)
    let fraction = Float(coordinate - floor(coordinate))
    let a = frames[index], b = frames[next]
    return MusicHapticFrame(intensity: a.intensity + (b.intensity - a.intensity) * fraction,
      sharpness: a.sharpness + (b.sharpness - a.sharpness) * fraction, transient: 0)
  }

  struct Point: Sendable { let time: Double; let value: MusicHapticFrame }
  struct Pulse: Sendable { let time: Double; let intensity: Float; let sharpness: Float }
  struct Window: Sendable { let points: [Point]; let pulses: [Pulse] }

  func window(position: Double, rate: Double, duration: Double) -> Window {
    guard position.isFinite, position >= 0, rate.isFinite, rate > 0,
      duration.isFinite, duration > 0, duration <= 1 else { return Window(points: [], pulses: []) }
    let steps = max(1, Int(ceil(duration / Self.interval)))
    let points = (0...steps).map { step in
      let time = min(duration, Double(step) * duration / Double(steps))
      return Point(time: time, value: sample(at: position + time * rate))
    }
    let end = min(self.duration, position + duration * rate)
    guard position < end else { return Window(points: points, pulses: []) }
    let lower = max(0, Int(ceil(position / Self.interval - 0.0000001)))
    let upper = min(frames.count, Int(ceil(end / Self.interval - 0.0000001)))
    let pulses: [Pulse] = lower < upper ? (lower..<upper).compactMap { index in
      let frame = frames[index]
      guard frame.transient > 0 else { return nil }
      return Pulse(time: max(0, (Double(index) * Self.interval - position) / rate),
        intensity: frame.transient, sharpness: frame.sharpness)
    } : []
    return Window(points: points, pulses: pulses)
  }

  func pattern(position: Double, rate: Double, duration: Double) throws -> CHHapticPattern {
    let window = window(position: position, rate: rate, duration: duration)
    let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
      CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
      CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
    ], relativeTime: 0, duration: duration)
    let curves = [
      CHHapticParameterCurve(parameterID: .hapticIntensityControl,
        controlPoints: window.points.map { .init(relativeTime: $0.time, value: $0.value.intensity) }, relativeTime: 0),
      CHHapticParameterCurve(parameterID: .hapticSharpnessControl,
        controlPoints: window.points.map { .init(relativeTime: $0.time, value: $0.value.sharpness - 0.5) }, relativeTime: 0),
    ]
    let pulses = window.pulses.map { pulse in
      CHHapticEvent(eventType: .hapticTransient, parameters: [
        CHHapticEventParameter(parameterID: .hapticIntensity, value: pulse.intensity),
        CHHapticEventParameter(parameterID: .hapticSharpness, value: pulse.sharpness),
      ], relativeTime: pulse.time)
    }
    return try CHHapticPattern(events: [event] + pulses, parameterCurves: curves)
  }

  static func read(_ url: URL) throws -> Self {
    let audio = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
    let format = audio.processingFormat
    guard format.sampleRate > 0, (1...8).contains(format.channelCount),
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)
    else { throw CocoaError(.fileReadCorruptFile) }
    var extractor = MusicHapticExtractor(sampleRate: format.sampleRate, channels: Int(format.channelCount))
    while audio.framePosition < audio.length {
      try Task.checkCancellation()
      try audio.read(into: buffer)
      guard buffer.frameLength > 0 else { break }
      extractor.consume(buffer)
    }
    return extractor.finish()
  }
}

struct MusicHapticExtractor {
  private let sampleRate: Double
  private let channels: Int
  private let windowLength: Int
  private let lowPassCoefficient: Double
  private var lowPass: [Double]
  private var count = 0
  private var total = 0
  private var energy = 0.0
  private var bassEnergy = 0.0
  private var trebleEnergy = 0.0
  private var average = 0.0
  private var envelope = 0.0
  private var lastPulse = -Double.infinity
  private var frames: [MusicHapticFrame] = []

  init(sampleRate: Double, channels: Int) {
    self.sampleRate = sampleRate
    self.channels = channels
    windowLength = max(1, Int((sampleRate * MusicHapticTimeline.interval).rounded()))
    lowPassCoefficient = 1 - exp(-2 * .pi * 180 / sampleRate)
    lowPass = Array(repeating: 0, count: channels)
  }

  mutating func consume(_ buffer: AVAudioPCMBuffer) {
    guard buffer.format.commonFormat == .pcmFormatFloat32, !buffer.format.isInterleaved,
      Int(buffer.format.channelCount) == channels, buffer.format.sampleRate == sampleRate,
      let data = buffer.floatChannelData else { return }
    for index in 0..<Int(buffer.frameLength) {
      for channel in 0..<channels {
        let raw = Double(data[channel][index])
        let value = raw.isFinite ? min(1, max(-1, raw)) : 0
        lowPass[channel] += lowPassCoefficient * (value - lowPass[channel])
        energy += value * value
        bassEnergy += lowPass[channel] * lowPass[channel]
        let high = value - lowPass[channel]
        trebleEnergy += high * high
      }
      count += 1
      total += 1
      if count == windowLength { finishWindow() }
    }
  }

  private mutating func finishWindow() {
    guard count > 0 else { return }
    let divisor = Double(count * channels)
    let rms = sqrt(energy / divisor)
    let bass = sqrt(bassEnergy / divisor)
    let treble = sqrt(trebleEnergy / divisor)
    let target = rms < 0.00056 ? 0 : min(0.72, pow(max(0, rms - 0.001) * 2.3, 0.65) * 0.6 + bass * 0.35)
    let seconds = Double(count) / sampleRate
    let coefficient = exp(-seconds / (target > envelope ? 0.025 : 0.1))
    envelope = target + (envelope - target) * coefficient
    if rms < 0.00056, envelope < 0.003 { envelope = 0 }
    let sharpness = rms < 0.00056 ? 0 : min(0.85, max(0.1, treble / max(rms, 0.0001) * 0.65))
    let onset = max(0, rms - average * 1.2)
    let time = Double(frames.count) * MusicHapticTimeline.interval
    var transient: Float = 0
    if rms > 0.02, onset > 0.035, time - lastPulse >= 0.09 {
      transient = Float(min(0.85, 0.2 + onset * 2.5))
      lastPulse = time
    }
    average += (1 - exp(-seconds / 0.15)) * (rms - average)
    frames.append(MusicHapticFrame(intensity: Float(envelope), sharpness: Float(sharpness), transient: transient))
    energy = 0
    bassEnergy = 0
    trebleEnergy = 0
    count = 0
  }

  mutating func finish() -> MusicHapticTimeline {
    finishWindow()
    return MusicHapticTimeline(frames: frames, duration: Double(total) / sampleRate)
  }
}

@MainActor @Observable
final class MusicHapticsController {
  enum Status: Equatable { case unsupported, off, preparing, paused, playing, unavailable, failed }
  struct Clock { let position: Double; let rate: Double; let running: Bool }
  private struct Source: Equatable, Sendable { let url: URL; let recordingID: String }
  let supported: Bool
  private(set) var enabled: Bool
  private(set) var active = false
  private(set) var preparing = false
  private(set) var failure: String?
  private(set) var timeline: MusicHapticTimeline?
  @ObservationIgnored var clock: (() -> Clock)?
  private let preferences: UserDefaults?
  @ObservationIgnored private var source: Source?
  @ObservationIgnored private var foreground = true
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var analysisTask: Task<Void, Never>?
  @ObservationIgnored private var playbackTask: Task<Void, Never>?
  @ObservationIgnored private var engine: CHHapticEngine?
  @ObservationIgnored private var engineStarted = false
  @ObservationIgnored private var players: [(end: Double, player: any CHHapticPatternPlayer)] = []
  @ObservationIgnored private var nextStart = 0.0
  @ObservationIgnored private var lastClock: (time: Double, position: Double, rate: Double)?
  var status: Status {
    if !supported { return .unsupported }
    if !enabled { return .off }
    if failure != nil { return .failed }
    if active { return .playing }
    if preparing { return .preparing }
    if timeline == nil { return .unavailable }
    return .paused
  }

  init(preferences: UserDefaults? = .standard, supported: Bool = CHHapticEngine.capabilitiesForHardware().supportsHaptics) {
    self.preferences = preferences
    self.supported = supported
    enabled = preferences?.bool(forKey: "music_haptics_enabled") ?? false
  }

  deinit { analysisTask?.cancel(); playbackTask?.cancel() }

  func setEnabled(_ enabled: Bool) {
    guard !enabled || supported else { return }
    self.enabled = enabled
    preferences?.set(enabled, forKey: "music_haptics_enabled")
    failure = nil
    if enabled { prepare(); startClock() }
    else {
      generation += 1
      analysisTask?.cancel()
      preparing = false
      playbackTask?.cancel()
      playbackTask = nil
      suspendPlayback()
    }
  }

  func setSource(_ url: URL?, recordingID: String?) {
    let replacement = url.map { Source(url: $0, recordingID: recordingID ?? $0.absoluteString) }
    guard replacement != source else { return }
    let sameRecording = source != nil && replacement?.recordingID == source?.recordingID
    source = replacement
    generation += 1
    analysisTask?.cancel()
    preparing = false
    failure = nil
    if !sameRecording { timeline = nil; suspendPlayback() }
    if enabled { prepare(); startClock() }
  }

  func setForeground(_ value: Bool) {
    foreground = value
    if !value {
      playbackTask?.cancel()
      playbackTask = nil
      suspendPlayback()
    }
    else if enabled { startClock() }
  }

  func playbackStateChanged(_ playing: Bool) {
    if playing { startClock() }
    else {
      playbackTask?.cancel()
      playbackTask = nil
      suspendPlayback()
    }
  }

  func suspendPlayback() {
    for entry in players { try? entry.player.stop(atTime: CHHapticTimeImmediate) }
    players.removeAll()
    nextStart = 0
    lastClock = nil
    active = false
    if engineStarted { engine?.stop(completionHandler: nil); engineStarted = false }
  }

  private func prepare() {
    guard enabled, supported, let source else { return }
    preparing = true
    let ticket = generation
    analysisTask?.cancel()
    analysisTask = Task { [weak self] in
      let worker = Task.detached(priority: .utility) { try MusicHapticTimeline.read(source.url) }
      do {
        let result = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        guard let self, !Task.isCancelled, ticket == generation, self.source == source, enabled else { return }
        timeline = result
        preparing = false
        startClock()
      } catch {
        guard let self, !Task.isCancelled, ticket == generation else { return }
        preparing = false
        if timeline == nil { failure = error.localizedDescription }
      }
    }
  }

  private func startClock() {
    guard supported, enabled, foreground, timeline != nil,
      clock?().running == true, playbackTask == nil else { return }
    playbackTask = Task { [weak self] in
      while !Task.isCancelled {
        self?.update()
        do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
      }
    }
  }

  private func update() {
    guard foreground, enabled, failure == nil, let timeline, let clock = clock?(), clock.running,
      clock.position.isFinite, clock.position >= 0, clock.rate.isFinite, clock.rate > 0,
      clock.position < timeline.duration
    else { if engineStarted { suspendPlayback() }; return }
    do {
      if engine == nil {
        let created = try CHHapticEngine(audioSession: AVAudioSession.sharedInstance())
        created.playsHapticsOnly = true
        created.isAutoShutdownEnabled = true
        created.stoppedHandler = { [weak self] _ in Task { @MainActor in
          self?.engineStarted = false
          self?.players.removeAll()
          self?.nextStart = 0
          self?.active = false
        } }
        created.resetHandler = { [weak self] in Task { @MainActor in
          self?.engineStarted = false
          self?.players.removeAll()
          self?.nextStart = 0
          self?.active = false
        } }
        engine = created
      }
      guard let engine else { return }
      let now = CACurrentMediaTime()
      if let previous = lastClock,
        abs(clock.rate - previous.rate) > 0.0001
          || abs(clock.position - previous.position - (now - previous.time) * previous.rate) > 0.1 {
        suspendPlayback()
      }
      if !engineStarted { try engine.start(); engineStarted = true }
      let hapticNow = engine.currentTime
      lastClock = (now, clock.position, clock.rate)
      players.removeAll { $0.end < hapticNow }
      if nextStart < hapticNow { nextStart = hapticNow + 0.015 }
      while nextStart < hapticNow + 0.18 {
        let duration = 0.12
        let position = clock.position + (nextStart - hapticNow) * clock.rate
        let pattern = try timeline.pattern(position: position, rate: clock.rate, duration: duration)
        let player = try engine.makePlayer(with: pattern)
        try player.start(atTime: nextStart)
        players.append((nextStart + duration, player))
        nextStart += duration
      }
      if !active { active = true }
    } catch {
      failure = error.localizedDescription
      suspendPlayback()
    }
  }
}
