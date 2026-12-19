import AVFoundation
import AudioToolbox
import AmberAudioCore
import Synchronization

struct PlaybackBackdropAudioLevel: Equatable, Sendable {
  let bass: Float
  let detail: Float
  static let silence = Self(bass: 0, detail: 0)
}


final class PlaybackBackdropMeter: @unchecked Sendable {
  private let enabled = Atomic(false)
  private let restart = Atomic(false)
  private let published = Atomic<UInt64>(0)
  private var step = 1
  private var offset = 0
  private var window = 1
  private var coefficient: Float = 0
  private var lowLeft: Float = 0
  private var lowRight: Float = 0
  private var bassEnergy: Float = 0
  private var detailEnergy: Float = 0
  private var count = 0
  private var bass: Float = 0
  private var detail: Float = 0

  var level: PlaybackBackdropAudioLevel {
    guard enabled.load(ordering: .relaxed) else { return .silence }
    let value = published.load(ordering: .relaxed)
    return .init(bass: Float(bitPattern: UInt32(value >> 32)),
      detail: Float(bitPattern: UInt32(truncatingIfNeeded: value)))
  }

  func setEnabled(_ value: Bool) {
    guard value != enabled.load(ordering: .relaxed) else { return }
    if value {
      published.store(0, ordering: .relaxed)
      restart.store(true, ordering: .releasing)
    }
    enabled.store(value, ordering: .releasing)
  }

  func prepare(sampleRate: Double) {
    step = max(1, Int(sampleRate / 4_000))
    let rate = sampleRate / Double(step)
    window = max(1, Int(rate * 0.02))
    coefficient = Float(1 - exp(-2 * .pi * 160 / rate))
    reset()
  }

  func reset() {
    offset = 0
    count = 0
    lowLeft = 0
    lowRight = 0
    bassEnergy = 0
    detailEnergy = 0
    bass = 0
    detail = 0
    published.store(0, ordering: .relaxed)
  }

  func consume(_ samples: UnsafePointer<Int16>, frames: Int, channels: Int) {
    guard enabled.load(ordering: .acquiring) else { return }
    if restart.exchange(false, ordering: .acquiring) { reset() }
    var frame = offset
    while frame < frames {
      let left = Float(samples[frame * channels]) / 32768
      let right = channels == 2 ? Float(samples[frame * channels + 1]) / 32768 : left
      lowLeft += coefficient * (left - lowLeft)
      lowRight += coefficient * (right - lowRight)
      let highLeft = left - lowLeft
      let highRight = right - lowRight
      bassEnergy += lowLeft * lowLeft + lowRight * lowRight
      detailEnergy += highLeft * highLeft + highRight * highRight
      count += 1
      if count == window {
        bass = Self.envelope(bass, energy: bassEnergy, count: count, gain: 3.2)
        detail = Self.envelope(detail, energy: detailEnergy, count: count, gain: 2.3)
        published.store(UInt64(bass.bitPattern) << 32 | UInt64(detail.bitPattern), ordering: .relaxed)
        count = 0
        bassEnergy = 0
        detailEnergy = 0
      }
      frame += step
    }
    offset = frame - frames
  }

  private static func envelope(_ previous: Float, energy: Float, count: Int, gain: Float) -> Float {
    let rms = (energy / Float(2 * count)).squareRoot()
    let target = min(1, max(0, rms - 0.008) * gain)
    return previous + (target - previous) * (target > previous ? 0.34 : 0.10)
  }
}



final class AndroidPCMProcessor: @unchecked Sendable {
  let backdropMeter = PlaybackBackdropMeter()
  private let core = AndroidEffectProcessor()
  private let resetFlag = AmberAudioResetFlagCreate()!
  private var samples: UnsafeMutablePointer<Int16>?
  private var capacity = 0
  private var channels = 2
  private var interleaved = false
  private var configured = false
  private static let keys = [
    "radio", "bitcrusher", "wobble", "underwater", "telephone", "robot", "phaser", "stutter",
    "vibrato", "wahwah", "treble", "bass", "surround", "echo", "reverb", "chorus", "monster",
    "nightcore", "eightd", "vinyl", "karaoke", "punch", "scream", "crystal", "lofi", "teleport",
  ]

  deinit {
    samples?.deallocate()
    AmberAudioResetFlagDestroy(resetFlag)
  }

