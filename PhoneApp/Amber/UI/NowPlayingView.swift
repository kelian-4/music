import AVKit
import MediaPlayer
import SwiftUI
#if DEBUG
  import OSLog
#endif

enum PlayerPanel: String { case artwork, lyrics, queue }

enum PlayerPanelPreferences {
  static let key = "player.lastPanel"
  static var store: UserDefaults {
    #if DEBUG
      if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-test-player-panel-preferences=") }),
        let store = UserDefaults(suiteName: String(argument.dropFirst("--ui-test-player-panel-preferences=".count))) {
        return store
      }
    #endif
    return .standard
  }
  static var initial: PlayerPanel {
    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      if arguments.contains("--ui-test-lyrics") { return .lyrics }
      if arguments.contains("--ui-test-queue") { return .queue }
      if arguments.contains(where: { $0.hasPrefix("--ui-test-") }),
        !arguments.contains(where: { $0.hasPrefix("--ui-test-player-panel-preferences=") }) { return .artwork }
    #endif
    return PlayerPanel(rawValue: store.string(forKey: key) ?? "") ?? .artwork
  }
}

struct NowPlayingView: View {
  @Environment(PlayerModel.self) var p
  @Environment(AppModel.self) var app
  @Environment(\.displayScale) private var displayScale
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @Binding var dismissalOffset: CGFloat
  var isPresented = true
  var topInset: CGFloat = 0
  var bottomInset: CGFloat = 0
  var horizontalInsets = EdgeInsets()
  var dismissalTravel: CGFloat = 900
  var presentationTravel: CGFloat = 900
  var miniArtworkFrame = CGRect.zero
  @Binding var panel: PlayerPanel
  var onClose: () -> Void
  var onRelease: (CGFloat) -> Void
  @AppStorage("hide_status_bar_in_player") private var hideStatusBar = false
  @AppStorage("player_lyric_line") private var showsLyricLine = false
  @AppStorage("show_music_videos") private var showsMusicVideo = false
  @State var actions = ProcessInfo.processInfo.arguments.contains("--ui-test-actions")
  @State private var panelShowsLyrics = ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics")
  @State private var panelReady =
    ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics")
    || ProcessInfo.processInfo.arguments.contains("--ui-test-queue")
  @State private var panelOpacity: Double =
    ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics")
      || ProcessInfo.processInfo.arguments.contains("--ui-test-queue") ? 1 : 0
  @State private var panelProgress: CGFloat =
    ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics")
      || ProcessInfo.processInfo.arguments.contains("--ui-test-queue") ? 1 : 0
  @State private var lyricsControls =
    !ProcessInfo.processInfo.arguments.contains("--ui-test-reference-replay")
  @State private var favoritePassageSong: Song?
  @State private var lyricsOffset = false
  @State private var lyricsShare: LyricsShareRequest?
  @State private var lyricsProviders = ProcessInfo.processInfo.arguments.contains(
    "--ui-test-providers")
  @State private var controlsInteraction = Date()
  @State private var controlsDragging = false
  @State private var volumeDragging = false
  @State private var canvasFrame: UIImage?
  @State private var coverPaletteReady = false
  @State private var artworkControlColors: PlayerControlColors?
  private func coverControlTint(immersive: Bool) -> Color {
    guard let colors = artworkControlColors else { return .white }
    let rgb = immersive ? colors.immersive : colors.artwork
    return Color(.sRGB, red: rgb.x, green: rgb.y, blue: rgb.z, opacity: 1)
  }
  @State private var resolvedCanvas: CanvasArtwork?
  private var hasMotionArtwork: Bool { resolvedCanvas != nil }
  @State private var playlistPicker = false
  @State private var canvasAspect: CGFloat = 0
  @State private var canvasRendered = false
  @State private var canvasReveal = 0.0
  private let controlSpread: CGFloat = 21
  @State private var heroAnchor: CGFloat = 0
  @State private var titleOverflowing = false
  private var queue: Bool {
    get { panel == .queue }
    nonmutating set {
      if newValue { panel = .queue }
      else if panel == .queue { panel = .artwork }
    }
  }
  private var lyrics: Bool {
    get { panel == .lyrics }
    nonmutating set {
      if newValue { panel = .lyrics }
      else if panel == .lyrics { panel = .artwork }
    }
  }

