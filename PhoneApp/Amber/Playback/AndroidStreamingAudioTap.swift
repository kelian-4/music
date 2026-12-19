import AVFoundation
import MediaToolbox

private final class StreamingDSPState: @unchecked Sendable {
  let processor = AndroidPCMProcessor()
  var ready = false
}



@MainActor
final class AndroidStreamingAudioTap {
  private let state = StreamingDSPState()
  private var tap: MTAudioProcessingTap?

  var backdropMeter: PlaybackBackdropMeter { state.processor.backdropMeter }
  func setEffects(_ effects: Set<String>) { state.processor.setEffects(effects) }

  func attach(to item: AVPlayerItem) async throws {
    let tracks = try await item.asset.loadTracks(withMediaType: .audio)
    try Task.checkCancellation()
    guard let track = tracks.first else { return }
    let retained = Unmanaged.passRetained(state)
    var callbacks = MTAudioProcessingTapCallbacks(
      version: kMTAudioProcessingTapCallbacksVersion_0,
      clientInfo: retained.toOpaque(),
      init: { _, info, storage in storage.pointee = info },
      finalize: { tap in
        Unmanaged<StreamingDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
      },
      prepare: { tap, maximum, description in
        let state = Unmanaged<StreamingDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
          .takeUnretainedValue()
        guard let format = AVAudioFormat(streamDescription: description) else { return }
        do {
          try state.processor.prepare(format: format, maximumFrames: maximum)
          state.ready = true
        } catch { state.ready = false }
      },
      unprepare: { tap in
        let state = Unmanaged<StreamingDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
          .takeUnretainedValue()
        state.ready = false
      },
      process: { tap, requested, _, buffers, actual, flags in
        let status = MTAudioProcessingTapGetSourceAudio(tap, requested, buffers, flags, nil, actual)
        guard status == noErr else {
          actual.pointee = 0
          return
        }
        let state = Unmanaged<StreamingDSPState>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
          .takeUnretainedValue()
        guard state.ready else { return }
        if flags.pointee & kMTAudioProcessingTapFlag_StartOfStream != 0 { state.processor.flush() }
        _ = state.processor.process(buffers, frames: actual.pointee)
      })
    var created: MTAudioProcessingTap?
    let status = MTAudioProcessingTapCreate(
      kCFAllocatorDefault, &callbacks,
      kMTAudioProcessingTapCreationFlag_PreEffects, &created)
    guard status == noErr, let created else {
      retained.release()
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
    let tap = created
    let parameters = AVMutableAudioMixInputParameters(track: track)
    parameters.audioTapProcessor = tap
    let mix = AVMutableAudioMix()
    mix.inputParameters = [parameters]
    item.audioMix = mix
    self.tap = tap
  }
}