  func prepare(format: AVAudioFormat, maximumFrames: Int) throws {
    guard format.commonFormat == .pcmFormatFloat32, (1...2).contains(format.channelCount) else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
    }
    samples?.deallocate()
    channels = Int(format.channelCount)
    interleaved = format.isInterleaved
    capacity = maximumFrames * channels
    samples = .allocate(capacity: capacity)
    core.reset()
    core.configure(rate: Int32(format.sampleRate.rounded()), channels: Int32(channels))
    backdropMeter.prepare(sampleRate: format.sampleRate)
    configured = true
  }

  func setEffects(_ effects: Set<String>) {

    for key in Self.keys { core.toggleEffect(key: key, enabled: effects.contains(key)) }
  }



  func flush() { AmberAudioResetFlagRequest(resetFlag) }

  func process(_ data: UnsafeMutablePointer<AudioBufferList>, frames: Int) -> OSStatus {
    guard configured, let samples, frames * channels <= capacity else {
      return kAudioUnitErr_TooManyFramesToProcess
    }
    if AmberAudioResetFlagConsume(resetFlag) {
      core.flush()
      backdropMeter.reset()
    }
    let buffers = UnsafeMutableAudioBufferListPointer(data)
    guard !buffers.isEmpty, let firstData = buffers[0].mData else {
      return kAudioUnitErr_NoConnection
    }
    let first = firstData.assumingMemoryBound(to: Float.self)
    let second: UnsafeMutablePointer<Float>?
    if channels == 2 && !interleaved {
      guard buffers.count >= 2, let rightData = buffers[1].mData else {
        return kAudioUnitErr_NoConnection
      }
      second = rightData.assumingMemoryBound(to: Float.self)
    } else {
      second = nil
    }
    for frame in 0..<frames {
      let index = frame * channels
      samples[index] = Self.pcm16(first[interleaved ? index : frame])
      if channels == 2 {
        samples[index + 1] = Self.pcm16(interleaved ? first[index + 1] : second![frame])
      }
    }
    core.processPCM16(
      address: Int64(Int(bitPattern: samples)), sampleCount: Int32(frames * channels))
    backdropMeter.consume(samples, frames: frames, channels: channels)
    for frame in 0..<frames {
      let index = frame * channels
      first[interleaved ? index : frame] = Float(samples[index]) / 32768
      if channels == 2 {
        let right = Float(samples[index + 1]) / 32768
        if interleaved { first[index + 1] = right } else { second![frame] = right }
      }
    }
    return noErr
  }

  private static func pcm16(_ sample: Float) -> Int16 {
    guard sample.isFinite else { return 0 }
    return Int16(min(32767, max(-32768, Int(min(1, max(-1, sample)) * 32768))))
  }
}

private final class AndroidDSPRenderState: @unchecked Sendable {
  let processor = AndroidPCMProcessor()
  var buffer: AVAudioPCMBuffer?

  func render(
    flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, time: UnsafePointer<AudioTimeStamp>,
    frames: AUAudioFrameCount, data: UnsafeMutablePointer<AudioBufferList>,
    pull: AURenderPullInputBlock?
  ) -> AUAudioUnitStatus {
    guard let pull, let buffer, frames <= buffer.frameCapacity else {
      return kAudioUnitErr_NoConnection
    }
    let output = UnsafeMutableAudioBufferListPointer(data)
    let backing = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
    guard output.count == backing.count else { return kAudioUnitErr_FormatNotSupported }
    for index in output.indices {
      if output[index].mData == nil { output[index].mData = backing[index].mData }
      output[index].mDataByteSize = frames * output[index].mNumberChannels * 4
    }
    let status = pull(flags, time, frames, 0, data)
    guard status == noErr else { return status }
    return processor.process(data, frames: Int(frames))
  }
}

final class AndroidDSPAudioUnit: AUAudioUnit, @unchecked Sendable {
  private var input: AUAudioUnitBus!
  private var output: AUAudioUnitBus!
  private var inputs: AUAudioUnitBusArray!
  private var outputs: AUAudioUnitBusArray!
  private let state = AndroidDSPRenderState()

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
    try state.processor.prepare(format: output.format, maximumFrames: Int(maximumFramesToRender))
    state.buffer = AVAudioPCMBuffer(pcmFormat: output.format, frameCapacity: maximumFramesToRender)
  }

  override func deallocateRenderResources() {
    state.buffer = nil
    super.deallocateRenderResources()
  }

  override func reset() { state.processor.flush() }

  func setEffects(_ effects: Set<String>) { state.processor.setEffects(effects) }
  var backdropMeter: PlaybackBackdropMeter { state.processor.backdropMeter }

  override var internalRenderBlock: AUInternalRenderBlock {
    let state = state
    return { flags, time, frames, _, data, _, pull in
      state.render(flags: flags, time: time, frames: frames, data: data, pull: pull)
    }
  }
}

@MainActor
enum AndroidDSPFactory {
  private static let description = AudioComponentDescription(
    componentType: kAudioUnitType_Effect,
    componentSubType: 0x4270_4678, componentManufacturer: 0x4274_506c, componentFlags: 0,
    componentFlagsMask: 0)
  private static let registration: Void = {
    AUAudioUnit.registerSubclass(
      AndroidDSPAudioUnit.self, as: description, name: "Amber: Android PCM", version: 1)
  }()

  static func make() -> AVAudioUnitEffect {
    _ = registration
    return AVAudioUnitEffect(audioComponentDescription: description)
  }
}