  init(dismissalOffset: Binding<CGFloat>, isPresented: Bool = true, topInset: CGFloat = 0, bottomInset: CGFloat = 0,
    horizontalInsets: EdgeInsets = EdgeInsets(),
    dismissalTravel: CGFloat = 900, presentationTravel: CGFloat = 900,
    miniArtworkFrame: CGRect = .zero, panel: Binding<PlayerPanel>,
    onClose: @escaping () -> Void, onRelease: @escaping (CGFloat) -> Void) {
    _dismissalOffset = dismissalOffset
    self.isPresented = isPresented
    self.topInset = topInset
    self.bottomInset = bottomInset
    self.horizontalInsets = horizontalInsets
    self.dismissalTravel = dismissalTravel
    self.presentationTravel = presentationTravel
    self.miniArtworkFrame = miniArtworkFrame
    _panel = panel
    self.onClose = onClose
    self.onRelease = onRelease
    let selected = panel.wrappedValue
    _panelShowsLyrics = State(initialValue: selected == .lyrics)
    _panelReady = State(initialValue: selected != .artwork)
    _panelOpacity = State(initialValue: selected == .artwork ? 0 : 1)
    _panelProgress = State(initialValue: selected == .artwork ? 0 : 1)
  }
  var body: some View {
    GeometryReader { g in

      let separatePanels = MusicDisplayLayout.usesColumns(in: g, sizeClass: horizontalSizeClass)
      let isTablet = UIDevice.current.userInterfaceIdiom == .pad
      let stackedPanels = UIDevice.current.userInterfaceIdiom == .phone
        && MusicDisplayLayout.usesStackedPlayer(in: g)
      let tabletPanels = isTablet
        && MusicDisplayLayout.tabletPlayerUsesColumns(size: CGSize(
          width: g.size.width, height: g.size.height + topInset + bottomInset))
      let viewportWidth = max(1, g.size.width - horizontalInsets.leading - horizontalInsets.trailing)
      let widePortraitTransport = UIDevice.current.userInterfaceIdiom == .phone
        && MusicDisplayLayout.usesWidePortraitTransport(size: CGSize(width: viewportWidth,
          height: g.size.height + topInset + bottomInset))
      let contentWidth = min(max(264, viewportWidth - 60),
        UIDevice.current.userInterfaceIdiom == .pad && !tabletPanels ? 668 : 560)
      let fullBleed = !stackedPanels && app.settings.fullBleedArtwork && app.settings.animatedCanvas
        && hasMotionArtwork && canvasRendered && viewportWidth < 600
      let immersiveArtwork = fullBleed || (separatePanels && !tabletPanels && !stackedPanels
        && app.settings.fullBleedArtwork && app.settings.animatedCanvas && hasMotionArtwork && canvasRendered)
      let controlTint = coverControlTint(immersive: immersiveArtwork)
      let allowsFullBleed = app.settings.fullBleedArtwork && viewportWidth < 600
      let surfaceHeight = g.size.height + topInset + bottomInset
      ZStack {
        Backdrop(
          url: p.current?.thumbnailURL, canvasFrame: canvasFrame,
          preferCanvas: false, extendsIntoSafeArea: false, isActive: isPresented,
          onCoverPaletteReady: { coverPaletteReady = $0 },
          onControlColors: { artworkControlColors = $0 }
        )
        .overlay {
          if immersiveArtwork {
            LinearGradient(stops: [
              .init(color: .clear, location: PlayerControlColors.shadeStart),
              .init(color: .black.opacity(PlayerControlColors.shadeOpacity), location: PlayerControlColors.shadeEnd),
              .init(color: .black.opacity(PlayerControlColors.shadeOpacity), location: 1),
            ], startPoint: .top, endPoint: .bottom)
          }
        }
        .frame(width: g.size.width, height: g.size.height + topInset + bottomInset)
        .compositingGroup()
        .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
        .offset(y: -topInset)
        .frame(width: g.size.width, height: g.size.height, alignment: .top)
        VStack(spacing: 0) {
          ZStack(alignment: .top) {
            Button {
              onClose()
            } label: {
              Color.clear.frame(width: 100, height: Self.dismissalHandleHeight)
                .overlay(alignment: .top) {
                  Capsule().fill(.white.opacity(0.70))
                    .overlay { Capsule().strokeBorder(.black.opacity(immersiveArtwork ? 0.55 : 0), lineWidth: 0.75) }
                    .frame(width: UIDevice.current.userInterfaceIdiom == .pad ? 60 : 38,
                      height: UIDevice.current.userInterfaceIdiom == .pad ? 4 : 5)
                    .shadow(color: .black.opacity(0.2), radius: 2)
                    .offset(y: UIDevice.current.userInterfaceIdiom == .pad ? 12 : 6)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Close player")
              .accessibilityValue(canvasRendered ? "Animated artwork" : "Still artwork")
              .modifier(PlayerControlVisibility(presented: isPresented))
          }.frame(height: 32, alignment: .top).zIndex(2)
            .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
            .animation(
              app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.42),
              value: lyrics || queue)

          Color.clear.frame(height: 8)
          if tabletPanels {
            tabletPlayer(in: g)
          } else if #available(iOS 27.1, *), stackedPanels {
            stackedPlayer(tint: controlTint)
          } else if #available(iOS 27.1, *), separatePanels {
            dividedPlayer(in: g, tint: controlTint)
          } else {
            GeometryReader { region in
              core(
                region, contentWidth: contentWidth,
                fullBleed: fullBleed, allowsFullBleed: allowsFullBleed, surfaceHeight: surfaceHeight,
                viewportWidth: viewportWidth, viewportOriginX: horizontalInsets.leading)
            }.frame(maxHeight: .infinity)
            let controlsVisible = !lyrics || lyricsControls
            if isTablet {
              VStack(spacing: 0) {
                portraitPlaybackControls(contentWidth: contentWidth, tint: controlTint,
                  widePortraitTransport: widePortraitTransport)
              }
              .opacity(controlsVisible ? 1 : 0)
              .allowsHitTesting(controlsVisible)
              .accessibilityHidden(!controlsVisible)
            } else if controlsVisible {
              portraitPlaybackControls(contentWidth: contentWidth, tint: controlTint,
                widePortraitTransport: widePortraitTransport)
            }
          }
        }.frame(width: separatePanels || tabletPanels || stackedPanels ? g.size.width : contentWidth)
          .frame(maxHeight: .infinity)
          .offset(x: separatePanels || tabletPanels || stackedPanels ? 0
            : (horizontalInsets.leading - horizontalInsets.trailing) / 2)
      }.coordinateSpace(name: "playerSurface").contentShape(Rectangle())
        .onChange(of: g.size, initial: true) { _, size in
          #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-test-player"), #available(iOS 27.1, *) {
              let occlusions = g.reservedRegions(kind: .occlusion).map { "\($0.frame):\($0.margins)" }
              print("DUO_REGIONS size=\(size) safe=\(g.safeAreaInsets) horizontal=\(horizontalInsets) occlusions=\(occlusions)")
            }
          #endif
        }
        .simultaneousGesture(
          DragGesture(minimumDistance: 15, coordinateSpace: .global).onChanged { value in
            let allowedTop =
              queue || lyrics ? CGFloat(100) : max(100, heroAnchor + 70 - g.frame(in: .global).minY)
            guard value.startLocation.y - g.frame(in: .global).minY < allowedTop,
              abs(value.translation.height) > abs(value.translation.width),
              value.translation.height > 0
            else { return }
            dismissalOffset = value.translation.height
          }.onEnded { value in
            guard dismissalOffset > 0 else { return }
            onRelease(value.velocity.height)
          }, including: tabletPanels ? .subviews : .all)
        .gesture(TabletPlayerDismissPan(
          enabled: isPresented && tabletPanels,
          regions: tabletDismissRegions(in: g),
          onChanged: { dismissalOffset = $0 },
          onEnded: { onRelease($0) }))
    }.tint(.white).presentationBackground(.clear).presentationDragIndicator(.hidden)

      .overlay {
        if actions, let song = p.current {
          SongOptionsDrawer(
            song: song, onDismiss: { actions = false }, showPlayerExtras: true,
            onLyricsOffset: {
              actions = false
              lyricsOffset = true
            })
        }
      }
      .sheet(item: $favoritePassageSong) { song in
        FavoritePassageView(song: song)
      }
      .sheet(isPresented: $lyricsOffset) { LyricsOffsetSheet { lyricsOffset = false } }
      .sheet(isPresented: $lyricsProviders) { LyricsProviderSheet { lyricsProviders = false } }
      .sheet(item: $lyricsShare) { request in
        if let song = p.current {
          LyricsShareSheet(song: song, lines: app.playerLyrics, initialSelection: request.selected)
        }
      }
      .sheet(isPresented: $playlistPicker) {
        if let song = p.current { NavigationStack { AddToPlaylistView(song: song) } }
      }
      .task(id: "\(isPresented):\(p.current?.lyricsRecordingKey ?? ""):\(app.lyricsConfigurationKey)") {
        guard isPresented else { return }
        await app.loadLyrics(for: p.current)
      }
      .onChange(of: isPresented && scenePhase == .active && !reduceMotion
        && !app.settings.reduceAnimation, initial: true) { _, enabled in
        p.setBackdropMeterEnabled(enabled)
      }
      .onDisappear { p.setBackdropMeterEnabled(false) }
      .onChange(of: isPresented) { _, presented in
        if presented {
          lyricsControls = true
          controlsInteraction = Date()
        }
      }
      .onChange(of: p.showsPlayingIndicator) { _, wantsPlayback in
        guard UIDevice.current.userInterfaceIdiom == .pad, !wantsPlayback, isPresented, lyrics else { return }
        withAnimation(lyricsControlsAnimation) {
          lyricsControls = true
        }
        controlsInteraction = Date()
      }
      .onChange(of: p.current) { previous, next in
        guard previous?.artworkRecordingKey != next?.artworkRecordingKey
          || previous?.albumBrowseId != next?.albumBrowseId else { return }
        coverPaletteReady = false
        artworkControlColors = nil
        guard resolvedCanvas?.canCarry(from: previous, to: next) != true else { return }
        resolvedCanvas = nil
        canvasFrame = nil
        canvasAspect = 0
        canvasRendered = false
        canvasReveal = 0
      }
      .onChange(of: panel) { previous, selected in
        guard selected != .artwork else { return }
        if previous == .artwork {
          var transaction = Transaction()
          transaction.disablesAnimations = true
          withTransaction(transaction) { panelShowsLyrics = selected == .lyrics }
        } else {
          withAnimation(paneSwapAnimation) { panelShowsLyrics = selected == .lyrics }
        }
        if selected == .lyrics {
          lyricsControls = true
          controlsInteraction = Date()
        }
      }
      .task(
        id:
          "\(isPresented):\(lyrics):\(lyricsControls):\(lyricsProviders):\(lyricsOffset):\(lyricsShare != nil):\(playlistPicker):\(actions):\(controlsDragging):\(controlsInteraction.timeIntervalSince1970):\(UIDevice.current.userInterfaceIdiom == .pad ? p.isPlaying : true)"
      ) {
        guard
          isPresented && lyrics && lyricsControls && !lyricsProviders && !lyricsOffset && lyricsShare == nil
            && !playlistPicker && !actions && !controlsDragging
            && (UIDevice.current.userInterfaceIdiom != .pad || p.isPlaying)
        else { return }
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
        withAnimation(lyricsControlsAnimation) {
          lyricsControls = false
        }
      }
    .statusBarHidden(isPresented && hideStatusBar)
  }

  @ViewBuilder private func portraitPlaybackControls(contentWidth: CGFloat, tint: Color,
    widePortraitTransport: Bool) -> some View {
    playbackControls(compact: false, tint: tint, widePortrait: widePortraitTransport)
      .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
      .modifier(PlayerControlVisibility(presented: isPresented))
    Color.clear.frame(height: 6)
    bottom(width: contentWidth, tint: tint)
      .padding(.trailing, widePortraitTransport ? 32 : 0)
      .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
      .modifier(PlayerControlVisibility(presented: isPresented))
  }

  private var collapsed: Bool { lyrics || queue }
  private var paneSwapAnimation: Animation? {
    app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.24)
  }
  private var paneSwapTransition: AnyTransition {
    guard !app.settings.reduceAnimation && !reduceMotion else { return .identity }
    return .asymmetric(
      insertion: .opacity.animation(.easeInOut(duration: 0.24).delay(0.1)),
      removal: .opacity.animation(.easeOut(duration: 0.16)))
  }
  private var collapseAnimation: Animation? {
    app.settings.reduceAnimation || reduceMotion ? nil
      : .spring(response: app.settings.fullBleedArtwork && hasMotionArtwork ? 0.2965 : 0.32,
        dampingFraction: 1)
  }

  @ViewBuilder func core(
    _ g: GeometryProxy, contentWidth: CGFloat, fullBleed: Bool, allowsFullBleed: Bool,
    surfaceHeight: CGFloat,
    viewportWidth: CGFloat, separatesPanel: Bool = false, viewportOriginX: CGFloat = 0
  ) -> some View {
    let collapsed = self.collapsed && !separatesPanel
    let tabletColumn = UIDevice.current.userInterfaceIdiom == .pad && separatesPanel
    let artworkSize = min(min(viewportWidth - (tabletColumn ? 8 : 48), 560), max(72, g.size.height - (tabletColumn ? 75 : 56)))
    let groupTop: CGFloat = tabletColumn ? 0 : viewportWidth < 600 ? -7 : max(0, (g.size.height - artworkSize - 80) / 2)
    let regionTop = g.frame(in: .named("playerSurface")).minY + topInset
    let anchor = regionTop + groupTop + artworkSize + 10
    let width = collapsed ? 72 : fullBleed ? viewportWidth : artworkSize
    let height = collapsed ? 72 : fullBleed ? surfaceHeight : artworkSize
    let x =
      collapsed
      ? 2 : fullBleed ? -(viewportWidth - contentWidth) / 2 : (contentWidth - artworkSize) / 2
    let y = collapsed ? -7 : fullBleed ? -regionTop : groupTop
    let corner: CGFloat = fullBleed && !collapsed ? (separatesPanel ? 0 : 50) : 8
    let idleScale: CGFloat = p.isPlaying || collapsed || fullBleed ? 1 : 0.73
    let restFrame = CGRect(
      x: viewportOriginX + x + (viewportWidth - contentWidth) / 2 + width * (1 - idleScale) / 2,
      y: y + regionTop + height * (1 - idleScale) / 2,
      width: width * idleScale, height: height * idleScale)
    let motionWidth = allowsFullBleed ? viewportWidth : artworkSize
    let motionHeight = allowsFullBleed ? surfaceHeight : artworkSize
    let captionTop = regionTop + g.size.height - 63
    let sourceBottom = canvasAspect > 0 && canvasAspect < 1 ? motionWidth / canvasAspect : motionHeight

    ZStack(alignment: .topLeading) {
      PlayerDockSleeve(
        offset: dismissalOffset, travel: dismissalTravel, presentationTravel: presentationTravel,
        restFrame: restFrame,
        dockFrame: miniArtworkFrame,
        boxOrigin: CGPoint(x: viewportOriginX + (viewportWidth - contentWidth) / 2, y: regionTop),
        corner: corner
      ) { size, radius, dockT in
        ZStack(alignment: .topLeading) {
          Artwork(url: p.current?.thumbnailURL, radius: radius, pixels: 1200)
            .frame(width: size.width, height: size.height)
            .modifier(PlayerMotionVisibility(progress: collapsed ? 1 : 0,
              offset: dismissalOffset, travel: dismissalTravel, reveal: canvasReveal,
              fullBleed: fullBleed, inverse: true))
          ZStack(alignment: .topLeading) {
            DynamicArtwork(
              song: p.current, size: motionWidth, radius: 0, height: motionHeight,
              onFrame: coverPaletteReady ? nil : { if !collapsed { canvasFrame = $0 } },
              fitPortrait: allowsFullBleed, preferPortrait: allowsFullBleed,
              onAspectRatio: { canvasAspect = $0 },
              pausedForPanel: collapsed || dockT < 0.9999, presentationCollapse: 0,
              showsStill: false, animatesReadiness: false,
              onRenderedChanged: { ready in
                canvasRendered = ready
                withAnimation(app.settings.reduceAnimation || reduceMotion ? nil
                  : .timingCurve(0.4, 0, 0.2, 1, duration: 0.32)) {
                  canvasReveal = ready ? 1 : 0
                }
              },
              onCanvasResolved: { resolvedCanvas = $0 })
              .mask {
                if allowsFullBleed {
                  LinearGradient(stops: CanvasGeometry.immersiveFade(
                    sourceBottom: sourceBottom, captionTop: captionTop, height: motionHeight,
                    artworkVisibilityAtCaption: artworkControlColors?.artworkVisibilityAtCaption ?? 0.16
                  ), startPoint: .top, endPoint: .bottom)
                } else { Rectangle() }
              }
              .mask {
                if separatesPanel && allowsFullBleed {
                  LinearGradient(stops: [
                    .init(color: .white, location: 0),
                    .init(color: .white, location: 0.8),
                    .init(color: .clear, location: 1),
                  ], startPoint: .leading, endPoint: .trailing)
                } else { Rectangle() }
              }
          }
          .frame(width: motionWidth, height: motionHeight)
          .compositingGroup()
          .scaleEffect(size.width / max(1, motionWidth), anchor: .topLeading)
          .frame(width: size.width, height: size.height, alignment: .topLeading)
          .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
          .modifier(PlayerMotionVisibility(progress: collapsed ? 1 : 0,
            offset: dismissalOffset, travel: dismissalTravel, reveal: canvasReveal,
            fullBleed: fullBleed))
          if showsMusicVideo && !collapsed && isPresented && dockT > 0.9999 {
            MusicVideoSurface()
              .frame(width: size.width, height: size.height)
              .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
          }
        }
        .shadow(
          color: .black.opacity(fullBleed && !collapsed ? 0 : 0.4 * dockT),
          radius: collapsed ? 5 : 10, y: collapsed ? 2 : 5)
      }.allowsHitTesting(false).accessibilityHidden(true)
        .animation(app.settings.reduceAnimation ? nil : .spring(response: 0.5, dampingFraction: 1),
          value: p.isPlaying)
        .animation(collapseAnimation, value: collapsed)
        .animation(collapseAnimation, value: fullBleed)

      if panelReady && !separatesPanel {
        VStack(spacing: 0) {
          Color.clear.frame(height: 79)
          ZStack(alignment: .top) {
            playerPanelContent()
          }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }.frame(width: contentWidth, height: g.size.height)
          .overlay(alignment: .bottom) {
            if isPresented && lyrics && lyricsControls { lyricsTools.padding(.bottom, 10).transition(.opacity) }
          }
          .offset(y: UIDevice.current.userInterfaceIdiom == .pad && panelShowsLyrics ? 0
            : (1 - panelProgress) * max(0, g.size.height - 48))
          .opacity(UIDevice.current.userInterfaceIdiom == .pad && panelShowsLyrics ? 1 : panelOpacity)
          .clipShape(PlayerPanelViewport())
          .transition(.identity)
          .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
      }
      if collapsed && isPresented {
        Button {
          queue = false
          lyrics = false
        } label: {
          Color.clear.frame(width: 72, height: 72).contentShape(Rectangle())
        }.buttonStyle(.plain).offset(x: 2, y: -7).accessibilityLabel("Return to player")
          .transition(.identity).zIndex(1)
      }
      playerCredits(compact: false, interactive: !collapsed)
        .modifier(PlayerCaptionPlacement(progress: collapsed ? 1 : 0,
          expandedY: g.size.height - 63))
        .animation(captionAnimation, value: collapsed)
        .opacity(collapsed ? 0 : 1)
        .animation(app.settings.reduceAnimation ? nil : .easeInOut(duration: 0.12)
          .delay(collapsed ? 0.06 : 0.16), value: collapsed)
        .allowsHitTesting(!collapsed).accessibilityHidden(collapsed)
        .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
        .modifier(PlayerControlVisibility(presented: isPresented))
      playerCredits(compact: true, interactive: collapsed)
        .padding(.leading, 84)
        .modifier(PlayerCaptionPlacement(progress: collapsed ? 1 : 0,
          expandedY: g.size.height - 63))
        .animation(captionAnimation, value: collapsed)
        .opacity(collapsed ? 1 : 0)
        .animation(app.settings.reduceAnimation ? nil : .easeInOut(duration: 0.16)
          .delay(collapsed ? 0.22 : 0), value: collapsed)
        .allowsHitTesting(collapsed).accessibilityHidden(!collapsed)
        .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
        .modifier(PlayerControlVisibility(presented: isPresented))
    }
    .frame(width: contentWidth, height: g.size.height, alignment: .topLeading)
    .onChange(of: g.size, initial: true) { _, size in
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-player") {
          print("PLAYER_LAYOUT core=\(size) globalY=\(g.frame(in: .global).minY) art=\(artworkSize) artY=\(groupTop) captionY=\(size.height - 63) compact=\(collapsed)")
        }
      #endif
    }
    .onChange(of: anchor, initial: true) { _, value in
      guard !collapsed || heroAnchor == 0 else { return }
      if abs(heroAnchor - value) > 0.5 { heroAnchor = value }
    }
    .task(id: self.collapsed) {
      let tablet = UIDevice.current.userInterfaceIdiom == .pad
      if !self.collapsed {
        withAnimation(tablet ? tabletPanelExitAnimation : panelAnimation) { panelProgress = 0 }
        withAnimation(app.settings.reduceAnimation ? nil : .easeOut(duration: 0.16)) {
          panelOpacity = 0
        }
        if tablet { return }
        if !app.settings.reduceAnimation {
          do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        panelReady = false
        return
      }
      if !panelReady {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
          panelReady = true
          panelOpacity = 0
          panelProgress = 0
        }
      }
      await Task.yield()
      guard !Task.isCancelled else { return }
      withAnimation(tablet ? tabletPanelEntryAnimation : panelAnimation) { panelProgress = 1 }
      withAnimation(app.settings.reduceAnimation || reduceMotion ? nil
        : .easeInOut(duration: tablet ? 0.2 : 0.28).delay(tablet ? 0.18 : 0.12)) {
        panelOpacity = 1
      }
    }
    .contentShape(Rectangle()).simultaneousGesture(
      DragGesture(minimumDistance: 24).onEnded { gesture in
        guard !collapsed else { return }
        let horizontal = gesture.translation.width
        let vertical = gesture.translation.height
        if abs(horizontal) > abs(vertical), app.settings.swipeToNext {
          if horizontal < -60 { p.next() } else if horizontal > 60 { p.previous() }
        } else if vertical < -80 {
          queue = true
          lyrics = false
        }
      })
  }

  private static let favoritePassageMenuIcon = UIImage(
    systemName: "music.note", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22)
  ) ?? UIImage()

  private static let dismissalHandleHeight: CGFloat = 48

  private func tabletDismissRegions(in geometry: GeometryProxy) -> [CGRect] {
    let columnWidth = geometry.size.width * 0.45
    let contentWidth = max(72, columnWidth - 72)
    let artworkSide = min(max(72, contentWidth - 8), max(72, geometry.size.height + topInset + bottomInset - 372))
    let columnOffset = collapsed ? 14 : (geometry.size.width - columnWidth) / 2
    return [CGRect(x: 0, y: 0, width: geometry.size.width, height: Self.dismissalHandleHeight + 16),
      CGRect(x: 36 + columnOffset, y: 64 - topInset, width: contentWidth, height: artworkSide + 75)]
  }

  private func tabletPlayer(in geometry: GeometryProxy) -> some View {
    let columnWidth = geometry.size.width * 0.45
    let contentWidth = max(72, columnWidth - 72)
    let artworkSide = min(max(72, contentWidth - 8), max(72, geometry.size.height + topInset + bottomInset - 372))
    let motion: Animation? = app.settings.reduceAnimation || reduceMotion ? nil
      : .spring(response: collapsed ? 0.298 : 0.321, dampingFraction: 1)
    return ZStack(alignment: .topLeading) {
      VStack(spacing: 0) {
        GeometryReader { region in
          core(region, contentWidth: contentWidth,
            fullBleed: false, allowsFullBleed: false,
            surfaceHeight: geometry.size.height + topInset + bottomInset,
            viewportWidth: contentWidth, separatesPanel: true)
        }.frame(height: artworkSide + 75)
        playbackControls(compact: true)
      }
      .frame(width: contentWidth).padding(.horizontal, 36)
      .offset(x: collapsed ? 14 : (geometry.size.width - columnWidth) / 2, y: 24 - topInset)
      .animation(motion, value: collapsed)
      VStack(spacing: 0) {
        playerPanelContent(tablet: true)
          .opacity(panelShowsLyrics ? 1 : panelOpacity)
          .offset(y: panelShowsLyrics ? 0
            : (1 - panelProgress) * (collapsed ? max(1, geometry.size.height - 128) * 0.635 : 18))
      }
      .padding(.leading, 27).padding(.trailing, 30)
      .frame(width: geometry.size.width - columnWidth, height: max(1, geometry.size.height - 128))
      .offset(x: columnWidth)
      .allowsHitTesting(collapsed && isPresented)
      HStack(spacing: 0) {
        AudioRoutePicker().frame(width: 44, height: 44).padding(.leading, 16)
          .accessibilityLabel("Audio output")
        Spacer(minLength: 0)
        bottom(width: geometry.size.width, showsAudioRoute: false, alignTrailing: true)
      }.padding(.horizontal, 24).padding(.bottom, 26)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .offset(y: bottomInset)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
      .modifier(PlayerControlVisibility(presented: isPresented))
  }

  @available(iOS 27.1, *)
  private func stackedPlayer(tint: Color) -> some View {
    ArrangementView {
      if collapsed {
        playerPanelContent()
          .padding(.horizontal, 24)
      } else {
        GeometryReader { pane in
          let edge = max(1, min(pane.size.height - 16, pane.size.width - 48))
          DynamicArtwork(song: p.current, size: edge, radius: 12, pausedForPanel: !isPresented)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
    } secondary: {
      GeometryReader { pane in
        let width = max(1, min(520, pane.size.width - 56))
        VStack(spacing: 4) {
          playerCredits(compact: true, interactive: isPresented)
          playbackControls(compact: true, tint: tint)
          bottom(width: width, tint: tint)
        }.frame(width: width)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .arrangementViewStyle(.split.axes(.vertical))
    .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
    .modifier(PlayerControlVisibility(presented: isPresented))
  }

  @available(iOS 27.1, *)
  private func dividedPlayer(in geometry: GeometryProxy, tint: Color) -> some View {
    ArrangementView {
      GeometryReader { column in
        let width = max(1, column.size.width - 64)
        VStack(spacing: 0) {
          GeometryReader { region in
            let surfaceHeight = geometry.size.height + topInset + bottomInset
            let allowsFullBleed = app.settings.fullBleedArtwork
            core(region, contentWidth: width,
              fullBleed: allowsFullBleed && app.settings.animatedCanvas && hasMotionArtwork && canvasRendered,
              allowsFullBleed: allowsFullBleed,
              surfaceHeight: surfaceHeight, viewportWidth: column.size.width, separatesPanel: true)
          }
          playbackControls(compact: false, tint: tint)
          HStack {
            AudioRoutePicker(tint: tint).frame(width: 44, height: 44).accessibilityLabel("Audio output")
            Spacer()
          }.padding(.top, 8).padding(.bottom, 10)
        }.frame(width: width).padding(.horizontal, 32)
      }
    } secondary: {
      VStack(spacing: 0) {
        if panelReady {
          playerPanelContent()
            .overlay(alignment: .bottom) {
              if lyrics && lyricsControls { lyricsTools.padding(.bottom, 10) }
            }
            .opacity(panelOpacity)
        } else {
          Color.clear
        }
        bottom(width: geometry.size.width / 2, showsAudioRoute: false, tint: tint)
      }.padding(.leading, 24).padding(.trailing, 24 + horizontalInsets.trailing)
    }
    .arrangementViewStyle(.split.axes(.horizontal))
    .modifier(PlayerDockChrome(offset: dismissalOffset, travel: dismissalTravel))
    .modifier(PlayerControlVisibility(presented: isPresented))
  }

  @ViewBuilder private func playerPanelContent(tablet: Bool = false) -> some View {
    if !isPresented {
      Color.clear
    } else if UIDevice.current.userInterfaceIdiom == .pad {
      let lyricsVisible = lyrics && collapsed
      let queueVisible = queue && collapsed
      ZStack {
        TabletLyricsView(visible: lyricsVisible, landscape: tablet, controlsOpen: lyricsControls,
          revealControls: revealLyricsControls, hideControls: hideLyricsControls)
          .environment(\.lyricRenderingEnabled, lyricsVisible && dismissalOffset < 2)
          .allowsHitTesting(lyricsVisible)
          .accessibilityHidden(!lyricsVisible)
        QueueView()
          .opacity(panelShowsLyrics ? 0 : 1)
          .allowsHitTesting(queueVisible)
          .accessibilityHidden(!queueVisible)
      }
    } else if panelShowsLyrics {
      lyricPanel().transition(paneSwapTransition)
    } else {
      QueueView().transition(paneSwapTransition)
    }
  }

  private func lyricPanel() -> some View {
    LyricsView(
      controlsOpen: lyricsControls,
      revealControls: revealLyricsControls,
      hideControls: hideLyricsControls)
  }

  private func revealLyricsControls() {
    withAnimation(lyricsControlsAnimation) {
      lyricsControls = true
    }
    controlsInteraction = Date()
  }

  private func hideLyricsControls() {
    withAnimation(lyricsControlsAnimation) {
      lyricsControls = false
    }
  }

  private var lyricsControlsAnimation: Animation? {
    app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.4)
  }

  private var tabletPanelEntryAnimation: Animation? {
    app.settings.reduceAnimation || reduceMotion ? nil
      : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.15).delay(0.19)
  }

  private var tabletPanelExitAnimation: Animation? {
    app.settings.reduceAnimation || reduceMotion ? nil : .easeIn(duration: 0.18)
  }

  private var lyricsTools: some View {
    HStack {
      Button { controlsInteraction = Date(); lyricsProviders = true } label: {
        Image(systemName: "text.quote").font(.system(size: 19, weight: .medium))
          .frame(width: 38, height: 38).background(.white.opacity(0.15), in: Circle())
      }.accessibilityLabel("Choose lyrics provider").accessibilityIdentifier("playerLyricsSources")
      Spacer()
      if !app.playerLyrics.isEmpty {
        Button { controlsInteraction = Date(); lyricsShare = LyricsShareRequest() } label: {
          Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .medium))
            .frame(width: 38, height: 38).background(.white.opacity(0.15), in: Circle())
        }.accessibilityLabel("Share Lyrics").accessibilityIdentifier("playerLyricsShare")
      }
      if app.settings.showsPlayerEffects {
        KaraokeButton { controlsInteraction = Date() }
          .accessibilityIdentifier("playerLyricsAudio")
      }
    }.buttonStyle(.plain).foregroundStyle(.white)
  }

  private var captionAnimation: Animation? {
    app.settings.reduceAnimation ? nil : .spring(response: 0.366, dampingFraction: 1)
  }
  private var panelAnimation: Animation? {
    app.settings.reduceAnimation ? nil : .spring(response: 0.293, dampingFraction: 1)
  }

  private func playerCredits(compact: Bool, interactive: Bool) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        PlayerMarqueeText(
          text: p.current?.title ?? "Nothing Playing", size: compact ? 17 : 20,
          enabled: interactive && isPresented,
          onOverflow: { if interactive { titleOverflowing = $0 } })
          .accessibilityIdentifier(interactive ? "playerSongTitle" : "playerSongTitlePreview")
        HStack(spacing: 5) {
          if p.current?.isExplicit == true { ExplicitBadge() }
          PlayerMarqueeText(
            text: p.current?.artist ?? "Amber", weight: .regular, size: compact ? 17 : 20,
            color: .white.opacity(0.55), enabled: interactive && isPresented,
            startDelay: titleOverflowing ? 3 : 0)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 2)
        .foregroundStyle(.white)
      Group {
        if interactive {
          Button {
            if let song = p.current { app.toggleMusicLibraryFavorite(song) }
            controlsInteraction = Date()
          } label: {
            Image(systemName: p.current.map { app.isMusicLibraryFavorite($0) } == true ? "star.fill" : "star")
              .font(.system(size: 21, weight: .medium)).frame(width: 36, height: 44)
              .foregroundStyle(.white)
          }.buttonStyle(.plain).accessibilityLabel(
            p.current.map { app.isMusicLibraryFavorite($0) } == true ? "Undo Favorite" : "Favorite")
            .transition(.identity)
          Menu {
            Group {
            if let song = p.current {
              SongNativeActions(song: song, onPlaylist: { playlistPicker = true },
                beforeAction: { controlsInteraction = Date() })
              Divider()
              Button { controlsInteraction = Date(); favoritePassageSong = song } label: {
                Label {
                  Text(Locale.current.language.languageCode?.identifier == "fr" ? "Passage préféré" : "Favorite passage")
                } icon: { Image(uiImage: Self.favoritePassageMenuIcon) }
              }
            }
            if app.settings.showsPlayerEffects {
              Button { controlsInteraction = Date(); p.toggleEffect("karaoke") } label: {
                Label("Karaoke", systemImage: p.effects.contains("karaoke") ? "music.mic.circle.fill" : "music.mic")
              }
            }
            Button { controlsInteraction = Date(); lyricsProviders = true } label: {
              Label {
                if let source = app.currentLyricsSource { Text("Lyrics by \(source.label)") }
                else { Text("Choose lyrics provider") }
              } icon: { Image(systemName: "text.quote") }
            }.accessibilityIdentifier("chooseLyricsProvider")
            Button { controlsInteraction = Date(); lyricsOffset = true } label: {
              Label("Lyrics offset", systemImage: "clock.arrow.2.circlepath")
            }
            if !app.playerLyrics.isEmpty {
              Button { controlsInteraction = Date(); lyricsShare = LyricsShareRequest() } label: {
                Label("Share Lyrics", systemImage: "quote.bubble")
              }
            }
            }.foregroundStyle(.primary).tint(.primary)
          } label: {
            Image(systemName: "ellipsis").font(.system(size: 21, weight: .bold))
              .frame(width: 36, height: 44).contentShape(Rectangle())
              .foregroundStyle(.white)
          }.accessibilityLabel("More").accessibilityIdentifier("playerMore").transition(.identity)
        } else {
          Image(systemName: p.current.map { app.isMusicLibraryFavorite($0) } == true ? "star.fill" : "star")
            .font(.system(size: 21, weight: .medium)).frame(width: 36, height: 44)
            .foregroundStyle(.white)
            .transition(.identity)
          Image(systemName: "ellipsis").font(.system(size: 21, weight: .bold))
            .frame(width: 36, height: 44).transition(.identity)
            .foregroundStyle(.white)
        }
      }.transaction { if UIDevice.current.userInterfaceIdiom != .pad { $0.animation = nil } }

    }.frame(height: 60)
  }
  private func playbackControls(compact: Bool, tint: Color = .white, widePortrait: Bool = false) -> some View {
    let toolbarHeight: CGFloat = compact || widePortrait ? 60 : 80
    let leadingPadding: CGFloat = widePortrait || UIDevice.current.userInterfaceIdiom == .pad ? 24 : 0
    let trailingPadding: CGFloat = widePortrait ? 56 : leadingPadding
    let sliderInset: CGFloat = widePortrait ? 32 : 0
    let volumeSpacing: CGFloat = compact ? 12 : widePortrait ? 18 : 24 + controlSpread / 2
    return VStack(spacing: 0) {
      Color.clear.frame(height: compact ? 0 : widePortrait ? 6 : 12)
      Group {
        if case .resolving = p.loadState {
          Scrubber(tint: tint).disabled(true).opacity(0.55).offset(y: compact ? -5 : 0)
        } else if case .downloading = p.loadState {
          Scrubber(tint: tint).disabled(true).opacity(0.55).offset(y: compact ? -5 : 0)
        } else if case .failed(let message) = p.loadState {
          HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.amberRed)
            Text(PlaybackFailure.friendly(message, title: p.current?.title)).font(.footnote).lineLimit(2)
            Spacer()
            Button("Retry", action: p.retry).buttonStyle(.bordered)
          }
        } else {
          Scrubber(tint: tint, onEditingChanged: controlEditingChanged).offset(y: compact ? -5 : 0)
        }
      }.padding(.trailing, sliderInset)
        .overlay(alignment: .top) {
          if showsLyricLine && !compact && !lyrics {
            PlayerLyricLine().offset(y: -22).allowsHitTesting(false)
          }
        }
      Color.clear.frame(height: compact ? 0 : widePortrait ? 12 : 14 + controlSpread / 2)
      HStack(spacing: 0) {
        if UIDevice.current.userInterfaceIdiom == .pad {
          tabletPlaybackMode("Shuffle", symbol: "shuffle", active: p.shuffle) { p.shuffle.toggle() }
        }
        Spacer(minLength: 0)
        PlayerSkipButton(direction: .previous, reducedMotion: app.settings.reduceAnimation || reduceMotion, tint: tint) {
          controlsInteraction = Date()
          p.previous()
        }.disabled(!p.canSkipPrevious).opacity(p.canSkipPrevious ? 1 : 0.3)
          .accessibilityLabel("Previous").accessibilityIdentifier("playerPrevious")
        Spacer(minLength: 0)
        Button {
          controlsInteraction = Date()
          p.toggle()
        } label: {
          Group {
            if transportLoading {
              ProgressView().tint(.white).controlSize(.large)
            } else {
              Image(systemName: p.playWhenReady ? "pause.fill" : "play.fill")
                .font(.system(size: 40, weight: .regular)).contentTransition(.symbolEffect(.replace))
                .animation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.3),
                  value: p.playWhenReady)
            }
          }.frame(width: 72, height: widePortrait ? 60 : 80).contentShape(Rectangle())
        }.buttonStyle(PlayerTransportPressStyle(reducedMotion: app.settings.reduceAnimation || reduceMotion))
          .disabled(transportLoading)
          .accessibilityLabel(p.playWhenReady ? "Pause" : "Play")
          .accessibilityIdentifier("playerTransportToggle")
        Spacer(minLength: 0)
        PlayerSkipButton(direction: .next, reducedMotion: app.settings.reduceAnimation || reduceMotion, tint: tint) {
          controlsInteraction = Date()
          p.next()
        }.disabled(!p.canSkipNext).opacity(p.canSkipNext ? 1 : 0.3)
          .accessibilityLabel("Next").accessibilityIdentifier("playerNext")
        Spacer(minLength: 0)
        if UIDevice.current.userInterfaceIdiom == .pad {
          tabletPlaybackMode("Repeat", symbol: p.repeatMode == 1 ? "repeat.1" : "repeat", active: p.repeatMode > 0) {
            p.repeatMode = p.repeatMode == 0 ? 2 : p.repeatMode == 2 ? 1 : 0
          }
        }
      }.foregroundStyle(tint).frame(height: toolbarHeight)
        .padding(.leading, leadingPadding).padding(.trailing, trailingPadding)
      if !app.settings.hideVolumeBar {
        Color.clear.frame(height: volumeSpacing)
        HStack(spacing: 10) {
          Image(systemName: "speaker.fill").font(.system(size: 13)).frame(width: 16)
          #if targetEnvironment(simulator)
            ThinSlider(value: Binding(get: { Double(p.volume) }, set: { p.volume = Float($0) }),
              range: 0...1, idleHeight: 6, activeHeight: 10,
              onEditingChanged: volumeEditingChanged)
              .accessibilityLabel("Volume").accessibilityIdentifier("playerSimulatorVolume")
          #else
            if isPresented {
              PlayerSystemVolumeSlider(onEditingChanged: volumeEditingChanged)
            } else {
              Color.clear.frame(height: 32)
            }
          #endif
          Image(systemName: "speaker.wave.3.fill").font(.system(size: 15)).frame(width: 22)
        }.foregroundStyle(tint.opacity(volumeDragging ? 1 : 0.65)).frame(height: 32)
          .padding(.trailing, sliderInset)
      } else {
        Color.clear.frame(height: volumeSpacing)
        Color.clear.frame(height: 32)
      }
    }.tint(tint)
  }

  private func tabletPlaybackMode(_ title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
    Button {
      controlsInteraction = Date()
      action()
    } label: {
      Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white.opacity(active ? 1 : 0.25))
        .shadow(color: .white.opacity(active ? 0.4 : 0), radius: 6)
        .contentTransition(.symbolEffect(.replace))
        .frame(width: 40, height: 44)
    }.buttonStyle(TabletPlaybackModePressStyle(
      reducedMotion: app.settings.reduceAnimation || reduceMotion))
      .animation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.3), value: active)
      .hoverEffect(.highlight)
      .accessibilityLabel(Text(title))
      .accessibilityValue(active ? "On" : "Off")
      .accessibilityIdentifier("playerTablet" + title)
  }

  private func controlEditingChanged(_ editing: Bool) {
    controlsDragging = editing
    controlsInteraction = Date()
  }

  private func volumeEditingChanged(_ editing: Bool) {
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeOut(duration: 0.2)) {
      volumeDragging = editing
    }
    controlEditingChanged(editing)
  }

  private var transportLoading: Bool {
    switch p.loadState {
    case .resolving, .downloading: return true
    default: return false
    }
  }

  func bottom(width: CGFloat, showsAudioRoute: Bool = true, alignTrailing: Bool = false, tint: Color = .white) -> some View {
    HStack {
      if alignTrailing { Spacer(minLength: 0) }
      Button {
        withAnimation(collapseAnimation) { lyrics.toggle(); queue = false }
      } label: {
        Image(systemName: "quote.bubble").font(.system(size: 23, weight: .medium))
          .frame(width: 40, height: 40)
          .foregroundStyle(lyrics ? .black : tint)
          .background(lyrics ? .white.opacity(0.88) : .clear, in: Circle())
      }.accessibilityLabel("Lyrics")
        .accessibilityAddTraits(lyrics ? .isSelected : [])
        .accessibilityIdentifier("playerLyrics")
      if !alignTrailing { Spacer(minLength: 12) }
      if showsAudioRoute {
        AudioRoutePicker(tint: tint).frame(width: 44, height: 44).accessibilityLabel("Audio output")
        Spacer(minLength: 12)
      }
      Button {
        withAnimation(collapseAnimation) { queue.toggle(); lyrics = false }
      } label: {
        Image(systemName: "list.bullet").font(.system(size: 23, weight: .medium))
          .frame(width: 40, height: 40)
          .foregroundStyle(queue ? .black : tint)
          .background(queue ? .white.opacity(0.88) : .clear, in: Circle())
          .overlay(alignment: .topTrailing) {
            if UIDevice.current.userInterfaceIdiom != .pad && !queue && p.repeatMode > 0 {
              Image(systemName: p.repeatMode == 1 ? "repeat.1" : "repeat")
                .font(.system(size: 9, weight: .semibold)).frame(width: 20, height: 20)
                .background(.white.opacity(0.12), in: Circle()).offset(x: 7, y: -7)
                .accessibilityHidden(true)
            }
          }
      }.accessibilityLabel("Up next").accessibilityIdentifier("playerQueue")
      if UIDevice.current.userInterfaceIdiom == .pad && app.settings.showsPlayerEffects {
        KaraokeButton { controlsInteraction = Date() }
          .accessibilityIdentifier("playerTabletEffects")
      }
    }.buttonStyle(.plain).frame(height: 44).foregroundStyle(tint)
      .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 10)
  }

}

