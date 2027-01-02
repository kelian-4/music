import AVFoundation
import Darwin
import MediaPlayer
import Observation
import UIKit

private struct PlaybackCheckpoint: Codable, Equatable {
  let song: Song
  let position: Double
  let duration: Double
  let source: String
}

@MainActor @Observable
final class PlayerModel {
  enum LoadState: Equatable {
    case idle, resolving
    case downloading(Double)
    case ready
    case failed(String)
  }
  var queue: [Song] = [] {
    didSet {
      let previousID = oldValue.indices.contains(index) ? oldValue[index].videoId : nil
      let currentID = queue.indices.contains(index) ? queue[index].videoId : nil
      if previousID != currentID { presentationRevision &+= 1 }
      invalidateChangedUpcoming()
    }
  }
  var index = -1 {
    didSet { if index != oldValue { presentationRevision &+= 1 } }
  }
  var isPlaying = false {
    didSet {
      if isPlaying != oldValue {
        positionSampledAt = .now
        presentationRevision &+= 1
      }
    }
  }
  private(set) var positionSampledAt: Date = .now
  private(set) var presentationRevision: UInt64 = 0
  private(set) var seekRevision: UInt64 = 0
  var position: Double = 0 {
    didSet { positionSampledAt = .now }
  }
  var duration: Double = 0
  var loadState: LoadState = .idle {
    didSet {
      if loadState == .ready {
        savePlaybackCheckpoint(refreshClock: false)
        sequenceUpcoming()
        applyOutputSettings()
        prepareUpcoming()
      }
    }
  }
  private(set) var playWhenReady = false
  var showsPlayingIndicator: Bool {
    if case .failed = loadState { return false }
    return playWhenReady
  }
  var repeatMode = 0 { didSet { invalidateChangedUpcoming() } }
  var shuffle = false {
    didSet { if shuffle != oldValue { reorderUpcomingQueue() } }
  }
  private var unshuffledQueue: [Song]?
  var favoritePassage: ((String) -> FavoritePassage?)?
  private var passageAudition: (id: String, passage: FavoritePassage)?
  private var passageAuditionTicket: UUID?
  var isAuditioningPassage: Bool { passageAudition?.id == current?.id && isPlaying }
  private func configuredPassage(for id: String) -> FavoritePassage? {
    passageAudition?.id == id ? passageAudition?.passage : favoritePassage?(id)
  }
  func auditionFavoritePassage(start: Double, end: Double) {
    let candidate = FavoritePassage(start: start, end: end)
    guard let current, candidate.bounds(duration: duration) != nil else { return }
    passageAudition = (current.id, candidate)
    if let remote = streamingPlayer {
      pause()
      let ticket = UUID()
      passageAuditionTicket = ticket
      let generation = playbackGeneration
      remote.currentItem?.forwardPlaybackEndTime = CMTime(seconds: min(end, duration), preferredTimescale: 600)
      remote.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak remote] finished in
        Task { @MainActor in
          guard finished, let self, let remote, self.streamingPlayer === remote,
            self.playbackGeneration == generation, self.passageAuditionTicket == ticket else { return }
          self.position = start
          self.resume()
        }
      }
    } else {
      seek(start)
      resume()
    }
  }
  func endFavoritePassageAudition() {
    guard let audition = passageAudition else { return }
    passageAudition = nil
    passageAuditionTicket = nil
    guard current?.id == audition.id else { return }
    pause()
    seek(position)
  }
  func favoritePassageDidChange(for id: String) {
    guard current?.id == id else { return }
    endFavoritePassageAudition()
    guard loadState == .ready else { return }
    let bounds = passage(for: current, duration: duration)
    let target = bounds.map { $0.contains(position) ? position : $0.lowerBound } ?? position
    seek(target)
  }
  private func passage(for song: Song?, duration: Double) -> ClosedRange<Double>? {
    guard let song else { return nil }
    if let configured = configuredPassage(for: song.id)?.bounds(duration: duration) { return configured }
    guard AmberPlaybackPrefs.trimEdges, let found = analyses[song.id],
      abs(found.duration - duration) < 1, found.end - found.start > 5,
      found.start > 0 || found.end < duration - 0.05
    else { return nil }
    return found.start...min(found.end, duration)
  }

  @ObservationIgnored private var analyses: [String: TrackAnalysis] = [:]
  @ObservationIgnored private var albumGain: (song: String, value: Double)?
  @ObservationIgnored private var nonMusic: [String: [[Double]]] = [:]
  @ObservationIgnored private var requestedSegments: Set<String> = []
  @ObservationIgnored private var instrumentalRequest: URL?
  @ObservationIgnored private var instrumentalActive = false
  @ObservationIgnored private var instrumentalFailed: URL?
  private(set) var karaokeStatus: String?

  private func reportKaraoke(_ status: String?) {
    if karaokeStatus != status { karaokeStatus = status }
  }

  private func analyze(_ songID: String, _ url: URL) async {
    guard AmberPlaybackPrefs.needsAnalysis else { return }
    let source = InstrumentalRenderer.contains(url) ? nil : url
    guard let source, let found = await TrackAnalyzer.shared.analysis(for: source) else { return }
    analyses[songID] = found
  }

  private var dspEffects: Set<String> {
    instrumentalActive ? effects.subtracting(["karaoke"]) : effects
  }

  private func preferredFile(_ url: URL) -> URL {
    guard effects.contains("karaoke"), DownloadableModel.vocals.installed,
      let ready = InstrumentalRenderer.existing(for: url) else { return url }
    return ready
  }

  private func applyGain(_ target: AVAudioPlayerNode, songID: String?) {
    guard let unit = gainUnits[ObjectIdentifier(target)] else { return }
    var decibels = 0.0
    if AmberPlaybackPrefs.normalizes, !bitPerfectActive, let songID, let found = analyses[songID] {
      decibels = found.gainDecibels
      if AmberPlaybackPrefs.albumMode, let song = current, song.id == songID, let album = song.albumBrowseId ?? song.albumName {
        if albumGain?.song != songID {
          albumGain = (songID, AlbumLoudness.gain(album: album, song: songID, analysis: found))
        }
        decibels = albumGain?.value ?? decibels
      } else if AmberPlaybackPrefs.albumMode, let held = albumGain, held.song == songID {
        decibels = held.value
      }
    }
    let value = Float(decibels)
    if unit.globalGain != value { unit.globalGain = value }
  }

  private func maintainTrack() {
    applyGain(node, songID: current?.id)
    let rendered = file.map { InstrumentalRenderer.contains($0.url) } ?? false
    if rendered != instrumentalActive {
      instrumentalActive = rendered
      applySound()
    }
    maintainInstrumental()
    skipUnwanted()
  }

  private func maintainInstrumental() {
    let wanted = effects.contains("karaoke") && DownloadableModel.vocals.installed
    guard streamingPlayer == nil, !networkWarming, loadState == .ready, seekTask == nil,
      let song = current, let file else {
      reportKaraoke(wanted && current != nil ? String(localized: "Waiting for the song to load") : nil)
      return
    }
    if !wanted, instrumentalRequest != nil {
      instrumentalRequest = nil
      InstrumentalRenderer.cancel()
    }
    if !wanted {
      instrumentalFailed = nil
      reportKaraoke(nil)
    } else if InstrumentalRenderer.contains(file.url) {
      reportKaraoke(nil)
    } else if instrumentalFailed == file.url {
      reportKaraoke(String(localized: "Vocal removal failed"))
    } else {
      let percent = instrumentalRequest == file.url ? Int(amber_vocals_progress() / 10) : 0
      reportKaraoke(String(localized: "Removing vocals: \(percent)%"))
    }
    if InstrumentalRenderer.contains(file.url) {
      if !wanted, let original = localOrCachedURL(for: song), !InstrumentalRenderer.contains(original) {
        swapFile(original, songID: song.id)
      }
      return
    }
    guard wanted, instrumentalRequest != file.url else { return }
    let source = file.url
    instrumentalRequest = source
    Task { [weak self] in
      let output = await InstrumentalRenderer.render(source)
      guard let self, self.current?.id == song.id, self.file?.url == source,
        self.effects.contains("karaoke") else { return }
      if let output {
        self.swapFile(output, songID: song.id)
      } else if self.instrumentalRequest == source {
        self.instrumentalFailed = source
      }
    }
  }

  private func swapFile(_ url: URL, songID: String) {
    guard current?.id == songID, let replacement = try? AVAudioFile(forReading: url) else { return }
    instrumentalRequest = nil
    let resume = position
    file = replacement
    duration = Double(replacement.length) / replacement.processingFormat.sampleRate
    seek(resume)
  }

  private func skipUnwanted() {
    guard isPlaying, streamingPlayer == nil, seekTask == nil, renderResetTask == nil,
      passageAudition == nil, let song = current else { return }
    var ranges: [[Double]] = []
    if AmberPlaybackPrefs.skipSilence, let found = analyses[song.id], abs(found.duration - duration) < 1 {
      ranges += found.silences
    }
    if AmberPlaybackPrefs.skipNonMusic, song.isYouTube {
      if let segments = nonMusic[song.videoId] {
        ranges += segments
      } else if requestedSegments.insert(song.videoId).inserted {
        let id = song.videoId
        Task { [weak self] in
          let segments = await NonMusicSegments.fetch(id)
          self?.nonMusic[id] = segments
        }
      }
    }
    guard let range = ranges.first(where: { $0.count == 2 && position >= $0[0] && position < $0[1] - 0.5 })
    else { return }
    if range[1] >= duration - 1 {
      cancelScheduledUpcomingAudio()
      advanceAfterCurrentTrack()
    } else {
      seek(range[1])
    }
  }
  var autoplay = true
  var speed: Float = 1 {
    didSet {
      if !restoringSound { applySound(); persistSound() }
    }
  }
  var pitch: Int = 0 {
    didSet {
      if !restoringSound { applySound(); persistSound() }
    }
  }
  var effects: Set<String> = [] {
    didSet {
      if !restoringSound { applySound(); persistSound() }
    }
  }
  var volume: Float = 1 {
    didSet {
      if renderResetTask == nil { engine.mainMixerNode.outputVolume = volume }
      streamingPlayer?.volume = volume
    }
  }
  private var nowPlayingArtworkURL: URL?
  @ObservationIgnored var systemFavorite: (isOn: @MainActor (Song) -> Bool, toggle: @MainActor (Song) -> Void)?
  private var nowPlayingArtwork: MPMediaItemArtwork?
  private var nowPlayingArtworkTask: Task<Void, Never>?
  private var nowPlayingArtworkCache: [URL: MPMediaItemArtwork] = [:]
  private var nextSystemMetadataCheck = ContinuousClock.now
  private(set) var appIsInBackground = false
  var publishesSystemNowPlaying: Bool { current != nil }

  func setAppInBackground(_ background: Bool) {
    appIsInBackground = background
    if playWhenReady && !isPlaybackEngineActive {
      switch loadState {
      case .resolving, .downloading: protectPlaybackPreparation()
      default: break
      }
    }
    if background { savePlaybackCheckpoint() }
    updateNowPlaying()
  }
  var playbackSource = "Queue"
  var sleepEndsAt: Date?
  var downloadedFile: ((String) -> URL?)?
  var current: Song? { queue.indices.contains(index) ? queue[index] : nil }
  var canSkipPrevious: Bool { current != nil }
  var canSkipNext: Bool { current != nil }
  var playbackDiagnostics: String {
    streamingPlayer == nil ? "engine; \(loadState)" : "stream; \(loadState)"
  }
  func presentationPosition(at date: Date) -> Double {
    PlaybackPresentationClock.position(
      sampledPosition: position, sampledAt: positionSampledAt, frameAt: date,
      running: isPlaying && isPlaybackEngineActive, rate: Double(effectivePlaybackRate),
      duration: duration)
  }

  func renderedPlaybackPosition(at frame: Date) -> Double {
    guard isPlaying, !interrupted else { return position }
    let rate = Double(effectivePlaybackRate)
    let displayLead = frame.timeIntervalSinceNow
    if let streamingPlayer, streamingPlayer.timeControlStatus == .playing {
      let currentTime = streamingPlayer.currentTime().seconds
      if currentTime.isFinite {
        return PlaybackPresentationClock.renderedPosition(currentTime, elapsed: displayLead,
          rate: rate, duration: duration)
      }
    } else if !needsReschedule, engine.isRunning, node.isPlaying, let file,
      let render = node.lastRenderTime, render.isHostTimeValid,
      let time = node.playerTime(forNodeTime: render), time.sampleRate > 0 {
      let rendered = Double(startFrame) / file.processingFormat.sampleRate
        + Double(max(0, time.sampleTime)) / time.sampleRate
      let elapsed = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        - AVAudioTime.seconds(forHostTime: render.hostTime) + displayLead
      return PlaybackPresentationClock.renderedPosition(rendered, elapsed: max(0, elapsed),
        rate: rate, duration: duration)
    }
    return presentationPosition(at: frame)
  }

  var isPreparingFullNetworkAudio: Bool { networkWarming }
  var appliedPitchCents: Float { pitchUnit.pitch }
  var appliedPlaybackRate: Float { pitchUnit.rate }
  var appliedAndroidEffects: Set<String> { effects }
  var isPlaybackEngineActive: Bool {
    (renderResetTask == nil && engine.isRunning && node.isPlaying)
      || streamingPlayer?.timeControlStatus == .playing
  }

  #if DEBUG
    var nextAudioForAudit: String {
      if upcomingAudio != nil { return "prepared" }
      if upcomingTask != nil { return "in-flight" }
      return "none"
    }

    func isStoredForPlaybackAudit(_ song: Song) -> Bool { localOrCachedURL(for: song) != nil }

    func seedBackgroundPreparationForAudit(network: Bool = false, transport: Bool = false) async throws {
      volume = 0
      if network {
        let song = Song(videoId: "Ryg4YV4LmtY", title: "Boyfriend", artist: "Dove Cameron",
          durationText: "2:33", albumName: "Boyfriend - Single", videoThumbnail: false,
          isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
        autoplay = false
        play(song, context: [song])
        return
      }
      let url = try await Task.detached {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("background-preparation-audit.caf")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
        buffer.frameLength = 44100
        for frame in 0..<44100 {
          let sample = Float(0.05 * sin(2 * .pi * 440 * Double(frame) / 44100))
          for channel in 0..<2 { buffer.floatChannelData![channel][frame] = sample }
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        for _ in 0..<35 { try file.write(from: buffer) }
        return url
      }.value
      let song = Song(videoId: "background-preparation-audit",
        title: transport ? "First local track" : "Background preparation track",
        artist: "Reference Artist", durationText: "0:35", localFile: url.lastPathComponent)
      autoplay = false
      let second = Song(videoId: "transport-audit-two", title: "Second local track",
        artist: "Reference Artist", durationText: "0:35", localFile: url.lastPathComponent)
      play(song, context: transport ? [song, second] : [song])
      if transport { pause() }
    }
  #endif

  #if DEBUG


    func preferredStartupForAudit(song: Song, previewURL: URL, completeURL: URL) async throws
      -> (waiting: Bool, before: Double, after: Double) {
      stop()
      try await Self.activateAudioSession()
      configureQueue([song], start: 0)
      duration = song.durationSeconds
      playWhenReady = true
      networkWarming = true
      try await startStartupPreview(previewURL)
      let waiting = pendingNetworkSeek != nil && !node.isPlaying
      let before = position
      finishNetworkAudio(try AVAudioFile(forReading: completeURL))
      return (waiting, before, position)
    }

    func renderAudioForAudit(
      url: URL, outputRate: Double, seconds: Double,
      startupURL: URL? = nil, handoffAfter: Double = 1
    ) throws -> [Float] {
      stop()
      engine.stop()
      let output = AVAudioFormat(standardFormatWithSampleRate: outputRate, channels: 2)!
      try engine.enableManualRenderingMode(.offline, format: output, maximumFrameCount: 4096)
      defer {
        node.stop()
        engine.stop()
        engine.disableManualRenderingMode()
        isPlaying = false
        networkWarming = false
      }
      let audio = try AVAudioFile(forReading: url)
      let initial = try startupURL.map { try AVAudioFile(forReading: $0) } ?? audio
      file = initial
      playWhenReady = true
      schedule(initial, frame: 0, autoplay: true)
      networkWarming = startupURL != nil
      let buffer = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 4096)!
      var result: [Float] = []
      let target = Int(seconds * outputRate)
      var attempts = 0
      var handedOff = false
      while result.count < target && attempts < 1000 {
        attempts += 1
        if startupURL != nil, !handedOff, Double(result.count) >= handoffAfter * outputRate {
          finishNetworkAudio(audio)
          handedOff = true
        }
        let count = AVAudioFrameCount(min(4096, target - result.count))
        let status = try engine.renderOffline(count, to: buffer)
        if status == .success, let data = buffer.floatChannelData {
          result.append(
            contentsOf: UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        }
      }
      return result
    }

    func captureNetworkHandoffForAudit(
      url: URL, startupURL: URL, seconds: Double, handoffAfter: Double = 1
    ) async throws -> (rate: Double, samples: [Float]) {
      stop()
      try await Self.activateAudioSession()
      let capture = AuditAudioCapture()
      engine.mainMixerNode.installTap(onBus: 0, bufferSize: 512, format: nil) {
        @Sendable buffer, _ in
        capture.append(buffer)
      }
      defer {
        engine.mainMixerNode.removeTap(onBus: 0)
        stop()
      }
      let initial = try AVAudioFile(forReading: startupURL)
      let complete = try AVAudioFile(forReading: url)
      file = initial
      playWhenReady = true
      networkWarming = true
      schedule(initial, frame: 0, autoplay: true)
      try await Task.sleep(for: .seconds(handoffAfter))
      finishNetworkAudio(complete)
      try await Task.sleep(for: .seconds(max(0, seconds - handoffAfter)))
      return capture.result()
    }

    func captureGaplessQueueForAudit(songs: [Song], seconds: Double,
      alterAfter: Double? = nil, alteration: (@MainActor (PlayerModel) -> Void)? = nil
    ) async throws -> (rate: Double, samples: [Float], playedIDs: [String], queuedAhead: Bool,
      position: Double, duration: Double, captureGaps: [Range<Int>]) {
      stop()
      let capture = AuditAudioCapture(alignToHostTime: true)
      engine.mainMixerNode.installTap(onBus: 0, bufferSize: 256, format: nil) {
        @Sendable buffer, time in capture.append(buffer, at: time)
      }
      defer { engine.mainMixerNode.removeTap(onBus: 0); stop() }
      playQueue(songs)
      let deadline = ContinuousClock.now.advanced(by: .seconds(3))
      while (loadState != .ready || !isPlaying) && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
      }
      guard loadState == .ready, isPlaying else { throw PlaybackGraphFailure("Gapless audit did not start") }
      let began = ContinuousClock.now
      var ids: [String] = []
      var queuedAhead = false
      var altered = false
      while began.duration(to: .now) < .seconds(seconds) {
        if let id = current?.id, ids.last != id { ids.append(id) }
        queuedAhead = queuedAhead || upcomingScheduled
        if !altered, let alterAfter, began.duration(to: .now) >= .seconds(alterAfter) {
          alteration?(self)
          altered = true
        }
        try await Task.sleep(for: .milliseconds(5))
      }
      let result = capture.result()
      return (result.rate, result.samples, ids, queuedAhead, position, duration, capture.gaps())
    }

    func captureTrackSelectionForAudit(first: Song, second: Song, skip: Bool = false) async throws -> (rate: Double, samples: [Float], selectionFrame: Int) {
      stop()
      let capture = AuditAudioCapture(alignToHostTime: true)
      engine.mainMixerNode.installTap(onBus: 0, bufferSize: 256, format: nil) { @Sendable buffer, time in capture.append(buffer, at: time) }
      defer { engine.mainMixerNode.removeTap(onBus: 0); stop() }
      play(first, context: [first, second])
      let deadline = ContinuousClock.now.advanced(by: .seconds(3))
      while (loadState != .ready || !isPlaying) && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
      }
      guard loadState == .ready, isPlaying else { throw PlaybackGraphFailure("Initial audit recording did not start") }
      try await Task.sleep(for: .milliseconds(650))
      let boundary = capture.frame(at: mach_absolute_time())
      if skip { next() } else { play(second, context: [first, second]) }
      try await Task.sleep(for: .milliseconds(650))
      let newDeadline = ContinuousClock.now.advanced(by: .seconds(3))
      while (loadState != .ready || !isPlaying) && ContinuousClock.now < newDeadline {
        try await Task.sleep(for: .milliseconds(10))
      }
      guard loadState == .ready, isPlaying else { throw PlaybackGraphFailure("Next audit recording did not start") }
      try await Task.sleep(for: .milliseconds(250))
      let result = capture.result()
      return (result.rate, result.samples, boundary)
    }

    func simulateEngineConfigurationChangeForAudit() {
      engine.stop()
      node.stop()
      NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
    }

    func simulateAudioSessionFailureForAudit() {
      failPlayback(PlaybackGraphFailure("Audio session reactivation was refused"))
    }

    private final class AuditAudioCapture: @unchecked Sendable {
      private let lock = NSLock()
      private var samples: [Float] = []
      private var rate = 0.0
      private let alignToHostTime: Bool
      private var firstHostTime: UInt64?
      private var missingFrames: [Range<Int>] = []
      init(alignToHostTime: Bool = false) { self.alignToHostTime = alignToHostTime }
      func append(_ buffer: AVAudioPCMBuffer, at time: AVAudioTime? = nil) {
        guard let data = buffer.floatChannelData else { return }
        lock.lock()
        defer { lock.unlock() }
        rate = buffer.format.sampleRate
        var skip = 0
        if alignToHostTime, let time, time.isHostTimeValid {
          if firstHostTime == nil { firstHostTime = time.hostTime }
          let offset = Int(((AVAudioTime.seconds(forHostTime: time.hostTime)
            - AVAudioTime.seconds(forHostTime: firstHostTime!)) * rate).rounded())


          if offset > samples.count, offset - samples.count < Int(rate * 10) {
            missingFrames.append(samples.count..<offset)
            samples.append(contentsOf: repeatElement(0, count: offset - samples.count))
          } else if offset < samples.count { skip = min(Int(buffer.frameLength), samples.count - offset) }
        }
        samples.append(
          contentsOf: UnsafeBufferPointer(start: data[0] + skip, count: Int(buffer.frameLength) - skip))
      }
      func frame(at hostTime: UInt64) -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let firstHostTime, rate > 0 else { return samples.count }
        return max(0, Int(((AVAudioTime.seconds(forHostTime: hostTime)
          - AVAudioTime.seconds(forHostTime: firstHostTime)) * rate).rounded()))
      }
      func result() -> (rate: Double, samples: [Float]) {
        lock.lock()
        defer { lock.unlock() }
        return (rate, samples)
      }
      func gaps() -> [Range<Int>] { lock.withLock { missingFrames } }
    }
  #endif

  private let engine = AVAudioEngine()
  private var node = AVAudioPlayerNode()
  private var standbyNode = AVAudioPlayerNode()
  private let sourceMixer = AVAudioMixerNode()
  private struct UpcomingIdentity: Equatable {
    let generation: Int
    let index: Int
    let videoID: String
    let entryID: UUID?
  }
  @MainActor private final class UpcomingAudio {
    let song: Song
    let file: AVAudioFile
    init(song: Song, file: AVAudioFile) { self.song = song; self.file = file }
  }
  private struct UpcomingPreview: Sendable {
    let song: Song
    let data: Data
  }
  private var upcomingIdentity: UpcomingIdentity?
  private var upcomingTask: Task<UpcomingAudio, Error>?
  private var upcomingPreviews: AsyncStream<UpcomingPreview>?
  private var upcomingWatcher: Task<Void, Never>?
  private var upcomingAudio: UpcomingAudio?
  private var upcomingScheduled = false
  private let upcomingAudioRequest: (@Sendable (Song) async throws -> URL)?
  private let androidDSP = AndroidDSPFactory.make()
  private let equalizer = AVAudioUnitEQ(numberOfBands: 7)
  private let amberSound = AmberSoundFactory.make()
  private let headTracker = HeadYawTracker()
  private let tailFilter = AVAudioUnitEQ(numberOfBands: 2)
  private var graphRate = 0.0
  private var bitPerfectActive = false
  private var sessionSongIDs: Set<String> = []
  private var sequencedFor: String?
  private var sequencingTask: Task<Void, Never>?
  private var skipMixTask: Task<Void, Never>?
  private var gainUnits: [ObjectIdentifier: AVAudioUnitEQ] = [:]
  private var stretchUnits: [ObjectIdentifier: AVAudioUnitTimePitch] = [:]
  @ObservationIgnored private var glideTask: Task<Void, Never>?
  @ObservationIgnored private var mixRequest: AutomixRequest?
  @ObservationIgnored private var mixResult: AutomixResult?
  @ObservationIgnored private var recentEffects: [Bool] = []
  @ObservationIgnored private var scheduledEffect: Bool?
  @ObservationIgnored private var tailScheduled = false
  private let tailNode = AVAudioPlayerNode()
  @ObservationIgnored private var incomingStartFrame: AVAudioFramePosition = 0
  @ObservationIgnored private var scheduledMixRate = 1.0
  @ObservationIgnored private var scheduledGlide = 0.0
  private var backdropMeterEnabled = false
  private var engineBackdropMeter: PlaybackBackdropMeter? {
    (androidDSP.auAudioUnit as? AndroidDSPAudioUnit)?.backdropMeter
  }
  var backdropAudioLevel: PlaybackBackdropAudioLevel {
    guard isPlaying else { return .silence }
    return streamingEffects?.backdropMeter.level ?? engineBackdropMeter?.level ?? .silence
  }
  func setBackdropMeterEnabled(_ enabled: Bool) {
    backdropMeterEnabled = enabled
    engineBackdropMeter?.setEnabled(enabled)
    streamingEffects?.backdropMeter.setEnabled(enabled)
  }
  private let pitchUnit = AVAudioUnitTimePitch()
  private let varispeed = AVAudioUnitVarispeed()
  private var file: AVAudioFile?
  private var streamingPlayer: AVPlayer?
  private var streamingEffects: AndroidStreamingAudioTap?
  private var streamEndObserver: NSObjectProtocol?
  private var progressiveStream: NetworkAudioDownloader.ProgressiveSABR?
  private var startupPreviewURL: URL?
  private var listenBrainzSession = ListenBrainzPlaybackSession()
  private let scrobblePreferences: UserDefaults?
  private var listeningRecorder = ListeningRecorder()
  private var lastListeningSample: Date?
  private var startFrame: AVAudioFramePosition = 0
  private var timer: Timer?
  private var loadTask: Task<Void, Never>?
  @ObservationIgnored private var renderResetTask: Task<Void, Never>?
  private enum RenderReset { case seek, preparedTrack, selection }
  @ObservationIgnored private var renderResetMode = RenderReset.seek
  @ObservationIgnored private var seekTask: Task<Void, Never>?
  @ObservationIgnored private var preparationExecution: PlaybackPreparationExecution?
  private var radioTask: Task<Void, Never>?
  @ObservationIgnored private var collectionTask: Task<Void, Never>?
  @ObservationIgnored private var collectionGeneration = 0
  private let cache: AudioCacheStore
  private let repo = MusicRepository.shared
  private let addonStream: @Sendable (SourceTrackKey) async throws -> ResolvedStream
  private let addonDownload: @Sendable (ResolvedStream) async throws -> URL
  private var networkWarming = false
  private var pendingNetworkSeek: Double?
  private var playbackGeneration = 0
  private var scheduleGeneration = 0
  private var needsReschedule = false
  private var interrupted = false
  private var resumeAfterInterruption = false
  private var recoveryGeneration = 0
  private var recoveryTask: Task<Void, Never>?
  private let lifetime = PlaybackObserverLifetime()
  private var streamStateObservation: NSKeyValueObservation?
  private var streamStatusObservation: NSKeyValueObservation?
  private let preferredSong: @Sendable (Song) async throws -> Song
  @ObservationIgnored private let soundPreferences: UserDefaults?
  @ObservationIgnored private let playbackPreferences: UserDefaults?
  @ObservationIgnored private var lastPlaybackCheckpoint: PlaybackCheckpoint?
  private static let playbackCheckpointKey = "player_playback_checkpoint"
  @ObservationIgnored private var restoringSound = true

  init(
    scrobblePreferences: UserDefaults? = .standard,
    soundPreferences: UserDefaults? = .standard,
    playbackPreferences: UserDefaults? = nil,
    addonStream: @escaping @Sendable (SourceTrackKey) async throws -> ResolvedStream = {
      if $0.sourceID == WebDavSource.sourceID { return try WebDavSource.stream($0) }
      return try await AudioSourceRegistry.shared.stream($0).resolved()
    },
    addonDownload: @escaping @Sendable (ResolvedStream) async throws -> URL = {
      try await NetworkAudioDownloader.downloadAddon($0)
    },
    upcomingAudioRequest: (@Sendable (Song) async throws -> URL)? = nil,
    preferredSong: @escaping @Sendable (Song) async throws -> Song = {
      try await MusicRepository.shared.preferredPlaybackSong($0)
    }
  ) {
    #if DEBUG
      let auditCache = ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency")
        ? FileManager.default.temporaryDirectory.appendingPathComponent("audio-audit-\(UUID().uuidString)")
        : nil
      cache = AudioCacheStore(root: auditCache)
    #else
      cache = AudioCacheStore()
    #endif
    self.addonStream = addonStream
    self.addonDownload = addonDownload
    self.preferredSong = preferredSong
    self.upcomingAudioRequest = upcomingAudioRequest
    self.scrobblePreferences = scrobblePreferences
    self.soundPreferences = soundPreferences
    self.playbackPreferences = playbackPreferences
    [node, standbyNode, tailNode, sourceMixer, androidDSP, amberSound, equalizer, pitchUnit, varispeed].forEach(engine.attach)
    for player in [node, standbyNode] {
      let gain = AVAudioUnitEQ(numberOfBands: 2)
      gain.bands[0].filterType = .lowPass
      gain.bands[1].filterType = .highPass
      let stretch = AVAudioUnitTimePitch()
      stretch.bypass = true
      engine.attach(gain)
      engine.attach(stretch)
      gainUnits[ObjectIdentifier(player)] = gain
      stretchUnits[ObjectIdentifier(player)] = stretch
    }
    tailFilter.bands[0].filterType = .lowPass
    tailFilter.bands[1].filterType = .highPass
    engine.attach(tailFilter)
    gainUnits[ObjectIdentifier(tailNode)] = tailFilter
    connectGraph(rate: 44100)
    let savedEffects = Set(soundPreferences?.stringArray(forKey: "sound_effects") ?? [])
      .intersection(AudioEffectOption.all.map(\.id))
    effects = savedEffects
    equalizerEnabled = soundPreferences?.bool(forKey: "equalizer_enabled") ?? false
    crossfadeSeconds = soundPreferences?.double(forKey: "crossfade_seconds") ?? 0
    let savedBands = (soundPreferences?.string(forKey: "equalizer_bands") ?? "").split(separator: ",").compactMap { Double($0) }
    if savedBands.count == Self.equalizerFrequencies.count { equalizerBands = savedBands }
    restoringSound = false
    applySound()
    applyEqualizer()
    applyOutputSettings()
    engine.mainMixerNode.outputVolume = volume
    if let data = playbackPreferences?.data(forKey: Self.playbackCheckpointKey),
      let checkpoint = try? JSONDecoder().decode(PlaybackCheckpoint.self, from: data),
      !checkpoint.song.id.isEmpty, checkpoint.position.isFinite, checkpoint.duration.isFinite,
      checkpoint.position >= 0, checkpoint.duration >= 0 {
      queue = [checkpoint.song]
      index = 0
      duration = checkpoint.duration
      position = checkpoint.duration > 0 ? min(checkpoint.position, checkpoint.duration) : checkpoint.position
      playbackSource = checkpoint.source
      lastPlaybackCheckpoint = checkpoint
    }
    timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
      guard self != nil else { timer.invalidate(); return }
      MainActor.assumeIsolated { self?.tick() }
    }
    observeAudioSession()
    configureRemote()
  }

  func play(_ song: Song, context: [Song], source: String? = nil) {
    playbackSource = source ?? song.albumName ?? "Queue"
    var songs = context
    let selected: Int
    if let match = songs.firstIndex(where: { $0.videoId == song.videoId }) {
      selected = match
      songs[match] = song
    } else {
      songs.insert(song, at: 0)
      selected = 0
    }
    let resume = alignedPosition(for: song)
    configureQueue(songs, start: selected)
    loadCurrent(autoplay: true, userInitiated: true, startingAt: resume)
  }

  private func alignedPosition(for song: Song) -> Double {
    guard UserDefaults.standard.object(forKey: "smart_version_alignment") as? Bool ?? true,
      let playing = current, playWhenReady, playing.videoId != song.videoId
    else { return 0 }
    func plain(_ value: String) -> String {
      value.replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        .trimmingCharacters(in: .whitespaces)
    }
    let title = plain(song.title)
    guard !title.isEmpty, title == plain(playing.title), plain(song.artist) == plain(playing.artist),
      song.durationSeconds <= 0 || position < Double(song.durationSeconds) - 5
    else { return 0 }
    return position
  }
  func playRadio(_ song: Song, source: String = "Radio") {
    play(song, context: [song], source: source)
    guard song.isYouTube else { return }
    let generation = playbackGeneration
    radioTask = Task { [weak self] in
      guard let self else { return }
      do {
        let songs = try await repo.radio(song.videoId)
        try Task.checkCancellation()
        guard playbackGeneration == generation, current?.id == song.id else { return }
        var seen = Set(queue.map(\.id))
        let additions = unheard(songs).filter { seen.insert($0.id).inserted }
        addToQueue(additions, tier: .context)
      } catch {

      }
    }
  }
  func playQueue(_ songs: [Song], start: Int = 0, source: String? = nil) {
    guard !songs.isEmpty else { return }
    playbackSource = source ?? songs.first?.albumName ?? "Queue"
    configureQueue(songs, start: min(max(0, start), songs.count - 1))
    loadCurrent(autoplay: true, userInitiated: true)
  }
  func playShuffled(_ songs: [Song], source: String? = nil) {
    guard !songs.isEmpty else { return }
    shuffle = true
    playQueue(songs, start: Int.random(in: songs.indices), source: source)
  }
  func playCollection(
    _ target: CollectionActionTarget, app: AppModel, shuffled: Bool = false,
    continuation: @escaping @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) async throws {
    let generation = playbackGeneration
    let page = try await app.pageForActionTarget(target)
    try Task.checkCancellation()
    guard playbackGeneration == generation else { throw CancellationError() }
    if shuffled { shuffle = true }
    if var loaded = page {
      if loaded.continuation == nil && !target.songs.isEmpty { loaded.songs = target.songs }
      playCollection(loaded, shuffled: shuffled, continuation: continuation)
    } else {
      if shuffled { playShuffled(target.songs, source: target.title) }
      else { playQueue(target.songs, source: target.title) }
    }
  }
  func playCollection(
    _ page: DetailPage, shuffled: Bool = false,
    continuation: @escaping @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) {
    guard !page.songs.isEmpty else { return }
    if shuffled { playShuffled(page.songs, source: page.title) }
    else { playQueue(page.songs, source: page.title) }
    guard page.continuation != nil else { return }
    let generation = collectionGeneration
    collectionTask = Task { [weak self] in
      defer {
        if self?.collectionGeneration == generation { self?.collectionTask = nil }
      }
      var token = page.continuation
      var tokens = Set<String>()
      var seen = Set(page.songs.map(\.id))
      do {
        while let next = token {
          try Task.checkCancellation()
          guard tokens.insert(next).inserted else { return }
          let more = try await continuation(next, page)
          try Task.checkCancellation()
          guard let self, self.collectionGeneration == generation else { return }
          let additions = more.songs.filter { seen.insert($0.id).inserted }
          self.addToQueue(additions, tier: .context, mixContext: true)
          token = more.token
        }
      } catch is CancellationError {} catch {
        #if DEBUG
          print("COLLECTION_QUEUE pagination-failed id=\(page.browseId) error=\(error)")
        #endif
      }
    }
  }
  func addToQueue(
    _ songs: [Song], playNext: Bool = false, tier: QueueTier = .user, mixContext: Bool = false
  ) {
    guard !songs.isEmpty else { return }
    let songs = songs.map { song in
      var entry = song
      entry.queueEntryID = UUID()
      entry.queueTier = tier
      return entry
    }
    if queue.isEmpty {
      queue = songs
      index = 0
      unshuffledQueue = shuffle ? songs : nil
      loadCurrent(autoplay: false)
      return
    }
    let insertion =
      tier == .user
      ? QueueCoordinator.manualInsertion(in: queue, index: index, playNext: playNext) : queue.count
    let presented = mixContext && shuffle
      ? QueueCoordinator.sections(songs, shuffled: true, avoidIdentity: true) : songs
    queue.insert(contentsOf: presented, at: insertion)
    if let original = unshuffledQueue {
      let originalCurrent =
        current.flatMap { active in
          original.firstIndex { $0.queueEntryID == active.queueEntryID }
        } ?? index
      let originalInsertion =
        tier == .user
        ? QueueCoordinator.manualInsertion(in: original, index: originalCurrent, playNext: playNext)
        : original.count
      unshuffledQueue?.insert(contentsOf: songs, at: originalInsertion)
    }
  }

  func jumpToQueueEntry(_ target: Int) {
    guard queue.indices.contains(target) else { return }
    if let result = QueueCoordinator.jump(in: queue, index: index, target: target) {
      queue = result.queue
      index = result.index
    } else {
      index = target
    }
    loadCurrent(autoplay: true, userInitiated: true)
  }
  func removeQueueEntry(_ target: Int) {
    guard queue.indices.contains(target) else { return }
    let removed = queue[target]
    let continuePlayback = playWhenReady
    queue.remove(at: target)
    if let entryID = removed.queueEntryID {
      unshuffledQueue?.removeAll { $0.queueEntryID == entryID }
    }
    guard !queue.isEmpty else {
      stop()
      return
    }
    if target < index {
      index -= 1
    } else if target == index {
      index = min(index, queue.count - 1)
      loadCurrent(autoplay: continuePlayback)
    }
    updateNowPlaying()
  }
  func moveQueueEntry(from source: Int, to destination: Int) {
    guard queue.indices.contains(source), queue.indices.contains(destination), source != destination
    else { return }
    let currentEntry = current?.queueEntryID
    let entry = queue.remove(at: source)
    queue.insert(entry, at: destination)
    if let currentEntry, let next = queue.firstIndex(where: { $0.queueEntryID == currentEntry }) {
      index = next
    } else if source == index {
      index = destination
    } else if source < index && destination >= index {
      index -= 1
    } else if source > index && destination <= index {
      index += 1
    }
    updateNowPlaying()
  }
  func clearManualQueue() {
    let targets = queue.indices.filter { $0 > index && queue[$0].queueTier == .user }
    for target in targets.reversed() { removeQueueEntry(target) }
  }
  private func configureQueue(_ songs: [Song], start: Int) {
    collectionGeneration += 1
    collectionTask?.cancel()
    collectionTask = nil
    let songs = QueueCoordinator.context(songs, selected: start, current: queue, index: index)
    unshuffledQueue = shuffle ? songs : nil
    if shuffle {
      queue =
        [songs[start]]
        + QueueCoordinator.sections(
          songs.enumerated().filter { $0.offset != start }.map(\.element),
          shuffled: true, avoidIdentity: true)
      index = 0
    } else {
      queue = songs
      index = start
    }
  }
  private func reorderUpcomingQueue() {
    guard queue.indices.contains(index) else { return }
    let played = Array(queue.prefix(index + 1))
    if shuffle {
      unshuffledQueue = queue
      queue =
        played
        + QueueCoordinator.sections(
          Array(queue.dropFirst(index + 1)),
          shuffled: true, avoidIdentity: true)
    } else if let original = unshuffledQueue {
      let consumedEntries = Set(played.compactMap(\.queueEntryID))
      let live = Dictionary(queue.compactMap { song in song.queueEntryID.map { ($0, song) } },
        uniquingKeysWith: { first, _ in first })
      var consumed = Dictionary(grouping: played.filter { $0.queueEntryID == nil }, by: \.id)
        .mapValues(\.count)
      let remaining = original.compactMap { song -> Song? in
        if let entry = song.queueEntryID {
          return consumedEntries.contains(entry) ? nil : live[entry]
        }
        guard let count = consumed[song.id], count > 0 else { return song }
        consumed[song.id] = count - 1
        return nil
      }
      let manual = queue.dropFirst(index + 1).filter { $0.queueTier == .user }
      queue = played + manual + QueueCoordinator.sections(remaining.filter { $0.queueTier != .user })
      unshuffledQueue = nil
    }
  }
  func toggle() { playWhenReady ? pause() : resume() }
  func retry() {
    guard current != nil else { return }
    resume()
  }
  func pause() {
    resumeAfterInterruption = false
    pauseOutput()
  }
  private func pauseOutput() {
    passageAuditionTicket = nil
    cancelScheduledUpcomingAudio()
    finishPlaybackPreparation()
    if let sample = currentEnginePosition { position = min(duration, sample) }
    cancelRecovery()
    listenBrainzSession.pause()
    playWhenReady = false
    pauseListeningSample()
    radioTask?.cancel()
    radioTask = nil
    if renderResetTask == nil {
      node.pause()
      engine.pause()
    }
    streamingPlayer?.pause()
    isPlaying = false
    savePlaybackCheckpoint()
    updateNowPlaying()
  }
  func resume() {
    guard current != nil || file != nil || streamingPlayer != nil else { return }
    let reactivating = interrupted
    interrupted = false
    resumeAfterInterruption = false
    cancelRecovery()
    playWhenReady = true
    switch loadState {
    case .resolving, .downloading: protectPlaybackPreparation()
    default: break
    }
    if case .failed = loadState {
      let recoverableStream = streamingPlayer?.currentItem.map { $0.status != .failed } ?? false
      if file != nil || recoverableStream {
        loadState = .ready
        recoverAudioOutput()
      } else { loadCurrent(autoplay: true, userInitiated: true, startingAt: position) }
      return
    }
    if reactivating { recoverAudioOutput(); updateNowPlaying(); return }
    guard pendingNetworkSeek == nil else {
      updateNowPlaying()
      return
    }
    let playbackBounds = passage(for: current, duration: duration)
    let playbackEnd = playbackBounds?.upperBound ?? duration
    if let streamingPlayer {
      if playbackEnd > 0, position >= playbackEnd - 0.05 {
        let generation = playbackGeneration
        let beginning = playbackBounds?.lowerBound ?? 0
        streamingPlayer.seek(to: CMTime(seconds: beginning, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak streamingPlayer] finished in
          Task { @MainActor in
            guard finished, let self, let streamingPlayer, self.playbackGeneration == generation,
              self.streamingPlayer === streamingPlayer, self.playWhenReady, !self.interrupted else { return }
            self.position = beginning
            streamingPlayer.playImmediately(atRate: self.effectivePlaybackRate)
            self.synchronizeStreamState(streamingPlayer)
          }
        }
      } else {
        streamingPlayer.playImmediately(atRate: effectivePlaybackRate)
      }
      isPlaying = streamingPlayer.timeControlStatus == .playing
      updateNowPlaying()
      return
    }
    guard file != nil else {
      switch loadState {
      case .resolving, .downloading: updateNowPlaying(); return
      default: break
      }
      if current != nil { loadCurrent(autoplay: true, startingAt: position) }
      return
    }
    if !needsReschedule && !engine.isRunning { try? engine.start() }
    if needsReschedule || !engine.isRunning { recoverAudioOutput(); return }
    if let file, playbackEnd > 0, position >= playbackEnd - 0.05 {
      schedule(file, frame: 0, autoplay: true)
    } else {
      node.play()
      isPlaying = engine.isRunning && node.isPlaying
    }
    updateNowPlaying()
    prepareUpcoming()
  }
  func next() {
    guard canSkipNext else { return }
    if mixIntoUpcoming() { return }
    index = index + 1 < queue.count ? index + 1 : 0
    loadCurrent(autoplay: true, userInitiated: true)
  }
  func previous() {
    if position - (passage(for: current, duration: duration)?.lowerBound ?? 0) > 3 {
      seek(0)
      return
    }
    guard current != nil else { return }
    index = index > 0 ? index - 1 : queue.count - 1
    loadCurrent(autoplay: true, userInitiated: true)
  }
  func seek(_ seconds: Double) {
    guard seconds.isFinite else { return }
    seekRevision &+= 1
    presentationRevision &+= 1
    let range = passage(for: current, duration: duration)
    let target = min(max(range?.lowerBound ?? 0, seconds), range?.upperBound ?? max(0, duration))
    if let streamingPlayer {
      streamingPlayer.currentItem?.forwardPlaybackEndTime = range.map {
        CMTime(seconds: $0.upperBound, preferredTimescale: 600)
      } ?? .invalid
      streamingPlayer.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
      position = target
      savePlaybackCheckpoint(refreshClock: false)
      updateNowPlaying(elapsed: target)
      return
    }
    guard file != nil else {
      if current != nil {
        position = target
        if loadState != .idle { pendingNetworkSeek = target }
        savePlaybackCheckpoint(refreshClock: false)
      }
      return
    }
    seekTask?.cancel()
    cancelRecovery()
    scheduleGeneration += 1
    pendingNetworkSeek = target
    let reset = discardRenderState(.seek)
    isPlaying = false
    position = target
    savePlaybackCheckpoint(refreshClock: false)
    updateNowPlaying(elapsed: target)
    seekTask = Task { [weak self] in
      await reset?.value
      guard let self, !Task.isCancelled else { return }
      seekTask = nil
      guard let file else { return }
      let sampleRate = file.processingFormat.sampleRate
      if networkWarming && target >= Double(file.length) / sampleRate {
        loadState = .downloading(0)
        return
      }
      pendingNetworkSeek = nil
      if schedule(file, frame: AVAudioFramePosition(target * sampleRate),
        autoplay: playWhenReady, nodeIsStopped: true), loadState != .ready {
        loadState = .ready
      }
    }
  }
  func toggleEffect(_ id: String) { effects.formSymmetricDifference([id]) }

  static let equalizerFrequencies: [Float] = [60, 150, 400, 1000, 2500, 6000, 14000]
  static let equalizerRange = 12.0

  var equalizerEnabled = false {
    didSet { if !restoringSound { applyEqualizer(); persistEqualizer() } }
  }
  var equalizerBands: [Double] = Array(repeating: 0, count: 7) {
    didSet { if !restoringSound { applyEqualizer(); persistEqualizer() } }
  }

  var crossfadeSeconds = 0.0 {
    didSet { if !restoringSound { soundPreferences?.set(crossfadeSeconds, forKey: "crossfade_seconds") } }
  }
  @ObservationIgnored private var crossfadeTask: Task<Void, Never>?

  private func resetCrossfade() {
    crossfadeTask?.cancel()
    crossfadeTask = nil
    node.volume = 1
    standbyNode.volume = 1
    if tailScheduled {
      tailScheduled = false
      tailNode.stop()
    }
    for player in [node, standbyNode] {
      setFilters(player, low: 22_000, high: 0)
      setStretch(player, 1)
    }
  }

  private func setFilters(_ player: AVAudioPlayerNode, low: Float, high: Float) {
    guard let unit = gainUnits[ObjectIdentifier(player)] else { return }
    let ceiling: Float = 19_000
    unit.bands[0].bypass = low >= ceiling
    unit.bands[0].frequency = min(max(low, 40), ceiling)
    unit.bands[1].bypass = high <= 30
    unit.bands[1].frequency = min(max(high, 20), ceiling)
  }

  private func setStretch(_ player: AVAudioPlayerNode, _ rate: Double) {
    guard let unit = stretchUnits[ObjectIdentifier(player)] else { return }
    let neutral = abs(rate - 1) < 0.001
    unit.rate = neutral ? 1 : Float(rate)
    unit.bypass = neutral
  }

  private func glideHome(_ player: AVAudioPlayerNode, from rate: Double, seconds: Double) {
    glideTask?.cancel()
    guard abs(rate - 1) >= 0.001 else { return }
    setStretch(player, rate)
    let steps = max(1, Int(seconds / 0.1))
    glideTask = Task { [weak self] in
      for step in 1...steps {
        try? await Task.sleep(for: .milliseconds(100))
        guard let self, !Task.isCancelled else { return }
        self.setStretch(player, rate + (1 - rate) * Double(step) / Double(steps))
      }
    }
  }

  private func startMixRamp(_ plan: AutomixPlan, seconds: Double, endsEarly: Bool) {
    crossfadeTask?.cancel()
    let incoming = standbyNode
    let outgoing = node
    incoming.volume = 0
    crossfadeTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(40))
        guard let self, !Task.isCancelled else { return }
        guard let time = incoming.lastRenderTime, let player = incoming.playerTime(forNodeTime: time),
          player.isSampleTimeValid, player.sampleRate > 0
        else { continue }
        let elapsed = Double(player.sampleTime) / player.sampleRate / self.scheduledMixRate
        if elapsed < 0 { continue }
        let progress = min(1, elapsed / seconds)
        let frame = plan.frame(progress)
        incoming.volume = frame.inGain
        if self.tailScheduled {
          outgoing.volume = 0
          self.tailNode.volume = plan.hasEffect ? 1 : frame.outGain
          self.setFilters(self.tailNode, low: frame.outLow, high: frame.outHigh)
        } else {
          outgoing.volume = frame.outGain
          self.setFilters(outgoing, low: frame.outLow, high: frame.outHigh)
        }
        self.setFilters(incoming, low: frame.inLow, high: frame.inHigh)
        if progress >= 1 {
          if endsEarly && self.isPlaying { self.advanceAfterCurrentTrack() }
          return
        }
      }
    }
  }

  private func requestMix(_ request: AutomixRequest) {
    guard mixRequest != request else { return }
    mixRequest = request
    mixResult = nil
    Task { [weak self] in
      let result = await AutomixPlanner.prepare(request)
      guard let self, self.mixRequest == request, let result else { return }
      self.mixResult = result
      guard self.upcomingScheduled, self.position < result.blendStart - 2 else { return }
      self.cancelScheduledUpcomingAudio()
      self.scheduleUpcomingIfReady()
    }
  }

  func automixChanged() {
    mixRequest = nil
    mixResult = nil
    if upcomingScheduled { cancelScheduledUpcomingAudio() }
    scheduleUpcomingIfReady()
  }

  private func startCrossfadeRamp(seconds: Double) {
    crossfadeTask?.cancel()
    let incoming = standbyNode
    let outgoing = node
    incoming.volume = 0
    crossfadeTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(40))
        guard self != nil, !Task.isCancelled else { return }
        guard let time = incoming.lastRenderTime, let player = incoming.playerTime(forNodeTime: time),
          player.isSampleTimeValid, player.sampleRate > 0
        else { continue }
        let elapsed = Double(player.sampleTime) / player.sampleRate
        if elapsed < 0 { continue }
        let progress = min(1, elapsed / seconds)
        outgoing.volume = Float(cos(progress * .pi / 2))
        incoming.volume = Float(sin(progress * .pi / 2))
        if progress >= 1 { return }
      }
    }
  }

  private func connectGraph(rate: Double) {
    guard rate != graphRate, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
    graphRate = rate
    for (bus, player) in [node, standbyNode].enumerated() {
      guard let gain = gainUnits[ObjectIdentifier(player)], let stretch = stretchUnits[ObjectIdentifier(player)] else { continue }
      engine.connect(player, to: gain, format: format)
      engine.connect(gain, to: stretch, format: format)
      engine.connect(stretch, to: sourceMixer, fromBus: 0, toBus: AVAudioNodeBus(bus), format: format)
    }
    engine.connect(tailNode, to: tailFilter, format: format)
    engine.connect(tailFilter, to: sourceMixer, fromBus: 0, toBus: 2, format: format)
    engine.connect(sourceMixer, to: androidDSP, format: format)
    engine.connect(androidDSP, to: amberSound, format: format)
    engine.connect(amberSound, to: equalizer, format: format)
    engine.connect(equalizer, to: pitchUnit, format: format)
    engine.connect(pitchUnit, to: varispeed, format: format)
    engine.connect(varispeed, to: engine.mainMixerNode, format: format)
  }

  private func matchOutputRate(to file: AVAudioFile) {
    let rate = AmberOutput.graphRate(for: file)
    guard rate != graphRate else { return }
    engine.stop()
    connectGraph(rate: rate)
    try? AVAudioSession.sharedInstance().setPreferredSampleRate(rate)
  }

  func applyOutputSettings() {
    let direct = AmberOutput.bitPerfect(for: file)
    let changed = direct != bitPerfectActive
    bitPerfectActive = direct
    let settings = AmberSoundSettings.stored()
    let unit = amberSound.auAudioUnit as? AmberSoundAudioUnit
    unit?.apply(settings)
    amberSound.bypass = direct || !settings.enhanced
    androidDSP.bypass = direct
    equalizer.bypass = direct || !equalizerEnabled
    pitchUnit.bypass = direct
    if changed { applyGain(node, songID: current?.id) }
    if settings.enhanced && settings.spatial && !direct && playWhenReady {
      headTracker.start { [weak unit] yaw in unit?.setYaw(yaw) }
    } else {
      headTracker.stop()
      unit?.setYaw(0)
    }
  }

  private func rememberSession(_ song: Song?) {
    if let id = song?.videoId { sessionSongIDs.insert(id) }
    CachedSongIndex.remember(song)
  }

  private func unheard(_ songs: [Song]) -> [Song] {
    guard UserDefaults.standard.bool(forKey: "dont_repeat_suggestions") else { return songs }
    return songs.filter { !sessionSongIDs.contains($0.videoId) }
  }

  private func sequenceUpcoming() {
    guard AmberPlaybackPrefs.automix, AmberPlaybackPrefs.smartSequencing, repeatMode != 1,
      let song = current, sequencedFor != song.id, queue.indices.contains(index + 1),
      queue[index + 1].queueTier == .autoplay || shuffle,
      let currentURL = localOrCachedURL(for: song) else { return }
    let candidates = queue.dropFirst(index + 1).prefix(12).compactMap { entry -> (Song, URL)? in
      guard entry.queueTier != .user, let url = localOrCachedURL(for: entry) else { return nil }
      return (entry, url)
    }
    guard candidates.count > 1 else { return }
    sequencedFor = song.id
    let fade = crossfadeSeconds > 0 ? crossfadeSeconds : 8
    let currentText = [song.title, song.artist].joined(separator: " ")
    let paths = candidates.map(\.1.path).joined(separator: "\n")
    let texts = candidates.map { [$0.0.title, $0.0.artist].joined(separator: " ").replacingOccurrences(of: "\n", with: " ") }
      .joined(separator: "\n")
    let count = candidates.count
    sequencingTask?.cancel()
    sequencingTask = Task { [weak self] in
      let best = await AutomixPlanner.best(current: currentURL.path, candidates: paths,
        currentText: currentText, texts: texts, count: count, fade: fade)
      guard let self, !Task.isCancelled, let best, best < candidates.count, current?.id == song.id,
        !upcomingScheduled, queue.indices.contains(index + 1),
        let from = queue.indices.first(where: { $0 > index && queue[$0].id == candidates[best].0.id }),
        from != index + 1
      else { return }
      let chosen = queue.remove(at: from)
      queue.insert(chosen, at: index + 1)
      prepareUpcoming()
    }
  }

  private func mixIntoUpcoming() -> Bool {
    guard AmberPlaybackPrefs.automix, AmberPlaybackPrefs.mixOnSkip, repeatMode != 1,
      isPlaying, streamingPlayer == nil, engine.isRunning, skipMixTask == nil,
      let identity = upcomingIdentity, identity == nextUpcomingIdentity(), let prepared = upcomingAudio
    else { return false }
    cancelScheduledUpcomingAudio()
    let beginning = passage(for: prepared.song, duration: Double(prepared.file.length) / prepared.file.processingFormat.sampleRate)?.lowerBound ?? 0
    incomingStartFrame = AVAudioFramePosition(beginning * prepared.file.processingFormat.sampleRate)
    standbyNode.stop()
    enqueueSegment(prepared.file, frame: incomingStartFrame, generation: scheduleGeneration,
      playerNode: standbyNode, song: prepared.song, targetIndex: identity.index)
    applyGain(standbyNode, songID: prepared.song.id)
    standbyNode.play()
    upcomingScheduled = true
    startCrossfadeRamp(seconds: 2.5)
    let generation = scheduleGeneration
    skipMixTask = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(2600))
      guard let self else { return }
      defer { skipMixTask = nil }
      guard !Task.isCancelled, scheduleGeneration == generation, upcomingScheduled, upcomingIdentity == identity else { return }
      _ = commitUpcoming()
    }
    return true
  }

  private func applyEqualizer() {
    let limit = Self.equalizerRange
    for (index, band) in equalizer.bands.enumerated() where index < Self.equalizerFrequencies.count {
      let gain = index < equalizerBands.count ? min(max(equalizerBands[index], -limit), limit) : 0
      band.filterType = .parametric
      band.frequency = Self.equalizerFrequencies[index]
      band.bandwidth = 1.0
      band.gain = Float(gain)
      band.bypass = false
    }
    let boost = max(equalizerBands.max() ?? 0, 0)
    equalizer.globalGain = Float(-boost)
    equalizer.bypass = bitPerfectActive || !equalizerEnabled
  }

  private func persistEqualizer() {
    soundPreferences?.set(equalizerEnabled, forKey: "equalizer_enabled")
    soundPreferences?.set(equalizerBands.map { String($0) }.joined(separator: ","), forKey: "equalizer_bands")
  }
  func resetSound() {
    speed = 1
    pitch = 0
    effects.removeAll()
  }
  func setSleepTimer(minutes: Int?) {
    sleepEndsAt = minutes.map { Date().addingTimeInterval(Double($0 * 60)) }
  }
  func stop() {
    collectionGeneration += 1
    collectionTask?.cancel()
    collectionTask = nil
    finishPlaybackPreparation()
    cancelRecovery()
    resumeAfterInterruption = false
    needsReschedule = true
    finishListenBrainzSession()
    playWhenReady = false
    stopListeningSample()
    playbackGeneration += 1
    scheduleGeneration += 1
    radioTask?.cancel()
    radioTask = nil
    loadTask?.cancel()
    loadTask = nil
    seekTask?.cancel()
    seekTask = nil
    clearUpcoming()
    if renderResetTask == nil { discardPreviousRenderState() }
    else { renderResetMode = .selection }
    streamingPlayer?.pause()
    streamingPlayer?.replaceCurrentItem(with: nil)
    streamingPlayer = nil
    streamingEffects = nil
    removeStreamEndObserver()
    if let progressiveStream { NetworkAudioDownloader.cancel(progressiveStream) }
    progressiveStream = nil
    removeStartupPreview()
    networkWarming = false
    pendingNetworkSeek = nil
    isPlaying = false
    updateNowPlaying()
  }

  private func loadCurrent(autoplay: Bool, userInitiated: Bool = false, startingAt: Double = 0) {
    let prepared = upcomingIdentity.map { identity in
      identity.videoID == current?.id && identity.entryID == current?.queueEntryID
    } == true ? upcomingTask : nil
    let preparedAudio = prepared == nil ? nil : upcomingAudio
    let previews = prepared == nil ? nil : upcomingPreviews
    let keepEngine = preparedAudio != nil && renderResetTask == nil && streamingPlayer == nil
      && !interrupted && !needsReschedule && engine.isRunning
    clearUpcoming(preserveRequest: prepared != nil, stopScheduled: !keepEngine)
    cancelRecovery()
    if userInitiated { interrupted = false }
    resumeAfterInterruption = interrupted && autoplay
    needsReschedule = false

    listenBrainzSession.discard()
    pendingNetworkSeek = startingAt > 0 ? startingAt : nil
    playWhenReady = autoplay && !interrupted
    stopListeningSample()


    for target in QueueCoordinator.consumedManualIndices(in: queue, index: index).reversed() {
      removeQueueEntry(target)
    }
    playbackGeneration += 1
    scheduleGeneration += 1
    let generation = playbackGeneration
    radioTask?.cancel()
    radioTask = nil
    loadTask?.cancel()
    seekTask?.cancel()
    seekTask = nil
    let renderReset = discardRenderState(keepEngine ? .preparedTrack : .selection)
    streamingPlayer?.pause()
    streamingPlayer?.replaceCurrentItem(with: nil)
    streamingPlayer = nil
    streamingEffects = nil
    removeStreamEndObserver()
    if let progressiveStream { NetworkAudioDownloader.cancel(progressiveStream) }
    progressiveStream = nil
    removeStartupPreview()
    networkWarming = false
    file = nil
    isPlaying = false
    position = startingAt
    if startingAt == 0 { duration = current?.durationSeconds ?? 0 }
    guard let song = current else { return }
    savePlaybackCheckpoint(refreshClock: false)
    loadState = .resolving
    finishPlaybackPreparation()
    if playWhenReady { protectPlaybackPreparation() }
    loadTask = Task { [selectedSong = song] in
      defer {
        prepared?.cancel()
        if playbackGeneration == generation { finishPlaybackPreparation() }
      }
      #if DEBUG
        let preparationStarted = ContinuousClock.now
        func tracePreparation(_ stage: String) {
          print("PLAYBACK_PREPARATION id=\(selectedSong.id) stage=\(stage) elapsed=\(preparationStarted.duration(to: .now))")
        }
      #endif
      var song = selectedSong
      var attemptedSABR = false
      var selectionValidated = false
      do {
        await renderReset?.value
        try Task.checkCancellation()
        guard playbackGeneration == generation else { return }
        if playWhenReady && !interrupted && (!keepEngine || !engine.isRunning) {
          try await Self.activateAudioSession()
          try Task.checkCancellation()
          guard self.playbackGeneration == generation else { return }
        }


        if let preparedAudio {
          playPreparedAudio(preparedAudio, nodeIsStopped: keepEngine)
          return
        }
        if try await playStoredAudioIfAvailable(for: song, generation: generation) { return }
        if let prepared {
          let ready = try await withTaskCancellationHandler {
            if let previews {
              var chunks = previews.makeAsyncIterator()
              if let preview = await chunks.next() {
                try Task.checkCancellation()
                guard playbackGeneration == generation else { throw CancellationError() }
                song = preview.song
                queue[index] = song
                networkWarming = true
                #if DEBUG
                  tracePreparation("prefetch-first-chunk")
                #endif
                try await playRangePreview(preview.data)
              }
            }
            return try? await prepared.value
          } onCancel: { prepared.cancel() }
          try Task.checkCancellation()
          guard playbackGeneration == generation else { return }
          if let ready {
            #if DEBUG
              tracePreparation("prefetch-complete")
            #endif
            if networkWarming {
              queue[index] = ready.song
              finishNetworkAudio(ready.file)
            } else {
              playPreparedAudio(ready)
            }
            return
          }
          if networkWarming {
            pendingNetworkSeek = pendingNetworkSeek ?? currentEnginePosition ?? position
          }
        }
        let preferred = try await preferredSong(song)
        #if DEBUG
          tracePreparation("edition-selected")
        #endif
        try Task.checkCancellation()
        guard self.playbackGeneration == generation else { return }
        if preferred.videoId != song.videoId || preferred.isExplicit != song.isExplicit
          || preferred.durationText != song.durationText || preferred.musicVideoType != song.musicVideoType
        {
          var replacement = preferred
          replacement.queueEntryID = song.queueEntryID
          replacement.queueTier = song.queueTier
          queue[index] = replacement
          song = replacement
          updateNowPlaying()
        }
        selectionValidated = true
        if try await playStoredAudioIfAvailable(for: song, generation: generation) { return }
        let resolved: ResolvedStream
        do {
          if song.isAddon {
            guard let key = SourceTrackKey(song.id) else { throw AudioSourceFailure.missing }
            resolved = try await addonStream(key)
          } else { resolved = try await repo.stream(song.videoId, prepareFirstRange: true) }
        } catch {
          try Task.checkCancellation()
          if (error as? NetworkError) == .ageRestricted { throw error }
          guard song.isYouTube else { throw error }





          attemptedSABR = true
          let resolutionFailure = error
          do { try await loadSABRFallback(for: song, autoplay: autoplay) } catch {
            throw NetworkError.keepRefusal(resolutionFailure, ifMaskedBy: error)
          }
          return
        }
        #if DEBUG
          tracePreparation("stream-resolved")
        #endif
        try Task.checkCancellation()
        guard playbackGeneration == generation else { throw CancellationError() }
        if resolved.mime?.contains("mpegurl") == true {
          let asset = AVURLAsset(
            url: resolved.url, options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers])
          let item = AVPlayerItem(asset: asset)
          item.audioTimePitchAlgorithm = .spectral
          try await configureStreamingEffects(item)
          let remote = AVPlayer(playerItem: item)
          remote.automaticallyWaitsToMinimizeStalling = true
          remote.volume = volume
          streamingPlayer = remote
          observeStreamEnd(item)
          let range = passage(for: song, duration: song.durationSeconds)
          let start = min(max(pendingNetworkSeek ?? 0, range?.lowerBound ?? 0),
            range?.upperBound ?? (duration > 0 ? duration : .greatestFiniteMagnitude))
          if start > 0 {
            await remote.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            try Task.checkCancellation()
            guard playbackGeneration == generation else { throw CancellationError() }
          }
          if let range { item.forwardPlaybackEndTime = CMTime(seconds: range.upperBound, preferredTimescale: 600) }
          pendingNetworkSeek = nil
          if playWhenReady { remote.playImmediately(atRate: effectivePlaybackRate) }
          isPlaying = remote.timeControlStatus == .playing && playWhenReady
          loadState = .ready
          networkWarming = false
          return
        }
        if song.isAddon {
          loadState = .downloading(0)
          let temporary = try await addonDownload(resolved)
          defer { try? FileManager.default.removeItem(at: temporary) }
          try Task.checkCancellation()
          guard playbackGeneration == generation else { throw CancellationError() }
          let audio = try AVAudioFile(forReading: temporary)
          let seconds = Double(audio.length) / audio.processingFormat.sampleRate
          guard isComplete(seconds, for: song) else { throw AddonError.invalidResponse }
          let cached = try cache.storeCopy(temp: temporary, id: song.id, mime: resolved.mime)
          let complete = try AVAudioFile(forReading: cached)
          file = complete
          duration = seconds
          if scheduleLoadedAudio(complete) { loadState = .ready }
          return
        }



        networkWarming = true
        let downloadVideoID = song.videoId
        let completed = try await NetworkAudioDownloader.downloadAndroidRanges(
          resolved, videoId: downloadVideoID, progress: nil,
          firstChunk: { @MainActor [weak self] data in
            try Task.checkCancellation()
            guard let self, self.playbackGeneration == generation else { throw CancellationError() }
            try await self.playRangePreview(data)
          })
        defer { try? FileManager.default.removeItem(at: completed) }
        try Task.checkCancellation()
        guard current?.videoId == song.videoId else {
          throw CancellationError()
        }


        let progressiveAudio = try AVAudioFile(forReading: completed)
        let progressiveDuration =
          Double(progressiveAudio.length) / progressiveAudio.processingFormat.sampleRate
        guard isComplete(progressiveDuration, for: song) else { throw NetworkError.noAudio }
        let cached = try cache.storeCopy(temp: completed, id: song.videoId, mime: "audio/mp4")
        let audio = try AVAudioFile(forReading: cached)
        finishNetworkAudio(audio)
      } catch is CancellationError {} catch {
        var failure = error



        if selectionValidated, !(error is PlaybackGraphFailure), !NetworkAudioDownloader.isStorageFull(error), !attemptedSABR,
          (error as? NetworkError) != .ageRestricted,
          song.isYouTube, !Task.isCancelled, self.playbackGeneration == generation {
          do {
            try Task.checkCancellation()
            try await loadSABRFallback(for: song, autoplay: autoplay)
            return
          } catch is CancellationError { return } catch {
            failure = NetworkError.keepRefusal(failure, ifMaskedBy: error)
          }
        }
        guard self.playbackGeneration == generation else { return }
        #if DEBUG
          print("Amber playback preparation failed for \(song.videoId): \(failure)")
        #endif
        networkWarming = false
        playWhenReady = false
        seekTask?.cancel()
        seekTask = nil
        pendingNetworkSeek = nil
        if renderResetTask == nil { node.stop() }



        isPlaying = false
        streamingPlayer?.pause()
        streamingPlayer = nil
        streamingEffects = nil
        removeStreamEndObserver()
        if let progressiveStream { NetworkAudioDownloader.cancel(progressiveStream) }
        progressiveStream = nil
        removeStartupPreview()
        loadState = .failed(failure.localizedDescription)
      }
    }
    if prepared == nil && !appIsInBackground { prepareUpcoming(whileResolving: true) }
  }

  private var currentEnginePosition: Double? {
    guard renderResetTask == nil, !interrupted, !needsReschedule, engine.isRunning, node.isPlaying,
      let file, let render = node.lastRenderTime,
      let time = node.playerTime(forNodeTime: render), time.sampleRate > 0
    else { return nil }
    return max(
      0,
      Double(startFrame) / file.processingFormat.sampleRate
        + Double(max(0, time.sampleTime)) / time.sampleRate)
  }

  private func playRangePreview(_ data: Data) async throws {
    let preview = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("m4a")
    try data.write(to: preview, options: .atomic)
    removeStartupPreview()
    startupPreviewURL = preview
    do {
      try await startStartupPreview(preview)
      loadState = .ready
    } catch is CancellationError {
      throw CancellationError()
    } catch let failure as PlaybackGraphFailure {
      throw failure
    } catch {
      try Task.checkCancellation()
      removeStartupPreview()
    }
  }

  private func startStartupPreview(_ url: URL) async throws {
    #if DEBUG
      let traceStartup = ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency")
      let started = ContinuousClock.now
    #endif
    let preview: AVAudioFile
    if let opened = try? AVAudioFile(forReading: url) {
      preview = opened
      #if DEBUG
        if traceStartup { print("NEXT_STAGE preview-open=\(started.duration(to: .now)) mode=direct") }
      #endif
    } else {
      let finalized = try await Task.detached(priority: .userInitiated) {
        try await Self.decodeStartupAudio(url)
      }.value
      if Task.isCancelled {
        try? FileManager.default.removeItem(at: finalized)
        throw CancellationError()
      }
      preview = try AVAudioFile(forReading: finalized)
      #if DEBUG
        if traceStartup { print("NEXT_STAGE preview-open=\(started.duration(to: .now)) mode=decode") }
      #endif
      startupPreviewURL = finalized
      try? FileManager.default.removeItem(at: url)
    }
    try Task.checkCancellation()
    file = preview
    let preferred = current.flatMap { configuredPassage(for: $0.id) }
    let passageStart = preferred.flatMap { $0.enabled && $0.isValid ? $0.start : nil } ?? 0
    let start = max(pendingNetworkSeek ?? 0, passageStart)
    if start >= Double(preview.length) / preview.processingFormat.sampleRate {
      pendingNetworkSeek = start
      position = start
      isPlaying = false
      return
    }
    pendingNetworkSeek = nil
    guard schedule(preview, frame: AVAudioFramePosition(start * preview.processingFormat.sampleRate),
      autoplay: playWhenReady) else {
      throw PlaybackGraphFailure("The audio engine could not start playback.")
    }
    #if DEBUG
      if traceStartup { print("NEXT_STAGE preview-scheduled=\(started.duration(to: .now)) stamp=\(Date().timeIntervalSince1970)") }
    #endif
  }

  nonisolated static func decodeStartupAudio(_ url: URL) async throws -> URL {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
      throw NetworkError.noAudio
    }
    let finalized = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString
    )
    .appendingPathExtension("caf")
    var completed = false
    defer {
      if !completed { try? FileManager.default.removeItem(at: finalized) }
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
        AVLinearPCMIsNonInterleaved: false,
      ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? NetworkError.noAudio }
    var decoded: AVAudioFile?
    var frames: AVAudioFramePosition = 0
    while let sample = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      guard let description = CMSampleBufferGetFormatDescription(sample),
        let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description),
        let format = AVAudioFormat(streamDescription: stream)
      else { throw NetworkError.noAudio }
      let count = CMSampleBufferGetNumSamples(sample)
      guard count > 0,
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))
      else { continue }
      pcm.frameLength = AVAudioFrameCount(count)
      let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
        sample, at: 0, frameCount: Int32(count), into: pcm.mutableAudioBufferList)
      guard status == noErr else {
        throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
      }
      if decoded == nil {
        decoded = try AVAudioFile(
          forWriting: finalized, settings: format.settings, commonFormat: format.commonFormat,
          interleaved: format.isInterleaved)
      }
      try decoded?.write(from: pcm)
      frames += AVAudioFramePosition(count)
    }
    reader.cancelReading()
    decoded = nil
    guard frames > 0 else {
      throw reader.error ?? NetworkError.noAudio
    }
    completed = true
    return finalized
  }

  private func loadSABRFallback(for song: Song, autoplay: Bool) async throws {
    networkWarming = true
    async let completeDownload = NetworkAudioDownloader.downloadSABR(song.videoId)
    let preview = try await NetworkAudioDownloader.downloadSABRPreview(song.videoId)
    try Task.checkCancellation()
    guard current?.videoId == song.videoId else { throw CancellationError() }

    startupPreviewURL = preview
    try await startStartupPreview(preview)
    loadState = .ready

    let completed = try await completeDownload
    defer { try? FileManager.default.removeItem(at: completed) }
    try Task.checkCancellation()
    guard current?.videoId == song.videoId else { throw CancellationError() }
    let completeAudio = try AVAudioFile(forReading: completed)
    let completeDuration = Double(completeAudio.length) / completeAudio.processingFormat.sampleRate
    guard isComplete(completeDuration, for: song) else { throw NetworkError.noAudio }

    let cached = try cache.storeCopy(temp: completed, id: song.videoId, mime: "audio/mp4")
    let audio = try AVAudioFile(forReading: cached)
    finishNetworkAudio(audio)
  }
  private func finishNetworkAudio(_ audio: AVAudioFile) {
    let resumeAt = pendingNetworkSeek ?? currentEnginePosition ?? position
    let shouldResume = playWhenReady
    let preview = file
    let canContinue =
      passage(for: current, duration: Double(audio.length) / audio.processingFormat.sampleRate) == nil
      && pendingNetworkSeek == nil && streamingPlayer == nil
      && shouldResume && renderResetTask == nil && node.isPlaying && engine.isRunning
      && preview.map {
        $0.processingFormat.isEqual(audio.processingFormat)
          && audio.length >= $0.length
          && resumeAt < Double($0.length) / $0.processingFormat.sampleRate - 0.1
      } == true
    streamingPlayer?.pause()
    streamingPlayer = nil
    streamingEffects = nil
    removeStreamEndObserver()
    file = audio
    duration = Double(audio.length) / audio.processingFormat.sampleRate
    networkWarming = false
    removeStartupPreview()
    if let id = current?.id {
      let url = audio.url
      Task { [weak self] in await self?.analyze(id, url) }
    }
    if seekTask != nil { return }
    pendingNetworkSeek = nil
    if canContinue, let preview {



      if audio.length > preview.length {
        scheduleGeneration += 1
        enqueueSegment(audio, frame: preview.length, generation: scheduleGeneration)
      }
      updateNowPlaying()
    } else {
      guard schedule(
        audio, frame: AVAudioFramePosition(resumeAt * audio.processingFormat.sampleRate),
        autoplay: shouldResume) else { return }
    }
    loadState = .ready
  }
  private func completeNetworkAudio(for song: Song, stream: ResolvedStream) async throws -> URL {
    do {
      let complete = try await NetworkAudioDownloader.download(
        stream, videoId: song.videoId
      ) { [weak self] progress in
        Task { @MainActor in
          guard self?.current?.videoId == song.videoId else { return }


          if self?.isPlaybackEngineActive != true {
            self?.loadState = .downloading(progress)
          }
        }
      }
      let file = try AVAudioFile(forReading: complete)
      let decodableSeconds = Double(file.length) / file.processingFormat.sampleRate
      let containerSeconds = try await AVURLAsset(url: complete).load(.duration).seconds




      if containerSeconds.isFinite, containerSeconds > 0,
        decodableSeconds < containerSeconds * 0.9
      {
        try? FileManager.default.removeItem(at: complete)
        throw NetworkError.noAudio
      }
      return complete
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      let stream = try await repo.stream(song.videoId)
      guard stream.mime?.contains("audio/mp4") == true else { throw error }
      return try await NetworkAudioDownloader.download(stream)
    }
  }
  private func localOrCachedURL(for song: Song) -> URL? {
    if let local = song.localFile {
      if local.hasPrefix("Downloads/"), let saved = downloadedFile?(song.id),
        FileManager.default.fileExists(atPath: saved.path) { return saved }
      return documents.appendingPathComponent(local)
    }
    if let saved = downloadedFile?(song.id), FileManager.default.fileExists(atPath: saved.path) {
      return saved
    }
    let offline = documents.appendingPathComponent("Downloads").appendingPathComponent(
      song.videoId + ".m4a")
    if FileManager.default.fileExists(atPath: offline.path) { return offline }
    if let cached = cache.file(for: song.videoId) {
      guard let audio = try? AVAudioFile(forReading: cached) else {
        try? FileManager.default.removeItem(at: cached)
        return nil
      }
      let seconds = Double(audio.length) / audio.processingFormat.sampleRate
      guard isComplete(seconds, for: song) else {
        try? FileManager.default.removeItem(at: cached)
        return nil
      }
      return cached
    }
    return nil
  }
  @concurrent nonisolated private static func openAudioFile(_ url: URL) async throws -> sending AVAudioFile {
    try Task.checkCancellation()
    let audio = try AVAudioFile(forReading: url)
    try Task.checkCancellation()
    return audio
  }
  private func playPreparedAudio(_ audio: UpcomingAudio, nodeIsStopped: Bool = false) {
    queue[index] = audio.song
    file = audio.file
    duration = Double(audio.file.length) / audio.file.processingFormat.sampleRate
    if scheduleLoadedAudio(audio.file, nodeIsStopped: nodeIsStopped) { loadState = .ready }
  }
  private func playStoredAudioIfAvailable(for song: Song, generation: Int) async throws -> Bool {
    guard let url = localOrCachedURL(for: song) else { return false }
    await analyze(song.id, url)
    let audio = try await Self.openAudioFile(preferredFile(url))
    try Task.checkCancellation()
    guard playbackGeneration == generation else { throw CancellationError() }
    file = audio
    duration = Double(audio.length) / audio.processingFormat.sampleRate
    if scheduleLoadedAudio(audio) { loadState = .ready }
    return true
  }
  private func scheduleLoadedAudio(_ file: AVAudioFile, nodeIsStopped: Bool = false) -> Bool {
    let length = Double(file.length) / file.processingFormat.sampleRate
    let range = passage(for: current, duration: length)
    let target = min(max(pendingNetworkSeek ?? 0, range?.lowerBound ?? 0), range?.upperBound ?? length)
    pendingNetworkSeek = nil
    return schedule(file, frame: AVAudioFramePosition(target * file.processingFormat.sampleRate),
      autoplay: playWhenReady, nodeIsStopped: nodeIsStopped)
  }
  private func isComplete(_ seconds: Double, for song: Song) -> Bool {
    let expected = song.durationSeconds
    return seconds.isFinite && seconds > 1 && (expected <= 0 || seconds >= expected * 0.9)
  }
  private var documents: URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
  }
  @discardableResult
  private func schedule(_ file: AVAudioFile, frame: AVAudioFramePosition, autoplay: Bool,
    nodeIsStopped: Bool = false) -> Bool {
    #if DEBUG
      let auditStarted = ContinuousClock.now
      defer {
        let duration = auditStarted.duration(to: .now)
        if duration > .milliseconds(100) { print("AUDIO_CONTROL_SLOW stage=engine-schedule-start elapsed=\(duration)") }
      }
    #endif
    guard file.length > 0 else {
      failPlayback(PlaybackGraphFailure("The audio file contains no playable samples"))
      return false
    }
    scheduleGeneration += 1
    let generation = scheduleGeneration
    #if DEBUG
      let beforeStandbyStop = ContinuousClock.now
    #endif
    cancelScheduledUpcomingAudio()
    #if DEBUG
      let beforeNodeStop = ContinuousClock.now
    #endif
    if !nodeIsStopped { node.stop() }
    #if DEBUG
      let beforeDSPReset = ContinuousClock.now
    #endif
    if !nodeIsStopped { androidDSP.auAudioUnit.reset(); amberSound.auAudioUnit.reset() }
    matchOutputRate(to: file)
    let range = passage(for: current, duration: Double(file.length) / file.processingFormat.sampleRate)
    let requested = frame == 0 ? AVAudioFramePosition((range?.lowerBound ?? 0) * file.processingFormat.sampleRate) : frame
    startFrame = min(max(0, requested), file.length - 1)
    position = Double(startFrame) / file.processingFormat.sampleRate
    applyGain(node, songID: current?.id)
    glideTask?.cancel()
    setStretch(node, 1)
    setFilters(node, low: 22_000, high: 0)
    enqueueSegment(file, frame: startFrame, generation: generation)
    #if DEBUG
      let beforeStart = ContinuousClock.now
    #endif
    do { if !engine.isRunning { try engine.start() } }
    catch { failPlayback(error); return false }
    needsReschedule = false
    rememberSession(current)
    if autoplay && !interrupted {
      node.play()
      isPlaying = engine.isRunning && node.isPlaying
      if isPlaying { finishPlaybackPreparation() }
    } else {
      isPlaying = false
      if !playWhenReady { engine.pause() }
    }
    updateNowPlaying()
    #if DEBUG
      let finished = ContinuousClock.now
      if beforeStandbyStop.duration(to: finished) > .milliseconds(20)
        || ProcessInfo.processInfo.arguments.contains("--ui-test-playback-timing") {
        print("PLAYBACK_SCHEDULE_TIMING standby=\(beforeStandbyStop.duration(to: beforeNodeStop)) node=\(beforeNodeStop.duration(to: beforeDSPReset)) resetAndEnqueue=\(beforeDSPReset.duration(to: beforeStart)) startAndPublish=\(beforeStart.duration(to: finished))")
      }
    #endif
    return true
  }
  private func enqueueSegment(_ file: AVAudioFile, frame: AVAudioFramePosition, generation: Int,
    playerNode: AVAudioPlayerNode? = nil, song: Song? = nil, targetIndex: Int? = nil) {
    let scheduledNode = playerNode ?? node
    let scheduledNodeID = ObjectIdentifier(scheduledNode)
    let trackID = (song ?? current)?.id
    let queueIndex = targetIndex ?? index
    let entryID = (song ?? current)?.queueEntryID
    let range = passage(for: song ?? current, duration: Double(file.length) / file.processingFormat.sampleRate)
    let finalFrame = range.map { AVAudioFramePosition($0.upperBound * file.processingFormat.sampleRate) } ?? file.length
    let count = AVAudioFrameCount(max(1, min(file.length, finalFrame) - frame))
    scheduledNode.scheduleSegment(
      file, startingFrame: frame, frameCount: count, at: nil,
      completionCallbackType: .dataPlayedBack
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.isPlaying, self.playWhenReady, self.engine.isRunning,
          self.scheduleGeneration == generation, ObjectIdentifier(self.node) == scheduledNodeID,
          !self.tailScheduled,
          self.current?.id == trackID,
          entryID != nil ? self.current?.queueEntryID == entryID : self.index == queueIndex
        else { return }
        let preferredEnd = trackID.flatMap { self.configuredPassage(for: $0) }.flatMap { $0.enabled && $0.isValid ? $0.end : nil }
        if self.networkWarming && (preferredEnd == nil || preferredEnd! > Double(file.length) / file.processingFormat.sampleRate) {
          let end = Double(file.length) / file.processingFormat.sampleRate
          self.pendingNetworkSeek = end
          self.position = end
          self.node.pause()
          self.isPlaying = false
          self.loadState = .downloading(0)
          self.updateNowPlaying()
          return
        }
        self.advanceAfterCurrentTrack()
      }
    }
  }
  private func tick() {
    defer {
      checkSystemNowPlaying()
      if isPlaying { savePlaybackCheckpoint(force: false, refreshClock: false) }
    }
    prepareUpcoming()
    maintainTrack()
    if let sleepEndsAt, Date() >= sleepEndsAt {
      pause()
      self.sleepEndsAt = nil
    }
    sampleListening()
    if let event = listenBrainzSession.observe(
      current, audible: isPlaying && isPlaybackEngineActive,
      position: position, duration: duration)
    {
      submitListenBrainz(event)
    }
    if let streamingPlayer {
      let sampled = streamingPlayer.currentTime().seconds
      if !interrupted, sampled.isFinite { position = max(0, sampled) }
      if let seconds = streamingPlayer.currentItem?.duration.seconds, seconds.isFinite, seconds > 0
      {
        duration = seconds
      }
      return
    }
    guard isPlaying, let file, let render = node.lastRenderTime,
      let time = node.playerTime(forNodeTime: render)
    else { return }
    position = min(
      duration,
      max(
        0,
        Double(startFrame) / file.processingFormat.sampleRate
          + Double(max(0, time.sampleTime)) / time.sampleRate))
  }
  private func stopListeningSample() {
    listeningRecorder.stopped()
    pauseListeningSample()
  }

  private func pauseListeningSample() {
    guard lastListeningSample != nil else { return }
    listeningRecorder.paused()
    lastListeningSample = nil
    ListeningHistory.shared.flush()
  }

  private func sampleListening() {

    guard isPlaying, isPlaybackEngineActive, passageAudition == nil, let song = current else {
      pauseListeningSample()
      return
    }
    let now = Date()
    guard lastListeningSample.map({ now.timeIntervalSince($0) >= 5 }) ?? true else { return }
    lastListeningSample = now
    if let contribution = listeningRecorder.sample(
      id: song.id, durationMs: Int64((duration > 0 ? duration : song.durationSeconds) * 1000),
      nowMs: Int64(ProcessInfo.processInfo.systemUptime * 1000))
    {
      ListeningHistory.shared.record(song, contribution: contribution, at: now)
    }
  }

  private func submitLastFm(_ event: ListenBrainzPlaybackSession.Event) {
    guard LastFmAccount.ready else { return }
    let primary = scrobblePreferences?.bool(forKey: "listenbrainz_primary_artist") ?? false
    Task {
      await LastFmService.shared.submit(
        event.song, playingNow: event.playingNow, startedAt: event.startedAt,
        duration: event.duration, primaryOnly: primary)
    }
  }

  private func submitListenBrainz(_ event: ListenBrainzPlaybackSession.Event) {
    submitLastFm(event)
    guard let defaults = scrobblePreferences, defaults.bool(forKey: "listenbrainz_enabled"),
      let token = defaults.string(forKey: "listenbrainz_token"),
      !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return }
    let primaryOnly = defaults.bool(forKey: "listenbrainz_primary_artist")
    Task {
      try? await ScrobbleService.shared.submit(
        event.song, token: token, playingNow: event.playingNow,
        startedAt: event.startedAt, endedAt: event.endedAt, position: event.position,
        duration: event.duration, primaryArtistOnly: primaryOnly)
    }
  }
  private func finishListenBrainzSession() {
    if let event = listenBrainzSession.finish(position: position, duration: duration) {
      submitListenBrainz(event)
    }
  }

  private func applySound() {
    (androidDSP.auAudioUnit as? AndroidDSPAudioUnit)?.setEffects(dspEffects)
    streamingEffects?.setEffects(effects)
    pitchUnit.pitch = Float(pitch) * 100
    pitchUnit.overlap = 8

    pitchUnit.rate = effectivePlaybackRate
    varispeed.rate = 1
    if isPlaying, let streamingPlayer { streamingPlayer.rate = effectivePlaybackRate }
    updateNowPlaying()
  }
  var effectivePlaybackRate: Float {
    speed
  }

  private func protectPlaybackPreparation() {
    if preparationExecution?.isActive != true { preparationExecution = PlaybackPreparationExecution() }
  }

  private func finishPlaybackPreparation() {
    preparationExecution?.end()
    preparationExecution = nil
  }

  private func cancelRecovery() {
    recoveryGeneration += 1
    recoveryTask?.cancel()
    recoveryTask = nil
  }

  private func discardPreviousRenderState() {
    let running = engine.isRunning
    guard running || file != nil else { return }
    #if DEBUG
      let auditStarted = ContinuousClock.now
    #endif
    if running { engine.stop() }
    #if DEBUG
    let engineStopped = ContinuousClock.now
    #endif
    node.stop()
    #if DEBUG
    let nodeStopped = ContinuousClock.now
    #endif
    engine.reset()
    #if DEBUG
    let resetFinished = ContinuousClock.now
    let duration = auditStarted.duration(to: resetFinished)
    if duration > .milliseconds(50) {
      print("AUDIO_CONTROL_SLOW stage=engine-stop-reset elapsed=\(duration) engine=\(auditStarted.duration(to: engineStopped)) node=\(engineStopped.duration(to: nodeStopped)) reset=\(nodeStopped.duration(to: resetFinished))")
    }
    #endif
  }

  private func discardRenderState(_ mode: RenderReset) -> Task<Void, Never>? {
    if let renderResetTask {
      if mode == .selection { renderResetMode = .selection }
      return renderResetTask
    }
    let running = engine.isRunning
    guard running || file != nil else { return nil }
    renderResetMode = mode
    if running {
      if mode == .selection { engine.stop() }
      else { engine.mainMixerNode.outputVolume = 0 }
    }
    let previousNode = node
    let previousStandby = upcomingScheduled ? standbyNode : nil
    if tailScheduled {
      tailScheduled = false
      tailNode.stop()
    }
    upcomingScheduled = false
    let stop = Task.detached(priority: .userInitiated) {
      previousNode.stop()
      previousStandby?.stop()
    }
    let reset = Task { [weak self] in
      await stop.value
      guard let self else { return }
      if renderResetMode == .selection && engine.isRunning { engine.stop() }
      if renderResetMode == .seek { androidDSP.auAudioUnit.reset() }
      else { engine.reset() }
      engine.mainMixerNode.outputVolume = volume
      renderResetTask = nil
    }
    renderResetTask = reset
    return reset
  }

  private func failPlayback(_ error: Error) {
    clearUpcoming()
    seekTask?.cancel()
    seekTask = nil
    pendingNetworkSeek = nil
    finishPlaybackPreparation()
    playWhenReady = false
    isPlaying = false
    needsReschedule = true
    stopListeningSample()
    if renderResetTask == nil { node.stop() }
    streamingPlayer?.pause()
    loadState = .failed(error.localizedDescription)
    updateNowPlaying()
  }

  private func interruptionBegan() {
    if !interrupted {
      resumeAfterInterruption = playWhenReady
      if let sample = currentEnginePosition { position = min(duration, sample) }
    }
    interrupted = true
    scheduleGeneration += 1
    needsReschedule = file != nil
    pauseOutput()
  }

  private func interruptionEnded(shouldResume: Bool) {
    guard interrupted else { return }
    interrupted = false
    let resumes = resumeAfterInterruption && shouldResume
    resumeAfterInterruption = false
    if resumes { playWhenReady = true; recoverAudioOutput() }
    else { updateNowPlaying() }
  }

  private func recoverAudioOutput() {
    guard playWhenReady, !interrupted, recoveryTask == nil else { return }
    let generation = playbackGeneration
    recoveryGeneration += 1
    let ticket = recoveryGeneration
    recoveryTask = Task { [weak self] in
      do {
        await self?.renderResetTask?.value
        try Task.checkCancellation()
        try await Self.activateAudioSession()
        guard let self, !Task.isCancelled, ticket == recoveryGeneration,
          generation == playbackGeneration, playWhenReady, !interrupted else { return }
        recoveryTask = nil
        guard pendingNetworkSeek == nil else { updateNowPlaying(); return }
        guard !isPlaying || !isPlaybackEngineActive else { return }
        if let remote = streamingPlayer {
          remote.playImmediately(atRate: effectivePlaybackRate)
          synchronizeStreamState(remote)
        } else if let file {
          let target = duration > 0 && position >= duration - 0.05 ? 0 : position
          if schedule(file, frame: AVAudioFramePosition(target * file.processingFormat.sampleRate), autoplay: true) {
            loadState = .ready
          }
        } else { resume() }
      } catch {
        guard let self, !Task.isCancelled, ticket == recoveryGeneration, generation == playbackGeneration else { return }
        recoveryTask = nil
        failPlayback(error)
      }
    }
  }

  nonisolated static func activateAudioSession() async throws {
    let activation = Task.detached(priority: .userInitiated) {
      try Task.checkCancellation()
      let session = AVAudioSession.sharedInstance()


      let options: AVAudioSession.CategoryOptions = AmberPrefs.mixWithOthers() ? [.mixWithOthers] : []
      if session.category != .playback || session.mode != .default || session.categoryOptions != options {
        try session.setCategory(.playback, mode: .default, options: options)
      }
      try Task.checkCancellation()
      try session.setActive(true)
    }
    try await withTaskCancellationHandler { try await activation.value } onCancel: { activation.cancel() }
  }

  private func observeAudioSession() {
    let center = NotificationCenter.default
    lifetime.notifications.append(center.addObserver(forName: AVAudioSession.interruptionNotification,
      object: nil, queue: .main) { [weak self] note in
      let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
      let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
      Task { @MainActor [weak self] in
        if type == AVAudioSession.InterruptionType.began.rawValue { self?.interruptionBegan() }
        else if type == AVAudioSession.InterruptionType.ended.rawValue {
          self?.interruptionEnded(shouldResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume))
        }
      }
    })
    if #available(iOS 27.0, *) {
      lifetime.notifications.append(center.addObserver(forName: AVAudioSession.didBecomeInactiveNotification,
        object: nil, queue: .main) { [weak self] note in
        let context = note.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
        guard context?.source != .app else { return }
        Task { @MainActor [weak self] in self?.interruptionBegan() }
      })
      lifetime.notifications.append(center.addObserver(forName: AVAudioSession.resumptionRecommendationNotification,
        object: nil, queue: .main) { [weak self] note in
        let resumes = (note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext)?.recommendation == .shouldResume
        Task { @MainActor [weak self] in self?.interruptionEnded(shouldResume: resumes) }
      })
    }
    lifetime.notifications.append(center.addObserver(forName: AVAudioSession.routeChangeNotification,
      object: nil, queue: .main) { [weak self] note in
      let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
      if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
        Task { @MainActor [weak self] in self?.pause() }
      }
      Task { @MainActor [weak self] in self?.applyOutputSettings() }
    })
    lifetime.notifications.append(center.addObserver(forName: .AVAudioEngineConfigurationChange,
      object: engine, queue: .main) { [weak self] _ in
      Task { @MainActor [weak self] in
        guard let self, self.renderResetTask == nil, self.streamingPlayer == nil,
          self.file != nil, !self.engine.isRunning else { return }
        self.scheduleGeneration += 1
        self.needsReschedule = true
        self.isPlaying = false
        self.stopListeningSample()
        if !self.interrupted { self.recoverAudioOutput() }
        self.updateNowPlaying()
      }
    })
  }

  private func synchronizeStreamState(_ remote: AVPlayer) {
    guard streamingPlayer === remote else { return }
    if remote.currentItem?.status == .failed {
      failPlayback(remote.currentItem?.error ?? NetworkError.noAudio)
      return
    }
    isPlaying = playWhenReady && !interrupted && remote.timeControlStatus == .playing
    if isPlaying { finishPlaybackPreparation() }
    updateNowPlaying()
  }

  private func configureStreamingEffects(_ item: AVPlayerItem) async throws {
    let tap = AndroidStreamingAudioTap()
    tap.setEffects(effects)
    try await tap.attach(to: item)
    try Task.checkCancellation()
    tap.backdropMeter.setEnabled(backdropMeterEnabled)
    streamingEffects = tap
  }

  private func observeStreamEnd(_ item: AVPlayerItem) {
    removeStreamEndObserver()
    let generation = playbackGeneration
    if let remote = streamingPlayer {
      streamStateObservation = remote.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self, weak remote] _, _ in
        Task { @MainActor in
          guard let self, let remote, self.playbackGeneration == generation else { return }
          self.synchronizeStreamState(remote)
        }
      }
      streamStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak remote] _, _ in
        Task { @MainActor in
          guard let self, let remote, self.playbackGeneration == generation else { return }
          self.synchronizeStreamState(remote)
        }
      }
    }
    streamEndObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self, weak item] _ in
      Task { @MainActor in

        guard let self, let item, self.playbackGeneration == generation, self.playWhenReady, !self.interrupted,
          let remote = self.streamingPlayer, remote.currentItem === item
        else { return }
        if self.networkWarming {
          remote.seek(to: .zero) { [weak self, weak remote] finished in
            Task { @MainActor in
              guard finished, let self, let remote, self.playbackGeneration == generation,
                self.streamingPlayer === remote, self.networkWarming, self.playWhenReady, !self.interrupted
              else { return }
              remote.playImmediately(atRate: self.effectivePlaybackRate)
            }
          }
        } else {
          self.advanceAfterCurrentTrack()
        }
      }
    }
  }

  private func removeStreamEndObserver() {
    streamStateObservation?.invalidate()
    streamStateObservation = nil
    streamStatusObservation?.invalidate()
    streamStatusObservation = nil
    if let streamEndObserver { NotificationCenter.default.removeObserver(streamEndObserver) }
    streamEndObserver = nil
  }

  private func removeStartupPreview() {
    if let startupPreviewURL { try? FileManager.default.removeItem(at: startupPreviewURL) }
    startupPreviewURL = nil
  }

  private func nextUpcomingIdentity() -> UpcomingIdentity? {
    guard queue.indices.contains(index) else { return nil }
    let target: Int
    if repeatMode == 1 { target = index }
    else if index + 1 < queue.count { target = index + 1 }
    else if repeatMode == 2 { target = 0 }
    else { return nil }
    let song = queue[target]
    return UpcomingIdentity(generation: playbackGeneration, index: target, videoID: song.id,
      entryID: song.queueEntryID)
  }
  private func invalidateChangedUpcoming() {
    if let upcomingIdentity, upcomingIdentity != nextUpcomingIdentity() { clearUpcoming() }
  }
  private func clearUpcoming(preserveRequest: Bool = false, stopScheduled: Bool = true) {
    upcomingWatcher?.cancel()
    upcomingWatcher = nil
    if !preserveRequest { upcomingTask?.cancel() }
    upcomingTask = nil
    upcomingPreviews = nil
    upcomingAudio = nil
    upcomingIdentity = nil
    if stopScheduled { cancelScheduledUpcomingAudio() }
  }
  private func cancelScheduledUpcomingAudio() {
    skipMixTask?.cancel()
    skipMixTask = nil
    guard upcomingScheduled else { return }
    standbyNode.stop()
    upcomingScheduled = false
    resetCrossfade()
  }
  private func prepareUpcoming(whileResolving: Bool = false) {
    guard loadState == .ready || (whileResolving && loadState == .resolving),
      playWhenReady || isPlaying, current != nil, let identity = nextUpcomingIdentity() else {
      if upcomingIdentity != nil, nextUpcomingIdentity() == nil { clearUpcoming() }
      return
    }
    if upcomingIdentity == identity { scheduleUpcomingIfReady(); return }
    if upcomingIdentity != nil { clearUpcoming() }
    let selected = queue[identity.index]
    upcomingIdentity = identity
    let previews = AsyncStream<UpcomingPreview>.makeStream(bufferingPolicy: .bufferingNewest(1))
    upcomingPreviews = previews.stream
    let request = Task<UpcomingAudio, Error> { [weak self] in
      defer { previews.continuation.finish() }
      guard let self else { throw CancellationError() }
      try Task.checkCancellation()
      #if DEBUG
        let auditStart = ContinuousClock.now
      #endif
      if let url = localOrCachedURL(for: selected) {
        await analyze(selected.id, url)
        return UpcomingAudio(song: selected, file: try await Self.openAudioFile(preferredFile(url)))
      }
      var resolved = try await preferredSong(selected)
      #if DEBUG
        let edition = ContinuousClock.now
        if ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency") {
          print("NEXT_STAGE edition=\(auditStart.duration(to: edition)) original=\(selected.id) chosen=\(resolved.id) type=\(selected.musicVideoType ?? "unknown")")
        }
      #endif
      resolved.queueEntryID = selected.queueEntryID
      resolved.queueTier = selected.queueTier
      try Task.checkCancellation()
      if let url = localOrCachedURL(for: resolved) {
        await analyze(resolved.id, url)
        return UpcomingAudio(song: resolved, file: try await Self.openAudioFile(preferredFile(url)))
      }
      let temporary: URL
      let mime: String?
      if let upcomingAudioRequest {
        temporary = try await upcomingAudioRequest(resolved)
        mime = nil
      } else if resolved.isAddon {
        guard let key = SourceTrackKey(resolved.id) else { throw AudioSourceFailure.missing }
        let stream = try await addonStream(key)
        temporary = try await addonDownload(stream)
        mime = stream.mime
      } else {
        #if DEBUG
          let streamRequest = ContinuousClock.now
          if ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency") {
            print("NEXT_STAGE local-check=\(edition.duration(to: streamRequest)) stamp=\(Date().timeIntervalSince1970)")
          }
        #endif
        let stream = try await repo.stream(resolved.id, prepareFirstRange: true)
        #if DEBUG
          let streamReady = ContinuousClock.now
          if ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency") {
            print("NEXT_STAGE stream=\(streamRequest.duration(to: streamReady)) stamp=\(Date().timeIntervalSince1970)")
          }
        #endif
        guard stream.mime?.contains("mpegurl") != true else { throw NetworkError.noAudio }
        let previewSong = resolved
        temporary = try await NetworkAudioDownloader.downloadAndroidRanges(stream,
          videoId: resolved.id, progress: nil, firstChunk: { data in
            #if DEBUG
              if ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency") {
                print("NEXT_STAGE first-block=\(streamReady.duration(to: .now)) bytes=\(data.count) stamp=\(Date().timeIntervalSince1970)")
              }
            #endif
            previews.continuation.yield(UpcomingPreview(song: previewSong, data: data))
          })
        mime = stream.mime
      }
      defer { try? FileManager.default.removeItem(at: temporary) }
      try Task.checkCancellation()
      let audio = try await Self.openAudioFile(temporary)
      let seconds = Double(audio.length) / audio.processingFormat.sampleRate
      guard isComplete(seconds, for: resolved) else { throw NetworkError.noAudio }
      try Task.checkCancellation()
      let cached = try cache.store(temp: temporary, id: resolved.id, mime: mime)
      return UpcomingAudio(song: resolved, file: try await Self.openAudioFile(cached))
    }
    upcomingTask = request
    upcomingWatcher = Task { [weak self] in
      do {
        let audio = try await request.value
        await self?.analyze(audio.song.id, audio.file.url)
        guard !Task.isCancelled, let self, self.upcomingIdentity == identity else { return }
        self.upcomingAudio = audio
        self.scheduleUpcomingIfReady()
      } catch {}
    }
  }
  private func scheduleUpcomingIfReady() {
    guard renderResetTask == nil, passageAudition == nil, !upcomingScheduled, let identity = upcomingIdentity,
      identity == nextUpcomingIdentity(), let prepared = upcomingAudio,
      streamingPlayer == nil, !networkWarming, playWhenReady, !interrupted,
      engine.isRunning, node.isPlaying, let currentFile = file else { return }
    let rate = node.outputFormat(forBus: 0).sampleRate
    let ending = passage(for: current, duration: Double(currentFile.length) / currentFile.processingFormat.sampleRate)?.upperBound
    let remainingFrames = (ending.map { AVAudioFramePosition($0 * currentFile.processingFormat.sampleRate) } ?? currentFile.length) - startFrame
    let remainingSeconds = Double(remainingFrames) / currentFile.processingFormat.sampleRate
    let incomingSeconds = Double(prepared.file.length) / prepared.file.processingFormat.sampleRate
    var overlap = crossfadeSeconds > 0 && remainingSeconds > crossfadeSeconds + 1 && incomingSeconds > crossfadeSeconds * 2
      ? crossfadeSeconds : 0
    var beginning = passage(for: prepared.song, duration: incomingSeconds)?.lowerBound ?? 0
    var lead = remainingSeconds - overlap
    var mix: AutomixResult?
    var endsEarly = false
    if AmberPlaybackPrefs.automix, repeatMode != 1 {
      let outgoingSeconds = Double(currentFile.length) / currentFile.processingFormat.sampleRate
      let request = AutomixRequest(
        outgoing: currentFile.url, incoming: prepared.file.url,
        outgoingText: [current?.title, current?.artist, current?.albumName].compactMap { $0 }.joined(separator: " "),
        incomingText: [prepared.song.title, prepared.song.artist, prepared.song.albumName].compactMap { $0 }.joined(separator: " "),
        performance: AmberPlaybackPrefs.automixPerformance,
        phraseBars: AmberPlaybackPrefs.phraseBars,
        albumSequential: current?.albumBrowseId != nil && current?.albumBrowseId == prepared.song.albumBrowseId,
        outgoingSeconds: outgoingSeconds, incomingSeconds: incomingSeconds,
        allowEffects: !(recentEffects.count == 3 && recentEffects.allSatisfy { $0 }))
      requestMix(request)
      if let result = mixResult, mixRequest?.outgoing == request.outgoing,
        mixRequest?.incoming == request.incoming {
        let plan = result.plan
        let sampleRate = currentFile.processingFormat.sampleRate
        let started = Double(startFrame) / sampleRate
        let limit = Double(startFrame + remainingFrames) / sampleRate
        let end = plan.end > 0 ? plan.end : limit
        let sourceEnd = end - plan.bridge
        let cue = max(beginning, plan.cue)
        if end - started - plan.fade > 1, sourceEnd <= limit + 0.5,
          incomingSeconds - cue > plan.fade * plan.rate * 1.5 {
          mix = result
          overlap = plan.fade
          beginning = cue
          lead = end - started - plan.fade
          endsEarly = result.tail != nil || end < limit - 0.5
        }
      }
    }
    guard remainingFrames > 0, rate > 0,
      let boundary = node.nodeTime(forPlayerTime: AVAudioTime(
        sampleTime: AVAudioFramePosition((lead * rate).rounded()),
        atRate: rate)), boundary.isSampleTimeValid else { return }
    standbyNode.stop()
    incomingStartFrame = AVAudioFramePosition(beginning * prepared.file.processingFormat.sampleRate)
    enqueueSegment(prepared.file, frame: incomingStartFrame, generation: scheduleGeneration,
      playerNode: standbyNode, song: prepared.song, targetIndex: identity.index)
    applyGain(standbyNode, songID: prepared.song.id)
    scheduledMixRate = mix?.plan.rate ?? 1
    scheduledGlide = mix?.plan.glide ?? 0
    scheduledEffect = mix?.plan.hasEffect
    setStretch(standbyNode, scheduledMixRate)
    var startAt = boundary
    if scheduledMixRate != 1, boundary.isHostTimeValid,
      let latency = stretchUnits[ObjectIdentifier(standbyNode)]?.auAudioUnit.latency, latency > 0 {
      let ticks = AVAudioTime.hostTime(forSeconds: latency)
      if boundary.hostTime > ticks { startAt = AVAudioTime(hostTime: boundary.hostTime - ticks) }
    }
    if let tail = mix?.tail, let rendered = try? AVAudioFile(forReading: tail) {
      tailNode.stop()
      tailNode.scheduleFile(rendered, at: nil, completionHandler: nil)
      tailNode.volume = 0
      applyGain(tailNode, songID: current?.id)
      tailNode.play(at: boundary)
      tailScheduled = true
    }
    standbyNode.play(at: startAt)
    upcomingScheduled = true
    if let mix, mix.tail == nil || tailScheduled {
      startMixRamp(mix.plan, seconds: overlap, endsEarly: endsEarly)
    } else if overlap > 0 {
      startCrossfadeRamp(seconds: overlap)
    }
  }
  private func commitUpcoming() -> Bool {
    guard upcomingScheduled, let identity = upcomingIdentity,
      identity == nextUpcomingIdentity(), let prepared = upcomingAudio,
      playWhenReady, !interrupted, engine.isRunning else { return false }
    finishListenBrainzSession()
    stopListeningSample()
    upcomingWatcher?.cancel()
    upcomingWatcher = nil
    upcomingTask = nil
    upcomingPreviews = nil
    upcomingAudio = nil
    upcomingIdentity = nil
    upcomingScheduled = false
    if let scheduledEffect {
      recentEffects = Array((recentEffects + [scheduledEffect]).suffix(3))
      self.scheduledEffect = nil
    }
    let previous = node
    node = standbyNode
    standbyNode = previous
    standbyNode.stop()
    let mixRate = scheduledMixRate
    resetCrossfade()
    if mixRate != 1 { glideHome(node, from: mixRate, seconds: max(scheduledGlide, 2)) }
    scheduledMixRate = 1
    index = identity.index
    queue[index] = prepared.song
    for target in QueueCoordinator.consumedManualIndices(in: queue, index: index).reversed() {
      removeQueueEntry(target)
    }
    playbackGeneration += 1
    loadTask?.cancel()
    loadTask = nil
    file = prepared.file
    startFrame = incomingStartFrame
    let beginning = Double(incomingStartFrame) / prepared.file.processingFormat.sampleRate
    position = beginning
    duration = Double(prepared.file.length) / prepared.file.processingFormat.sampleRate
    needsReschedule = false
    networkWarming = false
    pendingNetworkSeek = nil
    isPlaying = node.isPlaying
    finishPlaybackPreparation()
    loadState = .ready
    rememberSession(current)
    applyOutputSettings()
    updateNowPlaying()
    return true
  }
  private func advanceAfterCurrentTrack() {
    if passageAudition?.id == current?.id { pause(); return }
    if commitUpcoming() { return }
    guard let song = current else { return }
    finishListenBrainzSession()
    if repeatMode == 1 {
      loadCurrent(autoplay: true)
    } else if index + 1 < queue.count {


      index += 1
      loadCurrent(autoplay: true)
    } else if repeatMode == 2 {
      index = 0
      loadCurrent(autoplay: true)
    } else {
      playWhenReady = false
      isPlaying = false
      position = duration
      savePlaybackCheckpoint(refreshClock: false)
      updateNowPlaying()
      guard autoplay, song.isYouTube else { return }
      let endedIndex = index
      radioTask?.cancel()
      radioTask = Task { [weak self] in
        guard let self else { return }
        do {
          let recommendations = try await repo.radio(song.videoId)
          try Task.checkCancellation()
          guard current?.id == song.id, index == endedIndex else { return }
          var seen = Set(queue.map(\.id))
          let additions = unheard(recommendations).filter { seen.insert($0.id).inserted }.map { song in
            var entry = song
            entry.queueEntryID = UUID()
            entry.queueTier = .autoplay
            return entry
          }
          guard !additions.isEmpty else { return }
          queue.append(contentsOf: additions)
          unshuffledQueue?.append(contentsOf: additions)
          index = endedIndex + 1
          loadCurrent(autoplay: true)
        } catch {

        }
      }
    }
  }
  private func persistSound() {
    guard !restoringSound, let d = soundPreferences else { return }
    d.set(speed, forKey: "sound_speed")
    d.set(pitch, forKey: "sound_pitch")
    d.set(Array(effects), forKey: "sound_effects")
  }


  nonisolated private static func makeSystemArtwork(_ image: UIImage) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: image.size) { _ in image }
  }
  private func checkSystemNowPlaying() {
    let now = ContinuousClock.now
    guard let song = current, now >= nextSystemMetadataCheck else { return }
    nextSystemMetadataCheck = now.advanced(by: .seconds(1))
    let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
    let publishedDuration = (info?[MPMediaItemPropertyPlaybackDuration] as? NSNumber)?.doubleValue ?? 0


    if info?[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String != song.videoId
      || abs(publishedDuration - duration) > 0.1 {
      updateNowPlaying()
    }
  }
  func savePlaybackCheckpoint(force: Bool = true, refreshClock: Bool = true) {
    guard let playbackPreferences, var song = current else { return }
    let currentTime = refreshClock && isPlaying ? renderedPlaybackPosition(at: .now) : position
    guard currentTime.isFinite, duration.isFinite else { return }
    song.queueEntryID = nil
    song.queueTier = nil
    let checkpoint = PlaybackCheckpoint(song: song, position: max(0, currentTime),
      duration: max(0, duration), source: playbackSource)
    guard checkpoint != lastPlaybackCheckpoint else { return }
    if !force, let previous = lastPlaybackCheckpoint, previous.song == song,
      abs(previous.position - checkpoint.position) < 2 { return }
    guard let data = try? JSONEncoder().encode(checkpoint) else { return }
    playbackPreferences.set(data, forKey: Self.playbackCheckpointKey)
    lastPlaybackCheckpoint = checkpoint
  }

  private func updateNowPlaying(elapsed: Double? = nil) {
    #if DEBUG
      let auditStarted = ContinuousClock.now
      defer {
        let duration = auditStarted.duration(to: .now)
        if duration > .milliseconds(100) { print("AUDIO_CONTROL_SLOW stage=system-metadata elapsed=\(duration)") }
      }
    #endif
    defer {
      auditSystemNowPlaying()
      WidgetPublisher.shared.publish(self)
    }
    guard let song = current else {
      nowPlayingArtworkTask?.cancel()
      nowPlayingArtworkURL = nil
      nowPlayingArtwork = nil
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      return
    }
    nextSystemMetadataCheck = ContinuousClock.now.advanced(by: .seconds(1))
    let artworkURL = song.thumbnailURL?.artworkAt(544)
    if nowPlayingArtworkURL != artworkURL {
      nowPlayingArtworkTask?.cancel()
      nowPlayingArtworkURL = artworkURL
      nowPlayingArtwork = artworkURL.flatMap { nowPlayingArtworkCache[$0] }
      if nowPlayingArtwork == nil, let url = artworkURL {
        nowPlayingArtworkTask = Task { [weak self] in
          guard let image = await ArtworkImageStore.shared.image(for: url, pixels: 544),
            !Task.isCancelled
          else { return }
          let art = Self.makeSystemArtwork(image)
          guard let self, self.current != nil, self.nowPlayingArtworkURL == url else {
            return
          }
          if self.nowPlayingArtworkCache.count >= 16 { self.nowPlayingArtworkCache.removeAll() }
          self.nowPlayingArtworkCache[url] = art
          self.nowPlayingArtwork = art
          self.updateNowPlaying()
        }
      }
    }
    let commands = MPRemoteCommandCenter.shared()
    commands.nextTrackCommand.isEnabled = canSkipNext
    commands.previousTrackCommand.isEnabled = canSkipPrevious
    commands.changePlaybackPositionCommand.isEnabled = duration > 0
    refreshSystemFavorite()

    var info: [String: Any] = [
      MPMediaItemPropertyTitle: song.title,
      MPMediaItemPropertyArtist: song.artist,
      MPMediaItemPropertyAlbumTitle: song.albumName ?? "",
      MPMediaItemPropertyPlaybackDuration: duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed ?? (isPlaying ? renderedPlaybackPosition(at: .now) : position),
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? effectivePlaybackRate : 0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: effectivePlaybackRate,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
      MPNowPlayingInfoPropertyExternalContentIdentifier: song.videoId,
      MPNowPlayingInfoPropertyPlaybackQueueIndex: index,
      MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count,
    ]
    if let explicit = song.isExplicit { info[MPMediaItemPropertyIsExplicit] = explicit }
    if let nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = nowPlayingArtwork }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }
  private func auditSystemNowPlaying() {
    #if DEBUG
      guard ProcessInfo.processInfo.arguments.contains("--ui-test-now-playing-audit") else {
        return
      }
      let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
      let snapshot: [String: Any] = [
        "timestamp": Date().timeIntervalSince1970,
        "background": appIsInBackground,
        "published": info != nil,
        "title": info?[MPMediaItemPropertyTitle] as? String ?? "",
        "artwork": info?[MPMediaItemPropertyArtwork] != nil,
        "isPlaying": isPlaying, "engineActive": isPlaybackEngineActive,
      ]
      let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      let url = directory.appendingPathComponent("now-playing-publication-audit.jsonl")
      guard var data = try? JSONSerialization.data(withJSONObject: snapshot, options: [.sortedKeys])
      else { return }
      data.append(10)
      if let file = try? FileHandle(forWritingTo: url) {
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: data)
      } else {
        try? data.write(to: url, options: .atomic)
      }
    #endif
  }
  func refreshSystemFavorite() {
    let command = MPRemoteCommandCenter.shared().likeCommand
    command.localizedTitle = String(localized: "Favorite")
    command.isEnabled = current != nil && systemFavorite != nil
    command.isActive = current.map { systemFavorite?.isOn($0) == true } ?? false
  }
  private func toggleSystemFavorite() {
    guard let current else { return }
    systemFavorite?.toggle(current)
    refreshSystemFavorite()
  }
  private func registerRemote(_ command: MPRemoteCommand,
    action: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
    lifetime.commands.append((command, command.addTarget(handler: action)))
  }
  private func configureRemote() {
    let c = MPRemoteCommandCenter.shared()
    registerRemote(c.playCommand) { [weak self] _ in
      Task { @MainActor in self?.resume() }
      return .success
    }
    registerRemote(c.pauseCommand) { [weak self] _ in
      Task { @MainActor in self?.pause() }
      return .success
    }
    registerRemote(c.nextTrackCommand) { [weak self] _ in
      Task { @MainActor in self?.next() }
      return .success
    }
    registerRemote(c.togglePlayPauseCommand) { [weak self] _ in
      Task { @MainActor in self?.toggle() }
      return .success
    }
    registerRemote(c.changePlaybackPositionCommand) { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      let position = event.positionTime
      Task { @MainActor in self?.seek(position) }
      return .success
    }
    registerRemote(c.likeCommand) { [weak self] _ in
      Task { @MainActor in self?.toggleSystemFavorite() }
      return .success
    }
    registerRemote(c.previousTrackCommand) { [weak self] _ in
      Task { @MainActor in self?.previous() }
      return .success
    }
  }
}

