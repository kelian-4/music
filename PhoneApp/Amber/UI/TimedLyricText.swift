import SwiftUI
import UIKit

@MainActor @Observable
final class LyricFrameClock {
  private(set) var frame: LyricDisplayFrame?
  private(set) var playbackRevision: UInt64?
  @ObservationIgnored private(set) var position: Double?
  @ObservationIgnored private let sweeps = NSHashTable<SweptLyricUIView>.weakObjects()

  func publish(_ frame: LyricDisplayFrame) {
    position = frame.position
    if playbackRevision != frame.playbackRevision { playbackRevision = frame.playbackRevision }
    for sweep in sweeps.allObjects { sweep.advanceSweep(to: frame.position) }
    self.frame = frame
  }

  func add(_ sweep: SweptLyricUIView) { sweeps.add(sweep) }
  func remove(_ sweep: SweptLyricUIView) { sweeps.remove(sweep) }
  func matches(_ player: PlayerModel) -> Bool {
    playbackRevision == player.presentationRevision
  }
}

struct LyricDisplayFrame: Equatable {
  let date: Date
  let position: Double
  var playbackRevision: UInt64 = 0
}

@MainActor final class TabletLyricFrameContinuity {
  private var previous: LyricDisplayFrame?

  func publish(_ frame: LyricDisplayFrame) -> LyricDisplayFrame {
    let position = stablePosition(frame.position, revision: frame.playbackRevision)
    let accepted = LyricDisplayFrame(date: frame.date, position: position, playbackRevision: frame.playbackRevision)
    previous = accepted
    return accepted
  }

  func stablePosition(_ position: Double, revision: UInt64) -> Double {
    guard let previous, previous.playbackRevision == revision, previous.position > position,
      previous.position - position <= 0.075 else { return position }
    return previous.position
  }
}

extension EnvironmentValues {
  @Entry var lyricFrameClock: LyricFrameClock? = nil
  @Entry var lyricRenderingEnabled = true
}



private struct LyricFrameHost: ViewModifier {
  @Environment(PlayerModel.self) private var player
  @Environment(\.scenePhase) private var scenePhase
  @State private var clock = LyricFrameClock()
  @Environment(\.lyricRenderingEnabled) private var renderingEnabled
  let playing: Bool
  let prepareFrame: ((LyricDisplayFrame, CFTimeInterval, CFTimeInterval) -> LyricDisplayFrame)?

  func body(content: Content) -> some View {
    content.environment(\.lyricFrameClock, clock)
      .background {
        LyricsDisplayLink(paused: !playing || !renderingEnabled || scenePhase != .active) { date, timestamp, interval in
          let frame = LyricDisplayFrame(date: date, position: player.renderedPlaybackPosition(at: date),
            playbackRevision: player.presentationRevision)
          clock.publish(prepareFrame?(frame, timestamp, interval) ?? frame)
        }
          .frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
      }
  }
}

extension View {
  func lyricFrameClock(playing: Bool,
    prepareFrame: ((LyricDisplayFrame, CFTimeInterval, CFTimeInterval) -> LyricDisplayFrame)? = nil) -> some View {
    modifier(LyricFrameHost(playing: playing, prepareFrame: prepareFrame))
  }
}

struct LyricsTimeline<Content: View>: View {
  @Environment(PlayerModel.self) private var player
  @Environment(\.lyricFrameClock) private var clock
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.lyricRenderingEnabled) private var renderingEnabled
  let paused: Bool
  @ViewBuilder let content: (LyricDisplayFrame) -> Content

  var body: some View {
    let idle = paused || !renderingEnabled || scenePhase != .active
    let frame = idle || clock?.matches(player) != true ? nil : clock?.frame
    let now = Date.now
    content(frame ?? .init(date: now, position: player.presentationPosition(at: now)))
  }
}

private struct LyricsDisplayLink: UIViewRepresentable {
  let paused: Bool
  let sample: (Date, CFTimeInterval, CFTimeInterval) -> Void

  func makeUIView(context: Context) -> DisplayView { DisplayView() }

  func updateUIView(_ view: DisplayView, context: Context) {
    view.sample = sample
    view.paused = paused
    view.updateDisplayLink()
  }

  static func dismantleUIView(_ view: DisplayView, coordinator: ()) { view.stop() }

  final class DisplayView: UIView {
    var paused = true
    var sample: ((Date, CFTimeInterval, CFTimeInterval) -> Void)?
    private var link: CADisplayLink?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      updateDisplayLink()
    }

