import AVFoundation
import CoreImage
import SwiftUI

struct CanvasView: UIViewRepresentable {
  let url: URL
  var fallbackURL: URL? = nil
  var isPlaying = true
  var onFrame: ((UIImage) -> Void)?
  var onRenderedChanged: ((Bool) -> Void)? = nil
  var fitPortrait = false
  var onAspectRatio: ((CGFloat) -> Void)? = nil
  func makeUIView(context: Context) -> LoopView {
    let view = LoopView(url: url, isPlaying: isPlaying)
    view.fitPortrait = fitPortrait
    view.onAspectRatio = onAspectRatio
    view.fallbackURL = fallbackURL
    view.onFrame = onFrame
    view.onRenderedChanged = onRenderedChanged
    return view
  }
  func updateUIView(_ view: LoopView, context: Context) {
    view.fitPortrait = fitPortrait
    view.onAspectRatio = onAspectRatio
    view.fallbackURL = fallbackURL
    view.onFrame = onFrame
    view.onRenderedChanged = onRenderedChanged
    view.load(url)
    view.setPlayback(isPlaying)
  }
  static func dismantleUIView(_ view: LoopView, coordinator: ()) { view.releaseResources() }
}
final class LoopView: UIView {
  private let player = AVQueuePlayer()
  private let playerLayer = AVPlayerLayer()
  private var looper: AVPlayerLooper?
  private var requestedURL: URL?
  var onFrame: ((UIImage) -> Void)?
  var onRenderedChanged: ((Bool) -> Void)?
  var fallbackURL: URL?
  var fitPortrait = false
  var onAspectRatio: ((CGFloat) -> Void)?
  private var reportedAspect: CGFloat = 0
  private var fallbackAttempted = false
  private var captureTimer: Timer?
  private var readyObservation: NSKeyValueObservation?
  private var initialCapture: Task<Void, Never>?
  private var hasCapturedFrame = false
  private var hasRenderedCurrentVideo = false
  private weak var sampledItem: AVPlayerItem?
  private var videoOutput: AVPlayerItemVideoOutput?
  private let imageContext = CIContext()
  private var allowsPlayback: Bool
  init(url: URL, isPlaying: Bool) {
    allowsPlayback = isPlaying
    super.init(frame: .zero)
    isOpaque = false
    backgroundColor = .clear
    clipsToBounds = true
    playerLayer.player = player
    playerLayer.videoGravity = .resizeAspectFill
    layer.addSublayer(playerLayer)
    readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) {
      [weak self] _, _ in
      Task { @MainActor [weak self] in self?.renderingChanged() }
    }
    load(url)
  }
  required init?(coder: NSCoder) { nil }
  func releaseResources() {
    captureTimer?.invalidate()
    captureTimer = nil
    initialCapture?.cancel()
    initialCapture = nil
    readyObservation?.invalidate()
    readyObservation = nil
    player.pause()
    looper?.disableLooping()
    looper = nil
    if let videoOutput, let sampledItem { sampledItem.remove(videoOutput) }
    videoOutput = nil
    sampledItem = nil
    player.removeAllItems()
    playerLayer.player = nil
    imageContext.clearCaches()
    onFrame = nil
    onRenderedChanged = nil
    onAspectRatio = nil
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    updateVideoLayout()
  }
  private func updateVideoLayout() {


    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let size = player.currentItem?.presentationSize ?? .zero
    guard size.width > 0, size.height > 0 else {
      playerLayer.frame = bounds
      return
    }
    let aspect = size.width / size.height
    if fitPortrait && aspect < 1 {
      var frame = AVMakeRect(aspectRatio: size, insideRect: bounds)
      frame.origin.y = 0
      playerLayer.frame = frame
      playerLayer.videoGravity = .resizeAspect
    } else {
      playerLayer.frame = bounds
      playerLayer.videoGravity = .resizeAspectFill
    }
    if reportedAspect != aspect {
      reportedAspect = aspect
      Task { @MainActor [weak self] in
        guard let self, reportedAspect == aspect else { return }
        onAspectRatio?(aspect)
      }
    }
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    captureTimer?.invalidate()
    captureTimer = nil
    initialCapture?.cancel()
    guard window != nil else {
      player.pause()
      return
    }
    updatePlayback()
    renderingChanged()
    captureTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
      Task { @MainActor [weak self] in self?.captureFrame() }
    }
  }
  private func captureFrame() {
    if player.currentItem?.status == .failed || looper?.status == .failed,
      !fallbackAttempted, let fallbackURL, fallbackURL != requestedURL
    {
      fallbackAttempted = true
      replaceItem(with: fallbackURL)
      return
    }
    guard let item = player.currentItem else { return }
    guard playerLayer.isReadyForDisplay, allowsPlayback || !hasCapturedFrame, let onFrame else {
      return
    }
    if sampledItem !== item {
      if let videoOutput, let sampledItem { sampledItem.remove(videoOutput) }
      let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
      ])
      item.add(output)
      videoOutput = output
      sampledItem = item
    }
    guard
      let buffer = videoOutput?.copyPixelBuffer(
        forItemTime: item.currentTime(), itemTimeForDisplay: nil)
    else { return }
    let decoded = CIImage(cvPixelBuffer: buffer)
    let crop = CanvasGeometry.sampleRect(
      source: decoded.extent.size, viewport: bounds.size,
      fitPortrait: fitPortrait)
    let image = decoded.cropped(to: crop)
    let scale = 120 / max(image.extent.width, image.extent.height)
    let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    guard let cgImage = imageContext.createCGImage(small, from: small.extent) else { return }
    hasCapturedFrame = true
    onFrame(UIImage(cgImage: cgImage))
  }
  private func renderingChanged() {
    updateVideoLayout()
    let ready = playerLayer.isReadyForDisplay
    if ready { hasRenderedCurrentVideo = true }
    onRenderedChanged?(hasRenderedCurrentVideo)
    guard ready, !hasCapturedFrame, window != nil else { return }
    initialCapture?.cancel()
    initialCapture = Task { @MainActor [weak self] in
      for _ in 0..<20 {
        guard let self, !Task.isCancelled, !self.hasCapturedFrame else { return }
        self.captureFrame()
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }
  func load(_ url: URL) {
    guard requestedURL != url else { return }
    requestedURL = url
    fallbackAttempted = false
    replaceItem(with: url)
  }
  private func replaceItem(with url: URL) {
    initialCapture?.cancel()
    hasCapturedFrame = false
    hasRenderedCurrentVideo = false
    onRenderedChanged?(false)
    looper?.disableLooping()
    player.removeAllItems()
    looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    player.isMuted = true
    updatePlayback()
  }
  func setPlayback(_ playing: Bool) {
    guard allowsPlayback != playing else { return }
    allowsPlayback = playing
    updatePlayback()
  }
  private func updatePlayback() {
    if allowsPlayback && window != nil { player.play() } else { player.pause() }
  }
}

struct DynamicArtwork: View {
  @Environment(AppModel.self) var app
  @Environment(\.scenePhase) private var scenePhase
  let song: Song?
  let size: CGFloat
  let radius: CGFloat
  var height: CGFloat? = nil
  var onFrame: ((UIImage) -> Void)? = nil
  var fitPortrait = false
  var preferPortrait = false
  var stillHeight: CGFloat? = nil
  var onAspectRatio: ((CGFloat) -> Void)? = nil
  var pausedForPanel = false
  var presentationCollapse: Double? = nil
  var showsStill = true
  var animatesReadiness = true
  var onRenderedChanged: ((Bool) -> Void)? = nil
  var networkMetered: () -> Bool? = { ConnectionCost.shared.isMetered }
  var networkAvailable: () -> Bool? = { ConnectionCost.shared.isAvailable }
  var loadCanvas: @Sendable (Song) async -> CanvasArtwork? = {
    await CanvasRepository.shared.canvas(for: $0)
  }
  var onCanvasResolved: ((CanvasArtwork?) -> Void)? = nil
  @State private var canvas: CanvasArtwork?
  @State private var canvasSong: Song?
  @State private var lookupRecordingKey: String?
  @State private var canvasRendered = false
  private var allowsCanvas: Bool {
    app.settings.animatedCanvas
      && ((app.settings.canvasOverCellular && !UserDefaults.standard.bool(forKey: "data_saver")) || networkMetered() != true)
  }
  var body: some View {
    let recordingKey = song?.artworkRecordingKey
    let allowed = allowsCanvas
    let connected = networkAvailable() != false
    let keepsAlbumCanvas = canvas?.canCarry(from: canvasSong, to: song) == true
    ZStack(alignment: .top) {
      if showsStill {
        Artwork(url: song?.thumbnailURL, radius: radius, pixels: 1200)
          .frame(width: size, height: stillHeight ?? height ?? size)
      }
      if allowed, let canvas, canvasSong?.artworkRecordingKey == recordingKey || keepsAlbumCanvas {
        CanvasView(
          url: preferPortrait ? canvas.portraitURL ?? canvas.url : canvas.url,
          fallbackURL: preferPortrait && canvas.portraitURL != nil ? canvas.url : canvas.fallbackURL,
          isPlaying: scenePhase == .active && !pausedForPanel, onFrame: onFrame,
          onRenderedChanged: {
            canvasRendered = $0
            onRenderedChanged?($0)
          }, fitPortrait: fitPortrait,
          onAspectRatio: onAspectRatio
        )
        .opacity(canvasRendered ? 1 : 0)
        .animation(
          app.settings.reduceAnimation || !animatesReadiness ? nil
            : .timingCurve(0.4, 0, 0.2, 1, duration: 0.32),
          value: canvasRendered)
        .modifier(CanvasPanelVisibility(progress: presentationCollapse ?? (pausedForPanel ? 1 : 0)))
        .animation(
          app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.42),
          value: presentationCollapse ?? (pausedForPanel ? 1 : 0))
      }
    }.frame(width: size, height: height ?? size).clipShape(
      RoundedRectangle(cornerRadius: radius, style: .continuous)
    )
    .task(id: CanvasLookupKey(recording: recordingKey, allowed: allowed, connected: connected)) {
      if !allowed || (canvasSong?.artworkRecordingKey != recordingKey && !keepsAlbumCanvas) {
        canvasSong = nil
        lookupRecordingKey = nil
        canvas = nil
        canvasRendered = false
        onRenderedChanged?(false)
        onAspectRatio?(0)
      }
      guard allowed, connected, lookupRecordingKey != recordingKey, let song else { return }
      let result = await loadCanvas(song)
      guard !Task.isCancelled else { return }
      if let result {
        canvasSong = song
        canvas = result
        lookupRecordingKey = recordingKey
      }
    }
    .onChange(of: canvas) { _, result in onCanvasResolved?(result) }
  }
}