private struct PlayerControlVisibility: ViewModifier {
  let presented: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if presented { content }
    else { content.hidden().accessibilityHidden(true) }
  }
}

struct PlayerMotionVisibility: @MainActor AnimatableModifier {
  var progress: Double
  var offset: CGFloat
  let travel: CGFloat
  var reveal: Double
  let fullBleed: Bool
  var inverse = false
  var animatableData: AnimatablePair<AnimatablePair<Double, CGFloat>, Double> {
    get { .init(.init(progress, offset), reveal) }
    set {
      progress = newValue.first.first
      offset = newValue.first.second
      reveal = newValue.second
    }
  }
  func body(content: Content) -> some View {
    let panel = fullBleed ? min(1, max(0, (progress - 0.88) / 0.12))
      : min(1, max(0, progress * 2))
    let open = min(1, max(0, 1 - offset / max(1, travel)))
    let dock = min(1, max(0, (open - 0.12) / 0.28))
    let video = (1 - panel) * (fullBleed ? Double(dock) : 1) * min(1, max(0, reveal))
    content.opacity(inverse ? (fullBleed ? 1 - video : 1) : video)
  }
}

struct PlayerCaptionPlacement: @MainActor AnimatableModifier {
  var progress: CGFloat
  var expandedY: CGFloat
  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { .init(progress, expandedY) }
    set { progress = newValue.first; expandedY = newValue.second }
  }
  func body(content: Content) -> some View {
    content.offset(y: expandedY + (-1 - expandedY) * progress)
  }
}