    func updateDisplayLink() {
      guard let screen = window?.windowScene?.screen else { stop(); return }
      if link == nil, !paused {
        let link = CADisplayLink(target: self, selector: #selector(displayFrame(_:)))
        let maximum = Float(screen.maximumFramesPerSecond)
        link.preferredFrameRateRange = CAFrameRateRange(
          minimum: min(60, maximum), maximum: maximum, preferred: maximum)
        link.add(to: .main, forMode: .common)
        self.link = link
      }
      link?.isPaused = paused
    }

    func stop() {
      link?.invalidate()
      link = nil
    }

    @objc private func displayFrame(_ link: CADisplayLink) {
      let timestamp = link.targetTimestamp
      sample?(Date.now.addingTimeInterval(timestamp - CACurrentMediaTime()), timestamp, timestamp - link.timestamp)
    }
  }
}

struct InstrumentalLyricDots: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  let start: Double
  let end: Double
  let active: Bool
  var body: some View {
    LyricsTimeline(paused: !player.isPlaying || !active) { frame in
      let motion = InstrumentalLyricMotion.sample(
        position: app.settings.adjustedLyricsPosition(frame.position),
        start: start, end: end, reduceMotion: app.settings.reduceAnimation)
      Canvas { context, _ in
        let radius = 6 * motion.scale
        let centerY = UIDevice.current.userInterfaceIdiom == .pad ? 35.5 : 29.5
        for dot in 0..<3 {
          let x = 34 + Double(dot - 1) * 20 * motion.scale
          let rect = CGRect(x: x - radius, y: centerY - radius, width: radius * 2, height: radius * 2)
          context.fill(
            Path(ellipseIn: rect),
            with: .color(.white.opacity(motion.dotOpacities[dot] * motion.opacity)))
        }
      }
      .frame(height: 65)

      .padding(.horizontal, -8)
      .opacity(active ? 1 : 0)
    }



    .frame(height: 65, alignment: .top)
    .accessibilityLabel("Instrumental")
    .accessibilityHidden(!active)
  }
}


struct TimedLyricText: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let line: LyricLine
  let fontSize: CGFloat
  var browsing = false
  var active = true
  var sung = false
  var focused: Bool? = nil
  var body: some View {
    VStack(alignment: line.alignedEnd ? .trailing : .leading, spacing: 0) {
      vocal(text: line.text, words: line.words, size: fontSize, lead: true)
        .padding(.horizontal, 10)
        .padding(.top, UIDevice.current.userInterfaceIdiom == .pad && fontSize == 48
          && (line.words.isEmpty || !app.settings.syncedLyrics) ? 20 : 10)
        .padding(.bottom, UIDevice.current.userInterfaceIdiom == .pad && fontSize == 48
          && (line.words.isEmpty || !app.settings.syncedLyrics) ? 20 : 14)
      if let backing = line.background {
        vocal(
          text: backing.presentationText, words: backing.presentationWords, size: 22, lead: false
        )
        .padding(.horizontal, 10).padding(.bottom, 14)


        .opacity(backingVisible ? 1 : 0)
        .accessibilityHidden(!backingVisible)
      }
    }.frame(maxWidth: .infinity, alignment: line.alignedEnd ? .trailing : .leading)
      .animation(
        app.settings.reduceAnimation
          ? nil : .timingCurve(0.41, 0, 0.12, 0.99, duration: backingVisible ? 0.4 : 0.45),
        value: backingVisible)
  }
  private var backingVisible: Bool {
    guard let backing = line.background else { return false }
    if !app.settings.syncedLyrics { return true }
    if backing.words.isEmpty { return active }
    let now = app.settings.adjustedLyricsPosition(player.position)
    return active || (now >= backing.time - 0.25 && now < (backing.words.last?.end ?? backing.time))
  }
  @ViewBuilder private func vocal(text: String, words: [LyricWord], size: CGFloat, lead: Bool)
    -> some View
  {
    let emphasized = focused ?? active




    let vocalActive = lead ? emphasized : active
    if words.isEmpty || !app.settings.syncedLyrics {
      let inactiveAlpha = UIDevice.current.userInterfaceIdiom == .pad && size == 48 && !sung
        ? 0.21 : 0.15
      Text(text).font(.system(size: size, weight: .bold)).tracking(0)
        .opacity(lead ? (!app.settings.syncedLyrics || active ? 1 : inactiveAlpha) : 0.4)
        .animation(
          app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.12),
          value: active)
    } else {
      TimedLyricWords(
        identity: line.id,
        text: text, words: words, fontSize: size, alignEnd: line.alignedEnd,
        rise: lead, glow: lead && active && emphasized && !browsing,
        active: vocalActive && !browsing,


        unsungAlpha: lead ? (emphasized || browsing ? 0.45
          : size == 48 ? (sung ? 0.25 : 0.27) : 0.17) : 0.2,
        sungAlpha: lead ? 1 : 0.4)
      .animation(
        app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.18),
        value: focused)
    }
  }
}

