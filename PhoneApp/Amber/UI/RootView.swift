import SwiftUI
import os

struct ChromeSchemePreference: PreferenceKey {
  static var defaultValue: ColorScheme? { nil }
  static func reduce(value: inout ColorScheme?, nextValue: () -> ColorScheme?) { value = nextValue() ?? value }
}

enum MusicDisplayLayout {
  static func tabletPlayerUsesColumns(size: CGSize) -> Bool {
    size.height >= 669 && size.width / size.height >= 1.25
  }

  static func usesWidePortraitTransport(size: CGSize) -> Bool {
    size.width >= 420 && size.width < 540 && size.height > size.width
      && size.width / size.height >= 0.65
  }

  static func hasDivision(in geometry: GeometryProxy) -> Bool {
    if #available(iOS 27.1, *) {
      return !geometry.reservedRegions(kind: .division, options: .includeInactive).isEmpty
    }
    return false
  }

  static func spansAcrossPlayer(_ division: CGRect, width: CGFloat) -> Bool {
    width > 0 && division.width > division.height && division.width >= width * 0.6
  }

  static func usesStackedPlayer(in geometry: GeometryProxy) -> Bool {
    if #available(iOS 27.1, *) {
      return geometry.reservedRegions(kind: .division).contains {
        spansAcrossPlayer($0.frame, width: geometry.size.width)
      }
    }
    return false
  }

  static func usesColumns(in geometry: GeometryProxy, sizeClass: UserInterfaceSizeClass?) -> Bool {
    sizeClass == .regular && geometry.size.width > geometry.size.height && hasDivision(in: geometry)
  }
}

@MainActor private final class MiniPlayerGeometry {
  var artwork = CGRect.zero
  var player = CGRect.zero
  var viewportHeight: CGFloat = 900
}