struct PlayerPanelViewport: Shape {
  func path(in rect: CGRect) -> Path {
    Path(CGRect(x: rect.minX - 64, y: rect.minY,
      width: rect.width + 128, height: rect.height))
  }
}

struct AudioRoutePicker: UIViewRepresentable {
  var tint: Color = .white
  func makeUIView(context: Context) -> AVRoutePickerView {
    let view = AVRoutePickerView()
    view.prioritizesVideoDevices = false
    return view
  }
  func updateUIView(_ view: AVRoutePickerView, context: Context) {
    let color = UIColor(tint)
    view.tintColor = color
    view.activeTintColor = color
  }
}

struct Scrubber: View {
  @Environment(PlayerModel.self) var p
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State var held: Double?
  @State private var editing = false
  var tint: Color = .white
  var onEditingChanged: (Bool) -> Void = { _ in }
  var body: some View {
    let shown = held ?? p.position
    VStack(spacing: 3) {
      ThinSlider(
        value: Binding(get: { held ?? p.position }, set: { held = $0 }),
        range: 0...max(1, p.duration), idleHeight: 6, activeHeight: 10,
        onEditingChanged: { isEditing in
          withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeOut(duration: 0.2)) {
            editing = isEditing
          }
          onEditingChanged(isEditing)
          if !isEditing, let v = held {
            p.seek(v)
            held = nil
          }
        }
      ).accessibilityLabel("Playback position")
      HStack {
        Text(fmt(shown))
        Spacer()
        Text("-" + fmt(max(0, p.duration - shown)))
      }
      .font(.system(size: 11).monospacedDigit()).foregroundStyle(
        tint.opacity(editing ? 1 : 0.7)
      )
      .padding(.top, -9)
    }
  }
  func fmt(_ v: Double) -> String { String(format: "%d:%02d", Int(v) / 60, Int(v) % 60) }
}

