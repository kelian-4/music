import AVFAudio
import AudioToolbox
import CoreMotion
import os

struct AmberSoundSettings: Equatable, Sendable {
  var enhanced = false
  var preset: UInt32 = 0
  var wet: Float = 1
  var trims = [Float](repeating: 0, count: 8)
  var spatial = false

  static let presets = ["REFERENCE", "SPEAKER", "HEADPHONE", "DAC"]

  static func stored() -> AmberSoundSettings {
    let defaults = UserDefaults.standard
    var value = AmberSoundSettings()
    value.enhanced = defaults.string(forKey: "sound_mode") == "ENHANCED"
    value.preset = UInt32(presets.firstIndex(of: defaults.string(forKey: "clarity_preset") ?? "") ?? 0)
    value.wet = Float(defaults.object(forKey: "clarity_wet") as? Double ?? 1)
    let saved = (defaults.string(forKey: "clarity_trims") ?? "").split(separator: ",").compactMap { Float($0) }
    if saved.count == 8 { value.trims = saved }
    value.spatial = defaults.bool(forKey: "spatial_audio")
    return value
  }
}

private final class AmberSoundRenderState: @unchecked Sendable {
  private struct Pending {
    var settings = AmberSoundSettings.stored()
    var yaw: Float = 0
    var changed = true
    var flush = false
  }
  private let pending = OSAllocatedUnfairLock(initialState: Pending())
  private var sound: OpaquePointer?
  var buffer: AVAudioPCMBuffer?

  deinit { release() }

  func prepare(rate: Double) {
    release()
    sound = amber_sound_new(UInt32(rate.rounded()))
    pending.withLock { $0.changed = true }
  }

  func release() {
    if let sound { amber_sound_free(sound) }
    sound = nil
  }

  func apply(_ settings: AmberSoundSettings) {
    pending.withLock { $0.settings = settings; $0.changed = true }
  }
  func setYaw(_ yaw: Float) { pending.withLock { $0.yaw = yaw } }
  func flush() { pending.withLock { $0.flush = true } }

  func render(
    flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, time: UnsafePointer<AudioTimeStamp>,
    frames: AUAudioFrameCount, data: UnsafeMutablePointer<AudioBufferList>,
    pull: AURenderPullInputBlock?
  ) -> AUAudioUnitStatus {
    guard let pull, let buffer, frames <= buffer.frameCapacity else { return kAudioUnitErr_NoConnection }
    let output = UnsafeMutableAudioBufferListPointer(data)
    let backing = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    guard output.count == backing.count else { return kAudioUnitErr_FormatNotSupported }
    for index in output.indices {
      if output[index].mData == nil { output[index].mData = backing[index].mData }
      output[index].mDataByteSize = frames * output[index].mNumberChannels * 4
    }
    let status = pull(flags, time, frames, 0, data)
    guard status == noErr else { return status }
    guard let sound, output.count >= 2, let left = output[0].mData, let right = output[1].mData
    else { return noErr }
    _ = pending.withLockIfAvailableUnchecked { value in
      if value.changed {
        value.settings.trims.withUnsafeBufferPointer { trims in
          amber_sound_set(sound, value.settings.enhanced, value.settings.preset,
            value.settings.wet, trims.baseAddress, value.settings.spatial)
        }
        value.changed = false
      }
      if value.flush {
        amber_sound_flush(sound)
        value.flush = false
      }
      amber_sound_head(sound, value.yaw)
    }
    amber_sound_process(sound, left.assumingMemoryBound(to: Float.self),
      right.assumingMemoryBound(to: Float.self), Int(frames))
    return noErr
  }
}

final class AmberSoundAudioUnit: AUAudioUnit, @unchecked Sendable {
  private var input: AUAudioUnitBus!
  private var output: AUAudioUnitBus!
  private var inputs: AUAudioUnitBusArray!
  private var outputs: AUAudioUnitBusArray!
  private let state = AmberSoundRenderState()

  override init(
    componentDescription: AudioComponentDescription,
    options: AudioComponentInstantiationOptions = []
  ) throws {
    try super.init(componentDescription: componentDescription, options: options)
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    input = try AUAudioUnitBus(format: format)
    output = try AUAudioUnitBus(format: format)
    input.maximumChannelCount = 2
    output.maximumChannelCount = 2
    inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [input])
    outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [output])
    maximumFramesToRender = 4096
  }

  override var inputBusses: AUAudioUnitBusArray { inputs }
  override var outputBusses: AUAudioUnitBusArray { outputs }
  override var canProcessInPlace: Bool { true }

  override func allocateRenderResources() throws {
    guard input.format == output.format else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
    }
    try super.allocateRenderResources()
    state.prepare(rate: output.format.sampleRate)
    state.buffer = AVAudioPCMBuffer(pcmFormat: output.format, frameCapacity: maximumFramesToRender)
  }

  override func deallocateRenderResources() {
    state.buffer = nil
    state.release()
    super.deallocateRenderResources()
  }

  override func reset() { state.flush() }
  func apply(_ settings: AmberSoundSettings) { state.apply(settings) }
  func setYaw(_ yaw: Float) { state.setYaw(yaw) }

  override var internalRenderBlock: AUInternalRenderBlock {
    let state = state
    return { flags, time, frames, _, data, _, pull in
      state.render(flags: flags, time: time, frames: frames, data: data, pull: pull)
    }
  }
}

@MainActor
enum AmberSoundFactory {
  private static let description = AudioComponentDescription(
    componentType: kAudioUnitType_Effect,
    componentSubType: 0x416d_536e, componentManufacturer: 0x4274_506c, componentFlags: 0,
    componentFlagsMask: 0)
  private static let registration: Void = {
    AUAudioUnit.registerSubclass(
      AmberSoundAudioUnit.self, as: description, name: "Amber: Sound", version: 1)
  }()

  static func make() -> AVAudioUnitEffect {
    _ = registration
    return AVAudioUnitEffect(audioComponentDescription: description)
  }
}

final class HeadYawTracker: @unchecked Sendable {
  private let manager = CMHeadphoneMotionManager()
  private let queue: OperationQueue = {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    return queue
  }()
  private var reference: Double?
  private var running = false

  func start(_ update: @escaping @Sendable (Float) -> Void) {
    guard !running, CMHeadphoneMotionManager.authorizationStatus() != .denied,
      manager.isDeviceMotionAvailable
    else { return }
    running = true
    manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, _ in
      guard let self, let yaw = motion?.attitude.yaw else { return }
      let base = self.reference ?? yaw
      self.reference = base + (yaw - base) * 0.005
      var delta = yaw - base
      if delta > .pi { delta -= 2 * .pi }
      if delta < -.pi { delta += 2 * .pi }
      update(Float(min(max(delta / (.pi / 2), -1), 1)))
    }
  }

  func stop() {
    guard running else { return }
    running = false
    manager.stopDeviceMotionUpdates()
    queue.addOperation { [weak self] in self?.reference = nil }
  }
}