struct RootView: View {
  #if DEBUG
  private static func traceRendering() {
    if ProcessInfo.processInfo.arguments.contains("--ui-test-render-trace") {
      Logger(subsystem: "app.amber.Amber", category: "PlayerRender").notice("Root body update")
    }
  }
  #endif
  @Environment(AppModel.self) var app
  @Environment(PlayerModel.self) var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.scenePhase) private var scenePhase
  @State private var chromeSchemes: [Int: ColorScheme] = [:]
  private var chromeScheme: ColorScheme { chromeSchemes[tab] ?? colorScheme }
  private func updateChromeScheme(_ scheme: ColorScheme?, section: Int) {
    guard chromeSchemes[section] != scheme else { return }
    chromeSchemes[section] = scheme
  }
  #if DEBUG
    @State var tab =
      ProcessInfo.processInfo.arguments.contains("--ui-test-local-library")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-download-library")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-music-library")
      ? 2
      : (ProcessInfo.processInfo.arguments.contains("--ui-test-search")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-search-categories")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-search-browse-menu"))
        ? 3 : ProcessInfo.processInfo.arguments.contains("--ui-test-explore") ? 1 : 0
    private struct AuditDestination: Identifiable { let id: String }
    @State private var auditDestination: AuditDestination?
  #else
    @State var tab = 0
  #endif
  @State var playerOpen = ProcessInfo.processInfo.arguments.contains("--ui-test-player")
  @State private var playerPanel = PlayerPanelPreferences.initial
  @State private var playerOffset: CGFloat = 0
  @State private var playerHeight: CGFloat = 900
  @State private var displayHasDivision = false
  @State private var playerPulling = false
  @GestureState private var miniPlayerDragActive = false
  @State private var pullStarted = Date()
  @State private var motionGeneration = 0
  @State var settings = false
  #if DEBUG
    @State var login = ProcessInfo.processInfo.arguments.contains("--ui-test-youtube-login")
  #else
    @State var login = false
  #endif
  @State private var keyboardVisible = false
  private var showsNativeMiniPlayer: Bool {
    player.current != nil && (UIDevice.current.userInterfaceIdiom == .pad || !keyboardVisible)
  }
  @State private var searchFocusRequest = 0
  @State private var homePath = NavigationPath()
  @State private var newPath = NavigationPath()
  @State private var libraryPath = NavigationPath()
  @State private var searchPath = NavigationPath()
  @State private var podcastsPath = NavigationPath()
  private enum TabletTab: Hashable { case page(Int), playlist(String) }
  @State private var selectedTabletPlaylist: String?
  @State private var tabletPaths: [String: NavigationPath] = [:]
  @AppStorage("ipad_navigation_customization") private var tabletCustomization = TabViewCustomization()
  private var tabletSelection: Binding<TabletTab> {
    Binding(get: { selectedTabletPlaylist.map(TabletTab.playlist) ?? .page(tab) }, set: { selected in
      let current = selectedTabletPlaylist.map(TabletTab.playlist) ?? .page(tab)
      #if DEBUG
      tracePresentation("tablet-selection selected=\(selected) current=\(current)")
      #endif
      guard selected != current else {
        if selected == .page(3) { searchFocusRequest += 1 }
        return
      }
      switch selected {
      case .page(let value):
        selectedTabletPlaylist = nil
        tab = value
      case .playlist(let id):
        selectedTabletPlaylist = id
        tab = 4
      }
    })
  }
  private func tabletPath(_ key: String) -> Binding<NavigationPath> {
    Binding(get: { tabletPaths[key] ?? NavigationPath() }, set: { tabletPaths[key] = $0 })
  }
  private var tabletPlaylists: [LibraryPlaylistEntry] {
    LibraryPlaylistEntry.merged(library: app.musicLibrary, local: app.playlists,
      account: app.accountPlaylists, favorites: [])
  }
  private var tabSelection: Binding<Int> {
    Binding(get: { tab }, set: { selected in
      if selected == 3 && tab == 3 { searchFocusRequest += 1 }
      tab = selected
    })
  }


  @State private var miniGeometry = MiniPlayerGeometry()
  private var miniArtworkFrame: CGRect { miniGeometry.artwork }
  private var miniPlayerFrame: CGRect { miniGeometry.player }
  private var visibleCollection: CollectionActionTarget? {
    #if DEBUG
      guard auditDestination == nil else { return nil }
    #endif
    return app.collectionForActions
  }
  private var actionSheetsEnabled: Bool {
    #if DEBUG
      return auditDestination == nil
    #else
      return true
    #endif
  }
  @AppStorage(OnboardingView.doneKey) private var onboardingDone = false
  @State private var onboardingPresented = false

  var body: some View {
    #if DEBUG
    let _ = Self.traceRendering()
    let _ = tracePresentation("root-body tab=\(tab) height=\(playerHeight) open=\(playerOpen) keyboard=\(keyboardVisible) focusRequest=\(searchFocusRequest) chrome=\(String(describing: chromeSchemes))")
    #endif
    ZStack {
      tabs
        .tint(app.accentColor)
        .modifier(NativeStatusBarScheme(scheme: playerOpen ? .dark : chromeScheme))
        .accessibilityHidden(playerOpen)
    }
      .task {
        guard !onboardingDone else { return }
        try? await Task.sleep(for: .milliseconds(700))
        if app.signedIn || player.current != nil { onboardingDone = true } else { onboardingPresented = true }
      }
      .fullScreenCover(isPresented: $onboardingPresented) { OnboardingView(onSignIn: { login = true }) }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)
      ) { _ in
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        keyboardVisible = true
      }
      .onReceive(
        NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)
      ) { _ in
        guard UIDevice.current.userInterfaceIdiom != .pad else { return }
        keyboardVisible = false
      }
      .overlay {
        GeometryReader { safeGeometry in
        GeometryReader { geometry in
          let safeFrame = safeGeometry.frame(in: .global)
          let fullFrame = geometry.frame(in: .global)
          let horizontalInsets = MusicDisplayLayout.hasDivision(in: geometry)
            ? EdgeInsets(top: 0, leading: max(safeGeometry.safeAreaInsets.leading, safeFrame.minX - fullFrame.minX), bottom: 0,
                trailing: max(safeGeometry.safeAreaInsets.trailing, fullFrame.maxX - safeFrame.maxX))
            : EdgeInsets()
          let source = miniPlayerFrame.isEmpty
            ? CGRect(x: 16, y: geometry.size.height - 140, width: geometry.size.width - 32, height: 48)
            : miniPlayerFrame.offsetBy(dx: -geometry.frame(in: .global).minX,
                dy: -geometry.frame(in: .global).minY)
          ZStack(alignment: .top) {
            if playerOpen {
              Color.black.opacity(0.32 * (1 - min(1, playerOffset / max(1, geometry.size.height))))
                .ignoresSafeArea()
                .onTapGesture { settlePlayer(open: false) }
            }


            if playerOpen || player.current != nil {
              NowPlayingView(
                dismissalOffset: Binding(
                  get: { playerOpen ? playerOffset : playerHeight },
                  set: { if playerOpen { playerOffset = $0 } }),
                isPresented: playerOpen,
                topInset: geometry.safeAreaInsets.top,
                bottomInset: geometry.safeAreaInsets.bottom,
                horizontalInsets: horizontalInsets,
                dismissalTravel: playerHeight,
                presentationTravel: source.minY + geometry.safeAreaInsets.top,
                miniArtworkFrame: miniArtworkFrame,
                panel: $playerPanel,
                onClose: { settlePlayer(open: false) },
                onRelease: { velocity in
                  let closes = abs(velocity) >= 400 ? velocity > 0 : playerOffset > playerHeight / 2
                  #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--ui-test-audit-tablet-scroll") {
                      Logger(subsystem: "app.amber.Amber", category: "TabletPlayerDrag").notice(
                        "release offset=\(playerOffset, privacy: .public) height=\(playerHeight, privacy: .public) closes=\(closes, privacy: .public)")
                    }
                  #endif
                  settlePlayer(open: !closes, velocity: velocity)
                }
              )
              .frame(width: geometry.size.width, height: geometry.size.height)
              .modifier(PlayerPresentationSurface(offset: playerOpen ? playerOffset : playerHeight, travel: playerHeight,
                source: source, insets: geometry.safeAreaInsets))
              .accessibilityElement(children: playerOpen ? .contain : .ignore)
              .accessibilityHidden(!playerOpen)
              .allowsHitTesting(playerOpen)
              .accessibilityAction(.escape) { settlePlayer(open: false) }
            }
          }
          .onAppear {
            miniGeometry.viewportHeight = geometry.size.height
            playerHeight = geometry.size.height
          }
          .onChange(of: geometry.size.height) { _, height in
            miniGeometry.viewportHeight = height
            if playerOpen { playerHeight = height }
          }
          .onChange(of: MusicDisplayLayout.hasDivision(in: geometry), initial: true) { _, divided in
            displayHasDivision = divided
          }
        }.ignoresSafeArea(.container, edges: .horizontal)
        }.ignoresSafeArea(.keyboard, edges: .bottom)
          .allowsHitTesting(playerOpen && !playerPulling)
      }
      .overlay {
        if let song = app.songForActions {
          SongOptionsDrawer(
            song: song,
            onDismiss: {
              app.songForActions = nil
            })
        } else if let collection = visibleCollection {
          CollectionOptionsDrawer(
            target: collection,
            onDismiss: {
              app.collectionForActions = nil
            }
          )
        }
      }
      .onChange(of: app.actionBrowseID) { _, id in
        guard actionSheetsEnabled, let id else { return }
        app.actionBrowseID = nil
        if playerOpen {
          settlePlayer(open: false) { pushCatalogue(id) }
        } else { pushCatalogue(id) }
      }
      .overlay(alignment: .bottom) {
        if let notice = app.libraryNotice {
          Label(LocalizedStringKey(notice.message), systemImage: notice.symbol)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("appFeedbackNotice")
            .font(.system(size: 15, weight: .medium))
            .padding(.horizontal, 20).frame(minHeight: 54)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.bottom, player.current == nil ? 88 : 146)
            .id(notice.id).allowsHitTesting(false)
            .transition(.asymmetric(
              insertion: .scale(scale: 0.85).combined(with: .opacity)
                .animation(app.settings.reduceAnimation || reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.63)),
              removal: .scale(scale: 0.9).combined(with: .opacity)
                .animation(app.settings.reduceAnimation || reduceMotion ? nil : .easeIn(duration: 0.25))))
            .task(id: notice.id) {
              do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
              if app.libraryNotice?.id == notice.id { app.libraryNotice = nil }
            }
        }
      }
      .animation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.3), value: app.libraryNotice?.id)
      .confirmationDialog("Remove from Library?", isPresented: Binding(
        get: { app.songForLibraryRemoval != nil },
        set: { if !$0 { app.songForLibraryRemoval = nil } }), titleVisibility: .visible
      ) {
        if let song = app.songForLibraryRemoval {
          Button("Remove from Library", role: .destructive) {
            app.removeFromMusicLibrary(song)
            app.songForLibraryRemoval = nil
          }
        }
        Button("Cancel", role: .cancel) { app.songForLibraryRemoval = nil }
      } message: {
        Text("This removes the song from your library. Your downloaded files and local imports are kept.")
      }
      .fullScreenCover(isPresented: $settings) {
        NavigationStack { SettingsView(showLogin: $login, onClose: { settings = false }) }
      }.fullScreenCover(isPresented: $login) { YouTubeLoginView() }
      .onChange(of: miniPlayerDragActive) { wasActive, isActive in
        guard wasActive, !isActive, playerPulling else { return }
        let generation = motionGeneration
        Task { @MainActor in
          await Task.yield()
          guard generation == motionGeneration, !miniPlayerDragActive else { return }
          cancelPlayerPull()
        }
      }
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { cancelPlayerPull() }
      }
      #if DEBUG
        .onChange(of: settings) { _, value in tracePresentation("settings=\(value)") }
        .onChange(of: scenePhase) { _, value in tracePresentation("scene=\(String(describing: value)) settings=\(settings)") }
        .fullScreenCover(item: $auditDestination) { destination in
          NavigationStack { DetailView(id: destination.id).catalogueDestinations() }
          .modifier(ActionBrowseSheet())
          .overlay {
            if let collection = app.collectionForActions {
              CollectionOptionsDrawer(
                target: collection,
                onDismiss: {
                  app.collectionForActions = nil
                })
            }
          }
        }
        .task {
          if ProcessInfo.processInfo.arguments.contains("--ui-test-local-library")
            || ProcessInfo.processInfo.arguments.contains("--ui-test-download-library")
          {
            let fixtures = [
              Song(
                videoId: "local-audit-one", title: "First local track", artist: "Reference Artist",
                durationText: "0:35", albumName: "Reference Album", localFile: "audit-one.m4a"),
              Song(
                videoId: "local-audit-two", title: "Second local track", artist: "Reference Artist",
                durationText: "0:35", albumName: "Reference Album", localFile: "audit-two.m4a"),
              Song(
                videoId: "local-audit-other", title: "Other local track", artist: "Other Artist",
                durationText: "0:35", albumName: "Other Album", localFile: "audit-other.m4a"),
            ]
            if ProcessInfo.processInfo.arguments.contains("--ui-test-download-library") {
              app.downloads = fixtures.enumerated().map { index, song in
                DownloadRecord(
                  song: song, fileName: song.localFile ?? "fixture.m4a",
                  downloadedAt: Date(timeIntervalSince1970: Double(index + 1)))
              }
              app.downloadCollections = [
                SavedDownloadCollection(
                  id: "VL-audit-offline-mix", title: "Offline mix", subtitle: "Reference playlist",
                  isPlaylist: true, videoIDs: [fixtures[1].id, fixtures[2].id])
              ]
              if ProcessInfo.processInfo.arguments.contains("--ui-test-offline-shelf") {
                for index in 1...5 {
                  app.downloadCollections.append(
                    SavedDownloadCollection(
                      id: "stored-\(index)",
                      title: "Stored mix \(index)", subtitle: "Reference playlist",
                      isPlaylist: true,
                      videoIDs: [fixtures[1].id, fixtures[2].id]))
                }
              }
              for song in fixtures {
                app.downloadStates[song.id] = .complete
                app.downloadSongs[song.id] = song
              }
              let failed = Song(
                videoId: "audit-download-failed", title: "Transfer fixture",
                artist: "Reference Artist")
              app.downloadSongs[failed.id] = failed
              app.downloadStates[failed.id] = .failed("Transfer fixture unavailable")
            } else {
              app.localSongs = fixtures
            }
          }
          if ProcessInfo.processInfo.arguments.contains("--ui-test-hardware-search-stress") {
            await auditHardwareSearch()
            return
          }
          await seedPlayerForVisualAudit()
          if ProcessInfo.processInfo.arguments.contains("--ui-test-music-library"),
            let argument = ProcessInfo.processInfo.arguments.first(where: {
              $0.hasPrefix("--ui-test-add-album=")
            })
          {
            let id = String(argument.dropFirst("--ui-test-add-album=".count))
            do {
              let page = try await MusicRepository.shared.detail(id)
              try await app.addToMusicLibrary(page)
              print("LIBRARY_REFERENCE album=\(id) songs=\(app.musicLibrary.songs.count) artwork=\(page.thumbnailURL != nil)")
            } catch { print("LIBRARY_REFERENCE failed=\(error.localizedDescription)") }
          }
          if ProcessInfo.processInfo.arguments.contains("--ui-test-search-browse-menu") {
            app.searchQuery = "Hurry Up Tomorrow"
            app.searchFilter = .albums
            await app.runSearch()
          } else if ProcessInfo.processInfo.arguments.contains("--ui-test-search") {
            app.searchQuery = "Blinding Lights The Weeknd"
            app.searchFilter = .songs
            await app.runSearch()
          }
          if let argument = ProcessInfo.processInfo.arguments.first(where: {
            $0.hasPrefix("--ui-test-detail-browse-id=")
          }) {
            auditDestination = AuditDestination(
              id: String(argument.dropFirst("--ui-test-detail-browse-id=".count)))
          } else if ProcessInfo.processInfo.arguments.contains("--ui-test-detail") {
            let shelves = try? await MusicRepository.shared.home()
            if let item = shelves?.flatMap(\.items).first(where: {
              $0.title == "Mellow Pop Classics" && $0.browseId != nil
            }), let id = item.browseId {
              auditDestination = AuditDestination(id: id)
            } else {
              let results = try? await MusicRepository.shared.search(
                "Mellow Pop Classics", filter: .playlists)
              if case .browse(let item) = results?.first {
                auditDestination = AuditDestination(id: item.browseId)
              }
            }
          }
        }
      #endif
      .task {
        player.favoritePassage = { id in app.settings.favoritePassages?[id] }
        player.autoplay = app.settings.autoplay
        player.downloadedFile = { id in app.downloads.first { $0.id == id }?.fileURL }
        await app.loadAccountPlaylists()
      }
      .onChange(of: app.settings.autoplay) { _, value in player.autoplay = value }
      .onChange(of: playerPanel) { _, panel in
        PlayerPanelPreferences.store.set(panel.rawValue, forKey: PlayerPanelPreferences.key)
      }
  }

  private func openPlayer() {
    guard !playerOpen else { return }
    motionGeneration += 1
    let generation = motionGeneration
    playerHeight = miniGeometry.viewportHeight
    playerOffset = playerHeight
    playerOpen = true
    Task { @MainActor in
      await Task.yield()
      guard generation == motionGeneration, playerOpen else { return }
      settlePlayer(open: true)
    }
  }
  #if DEBUG
  private func tracePresentation(_ message: String) {
    guard ProcessInfo.processInfo.arguments.contains("--ui-test-search-input-log") else { return }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("root-presentation-audit.log")
    let data = Data("\(Date().timeIntervalSince1970) \(message)\n".utf8)
    if !FileManager.default.fileExists(atPath: url.path) { try? data.write(to: url); return }
    guard let handle = try? FileHandle(forWritingTo: url) else { return }
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: data)
  }
  #endif

  private func settlePlayer(open: Bool, velocity: CGFloat = 0, completion: (() -> Void)? = nil) {
    playerPulling = false
    motionGeneration += 1
    let generation = motionGeneration
    let target: CGFloat = open ? 0 : playerHeight
    let distance = target - playerOffset
    let animation: Animation? =
      app.settings.reduceAnimation
      ? nil
      : .interpolatingSpring(
        mass: 1, stiffness: 195, damping: 2 * sqrt(195),
        initialVelocity: abs(distance) > 1 ? velocity / distance : 0)
    withAnimation(animation) {
      playerOffset = target
    } completion: {
      guard generation == motionGeneration else { return }
      if !open { playerOpen = false }
      completion?()
    }
  }

  private func cancelPlayerPull() {
    guard playerPulling else { return }
    settlePlayer(open: false)
  }

  private func pushCatalogue(_ id: String) {
    let destination = CatalogueDestination(id: id)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .default) {
      switch tab {
      case 1: newPath.append(destination)
      case 2: libraryPath.append(destination)
      case 3: searchPath.append(destination)
      case 5: podcastsPath.append(destination)
      case 4:
        if let selectedTabletPlaylist {
          tabletPaths[selectedTabletPlaylist, default: NavigationPath()].append(destination)
        }
      case 10...14: tabletPaths["section-\(tab)", default: NavigationPath()].append(destination)
      default: homePath.append(destination)
      }
    }
  }

  #if DEBUG
    @MainActor private func auditHardwareSearch() async {
      player.volume = 0
      tab = 3
      defer { player.pause() }
      func waitFor(_ phase: String, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(18))
        while !condition() {
          if ContinuousClock.now >= deadline {
            print("HARDWARE_SEARCH stuck phase=\(phase)")
            throw URLError(.timedOut)
          }
          try await Task.sleep(for: .milliseconds(50))
        }
      }
      let queries = ["Blinding Lights The Weeknd", "TRINITY Laylow", "Rolling in the Deep Adele",
        "Discovery Daft Punk", "Superheroes The Script", "TRINITY Laylow"]
      do {
        for (index, query) in queries.enumerated() {
          let album = index.isMultiple(of: 2) == false
          app.searchFilter = album ? .albums : .songs
          try await waitFor("mount-\(index)") { NativeSearchBar.auditSearchBar?.window != nil && !playerOpen }
          guard let bar = NativeSearchBar.auditSearchBar else { throw NetworkError.noAudio }
          let field = bar.searchTextField
          field.becomeFirstResponder()
          try await waitFor("focus-\(index)") { field.isFirstResponder }
          field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
          field.insertText(query)
          try await waitFor("text-\(index)") { app.searchQuery == query }
          bar.delegate?.searchBarSearchButtonClicked?(bar)
          try await waitFor("results-\(index)") {
            guard app.isCurrentSearchSubmitted else { return false }
            if case .value = app.searchResults { return true }
            return false
          }
          guard case .value(let rows) = app.searchResults else { throw NetworkError.noAudio }
          if album {
            guard let release = rows.compactMap({ row -> BrowseItem? in
              if case .browse(let item) = row, item.kind == .album { return item }
              return nil
            }).first else { throw NetworkError.noAudio }
            pushCatalogue(release.browseId)
            try await Task.sleep(for: .milliseconds(400))
            guard !searchPath.isEmpty else { throw NetworkError.noAudio }
            searchPath.removeLast()
          } else {
            guard let song = rows.compactMap(\.track).first else { throw NetworkError.noAudio }
            player.playRadio(song, source: "Search")
            try await waitFor("render-\(index)") {
              player.loadState == .ready && player.isPlaybackEngineActive
                && player.renderedPlaybackPosition(at: .now) > 0.02
            }
            openPlayer()
            try await Task.sleep(for: .milliseconds(450))
            settlePlayer(open: false)
          }
          print("HARDWARE_SEARCH pass=\(index + 1) filter=\(album ? "albums" : "songs") results=\(rows.count)")
        }
        try await waitFor("last-focus") {
          !playerOpen && NativeSearchBar.auditSearchBar?.window != nil
        }
        print("HARDWARE_SEARCH_COMPLETE")
      } catch {
        print("HARDWARE_SEARCH_FAILED \(error.localizedDescription)")
      }
    }

    private func seedPlayerForVisualAudit() async {
      if ProcessInfo.processInfo.arguments.contains("--ui-test-next-latency") {
        await measureNextLatencyForAudit()
        return
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-playback-timing") {
        await measurePlaybackTimingForAudit()
        return
      }
      let miniStart = ProcessInfo.processInfo.arguments.contains("--ui-test-mini-start")
      guard ProcessInfo.processInfo.arguments.contains("--ui-test-player") || miniStart,
        player.current == nil
      else { return }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-transport-local") {
        try? await player.seedBackgroundPreparationForAudit(transport: true)
        if ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics-playback-observation") {
          player.resume()
        }
        return
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-background-preparation") {
        try? await player.seedBackgroundPreparationForAudit(
          network: ProcessInfo.processInfo.arguments.contains("--ui-test-background-network"))
        return
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-crisp-lyrics") {
        app.settings.lyricsBlur = false
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-reduced-blur") {
        app.settings.reduceBlur = true
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-music-library"),
        ProcessInfo.processInfo.arguments.contains("--ui-test-static-artwork") {
        app.settings.animatedCanvas = false
      }
      if miniStart {
        do { try await Task.sleep(for: .seconds(3)) } catch { return }
      }
      let adele = ProcessInfo.processInfo.arguments.contains("--ui-test-adele-reference")
      let natalie = ProcessInfo.processInfo.arguments.contains("--ui-test-natalie-reference")
      let queryArgument = ProcessInfo.processInfo.arguments.first {
        $0.hasPrefix("--ui-test-track-query=")
      }
      var querySong: Song?
      if ProcessInfo.processInfo.arguments.contains("--ui-test-dynasty-reference") {
        querySong = Song(videoId: "7HYYZb7Dcb0", title: "Dynasty", artist: "Miia",
          thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Music49/v4/3b/0d/91/3b0d9171-f640-4495-1794-f9e4dba1c101/886445716429.jpg/1200x1200bb.jpg"),
          durationText: "3:46", albumName: "Dynasty - Single", albumBrowseId: "MPREb_sTjpLPC9UaG",
          artistBrowseId: "UC3iCkZqzaGy-EB7T2sOyboA", videoThumbnail: false,
          isExplicit: false, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")
      }
      if let queryArgument {
        let query = String(queryArgument.dropFirst("--ui-test-track-query=".count))
        let wantedArtist =
          ProcessInfo.processInfo.arguments.first {
            $0.hasPrefix("--ui-test-track-artist=")
          }.map { String($0.dropFirst("--ui-test-track-artist=".count)) } ?? "Weeknd"
        let results = (try? await MusicRepository.shared.search(query, filter: .songs)) ?? []
        querySong = results.compactMap(\.track).first {
          $0.artist.localizedCaseInsensitiveContains(wantedArtist)
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-album-track"),
          let selected = querySong, let albumID = selected.albumBrowseId,
          let album = try? await MusicRepository.shared.detail(albumID),
          let albumTrack = album.songs.first(where: {
            $0.videoId == selected.videoId
              || ($0.title == selected.title && $0.artist == selected.artist)
          })
        {
          if ProcessInfo.processInfo.arguments.contains("--ui-test-album-canvas-cycle") {
            await seedAlbumCanvasCycle(album, startingWith: albumTrack)
            return
          }
          querySong = albumTrack
          print(
            "ALBUM_TRACK_AUDIT album=\(albumID) track=\(albumTrack.videoId) artwork=\(albumTrack.thumbnailURL?.absoluteString ?? "nil")"
          )
        }
        guard querySong != nil else {
          print("REFERENCE_REPLAY could not find the requested recording: \(query)")
          return
        }
      }
      let reference: (id: String, title: String, artist: String, duration: String, album: String)
      if let querySong {
        reference = (
          querySong.videoId, querySong.title, querySong.artist,
          querySong.durationText ?? "", querySong.albumName ?? ""
        )
      } else if adele {
        reference = ("4ujBQOzs6Lw", "Rolling in the Deep", "Adele", "3:49", "21")
      } else if natalie {
        reference = ("miZ9JsJqObM", "any1 but myself", "Natalie Jane", "3:08", "any1 but myself")
      } else if ProcessInfo.processInfo.arguments.contains("--ui-test-nemesis-reference") {
        reference = ("QhEnFhBWFcg", "NEMESIS", "Booba", "2:14", "NEMESIS")
      } else if ProcessInfo.processInfo.arguments.contains("--ui-test-gdg-reference") {
        reference = ("yryoa6NZ_d0", "GDG", "Booba", "2:28", "GDG")
      } else {
        reference = ("fHI8X4OXluQ", "Blinding Lights", "The Weeknd", "3:20", "After Hours")
      }
      let song =
        querySong
        ?? Song(
          videoId: reference.id, title: reference.title, artist: reference.artist,
          thumbnailURL: nil, durationText: reference.duration, albumName: reference.album,
          albumBrowseId: nil, artistBrowseId: nil, localFile: nil)
      let radio = ProcessInfo.processInfo.arguments.contains("--ui-test-dynasty-reference")
        ? [] : (try? await MusicRepository.shared.radio(song.videoId)) ?? []
      let selected = querySong ?? radio.first(where: { $0.videoId == song.videoId }) ?? song
      var seen = Set<String>()
      let context = ([selected] + radio).filter { seen.insert($0.videoId).inserted }
      let replaysReference = ProcessInfo.processInfo.arguments.contains("--ui-test-reference-replay")
      player.play(selected, context: context, source: "Shared link")
      if !replaysReference, let argument = ProcessInfo.processInfo.arguments.first(where: {
        $0.hasPrefix("--ui-test-position=")
      }),
        let position = Double(argument.replacingOccurrences(of: "--ui-test-position=", with: ""))
      {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while player.loadState != .ready && ContinuousClock.now < deadline && !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(100))
        }
        if !Task.isCancelled { player.seek(position) }
      }
      if !replaysReference, ProcessInfo.processInfo.arguments.contains("--ui-test-paused") {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while player.loadState != .ready && ContinuousClock.now < deadline && !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(100))
        }
        if !Task.isCancelled { player.pause() }
      }
      if replaysReference {
        player.pause()
        player.resetSound()
        await app.loadLyrics(for: player.current)
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while player.loadState != .ready || app.lyricsLoading || player.isPreparingFullNetworkAudio {
          if case .failed = player.loadState { break }
          guard ContinuousClock.now < deadline else { break }
          do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !Task.isCancelled, !app.playerLyrics.isEmpty, player.loadState == .ready,
          !player.isPreparingFullNetworkAudio else {
          print("REFERENCE_REPLAY failed to prepare the reference recording: \(player.playbackDiagnostics) lyrics=\(app.playerLyrics.count) pending=\(app.lyricsLoading) error=\(app.lyricsError ?? "none") cancelled=\(Task.isCancelled)")
          return
        }
        if let requested = ProcessInfo.processInfo.arguments.first(where: {
          $0.hasPrefix("--ui-test-lyrics-provider=")
        }).flatMap({ LyricsSource(rawValue: String($0.dropFirst("--ui-test-lyrics-provider=".count))) }) {
          await app.selectLyricsProvider(requested, for: player.current)
          let deadline = ContinuousClock.now.advanced(by: .seconds(15))
          while app.currentLyricsSource != requested && ContinuousClock.now < deadline && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
          }
          guard !Task.isCancelled, app.currentLyricsSource == requested else {
            print("REFERENCE_REPLAY requested lyric provider unavailable: \(requested.rawValue)")
            return
          }
        }
        let auditRows: [[String: Any]] = app.playerLyrics.map { line in
          func words(_ values: [LyricWord]) -> [[String: Any]] {
            values.map { word in
              [
                "text": word.text, "start": word.start, "end": word.end,
                "syllables": word.syllables.map { syllable in
                  [
                    "start": syllable.start, "end": syllable.end,
                    "startCharacter": syllable.startCharacter,
                    "endCharacter": syllable.endCharacter,
                  ]
                },
              ]
            }
          }
          var row: [String: Any] = [
            "time": line.time, "end": line.end, "text": line.text,
            "words": words(line.words), "alignedEnd": line.alignedEnd,
          ]
          if let backing = line.background {
            row["background"] = [
              "time": backing.time, "text": backing.presentationText,
              "words": words(backing.presentationWords),
            ]
          }
          return row
        }
        let auditURL = FileManager.default.temporaryDirectory.appendingPathComponent(
          querySong != nil
            ? "reference-\(song.videoId)-lyrics.json"
            : adele ? "reference-adele-lyrics.json" : "reference-natalie-lyrics.json")
        if let data = try? JSONSerialization.data(
          withJSONObject: auditRows, options: [.prettyPrinted])
        {
          try? data.write(to: auditURL)
          print("REFERENCE_REPLAY lyrics=\(auditURL.path)")
        }
        let requestedPosition = ProcessInfo.processInfo.arguments.first {
          $0.hasPrefix("--ui-test-position=")
        }.flatMap { Double($0.dropFirst("--ui-test-position=".count)) }
        let phraseArgument = ProcessInfo.processInfo.arguments.first {
          $0.hasPrefix("--ui-test-lyric-phrase=")
        }.map { String($0.dropFirst("--ui-test-lyric-phrase=".count)) }
        let phrasePosition = phraseArgument.flatMap { phrase in
          app.playerLyrics.first { $0.text.localizedCaseInsensitiveContains(phrase) }
            .map { max(0, $0.time - 1.25) }
        }
        let offset =
          phrasePosition ?? (querySong != nil ? (requestedPosition ?? 0) : adele ? 8.49 : 5.65)
        player.seek(offset)
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        print(
          "REFERENCE_REPLAY start=\(Date().timeIntervalSince1970) position=\(offset) source=\(app.currentLyricsSource?.label ?? "") wordLines=\(app.playerLyrics.filter { !$0.words.isEmpty }.count)"
        )
        player.resume()
      }
    }

    private func seedAlbumCanvasCycle(_ album: DetailPage, startingWith first: Song) async {
      var page = album
      page.songs = [first] + Array(album.songs.filter { $0.id != first.id }.prefix(3))
      page.continuation = nil
      guard page.songs.count == 4 else { return }
      let downloaded = ProcessInfo.processInfo.arguments.contains("--ui-test-album-canvas-downloaded")
      var queue = page.songs
      if downloaded {
        do { try await app.downloadAll(page) } catch {
          print("ALBUM_CANVAS_CYCLE failed: \(error.localizedDescription)")
          return
        }
        let wanted = Set(queue.map(\.id))
        let deadline = ContinuousClock.now.advanced(by: .seconds(90))
        while !wanted.isSubset(of: app.downloadedSongIDs) && ContinuousClock.now < deadline {
          if Task.isCancelled { return }
          if wanted.contains(where: { if case .failed = app.downloadStates[$0] { return true }; return false }) { break }
          try? await Task.sleep(for: .milliseconds(100))
        }
        guard let saved = app.downloadCollections.first(where: { $0.id == page.browseId }) else { return }
        queue = saved.availableSongs(in: app.downloads)
        guard queue.count == 4 else {
          print("ALBUM_CANVAS_CYCLE failed: \(app.downloadStates)")
          return
        }
      }
      player.autoplay = false
      player.repeatMode = 2
      player.playQueue(queue, source: page.title)
      print("ALBUM_CANVAS_CYCLE source=\(downloaded ? "downloaded" : "streaming") album=\(page.title) count=\(queue.count)")
    }

    @MainActor private func measureNextLatencyForAudit() async {
      player.volume = 0
      defer { player.pause() }
      func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while !condition() {
          if case .failed = player.loadState { throw NetworkError.noAudio }
          guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
          try await Task.sleep(for: .milliseconds(5))
        }
      }
      do {
        guard let playlistID = ProcessInfo.processInfo.environment["AMBER_TEST_PLAYLIST_ID"],
          !playlistID.isEmpty else { throw NetworkError.noAudio }
        let page = try await MusicRepository.shared.detail(playlistID)
        let offset = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--ui-test-next-index=") }
          .flatMap { Int($0.dropFirst("--ui-test-next-index=".count)) } ?? 1
        guard page.songs.indices.contains(offset) else { throw NetworkError.noAudio }
        let next = page.songs[offset]
        guard !player.isStoredForPlaybackAudit(next)
        else { throw NetworkError.noAudio }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-warm-next-edition") {
          let start = ContinuousClock.now
          let edition = try await MusicRepository.shared.preferredPlaybackSong(next)
          print("NEXT_LATENCY_EDITION_WARMED id=\(edition.id) elapsed=\(start.duration(to: .now))")
        }
        try await player.seedBackgroundPreparationForAudit(transport: true)
        guard let first = player.current else { throw NetworkError.noAudio }
        for mode in ["uncached", "prepared"] {
          player.playQueue([first, next])
          try await waitUntil {
            player.isPlaybackEngineActive
              && player.nextAudioForAudit != "none"
              && (mode == "uncached" || player.nextAudioForAudit == "prepared")
          }
          let state = player.nextAudioForAudit
          guard mode != "uncached" || state == "in-flight" else { throw NetworkError.noAudio }
          let start = ContinuousClock.now
          player.next()
          let call = start.duration(to: .now)
          try await waitUntil {
            player.current?.id != first.id && player.isPlaybackEngineActive
              && player.renderedPlaybackPosition(at: .now) > 0.02
          }
          print("NEXT_LATENCY mode=\(mode) prefetch=\(state) title=\(player.current?.title ?? "") call=\(call) audible=\(start.duration(to: .now)) stamp=\(Date().timeIntervalSince1970)")
          try await waitUntil { !player.isPreparingFullNetworkAudio }
        }
        print("NEXT_LATENCY_COMPLETE")
      } catch {
        print("NEXT_LATENCY_FAILED \(error) \(player.playbackDiagnostics)")
      }
    }

    @MainActor private func measurePlaybackTimingForAudit() async {
      player.volume = 0
      player.autoplay = false
      defer { player.pause() }
      func waitForPlayback(id: String?, after position: Double) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(15))
        while player.current?.id == id || !player.isPlaybackEngineActive || player.position <= position {
          if case .failed = player.loadState { throw NetworkError.noAudio }
          guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
          try await Task.sleep(for: .milliseconds(10))
        }
      }
      func measure(_ action: String, delay: Duration = .milliseconds(10), perform: () -> Void) async throws {
        let start = ContinuousClock.now
        perform()
        let call = start.duration(to: .now)
        try await Task.sleep(for: delay)
        print("PLAYBACK_TIMING action=\(action) call=\(call) main=\(start.duration(to: .now)) track=\(player.current?.id ?? "") position=\(player.position)")
      }
      do {
        guard let playlistID = ProcessInfo.processInfo.environment["AMBER_TEST_PLAYLIST_ID"],
          !playlistID.isEmpty else { throw NetworkError.noAudio }
        let page = try await MusicRepository.shared.detail(playlistID)
        guard page.songs.count > 1 else { throw NetworkError.noAudio }
        player.playCollection(page)
        if ProcessInfo.processInfo.arguments.contains("--ui-test-rapid-seek") {
          try await waitForPlayback(id: nil, after: -1)
          try await measure("rapid-next") { player.next() }
          try await measure("rapid-previous", delay: .milliseconds(40)) { player.previous() }
          try await measure("rapid-pause", delay: .milliseconds(120)) { player.pause() }
          try await measure("rapid-resume") { player.resume() }
          try await measure("rapid-seek", delay: .milliseconds(40)) { player.seek(1) }
          try await waitForPlayback(id: nil, after: 1.1)
          print("PLAYBACK_TIMING_COMPLETE")
          return
        }
        try await waitForPlayback(id: nil, after: 0.1)
        let first = player.current
        let start = ContinuousClock.now
        try await measure("first-next") { player.next() }
        try await waitForPlayback(id: first?.id, after: 0.1)
        print("PLAYBACK_TIMING_NEXT_READY elapsed=\(start.duration(to: .now)) from=\(first?.title ?? "") to=\(player.current?.title ?? "")")
        for offset in [1.0, 0.35 * player.duration, 0.70 * player.duration] {
          try await measure("seek-\(offset)") { player.seek(offset) }
          try await waitForPlayback(id: nil, after: offset + 0.1)
        }
        try await measure("seek-burst-and-pause") {
          player.seek(12)
          player.seek(32)
          player.seek(52)
          player.pause()
        }
        guard !player.isPlaybackEngineActive, abs(player.position - 52) < 0.1
        else { throw NetworkError.noAudio }
        player.resume()
        try await waitForPlayback(id: nil, after: 52.1)
        print("PLAYBACK_TIMING_COMPLETE")
      } catch {
        print("PLAYBACK_TIMING_FAILED \(error) \(player.playbackDiagnostics)")
      }
    }
  #endif

  @ViewBuilder private var tabs: some View {
    if UIDevice.current.userInterfaceIdiom == .pad, #available(iOS 26.1, *) {
      nativeTabs.toolbarColorScheme(chromeScheme, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
          if showsNativeMiniPlayer {
            miniPlayerBar(nativeMaterial: true)
              .glassEffect(.regular, in: Capsule())
              .padding(.horizontal, 16).padding(.bottom, 8)
          }
        }
    } else if #available(iOS 26.1, *) {
      nativeTabs.toolbarColorScheme(chromeScheme, for: .tabBar)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory(isEnabled: showsNativeMiniPlayer) {
        miniPlayerBar(nativeMaterial: true)
      }
      .animation(
        app.settings.reduceAnimation ? nil : .spring(response: 0.42, dampingFraction: 0.86),
        value: showsNativeMiniPlayer)
    } else {
      nativeTabs.toolbarColorScheme(chromeScheme, for: .tabBar)
    }
  }

  @ViewBuilder private var nativeTabs: some View {
    if UIDevice.current.userInterfaceIdiom == .pad {
      tabletTabs
    } else if #available(iOS 18.0, *) {
      TabView(selection: tabSelection) {
        Tab("Home", systemImage: "house.fill", value: 0) { homeTab }
        Tab("New", systemImage: "square.grid.2x2.fill", value: 1) { newTab }
        Tab("Podcasts", systemImage: "mic.fill", value: 5) { podcastsTab }
        Tab("Library", systemImage: "music.note.square.stack", value: 2) { libraryTab }
        Tab("Search", systemImage: "magnifyingglass", value: 3, role: .search) { searchTab }
      }
    } else {
      TabView(selection: tabSelection) {
        homeTab.tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
        newTab.tabItem { Label("New", systemImage: "square.grid.2x2.fill") }.tag(1)
        podcastsTab.tabItem { Label("Podcasts", systemImage: "mic.fill") }.tag(5)
        libraryTab.tabItem { Label("Library", systemImage: "music.note.square.stack") }.tag(2)
        searchTab.tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(3)
      }
    }
  }
  private var tabletTabs: some View {
    return TabView(selection: tabletSelection) {
      Tab("Search", systemImage: "magnifyingglass", value: TabletTab.page(3), role: .search) { searchTab.background(TabletSidebarContentLayout()) }
        .customizationID("search")
      Tab("Home", systemImage: "house", value: TabletTab.page(0)) { homeTab.background(TabletSidebarContentLayout()) }
        .customizationID("home")
      Tab("New", systemImage: "square.grid.2x2", value: TabletTab.page(1)) { newTab.background(TabletSidebarContentLayout()) }
        .customizationID("new")
      Tab("Podcasts", systemImage: "mic", value: TabletTab.page(5)) { podcastsTab.background(TabletSidebarContentLayout()) }
        .customizationID("podcasts")
      TabSection("Library") {
        Tab("Recently Added", systemImage: "clock", value: TabletTab.page(2)) { libraryTab.background(TabletSidebarContentLayout()) }
          .customizationID("library-recent")
        Tab("Artists", systemImage: "music.mic", value: TabletTab.page(10)) { tabletLibraryTab(10).background(TabletSidebarContentLayout()) }
          .customizationID("library-artists")
        Tab("Albums", systemImage: "square.stack", value: TabletTab.page(11)) { tabletLibraryTab(11).background(TabletSidebarContentLayout()) }
          .customizationID("library-albums")
        Tab("Songs", systemImage: "music.note", value: TabletTab.page(12)) { tabletLibraryTab(12).background(TabletSidebarContentLayout()) }
          .customizationID("library-songs")
        Tab("Downloads", systemImage: "arrow.down.circle", value: TabletTab.page(13)) { tabletLibraryTab(13).background(TabletSidebarContentLayout()) }
          .customizationID("library-downloads")
      }.customizationID("library")
      TabSection("Playlists") {
        Tab("All Playlists", systemImage: "square.grid.3x3", value: TabletTab.page(14)) { tabletLibraryTab(14).background(TabletSidebarContentLayout()) }
          .customizationID("all-playlists")
        ForEach(tabletPlaylists) { playlist in
          Tab(value: TabletTab.playlist(playlist.id)) {
            tabletPlaylistTab(playlist).background(TabletSidebarContentLayout())
          } label: {
            Label {
              Text(playlist.isFavorites ? LocalizedStringKey("Favorite Songs") : LocalizedStringKey(playlist.title))
            } icon: {
              if playlist.isFavorites {
                Image(systemName: "star.square.fill")
              } else {
                Artwork(url: playlist.artwork, radius: 3, pixels: 72).frame(width: 28, height: 28)
              }
            }
          }.customizationID("playlist-" + playlist.id)
        }
      }.customizationID("playlists").defaultVisibility(.hidden, for: .tabBar)
    }
    .tabViewStyle(.sidebarAdaptable)
    .defaultAdaptableTabBarPlacement(.sidebar)
    .tabViewCustomization($tabletCustomization)
    .onChange(of: tabletPlaylists.map(\.id)) { _, ids in
      if let selectedTabletPlaylist, !ids.contains(selectedTabletPlaylist) {
        self.selectedTabletPlaylist = nil
        tab = 14
      }
    }
    .tabViewSidebarBottomBar {
      TabletSidebarAccountControl(name: app.accountProfile?.name,
        artwork: app.accountProfile?.thumbnailURL) {
        #if DEBUG
        tracePresentation("sidebar-account-action")
        #endif
        settings = true
      }.frame(height: 54)
        .environment(\.colorScheme, colorScheme)
    }
  }
  private func tabletLibraryTab(_ section: Int) -> some View {
    NavigationStack(path: tabletPath("section-\(section)")) {
      Group {
        switch section {
        case 10: MusicLibraryBrowser(category: .artists)
        case 11: MusicLibraryBrowser(category: .albums)
        case 12: MusicLibraryBrowser(category: .songs)
        case 13: DownloadsView(onAccount: { settings = true })
        default: MusicLibraryBrowser(category: .playlists)
        }
      }.catalogueDestinations(onAccount: { settings = true })
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: section) }
  }
  private func tabletPlaylistTab(_ playlist: LibraryPlaylistEntry) -> some View {
    NavigationStack(path: tabletPath(playlist.id)) {
      LibraryDestinationView(destination: LibraryDestination(.playlist(playlist)), onAccount: { settings = true })
        .catalogueDestinations(onAccount: { settings = true })
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 4) }
  }
  private var homeTab: some View {
    NavigationStack(path: $homePath) {
      legacyMiniPlayer(FeedView(kind: .home, onAccount: {
        #if DEBUG
        tracePresentation("home-account-action")
        #endif
        settings = true
      }, onSignIn: { login = true }))
        .catalogueDestinations()
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 0) }
  }
  private var newTab: some View {
    NavigationStack(path: $newPath) {
      legacyMiniPlayer(FeedView(kind: .explore, onAccount: { settings = true }))
        .catalogueDestinations()
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 1) }
  }
  private var libraryTab: some View {
    NavigationStack(path: $libraryPath) {
      legacyMiniPlayer(MusicLibraryView(onAccount: { settings = true }, onSignIn: { login = true }))
        .catalogueDestinations(onAccount: { settings = true })
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 2) }
  }
  private var podcastsTab: some View {
    NavigationStack(path: $podcastsPath) {
      legacyMiniPlayer(PodcastsView(onAccount: { settings = true }, onSignIn: { login = true }))
        .catalogueDestinations(onAccount: { settings = true })
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 5) }
  }
  private var searchTab: some View {
    NavigationStack(path: $searchPath) {
      legacyMiniPlayer(SearchView(focusRequest: searchFocusRequest,
        onAccount: { settings = true }))
        .catalogueDestinations()
    }.onPreferenceChange(ChromeSchemePreference.self) { updateChromeScheme($0, section: 3) }
  }

  @ViewBuilder private func legacyMiniPlayer<Content: View>(_ content: Content) -> some View {
    if #available(iOS 26.1, *) {
      content
        .toolbarVisibility(playerOpen && displayHasDivision ? .hidden : .automatic, for: .navigationBar, .tabBar)
    } else {
      content.safeAreaInset(edge: .bottom, spacing: 8) {
        if player.current != nil && !keyboardVisible {
          miniPlayerBar(nativeMaterial: false).modifier(TabletMiniPlayerKeyboardVisibility())
            .padding(.horizontal, 16).padding(.bottom, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(
        app.settings.reduceAnimation ? nil : .spring(response: 0.42, dampingFraction: 0.86),
        value: player.current != nil && !keyboardVisible)
    }
  }

  private func miniPlayerBar(nativeMaterial: Bool) -> some View {
    MiniPlayer(
      nativeMaterial: nativeMaterial, onArtworkFrame: { [miniGeometry] in miniGeometry.artwork = $0 },
      hideArtwork: false,
      onLyrics: { playerPanel = .lyrics; openPlayer() },
      onQueue: { playerPanel = .queue; openPlayer() }
    )
    .environment(\.colorScheme, chromeScheme)
    .background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.frame(in: .global), initial: true) { [miniGeometry] _, frame in
          miniGeometry.player = frame
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(
      "miniPlayer"
    ).accessibilityValue(chromeScheme == .dark ? "Dark chrome" : "Light chrome")
    .contentShape(Rectangle())
    .onTapGesture { openPlayer() }
    .simultaneousGesture(
      DragGesture(minimumDistance: 12)
        .updating($miniPlayerDragActive) { _, active, _ in active = true }
        .onChanged { value in
          guard abs(value.translation.height) > abs(value.translation.width) else { return }
          if !playerPulling {
            guard value.translation.height < 0, !playerOpen else { return }
            motionGeneration += 1
            playerPulling = true
            pullStarted = value.time
            playerOpen = true
          }
          playerOffset = min(playerHeight, max(0, playerHeight + value.translation.height))
        }.onEnded { value in
          guard playerPulling else { return }
          let elapsed = max(0.001, value.time.timeIntervalSince(pullStarted))
          let average = value.translation.height / elapsed
          let velocity = abs(average) > abs(value.velocity.height) ? average : value.velocity.height
          let opens = abs(velocity) >= 400 ? velocity < 0 : playerOffset < playerHeight / 2
          settlePlayer(open: opens, velocity: velocity)
        })
  }
}

private struct TabletSidebarContentLayout: UIViewRepresentable {
  func makeUIView(context: Context) -> LayoutProbe {
    let view = LayoutProbe()
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ uiView: LayoutProbe, context: Context) {}

  final class LayoutProbe: UIView {
    override func didMoveToWindow() {
      super.didMoveToWindow()
      guard window != nil else { return }
      Task { @MainActor [weak self] in self?.applyLayout() }
    }

    private func applyLayout() {
      guard window != nil else { return }
      var responder: UIResponder? = self
      while let current = responder {
        if let controller = current as? UIViewController,
          let tabs = (controller as? UITabBarController) ?? controller.tabBarController
        {
          if tabs.sidebar.preferredLayout != .tile {
            tabs.sidebar.preferredLayout = .tile
          }
          return
        }
        responder = current.next
      }
    }
  }
}

private struct TabletSidebarAccountControl: UIViewRepresentable {
  let name: String?
  let artwork: URL?
  let action: () -> Void

  func makeUIView(context: Context) -> AccountControl {
    let control = AccountControl()
    control.addTarget(context.coordinator, action: #selector(Coordinator.activate(_:event:)), for: .touchUpInside)
    return control
  }
  func updateUIView(_ control: AccountControl, context: Context) {
    context.coordinator.action = action
    control.title.text = name ?? String(localized: "Settings")
    context.coordinator.updateArtwork(artwork, control: control)
  }
  func makeCoordinator() -> Coordinator { Coordinator(action: action) }
  static func dismantleUIView(_ control: AccountControl, coordinator: Coordinator) {
    coordinator.imageTask?.cancel()
    control.removeTarget(coordinator, action: #selector(Coordinator.activate(_:event:)), for: .touchUpInside)
  }
  final class Coordinator: NSObject {
    var action: () -> Void
    var imageTask: Task<Void, Never>?
    private var artwork: URL?
    init(action: @escaping () -> Void) { self.action = action }
    @objc func activate(_ sender: AccountControl, event: UIEvent?) {
      #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-search-input-log") {
        let frame = sender.convert(sender.bounds, to: nil)
        let touch = event?.allTouches?.first.map { String(describing: $0.location(in: sender)) } ?? "none"
        let message = "\(Date().timeIntervalSince1970) frame=\(frame) touch=\(touch)\n"
          + Thread.callStackSymbols.joined(separator: "\n") + "\n"
        try? Data(message.utf8).write(to: FileManager.default.temporaryDirectory
          .appendingPathComponent("sidebar-account-action-stack.log"), options: .atomic)
      }
      #endif
      action()
    }
    func updateArtwork(_ url: URL?, control: AccountControl) {
      guard artwork != url else { return }
      artwork = url
      imageTask?.cancel()
      control.icon.image = UIImage(systemName: "person.crop.circle.fill")
      guard let url else { return }
      imageTask = Task { @MainActor [weak control] in
        let image = await ArtworkImageStore.shared.image(for: url, pixels: 72)
        guard !Task.isCancelled, let image else { return }
        control?.icon.image = image
      }
    }
  }
  final class AccountControl: UIButton {
    let icon = UIImageView(image: UIImage(systemName: "person.crop.circle.fill"))
    let title = UILabel()
    override init(frame: CGRect) {
      super.init(frame: frame)
      isAccessibilityElement = true
      accessibilityLabel = String(localized: "Settings")
      accessibilityIdentifier = "tabletAccountSettings"
      accessibilityTraits = .button
      isPointerInteractionEnabled = true
      icon.tintColor = .label
      icon.contentMode = .scaleAspectFit
      icon.layer.cornerRadius = 15
      icon.clipsToBounds = true
      title.font = .systemFont(ofSize: 15, weight: .medium)
      title.textColor = .label
      title.numberOfLines = 1
      let stack = UIStackView(arrangedSubviews: [icon, title])
      stack.spacing = 10
      stack.alignment = .center
      stack.isUserInteractionEnabled = false
      stack.translatesAutoresizingMaskIntoConstraints = false
      addSubview(stack)
      NSLayoutConstraint.activate([
        stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
        stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
        stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        icon.widthAnchor.constraint(equalToConstant: 30),
        icon.heightAnchor.constraint(equalToConstant: 30),
      ])
      setContentHuggingPriority(.required, for: .vertical)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 54) }
    override var isHighlighted: Bool {
      didSet { alpha = isHighlighted ? 0.6 : 1 }
    }
  }
}

private struct TabletMiniPlayerKeyboardVisibility: ViewModifier {
  @State private var keyboardVisible = false
  private var enabled: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  func body(content: Content) -> some View {
    content
      .opacity(enabled && keyboardVisible ? 0 : 1)
      .allowsHitTesting(!enabled || !keyboardVisible)
      .accessibilityHidden(enabled && keyboardVisible)
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
        if enabled { keyboardVisible = true }
      }
      .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
        if enabled { keyboardVisible = false }
      }
  }
}