@MainActor struct AudioCacheStore {
  let root: URL
  init(root: URL? = nil) {
    self.root =
      root
      ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Audio", isDirectory: true)
    try? FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
  }
  func clear() throws {
    let manager = FileManager.default
    try manager.createDirectory(at: root, withIntermediateDirectories: true)

    for file in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
      try manager.removeItem(at: file)
    }
  }
  func file(for id: String) -> URL? {
    let basename = root.appendingPathComponent(safe(id))
    for ext in ["m4a", "mp3", "flac", "wav", "aac", "aif", "aiff", "caf", "webm", "opus", "ogg", "audio"] {
      let candidate = basename.appendingPathExtension(ext)
      if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
    }
    return nil
  }
  func store(temp: URL, id: String, mime: String?) throws -> URL {

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let ext = NetworkAudioDownloader.audioExtension(mime: mime, url: temp)
    let target = root.appendingPathComponent(safe(id)).appendingPathExtension(ext)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.moveItem(at: temp, to: target)
    trim(keeping: target)
    return target
  }
  func trim(keeping: URL? = nil) {
    let limit = Int64(UserDefaults.standard.integer(forKey: "audio_cache_limit_bytes"))
    guard limit > 0 else { return }
    let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
    guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
    else { return }
    let entries = files.map { url -> (URL, Int64, Date) in
      let values = try? url.resourceValues(forKeys: keys)
      return (url, Int64(values?.fileSize ?? 0), values?.contentModificationDate ?? .distantPast)
    }
    var total = entries.reduce(Int64(0)) { $0 + $1.1 }
    for (url, size, _) in entries.sorted(by: { $0.2 < $1.2 }) {
      guard total > limit else { break }
      if url.lastPathComponent == keeping?.lastPathComponent { continue }
      try? FileManager.default.removeItem(at: url)
      total -= size
    }
  }
  func storeCopy(temp: URL, id: String, mime: String?) throws -> URL {

    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let ext = NetworkAudioDownloader.audioExtension(mime: mime, url: temp)
    let target = root.appendingPathComponent(safe(id)).appendingPathExtension(ext)
    try? FileManager.default.removeItem(at: target)
    try FileManager.default.copyItem(at: temp, to: target)
    trim(keeping: target)
    return target
  }
  private func safe(_ id: String) -> String {
    id.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }.reduce("") {
      $0 + String($1)
    }
  }
}