struct TimedLyricWords: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  @Environment(\.lyricFrameClock) private var clock
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.lyricRenderingEnabled) private var renderingEnabled
  let identity: UUID
  let text: String
  let words: [LyricWord]
  let fontSize: CGFloat
  let alignEnd: Bool
  let rise: Bool
  let glow: Bool
  let active: Bool
  var maxLines = 0
  var unsungAlpha = 0.45
  var sungAlpha = 1.0
  @State private var animationWindow = 0...Double.greatestFiniteMagnitude
  var body: some View {
    let clock = player.isPlaying && renderingEnabled && scenePhase == .active
      && clock?.matches(player) == true ? clock : nil
    SweptLyricText(
      identity: identity,
      text: text, words: words,
      position: clock?.position ?? player.presentationPosition(at: .now),
      fontSize: fontSize, alignEnd: alignEnd,
      animate: rise && !app.settings.reduceAnimation,
      glow: glow && !app.settings.reduceAnimation, active: active,
      maxLines: maxLines, unsungAlpha: unsungAlpha, sungAlpha: sungAlpha,
      clock: clock, animationWindow: animationWindow,
      lyricsOffset: Double(app.settings.lyricsOffsetMs ?? 0) / 1000)
      .onChange(of: identity, initial: true) { _, _ in
        animationWindow = AppleHeldLyricMotion.window(words: words)
      }
  }
}



struct CurrentPlayerLyricStrip: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  @State private var introLine = "Just the groove for now"
  private var current: LyricLine? {
    app.playerLyrics.last {
      $0.time >= 0 && $0.time <= app.settings.adjustedLyricsPosition(player.position)
    }
  }
  private var synced: Bool { app.playerLyrics.contains { $0.time > 0 } }
  private var instrumental: Bool { synced && (current == nil || current?.isGap == true) }
  private var text: String {
    if app.lyricsLoading { return "Finding lyrics…" }
    if app.playerLyrics.isEmpty { return "No lyrics for this track" }
    if !synced { return "Lyrics" }
    if !instrumental { return current?.text ?? "" }
    let firstVocal = app.playerLyrics.first { !$0.isGap }?.time ?? 0
    return app.settings.adjustedLyricsPosition(player.position) < firstVocal
      ? introLine : "Instrumental"
  }
  var body: some View {
    GeometryReader { geometry in
      let note = instrumental || (!synced && !app.playerLyrics.isEmpty)
      let font = LyricTypography.font(size: 16)
      let naturalWidth = ceil(
        (text as NSString).size(withAttributes: [.font: font, .kern: -0.2]).width)
      let available = max(1, geometry.size.width - 20 - (note ? 22 : 0))
      HStack(spacing: 6) {
        if note { Image(systemName: "music.note").frame(width: 16, height: 16) }
        Group {
          if let current, !current.words.isEmpty, synced && !instrumental {
            TimedLyricWords(
              identity: current.id, text: current.text, words: current.words,
              fontSize: 16, alignEnd: false, rise: false, glow: false, active: true,
              maxLines: 1, unsungAlpha: 0.55
            )
            .frame(width: min(available, naturalWidth), height: 20)
          } else {
            Text(text).lineLimit(1).truncationMode(.tail)
              .foregroundStyle(.white.opacity(instrumental ? 0.5 : 1))
              .frame(width: min(available, naturalWidth), alignment: .leading)
          }
        }.id(current?.id)
          .transition(
            .asymmetric(
              insertion: .opacity.combined(with: .offset(y: 7)),
              removal: .opacity.combined(with: .offset(y: -7))))
        Image(systemName: "chevron.right").font(.amber(size: 12, weight: .semibold))
          .frame(width: 14, height: 14).foregroundStyle(.white.opacity(0.5))
        Spacer(minLength: 0)
      }.font(.amber(size: 16, weight: .semibold)).tracking(-0.2).foregroundStyle(.white)
        .frame(height: 20, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .animation(
          app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.34),
          value: current?.id)
    }.frame(height: 28)
      .lyricFrameClock(playing: player.isPlaying && synced && current?.words.isEmpty == false)
      .task(id: player.current?.videoId) {
        introLine = [
          "The beat is landing", "The song is starting", "Warming up", "Setting the mood",
          "Bass first, words later", "Wait for it", "Feel that build", "Just the groove for now",
          "The hook is on the way", "Let it breathe",
        ].randomElement()!
      }
  }
}