struct AccountButton: View {
  let action: () -> Void
  var inToolbar = false
  @Environment(AppModel.self) private var app
  @ViewBuilder private var avatar: some View {
    let side: CGFloat = inToolbar ? 28 : 40
    if let url = app.accountProfile?.thumbnailURL {
      AsyncImage(url: url) { phase in
        if let image = phase.image {
          image.resizable().scaledToFill()
        } else {
          Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
        }
      }
      .frame(width: side, height: side).clipShape(Circle())
    } else {
      Image(systemName: "person.crop.circle.fill").font(.system(size: inToolbar ? 24 : 30))
        .foregroundStyle(.secondary)
    }
  }
  private var button: some View {
    Button(action: action) {
      avatar.frame(width: inToolbar ? 32 : 48, height: inToolbar ? 32 : 48)
    }.accessibilityLabel("Settings").accessibilityIdentifier("accountSettings")
  }
  var body: some View {
    if inToolbar {
      button.buttonStyle(.automatic)
    } else if #available(iOS 26.0, *) {
      button.buttonStyle(.glass).buttonBorderShape(.circle)
    } else {
      button.buttonStyle(.plain).background(.thinMaterial, in: Circle())
    }
  }
}

struct PageHeader: View {
  let title: String
  let account: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Spacer()
        AccountButton(action: account)
      }
      Text(title).font(.amber(size: 34, weight: .heavy)).tracking(-0.8)
    }.padding(.horizontal, 16).padding(.top, 8)
  }
}