struct PlayerSystemVolumeSlider: UIViewRepresentable {
  var onEditingChanged: (Bool) -> Void = { _ in }
  func makeCoordinator() -> Coordinator { Coordinator(onEditingChanged) }
  func makeUIView(context: Context) -> VolumeHostView {
    let coordinator = context.coordinator
    return VolumeHostView { Self.makeVolumeView(coordinator: coordinator) }
  }
  func updateUIView(_ view: VolumeHostView, context: Context) {
    context.coordinator.onEditingChanged = onEditingChanged
    view.setNeedsLayout()
  }
  static func dismantleUIView(_ view: VolumeHostView, coordinator: Coordinator) {
    view.removeVolumeControl()
    coordinator.onEditingChanged(false)
  }
  private static func makeVolumeView(coordinator: Coordinator) -> MPVolumeView {

    let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 280, height: 32))
    view.showsVolumeSlider = true
    view.showsRouteButton = false
    if #unavailable(iOS 26.0) {
      let thumb = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
      view.setVolumeThumbImage(thumb, for: .normal)
      view.setVolumeThumbImage(thumb, for: .highlighted)
      for (state, height) in [(UIControl.State.normal, CGFloat(6)), (.highlighted, CGFloat(10))] {
        view.setMinimumVolumeSliderImage(track(height: height, alpha: 0.92), for: state)
        view.setMaximumVolumeSliderImage(track(height: height, alpha: 0.26), for: state)
      }
    }
    if let slider = view.subviews.compactMap({ $0 as? UISlider }).first {
      if #available(iOS 26.0, *) { slider.sliderStyle = .thumbless }
      slider.minimumTrackTintColor = UIColor.white.withAlphaComponent(0.92)
      slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.26)
      slider.accessibilityLabel = "Volume"
      slider.accessibilityIdentifier = "playerSystemVolume"
      slider.addTarget(coordinator, action: #selector(Coordinator.began), for: .touchDown)
      slider.addTarget(
        coordinator, action: #selector(Coordinator.ended),
        for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }
    return view
  }
  private static func track(height: CGFloat, alpha: CGFloat) -> UIImage {
    let image = UIGraphicsImageRenderer(size: CGSize(width: 12, height: height)).image { _ in
      UIColor.white.withAlphaComponent(alpha).setFill()
      UIBezierPath(
        roundedRect: CGRect(x: 0, y: 0, width: 12, height: height),
        cornerRadius: height / 2
      ).fill()
    }
    return image.resizableImage(withCapInsets: UIEdgeInsets(top: 0, left: 5, bottom: 0, right: 5))
  }
  final class VolumeHostView: UIView {
    private let makeVolumeControl: () -> MPVolumeView
    private var volumeControl: MPVolumeView?

    init(makeVolumeControl: @escaping () -> MPVolumeView) {
      self.makeVolumeControl = makeVolumeControl
      super.init(frame: CGRect(x: 0, y: 0, width: 280, height: 32))
      backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil { removeVolumeControl() } else { setNeedsLayout() }
    }
    override func layoutSubviews() {
      super.layoutSubviews()
      guard window != nil, bounds.width > 0, bounds.height > 0 else { return }
      let control: MPVolumeView
      if let volumeControl {
        control = volumeControl
      } else {
        control = makeVolumeControl()
        control.frame = bounds
        volumeControl = control
        addSubview(control)
      }
      control.frame = bounds
      control.layoutIfNeeded()

      if let slider = control.subviews.compactMap({ $0 as? UISlider }).first {
        let track = slider.convert(slider.trackRect(forBounds: slider.bounds), to: self)
        control.center.y += bounds.midY - track.midY
      }
    }
    func removeVolumeControl() {
      volumeControl?.removeFromSuperview()
      volumeControl = nil
    }
  }
  final class Coordinator: NSObject {
    var onEditingChanged: (Bool) -> Void
    init(_ callback: @escaping (Bool) -> Void) { onEditingChanged = callback }
    @objc func began() { onEditingChanged(true) }
    @objc func ended() { onEditingChanged(false) }
  }
}