struct CanvasLookupKey: Equatable {
  let recording: String?
  let allowed: Bool
  let connected: Bool
}



struct CanvasPanelVisibility: @MainActor AnimatableModifier {
  var progress: Double
  var inverse = false
  var enabled = true
  var dockOffset: CGFloat = 0
  var dockTravel: CGFloat = 1
  var reveal: Double = 1
  var animatableData: AnimatablePair<AnimatablePair<Double, CGFloat>, Double> {
    get { .init(.init(progress, dockOffset), reveal) }
    set {
      progress = newValue.first.first
      dockOffset = newValue.first.second
      reveal = newValue.second
    }
  }
  func body(content: Content) -> some View {
    let dock = min(1, max(0, 1 - dockOffset / max(1, dockTravel)))
    let fade = max(0, (dock - 0.15) / 0.85)
    let video = max(0, 1 - 2 * progress) * fade * min(1, max(0, reveal))
    content.opacity(enabled ? (inverse ? 1 - video : video) : 1)
  }
}

enum CanvasGeometry {
  static func immersiveFade(sourceBottom: CGFloat, captionTop: CGFloat,
    height: CGFloat, artworkVisibilityAtCaption: Double = 0.16) -> [Gradient.Stop] {
    let extent = max(1, height)
    let end = max(0, min(extent, sourceBottom, captionTop + extent * 0.18))
    guard end > 0 else { return [.init(color: .clear, location: 0), .init(color: .clear, location: 1)] }
    let start = max(0, min(captionTop - extent * 0.23, end - extent * 0.23))
    let caption = min(end, max(start, captionTop))
    let lead = caption - start
    let tail = end - caption
    let captionOpacity = artworkVisibilityAtCaption * Double(tail / (tail + extent * 0.03))
    return [
      .init(color: .white, location: start / extent),
      .init(color: .white.opacity(0.94), location: (start + lead * 0.42) / extent),
      .init(color: .white.opacity(0.5 + 0.5 * captionOpacity), location: (start + lead * 0.77) / extent),
      .init(color: .white.opacity(captionOpacity), location: caption / extent),
      .init(color: .clear, location: end / extent),
      .init(color: .clear, location: 1),
    ]
  }

  static func sampleRect(source: CGSize, viewport: CGSize, fitPortrait: Bool) -> CGRect {
    let full = CGRect(origin: .zero, size: source)
    guard source.width > 0, source.height > 0, viewport.width > 0, viewport.height > 0 else {
      return full
    }
    let sourceAspect = source.width / source.height
    if fitPortrait && sourceAspect < 1 { return full }
    let viewAspect = viewport.width / viewport.height
    if sourceAspect > viewAspect {
      let width = source.height * viewAspect
      return CGRect(x: (source.width - width) / 2, y: 0, width: width, height: source.height)
    }
    let height = source.width / viewAspect
    return CGRect(x: 0, y: (source.height - height) / 2, width: source.width, height: height)
  }
}