struct MiniPlayer: View {
  var nativeMaterial = false
  var onArtworkFrame: (CGRect) -> Void = { _ in }
  var hideArtwork = false
  var onLyrics: () -> Void = {}
  var onQueue: () -> Void = {}
  @State private var playlistSong: Song?
  @Environment(PlayerModel.self) var p
  @Environment(AppModel.self) var app
  @Environment(\.colorScheme) private var colorScheme

  private var loading: Bool {
    switch p.loadState {
    case .resolving, .downloading: true
    default: p.isPreparingFullNetworkAudio
    }
  }

  @ViewBuilder var body: some View {
    if UIDevice.current.userInterfaceIdiom == .pad {
      tabletBody
    } else {
      phoneBody
    }
  }

  private var tabletBody: some View {
    HStack(spacing: 10) {
      Button { p.shuffle.toggle() } label: {
        Image(systemName: "shuffle").font(.system(size: 18, weight: .semibold))
          .foregroundStyle(p.shuffle ? app.accentColor : Color.primary.opacity(0.35))
          .frame(width: 28, height: 44)
      }.accessibilityLabel("Shuffle")
      Button(action: p.previous) {
        Image(systemName: "backward.fill").font(.system(size: 23)).frame(width: 30, height: 44)
      }.accessibilityLabel("Previous")
      Button { p.toggle() } label: {
        Image(systemName: p.playWhenReady ? "pause.fill" : "play.fill")
          .font(.system(size: 28)).contentTransition(.symbolEffect(.replace))
          .frame(width: 30, height: 44)
          .animation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3), value: p.playWhenReady)
      }.accessibilityLabel(p.playWhenReady ? "Pause" : "Play").accessibilityIdentifier("miniTransportToggle")
      Button(action: p.next) {
        Image(systemName: "forward.fill").font(.system(size: 23)).frame(width: 30, height: 44)
      }.accessibilityLabel("Next").accessibilityIdentifier("miniNext")
      Button { p.repeatMode = p.repeatMode == 0 ? 2 : p.repeatMode == 2 ? 1 : 0 } label: {
        Image(systemName: p.repeatMode == 1 ? "repeat.1" : "repeat")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(p.repeatMode > 0 ? app.accentColor : Color.primary.opacity(0.35))
          .frame(width: 28, height: 44)
      }.accessibilityLabel("Repeat")
      Artwork(url: p.current?.thumbnailURL, radius: 5, pixels: 120).frame(width: 44, height: 44)
        .background {
          GeometryReader { geometry in
            Color.clear.onChange(of: geometry.frame(in: .global), initial: true) { _, frame in onArtworkFrame(frame) }
          }
        }.opacity(hideArtwork ? 0 : 1).padding(.leading, 6)
      VStack(alignment: .leading, spacing: 2) {
        Text(loading ? String(localized: "Loading…") : p.current?.title ?? "")
          .font(.system(size: 14, weight: .medium)).lineLimit(1)
        Text(p.current?.artist ?? "").font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
      }.frame(maxWidth: .infinity, alignment: .leading)
      if let song = p.current {
        Menu { SongNativeActions(song: song, onPlaylist: { playlistSong = song }, beforeAction: {}) } label: {
          Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).frame(width: 32, height: 44)
        }.tint(.primary).accessibilityLabel("More")
      }
      Button(action: onLyrics) {
        Image(systemName: "quote.bubble").font(.system(size: 22)).frame(width: 32, height: 44)
      }.accessibilityLabel("Lyrics").accessibilityIdentifier("miniLyrics")
      Button(action: onQueue) {
        Image(systemName: "list.bullet").font(.system(size: 23)).frame(width: 32, height: 44)
      }.accessibilityLabel("Up next").accessibilityIdentifier("miniQueue")
    }.buttonStyle(.plain).foregroundStyle(.primary)
      .padding(.horizontal, 18).padding(.vertical, 8).frame(maxWidth: 690)
      .sheet(item: $playlistSong) { song in NavigationStack { AddToPlaylistView(song: song) } }
  }

  private var phoneBody: some View {
    HStack(spacing: 0) {
      Artwork(url: p.current?.thumbnailURL, radius: 5).frame(width: 30, height: 30)
        .background {
          GeometryReader { geometry in
            Color.clear.onChange(of: geometry.frame(in: .global), initial: true) { _, frame in
              onArtworkFrame(frame)
            }
          }
        }
        .overlay {
          RoundedRectangle(cornerRadius: 5).strokeBorder(
            (colorScheme == .dark ? Color.white : Color.black).opacity(0.15), lineWidth: 1)
        }
        .opacity(hideArtwork ? 0 : 1)
        .padding(.trailing, 10)
      VStack(alignment: .leading, spacing: 0) {
        Group {
          if loading { Text("Loading…") }
          else { Text(p.current?.title ?? "") }
        }.font(.system(size: 16, weight: .semibold))
          .tracking(-0.2).lineLimit(1)
        HStack(spacing: 4) {
          if p.current?.isExplicit == true { ExplicitBadge() }
          Text(p.current?.artist ?? "").font(.system(size: 13))
            .foregroundStyle(.secondary).lineLimit(1)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      Button {
        if loading && p.playWhenReady { p.pause() }
        else { p.toggle() }
      } label: {
        Image(systemName: p.playWhenReady ? "pause.fill" : "play.fill")
          .font(.system(size: 23)).frame(width: 40, height: 40).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("miniTransportToggle")
        .accessibilityLabel(p.playWhenReady ? "Pause" : "Play")
      Button(action: p.next) {
        Image("PlayerNext").resizable().frame(width: 25, height: 25).scaleEffect(x: 1, y: 0.85)
          .frame(width: 40, height: 40).contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.leading, 8)
        .accessibilityIdentifier("miniNext").accessibilityLabel("Next")
    }.foregroundStyle(.primary).padding(.horizontal, 12).padding(.vertical, 4)
      .background {
        if !nativeMaterial {
          if app.settings.reduceBlur {
            Capsule().fill(Color(.systemBackground))
          } else {
            Capsule().fill(.thinMaterial)
          }
        }
      }
      .overlay {
        if !nativeMaterial { Capsule().stroke(.white.opacity(0.10), lineWidth: 0.5) }
      }
      .contentShape(Capsule())
      .simultaneousGesture(
        DragGesture(minimumDistance: 12).onEnded { value in
          guard abs(value.translation.width) >= 72,
            abs(value.translation.width) > abs(value.translation.height)
          else { return }
          if value.translation.width < 0 { p.next() } else { p.previous() }
        })
  }
}

struct Artwork: View {
  let url: URL?
  var radius: CGFloat = 16
  var contentMode: ContentMode = .fill
  var pixels: Int? = nil
  var showPlaceholderIcon = true
  var placeholderAsset: String? = nil
  @Environment(\.displayScale) private var displayScale
  @State private var loadedImage: UIImage?
  @State private var loadedSource: URL?
  @State private var releaseTask: Task<Void, Never>?
  var body: some View {
    GeometryReader { geometry in
      let drawnPixels = max(geometry.size.width, geometry.size.height) * displayScale
      let rung = pixels ?? (drawnPixels <= 160 ? 160 : drawnPixels <= 480 ? 480 : drawnPixels <= 720 ? 720 : 1200)
      let image = url.flatMap { source in
        loadedSource == source ? loadedImage : ArtworkImageStore.shared.cached(for: source, pixels: rung)
      }
      Group {
        if let image {
          Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
        } else {
          ZStack {
            Color(.secondarySystemBackground)
            if showPlaceholderIcon {
              if let placeholderAsset {
                Image(placeholderAsset).resizable().frame(width: 36, height: 36).foregroundStyle(.secondary)
              } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
              }
            }
          }
        }
      }.frame(width: geometry.size.width, height: geometry.size.height)
        .background(Color(.secondarySystemBackground)).clipped()
        .task(id: url?.artworkAt(rung)) {
          guard let source = url else { loadedSource = nil; loadedImage = nil; return }
          let image = await ArtworkImageStore.shared.image(for: source, pixels: rung)
          guard !Task.isCancelled else { return }
          var transaction = Transaction()
          transaction.disablesAnimations = true
          withTransaction(transaction) {
            loadedImage = image
            loadedSource = source
          }
        }
    }.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
      .onAppear { releaseTask?.cancel(); releaseTask = nil }
      .onDisappear {
        releaseTask?.cancel()
        releaseTask = Task { @MainActor in
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          loadedImage = nil
          loadedSource = nil
          releaseTask = nil
        }
      }
  }
}

private struct NativeStatusBarScheme: ViewModifier {
  let scheme: ColorScheme
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 27.0, *) {
      content.toolbarColorScheme(scheme, for: .statusBar)
    } else {
      content.toolbarColorScheme(scheme, for: .navigationBar)
    }
  }
}