@available(iOS 26.0, *)
private struct NativePlaybackSlider: UIViewRepresentable {
  @Environment(\.isEnabled) private var isEnabled
  @Binding var value: Double
  let range: ClosedRange<Double>
  let onEditingChanged: (Bool) -> Void

  func makeCoordinator() -> Coordinator { Coordinator(value: $value, onEditingChanged: onEditingChanged) }
  func makeUIView(context: Context) -> UISlider {
    let slider = UISlider()
    slider.sliderStyle = .thumbless
    slider.isContinuous = true
    slider.minimumTrackTintColor = UIColor.white.withAlphaComponent(0.92)
    slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.26)
    slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    slider.addTarget(context.coordinator, action: #selector(Coordinator.began), for: .touchDown)
    slider.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .valueChanged)
    slider.addTarget(context.coordinator, action: #selector(Coordinator.ended),
      for: [.touchUpInside, .touchUpOutside, .touchCancel])
    return slider
  }
  func updateUIView(_ slider: UISlider, context: Context) {
    context.coordinator.value = $value
    context.coordinator.onEditingChanged = onEditingChanged
    slider.isEnabled = isEnabled
    slider.minimumValue = Float(range.lowerBound)
    slider.maximumValue = Float(range.upperBound)
    if !context.coordinator.editing { slider.setValue(Float(value), animated: false) }
  }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISlider, context: Context) -> CGSize? {
    CGSize(width: proposal.width ?? 280, height: proposal.height ?? 32)
  }
  static func dismantleUIView(_ slider: UISlider, coordinator: Coordinator) {
    if coordinator.editing { coordinator.ended() }
  }
  final class Coordinator: NSObject {
    var value: Binding<Double>
    var onEditingChanged: (Bool) -> Void
    var editing = false
    init(value: Binding<Double>, onEditingChanged: @escaping (Bool) -> Void) {
      self.value = value
      self.onEditingChanged = onEditingChanged
    }
    @objc func began() {
      guard !editing else { return }
      editing = true
      onEditingChanged(true)
    }
    @objc func changed(_ slider: UISlider) {
      let accessibilityChange = !editing
      if accessibilityChange { onEditingChanged(true) }
      value.wrappedValue = Double(slider.value)
      if accessibilityChange { onEditingChanged(false) }
    }
    @objc func ended() {
      guard editing else { return }
      editing = false
      onEditingChanged(false)
    }
  }
}

struct ThinSlider: View {
  @Binding var value: Double
  var range: ClosedRange<Double>
  var idleHeight: CGFloat = 7
  var activeHeight: CGFloat = 12
  var onEditingChanged: (Bool) -> Void = { _ in }
  @State private var dragging = false
  @ViewBuilder var body: some View {
    if #available(iOS 26.0, *) {
      NativePlaybackSlider(value: $value, range: range, onEditingChanged: onEditingChanged)
        .frame(height: activeHeight + 22)
    } else { legacySlider }
  }
  private var legacySlider: some View {
    GeometryReader { geometry in
      let fraction = min(
        1, max(0, (value - range.lowerBound) / max(0.001, range.upperBound - range.lowerBound)))
      let height = dragging ? activeHeight : idleHeight
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.26))
        Capsule().fill(.white.opacity(0.92)).frame(
          width: min(geometry.size.width, max(height * 0.5, geometry.size.width * fraction)))
      }.frame(height: height).frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0).onChanged { gesture in
            if !dragging {
              dragging = true
              onEditingChanged(true)
            }
            let fraction = min(1, max(0, gesture.location.x / max(1, geometry.size.width)))
            value = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
          }.onEnded { _ in
            dragging = false
            onEditingChanged(false)
          }
        )
        .animation(.easeOut(duration: 0.15), value: dragging)
    }.frame(height: activeHeight + 22)
      .accessibilityElement().accessibilityValue(
        "\(Int((value - range.lowerBound) / max(0.001, range.upperBound - range.lowerBound) * 100))%"
      )
      .accessibilityAdjustableAction { direction in
        onEditingChanged(true)
        let step = (range.upperBound - range.lowerBound) / 20
        value = min(
          range.upperBound, max(range.lowerBound, value + (direction == .increment ? step : -step)))
        onEditingChanged(false)
      }
  }
}