enum PlaybackPresentationClock {
  static func renderedPosition(
    _ position: Double, elapsed: Double, rate: Double, duration: Double
  ) -> Double {
    let projected = max(0, position + min(0.1, max(-0.05, elapsed)) * rate)
    return duration > 0 ? min(duration, projected) : projected
  }

  static func position(
    sampledPosition: Double, sampledAt: Date, frameAt: Date,
    running: Bool, rate: Double, duration: Double
  ) -> Double {
    let elapsed = running ? min(0.25, max(0, frameAt.timeIntervalSince(sampledAt))) : 0
    let position = max(0, sampledPosition + elapsed * rate)
    return duration > 0 ? min(duration, position) : position
  }
}

private struct PlaybackGraphFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

private final class PlaybackObserverLifetime {
  var notifications: [NSObjectProtocol] = []
  var commands: [(MPRemoteCommand, Any)] = []
  deinit {
    for token in notifications { NotificationCenter.default.removeObserver(token) }
    for (command, token) in commands { command.removeTarget(token) }
  }
}



@MainActor
private final class PlaybackPreparationExecution {
  private var identifier: UIBackgroundTaskIdentifier = .invalid
  var isActive: Bool { identifier != .invalid }
  init() {
    identifier = UIApplication.shared.beginBackgroundTask(withName: "Prepare audio playback") { [weak self] in
      Task { @MainActor in self?.end() }
    }
  }
  func end() {
    guard identifier != .invalid else { return }
    let pending = identifier
    identifier = .invalid
    UIApplication.shared.endBackgroundTask(pending)
  }
  deinit {
    let pending = identifier
    if pending != .invalid {
      Task { @MainActor in UIApplication.shared.endBackgroundTask(pending) }
    }
  }
}