private struct PlayerPresentationSurface: ViewModifier, @MainActor Animatable {
  var offset: CGFloat
  let travel: CGFloat
  let source: CGRect
  let insets: EdgeInsets
  var animatableData: CGFloat {
    get { offset }
    set { offset = newValue }
  }
  func body(content: Content) -> some View {
    let closed = min(1, max(0, offset / max(1, travel)))
    content
      .padding(.top, insets.top).padding(.bottom, insets.bottom)
      .background(.ultraThinMaterial)
      .clipShape(PlayerPresentationOutline(closed: closed, source: source))
      .offset(y: -insets.top + (source.minY + insets.top) * closed)
      .opacity(min(1, max(0, (1 - closed) / 0.12)))
  }
}

private struct PlayerPresentationOutline: Shape {
  var closed: CGFloat
  let source: CGRect
  var animatableData: CGFloat {
    get { closed }
    set { closed = newValue }
  }
  func path(in rect: CGRect) -> Path {
    let open = 1 - closed
    let frame = CGRect(x: source.minX * closed, y: 0,
      width: rect.width * open + source.width * closed,
      height: rect.height * open + source.height * closed)
    let revealedCorner = min(1, max(0, closed / 0.035))
    let radius = (50 * open + source.height / 2 * closed) * revealedCorner
    return RoundedRectangle(cornerRadius: radius,
      style: .continuous).path(in: frame)
  }
}