struct LyricsView: View {
  @Environment(PlayerModel.self) var p
  @Environment(AppModel.self) var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var controlsOpen = true
  var revealControls: () -> Void = {}
  var hideControls: () -> Void = {}
  @State private var focusedLine: UUID?
  @State private var shareRequest: LyricsShareRequest?
  @State private var translation = LyricsTranslationStore()
  @State private var presentationClock: LyricPresentationSnapshot?
  @State private var browsing = false
  @State private var lastBrowse = Date.distantPast
  @State private var dragTranslation: CGFloat = 0
  @State private var controlsTravel: CGFloat = 0
  @State private var draggingLyrics = false
  @State private var visibleLines = Set<UUID>()
  @State private var rowPositions = LyricRowPositionStore()
  @State private var handoverProgress = 1.0
  @State private var handoverOrigin = 0.0
  @State private var handoverDelta = 0.0
  @State private var handoverDuration = 0.35
  @State private var handoverIndex = 0
  private var reducesMotion: Bool { reduceMotion || app.settings.reduceAnimation }
  private var lines: [LyricLine] { app.playerLyrics }
  private var clock: LyricPresentationSnapshot {
    if let presentationClock, presentationClock.documentID == lines.first?.id {
      return presentationClock
    }
    return LyricPresentationSnapshot(
      lines: lines, position: app.settings.adjustedLyricsPosition(p.position))
  }
  var body: some View {
    let lines = self.lines
    let clock = self.clock
    let activeIndex = clock.activeRows.last
    let activeRows = Set(clock.activeRows)
    let focusIndex = clock.focus
    let focusedRow = focusIndex.flatMap { lines.indices.contains($0) ? lines[$0] : nil }
    let activeLineVisible = focusedRow.map { visibleLines.contains($0.id) } ?? false
    let isSynced = app.settings.syncedLyrics && lines.contains { $0.time > 0 }
    let hasDuetAlignment = lines.contains(where: \.alignedEnd)
    let wordTimedHandover = focusedRow.map { !$0.words.isEmpty } ?? false

    GeometryReader { geometry in
      let lyricsTopMargin: CGFloat = isSynced && !lines.contains { !$0.words.isEmpty } ? 68 : 60
      Group {
        if app.lyricsLoading {
          LyricsLoadingView()
        } else if lines.isEmpty {
          Text("No lyrics for this track").font(.amber(size: 16, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollViewReader { proxy in
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                  let presented = focusIndex == index
                  let lineIsActive = activeRows.contains(index)

                  let emphasized = line.words.isEmpty ? lineIsActive : presented
                  let distance = (focusIndex ?? activeIndex).map { min(4, abs(index - $0)) } ?? 0
                  let alpha =
                    !isSynced
                    ? 0.95
                    : emphasized
                      ? 1 : browsing ? 0.8 : [1.0, 0.8, 0.7, 0.58, 0.46][distance]
                  let blur: CGFloat =
                    !isSynced || app.settings.reduceBlur || !(app.settings.lyricsBlur ?? true)
                      || browsing || emphasized
                    ? 0
                    : CGFloat(distance)
                  Group {
                    if !isSynced && line.isGap {
                      Color.clear.frame(height: 14)
                    } else if line.isGap {
                      InstrumentalLyricDots(
                        start: line.time,
                        end: index + 1 < lines.count ? lines[index + 1].time : line.end,
                        active: isSynced && lineIsActive
                      ).padding(.horizontal, 10)
                    } else {
                      TimedLyricText(
                        line: line, fontSize: isSynced ? 34 : 30, browsing: browsing,
                        active: !isSynced || lineIsActive,
                        sung: activeIndex.map { index < $0 } ?? false, focused: presented)
                    }
                  }
                  .tracking(0).lineSpacing(isSynced ? 0 : 2)
                  .modifier(LyricTranslationLine(text: translation.lines[line.id], trailing: line.alignedEnd))
                  .padding(
                    .leading, hasDuetAlignment && line.alignedEnd ? 44 : 0
                  )
                  .padding(
                    .trailing, hasDuetAlignment && !line.alignedEnd ? 44 : 0
                  )
                  .scaleEffect(
                    isSynced && !emphasized ? 0.98 : 1,
                    anchor: line.alignedEnd ? .trailing : .leading
                  )
                  .animation(
                    reducesMotion
                      ? nil
                      : .timingCurve(0.41, 0, 0.12, 0.99, duration: line.words.isEmpty ? 0.3 : 0.4),
                    value: lineIsActive
                  )
                  .animation(
                    reducesMotion
                      ? nil
                      : .timingCurve(0.41, 0, 0.12, 0.99, duration: 0.4),
                    value: presented
                  )

                  .padding(24)
                  .foregroundStyle(.white).opacity(alpha).blur(radius: blur)
                  .animation(
                    reducesMotion
                      ? nil
                      : .timingCurve(0.4, 0, 0.2, 1, duration: line.words.isEmpty ? 0.12 : 0.4),
                    value: lineIsActive
                  )
                  .animation(
                    reducesMotion
                      ? nil
                      : .timingCurve(
                        0.4, 0, 0.2, 1, duration: line.words.isEmpty ? 0.4 : 0.18),
                    value: presented
                  )
                  .animation(
                    reducesMotion
                      ? nil
                      : .timingCurve(0.4, 0, 0.2, 1, duration: line.words.isEmpty ? 0.12 : 0.18),
                    value: distance
                  )
                  .animation(
                    reducesMotion ? nil : .easeOut(duration: 0.4), value: browsing
                  )
                  .padding(-24)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .modifier(
                    LyricRowStagger(
                      progress: handoverProgress, origin: handoverOrigin, delta: handoverDelta,
                      steps: browsing || reducesMotion
                        ? 0 : handoverDelta >= 0 ? index - handoverIndex : handoverIndex - index,
                      wordTimed: wordTimedHandover)
                  )
                  .animation(.linear(duration: handoverDuration * LyricRowMotion.staggerSpan), value: handoverProgress)
                  .background { LyricRowGeometryProbe(id: line.id) }
                  .id(line.id).contentShape(Rectangle())
                  .accessibilityElement(children: .contain)
                  .accessibilityRemoveTraits(.isModal)
                  .accessibilityIdentifier("lyricRow-\(index)")
                  .accessibilityValue(lineIsActive ? "Current lyric" : "")
                  .onLongPressGesture {
                    guard !line.isGap else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    shareRequest = LyricsShareRequest(selected: index)
                  }
                  .accessibilityAction(named: Text("Share Lyrics")) {
                    shareRequest = LyricsShareRequest(selected: index)
                  }
                  .onAppear { visibleLines.insert(line.id) }
                  .onDisappear { visibleLines.remove(line.id) }

                }
              }.padding(.horizontal, 20)
                .padding(.bottom, geometry.size.height * 0.8)
            }.coordinateSpace(name: "lyricsPanel")
              .contentMargins(.top, lyricsTopMargin, for: .scrollContent)

              .mask {
                VStack(spacing: 0) {
                  LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                  Color.white
                  LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 64)
                }
              }

              .padding(.horizontal, -30)
              .accessibilityIdentifier("lyricsViewport")
              .onPreferenceChange(LyricRowPositions.self) { rowPositions.values = $0 }
              .onPreferenceChange(LyricRowHitRects.self) { rowPositions.hitRects = $0 }
              .scrollIndicators(.hidden)
              .contentShape(Rectangle())
              .simultaneousGesture(
                DragGesture(minimumDistance: 10).onChanged { value in
                  browsing = true
                  draggingLyrics = true
                  lastBrowse = Date()
                  let delta = value.translation.height - dragTranslation
                  dragTranslation = value.translation.height
                  if controlsTravel * delta < 0 { controlsTravel = 0 }
                  controlsTravel += delta
                  if controlsTravel <= -20 {
                    hideControls()
                    controlsTravel = 0
                  }
                  if controlsTravel >= 20 {
                    revealControls()
                    controlsTravel = 0
                  }
                }.onEnded { _ in
                  lastBrowse = Date()
                  dragTranslation = 0
                  controlsTravel = 0
                  draggingLyrics = false
                }
              )
              .task(id: "\(clock.documentID?.uuidString ?? ""):\(focusIndex ?? -1):\(browsing):\(controlsOpen)") {
                guard isSynced, !browsing, let index = focusIndex, lines.indices.contains(index),
                  focusedLine != lines[index].id else { return }
                let firstPlacement = focusedLine == nil
                let travel = firstPlacement ? 0 : Double(
                  (rowPositions.values[lines[index].id] ?? lyricsTopMargin) - lyricsTopMargin)
                handoverDuration = LyricTiming.handoverDuration(
                  lines, index: index, travel: travel, playbackRate: Double(p.effectivePlaybackRate))
                handoverIndex = !lines[index].words.isEmpty && travel > 0 ? index - 1 : index
                handoverOrigin = handoverProgress
                handoverDelta = travel
                withAnimation((reducesMotion || firstPlacement) ? nil : .linear(
                  duration: handoverDuration * LyricRowMotion.staggerSpan)) {
                  handoverProgress += 1
                }
                withAnimation((reducesMotion || firstPlacement) ? nil : .timingCurve(
                  LyricRowMotion.curve(wordTimed: wordTimedHandover), duration: handoverDuration)) {
                  proxy.scrollTo(lines[index].id, anchor: .top)
                }
                focusedLine = lines[index].id
              }
          }
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
          LyricPresentationClock(lines: lines) { presentationClock = $0 }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
          SpatialTapGesture(coordinateSpace: .local).onEnded { tap in
            guard CGRect(origin: .zero, size: geometry.size).contains(tap.location) else { return }
            if !controlsOpen && tap.location.y >= geometry.size.height / 2 {
              revealControls()
            } else if isSynced,
              let line = lines.first(where: {
                rowPositions.hitRects[$0.id]?.contains(tap.location) == true
              }), line.time >= 0
            {
              p.seek(app.settings.lyricsSeekTarget(line.time))
              browsing = false
              hideControls()
            }
          }
        )
    }.padding(.horizontal, 2)
      .lyricFrameClock(playing: isSynced && p.isPlaying)
      .task(id: "\(lastBrowse):\(p.isPlaying):\(draggingLyrics):\(activeLineVisible)") {
        guard browsing, p.isPlaying, !draggingLyrics else { return }
        do { try await Task.sleep(for: .milliseconds(activeLineVisible ? 600 : 5000)) } catch {
          return
        }
        browsing = false
        focusedLine = nil
      }.task(id: "\(p.current?.lyricsRecordingKey ?? ""):\(app.lyricsConfigurationKey)") {
        focusedLine = nil
        presentationClock = nil
        browsing = false
        visibleLines = []
        await app.loadLyrics(for: p.current)
      }
      .translatesLyrics(lines, into: translation)
      .sheet(item: $shareRequest) { request in
        if let song = p.current {
          LyricsShareSheet(song: song, lines: app.playerLyrics, initialSelection: request.selected)
        }
      }
  }
}

private struct LyricPresentationClock: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  @State private var sampler = LyricPresentationSampler()
  let lines: [LyricLine]
  let onChange: (LyricPresentationSnapshot) -> Void

  var body: some View {
    LyricsTimeline(paused: !player.isPlaying) { frame in
      let position = app.settings.adjustedLyricsPosition(frame.position)
      let snapshot = sampler.sample(lines: lines, position: position)
      Color.clear.onChange(of: snapshot, initial: true) { _, value in onChange(value) }
    }.frame(width: 0, height: 0).allowsHitTesting(false).accessibilityHidden(true)
  }
}

struct TrackHeader: View {
  @Environment(PlayerModel.self) var p
  var body: some View {
    HStack(spacing: 13) {
      Artwork(url: p.current?.thumbnailURL, radius: 10).frame(width: 58, height: 58)
      VStack(alignment: .leading) {
        Text(p.current?.title ?? "Amber").font(.headline).lineLimit(1)
        HStack(spacing: 4) {
          if p.current?.isExplicit == true { ExplicitBadge() }
          Text(p.current?.artist ?? "").foregroundStyle(.secondary).lineLimit(1)
        }
      }
      Spacer()
    }.padding(.horizontal, 20).padding(.vertical, 12)
  }
}
struct GlassSheet<Content: View>: View {
  @Environment(PlayerModel.self) var p
  @ViewBuilder let content: () -> Content
  var body: some View {
    ZStack {
      Backdrop(url: p.current?.thumbnailURL)
      ScrollView {
        VStack(spacing: 0) {
          Capsule().fill(.secondary).frame(width: 42, height: 5).padding(.vertical, 10)
          TrackHeader()
          Divider()
          content()
        }
      }
    }.presentationBackground(.clear).presentationDragIndicator(.hidden)
  }
}
struct SheetRow: View {
  let icon: String, label: String, trailing: String
  var chevron = true
  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: icon).font(.title3).frame(width: 28)
      Text(label).font(.title3)
      Spacer()
      Text(trailing).foregroundStyle(Color.amberRed)
      if chevron { Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
    }.foregroundStyle(.primary).padding(.horizontal, 20).frame(height: 62)
  }
}
struct AddToPlaylistView: View {
  @Environment(AppModel.self) var app
  @Environment(\.dismiss) var dismiss
  let songs: [Song]
  init(song: Song) { songs = [song] }
  init(songs: [Song]) { self.songs = songs }
  private var allYouTube: Bool { !songs.isEmpty && songs.allSatisfy(\.isYouTube) }
  @State private var name = ""
  @State private var devicePlaylistName = ""
  @State private var working = false
  @State private var error: String?
  @State private var login = false
  var body: some View {
    List {
      if app.signedIn && allYouTube {
        Section("Your Playlists") {
          if app.accountPlaylistsLoading { ProgressView("Loading playlists") }
          if let message = app.accountPlaylistsError {
            Text(message).foregroundStyle(.secondary)
            Button("Retry") { Task { await app.loadAccountPlaylists(force: true) } }
          }
          ForEach(app.accountPlaylists) { playlist in
            Button {
              perform { try await app.addToAccountPlaylist(songs, id: playlist.id) }
            } label: {
              HStack(spacing: 12) {
                Artwork(url: playlist.thumbnailURL, radius: 6).frame(width: 40, height: 40)
                VStack(alignment: .leading) {
                  Text(playlist.title)
                  if !playlist.subtitle.isEmpty {
                    Text(playlist.subtitle).font(.caption).foregroundStyle(.secondary)
                  }
                }
              }
            }.foregroundStyle(.primary).accessibilityIdentifier("accountPlaylist-" + playlist.id)
          }
          if !app.accountPlaylistsLoading && app.accountPlaylists.isEmpty
            && app.accountPlaylistsError == nil
          {
            Text("No playlists yet").foregroundStyle(.secondary)
          }
        }
        Section("New Playlist") {
          TextField("Playlist name", text: $name)
          Button("Create and Add") {
            perform { _ = try await app.createAccountPlaylist(named: name, songs: songs) }
          }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      } else if allYouTube {
        Section {
          Text("Sign in to add songs to your YouTube Music playlists.")
          Button("Sign in") { login = true }
        }
      }
      if !app.playlists.isEmpty {
        Section("On this device") {
          ForEach(app.playlists) { playlist in
            Button(playlist.name) {
              app.add(songs, to: playlist.id)
              dismiss()
            }
          }
        }
      }
      Section("New playlist on this device") {
        TextField("Playlist name", text: $devicePlaylistName)
        Button("Create and Add") {
          app.createPlaylist(named: devicePlaylistName, songs: songs)
          dismiss()
        }.disabled(devicePlaylistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      if working { ProgressView("Saving playlist") }
    }.disabled(working)
      .navigationTitle("Add to Playlist").navigationBarTitleDisplayMode(.inline)
      .task { await app.loadAccountPlaylists() }
      .onChange(of: app.signedIn) { _, signedIn in
        if signedIn { Task { await app.loadAccountPlaylists(force: true) } }
      }
      .fullScreenCover(isPresented: $login) { YouTubeLoginView() }
      .alert(
        "Couldn’t update playlist",
        isPresented: Binding(
          get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button("OK", role: .cancel) { error = nil }
      } message: {
        Text(error ?? "")
      }
  }
  private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
    guard !working else { return }
    working = true
    Task { @MainActor in
      defer { working = false }
      do {
        try await operation()
        dismiss()
      } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}

private struct PlayerSkipButton: View {
  enum Direction: CGFloat { case previous = -1, next = 1 }
  let direction: Direction
  let reducedMotion: Bool
  let tint: Color
  var action: () -> Void
  @State private var press = 0

  var body: some View {
    Button {
      if !reducedMotion { press &+= 1 }
      action()
    } label: {
      Color.clear.frame(width: 56, height: 72).contentShape(Rectangle())
    }
    .buttonStyle(SkipStyle(direction: direction, reducedMotion: reducedMotion, press: press, tint: tint))
  }

  private struct SkipStyle: ButtonStyle {
    let direction: Direction
    let reducedMotion: Bool
    let press: Int
    let tint: Color
    private static let duration = 0.51

    private static let ring: [(Double, Double)] = [
      (0, 0), (0.036, 0.035), (0.067, 0.12), (0.12, 0.12),
      (0.21, 0.084), (0.29, 0.047), (0.39, 0.008), (0.42, 0),
    ]
    private static let travel: [(Double, Double)] = [
      (0, 0), (0.038, 0), (0.057, 0.18), (0.094, 0.39),
      (0.144, 0.69), (0.198, 0.9), (0.26, 1), (0.36, 1.015), (0.51, 1),
    ]
    private static let entering: [(Double, Double)] = [
      (0, 0), (0.049, 0), (0.069, 0.10), (0.103, 0.27), (0.15, 0.51),
      (0.2, 0.78), (0.272, 0.99), (0.35, 1),
    ]
    private static let leaving: [(Double, Double)] = [
      (0, 1), (0.039, 1), (0.066, 0.79), (0.1, 0.49), (0.133, 0.26),
      (0.17, 0.06), (0.195, 0),
    ]
    private static let compression: [(Double, Double)] = [
      (0, 1), (0.04, 0.96), (0.095, 0.875), (0.2, 0.875),
      (0.29, 0.94), (0.388, 1.02), (0.51, 1),
    ]

    func makeBody(configuration: Configuration) -> some View {
      configuration.label.overlay {
        KeyframeAnimator(initialValue: Self.duration, trigger: press) { elapsed in
          let moving = !reducedMotion && elapsed < Self.duration
          let ring = moving ? Self.value(at: elapsed, from: Self.ring) : 0
          ZStack {
            Circle().fill(tint.opacity(ring))
              .frame(width: 58, height: 58)
            glyph(elapsed: moving ? elapsed : nil)
          }
        } keyframes: { _ in
          MoveKeyframe(0)
          LinearKeyframe(Self.duration, duration: Self.duration)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      .scaleEffect(configuration.isPressed && !reducedMotion ? 0.84 : 1)
      .opacity(configuration.isPressed ? 0.65 : 1)
      .background {
        Circle().fill(tint.opacity(configuration.isPressed ? 0.1 : 0))
          .frame(width: 64, height: 64)
      }
      .animation(reducedMotion ? nil : .smooth(duration: configuration.isPressed ? 0.12 : 0.28),
        value: configuration.isPressed)
    }

    private func glyph(elapsed: Double?) -> some View {
      Canvas { context, size in
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        var context = context
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: direction.rawValue, y: 1)
        var triangle = context.resolve(Image(systemName: "play.fill"))
        triangle.shading = .color(tint)
        let step: CGFloat = 20
        let height: CGFloat = 23
        let t = elapsed ?? Self.duration

        let travel = Self.value(at: t, from: Self.travel)
        let compression = Self.value(at: t, from: Self.compression)
        let entering = Self.value(at: t, from: Self.entering)
        let leaving = Self.value(at: t, from: Self.leaving)
        func draw(_ position: Double, _ scale: Double, _ opacity: Double) {
          guard scale > 0.015, opacity > 0.01 else { return }
          let width = step * scale * compression
          let height = height * scale * compression
          var layer = context
          layer.opacity = opacity
          layer.draw(triangle, in: CGRect(x: position * step * compression - width / 2,
            y: -height / 2, width: width, height: height))
        }
        draw(-1.22 + 0.72 * entering, entering, min(1, entering * 2.45))
        draw(-0.5 + travel, 1, 1)
        draw(0.5 + 0.53 * (1 - leaving), leaving, pow(leaving, 0.6))
      }
      .frame(width: 56, height: 72)
    }

    private static func value(at time: Double, from samples: [(Double, Double)]) -> Double {
      for index in 1..<samples.count where time <= samples[index].0 {
        let (start, initial) = samples[index - 1]
        let (end, final) = samples[index]
        return initial + (final - initial) * max(0, (time - start) / (end - start))
      }
      return samples[samples.count - 1].1
    }
  }
}

private struct PlayerTransportPressStyle: ButtonStyle {
  let reducedMotion: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reducedMotion ? 0.84 : 1)
      .opacity(configuration.isPressed ? 0.65 : 1)
      .background {
        Circle().fill(.white.opacity(configuration.isPressed ? 0.1 : 0))
          .frame(width: 64, height: 64)
      }
      .animation(reducedMotion ? nil : .smooth(duration: configuration.isPressed ? 0.12 : 0.28),
        value: configuration.isPressed)
  }
}

private struct TabletPlaybackModePressStyle: ButtonStyle {
  let reducedMotion: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reducedMotion ? 0.84 : 1)
      .background {
        Circle().fill(.white.opacity(configuration.isPressed ? 0.14 : 0))
          .frame(width: 36, height: 36)
      }
      .animation(reducedMotion ? nil : .smooth(duration: configuration.isPressed ? 0.12 : 0.28),
        value: configuration.isPressed)
  }
}

private struct TabletPlayerDismissPan: UIGestureRecognizerRepresentable {
  let enabled: Bool
  let regions: [CGRect]
  let onChanged: (CGFloat) -> Void
  let onEnded: (CGFloat) -> Void

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
    Coordinator(converter: converter, enabled: enabled, regions: regions)
  }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let recognizer = UIPanGestureRecognizer()
    recognizer.allowedScrollTypesMask = .continuous
    recognizer.cancelsTouchesInView = false
    recognizer.delaysTouchesBegan = false
    recognizer.delaysTouchesEnded = false
    recognizer.delegate = context.coordinator
    recognizer.isEnabled = enabled
    return recognizer
  }

  func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
    context.coordinator.enabled = enabled
    context.coordinator.regions = regions
    if recognizer.isEnabled != enabled { recognizer.isEnabled = enabled }
  }

  func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
    guard context.coordinator.enabled else { return }
    switch recognizer.state {
    case .began, .changed:
      onChanged(max(0, context.converter.localTranslation?.y ?? 0))
    case .ended:
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-audit-tablet-scroll") {
          Logger(subsystem: "app.amber.Amber", category: "TabletPlayerDrag").notice(
            "ended translation=\(context.converter.localTranslation?.y ?? 0, privacy: .public) velocity=\(context.converter.localVelocity?.y ?? 0, privacy: .public)")
        }
      #endif
      onEnded(context.converter.localVelocity?.y ?? 0)
    case .cancelled:
      onEnded(0)
    default:
      break
    }
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    let converter: CoordinateSpaceConverter
    var enabled: Bool
    var regions: [CGRect]

    init(converter: CoordinateSpaceConverter, enabled: Bool, regions: [CGRect]) {
      self.converter = converter
      self.enabled = enabled
      self.regions = regions
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard enabled, let velocity = converter.localVelocity else { return false }
      let location = converter.localLocation
      let translation = converter.localTranslation ?? .zero
      let origin = CGPoint(x: location.x - translation.x, y: location.y - translation.y)
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-audit-tablet-scroll") {
          Logger(subsystem: "app.amber.Amber", category: "TabletPlayerDrag").notice(
            "begin x=\(origin.x, privacy: .public) y=\(origin.y, privacy: .public) eligible=\(self.regions.contains { $0.contains(origin) }, privacy: .public) vx=\(velocity.x, privacy: .public) vy=\(velocity.y, privacy: .public)")
        }
      #endif
      guard regions.contains(where: { $0.contains(origin) }) else { return false }
      return velocity.y > 0 && velocity.y > abs(velocity.x)
    }
  }
}

struct KaraokeButton: View {
  @Environment(PlayerModel.self) private var player
  var onTap: () -> Void = {}

  var body: some View {
    let active = player.effects.contains("karaoke")
    Button { onTap(); player.toggleEffect("karaoke") } label: {
      Image(systemName: "music.mic").font(.system(size: 19, weight: .medium))
        .frame(width: 38, height: 38)
        .foregroundStyle(active ? Color.black : Color.white)
        .background(active ? Color.white : Color.white.opacity(0.15), in: Circle())
    }
    .overlay(alignment: .top) {
      if active, let status = player.karaokeStatus {
        Text(verbatim: status)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 8).padding(.vertical, 4)
          .background(.black.opacity(0.55), in: Capsule())
          .fixedSize()
          .offset(x: -50, y: -28)
          .allowsHitTesting(false)
      }
    }
    .accessibilityLabel("Karaoke")
    .accessibilityAddTraits(active ? [.isSelected] : [])
  }
}