struct PlayerDockChrome: @MainActor AnimatableModifier {
  var offset: CGFloat
  let travel: CGFloat
  var floor: Double = 1 / 255
  var animatableData: CGFloat {
    get { offset }
    set { offset = newValue }
  }
  func body(content: Content) -> some View {
    let open = min(1, max(0, 1 - offset / max(1, travel)))
    content.opacity(max(floor, Double((open - 0.15) / 0.85)))
  }
}

struct PlayerDockSleeve<Content: View>: View, @MainActor Animatable {
  var offset: CGFloat
  let travel: CGFloat
  let presentationTravel: CGFloat
  var restFrame: CGRect
  let dockFrame: CGRect
  let boxOrigin: CGPoint
  var corner: CGFloat
  @ViewBuilder let content: (CGSize, CGFloat, CGFloat) -> Content
  typealias Pair = AnimatablePair<CGFloat, CGFloat>
  var animatableData: AnimatablePair<Pair, AnimatablePair<Pair, Pair>> {
    get {
      .init(
        .init(offset, corner),
        .init(.init(restFrame.minX, restFrame.minY), .init(restFrame.width, restFrame.height)))
    }
    set {
      offset = newValue.first.first
      corner = newValue.first.second
      restFrame = CGRect(
        x: newValue.second.first.first, y: newValue.second.first.second,
        width: newValue.second.second.first, height: newValue.second.second.second)
    }
  }
  var body: some View {
    let open = dockFrame.isEmpty ? 1 : min(1, max(0, 1 - offset / max(1, travel)))
    let frame = CGRect(
      x: dockFrame.minX + (restFrame.minX - dockFrame.minX) * open,
      y: dockFrame.minY + (restFrame.minY - dockFrame.minY) * open,
      width: dockFrame.width + (restFrame.width - dockFrame.width) * open,
      height: dockFrame.height + (restFrame.height - dockFrame.height) * open)
    content(frame.size, 5 + (corner - 5) * open, open)
      .frame(width: 0, height: 0, alignment: .topLeading)
      .offset(x: frame.minX - boxOrigin.x,
        y: frame.minY - boxOrigin.y - presentationTravel * (1 - open))
  }
}


private struct ActionBrowseSheet: ViewModifier {
  @Environment(AppModel.self) private var app
  var enabled = true
  func body(content: Content) -> some View {
    content.sheet(
      isPresented: Binding(
        get: { enabled && app.actionBrowseID != nil },
        set: { if !$0 { app.actionBrowseID = nil } })
    ) {
      if let id = app.actionBrowseID { NavigationStack { DetailView(id: id).catalogueDestinations() } }
    }
  }
}
