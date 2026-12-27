import SwiftUI
import UIKit
#if DEBUG
import AVFoundation
#endif

@main
struct AmberApp: App {
  @Environment(\.scenePhase) private var scenePhase
  @State private var app: AppModel = makeAppModel()

  init() {
    CrashDiagnostics.shared.start()
    UserDefaults.standard.set(false, forKey: "show_music_videos")
    PerformanceTuner.shared.applyStored()
    NewReleaseNotifier.registerBackgroundTask()
  }
  #if DEBUG
    private static var didPrepareTestPreferences = false
  #endif

  private static func makeAppModel() -> AppModel {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-isolated-settings") {
        return AppModel(stateURL: FileManager.default.temporaryDirectory
          .appendingPathComponent("settings-audit-\(UUID().uuidString).json"),
          scrobblePreferences: nil, sessionIsSignedIn: { false })
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-replay-2026") {
        return AppModel(stateURL: FileManager.default.temporaryDirectory
          .appendingPathComponent("replay-audit-\(UUID().uuidString).json"),
          scrobblePreferences: nil, sessionIsSignedIn: { false })
      }
      if !didPrepareTestPreferences {
        didPrepareTestPreferences = true
        if ProcessInfo.processInfo.arguments.contains("--ui-test-reset-home-update") {
          UserDefaults.standard.removeObject(forKey: "home_update_dismissed_version")
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-reset-home-support") {
          UserDefaults.standard.removeObject(forKey: "home_support_dismissed")
        }
      }
      if LiveContainerPlaybackStress.enabled {
        let log = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("backend-stderr.log")
        let descriptor = open(log.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        if descriptor >= 0 { dup2(descriptor, STDERR_FILENO); close(descriptor) }
      }
      if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-test-performance-library-file=") }) {
        let model = AppModel(stateURL: FileManager.default.temporaryDirectory
          .appendingPathComponent("performance-ui-\(UUID().uuidString).json"), scrobblePreferences: nil,
          homeRequest: { HomeFeedPage(shelves: []) }, homeSupplementRequest: { _ in [] },
          sessionIsSignedIn: { false })
        if let data = try? Data(contentsOf: URL(fileURLWithPath: String(argument.dropFirst("--ui-test-performance-library-file=".count)))),
          let archive = try? LibraryTransferArchive.decode(data) {
          try? model.importLibrary(LibraryImportPlan(archive: archive, matches: []))
        }
        return model
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-music-library") {
        let downloadFixture = ProcessInfo.processInfo.arguments.contains("--ui-test-download-progress")
        let model = AppModel(
          stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(
            "music-library-ui-\(UUID().uuidString).json"),
          scrobblePreferences: nil,
          downloadAudio: { song, progress in
            guard downloadFixture else { throw URLError(.notConnectedToInternet) }
            for step in 0..<20 {
              try Task.checkCancellation()
              progress(Double(step) / 20)
              try await Task.sleep(for: .milliseconds(500))
            }
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            try Data([0, 1, 2, 3]).write(to: output)
            progress(1)
            return output
          }, sessionIsSignedIn: { false })
        for index in 0..<4 {
          let tracks = (0..<3).map { track in
            Song(videoId: "library-audit-\(index)-\(track)", title: "Track \(track + 1)",
              artist: index == 3 ? "Second Artist" : "Reference Artist",
              albumName: "Release \(index + 1)", albumBrowseId: "library-release-\(index)", isExplicit: track == 1)
          }
          model.musicLibrary.add(
            DetailPage(browseId: "library-release-\(index)", title: "Release \(index + 1)",
              subtitle: tracks[0].artist, kind: .album, songs: tracks, sections: []),
            songs: tracks, at: Date(timeIntervalSince1970: Double(index)))
        }
        let favorite = model.musicLibrary.songs[0].song
        model.musicLibrary.setFavorite(true, song: favorite)
        model.createPlaylist(named: "Reference Playlist", adding: favorite)
        if ProcessInfo.processInfo.arguments.contains("--ui-test-pinned-albums") {
          for album in model.musicLibrary.albums { model.musicLibrary.setAlbumPinned(true, id: album.id) }
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-pinned-playlists"),
          let playlist = model.playlists.first {
          model.settings.pinnedPlaylists = [LibraryPlaylistEntry.localID(playlist.id)]
        }
        return model
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-account-playlists")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-account-management")
      {
        let operations = AccountPlaylistOperations(
          list: {
            [
              AccountPlaylist(
                id: "reference", title: "Reference account playlist", subtitle: "Reference",
                thumbnailURL: nil),
              AccountPlaylist(
                id: "readonly", title: "Read only playlist", subtitle: "Reference",
                thumbnailURL: nil),
            ]
          },
          create: { _, _ in
            try await Task.sleep(for: .milliseconds(200))
            return "created-reference"
          },
          add: { _, id in
            try await Task.sleep(for: .milliseconds(200))
            if id == "readonly" {
              throw NetworkError.unplayable("YouTube Music refused the edit (STATUS_FAILED).")
            }
          },
          ownership: { $0 == "VLreference" }, rename: { _, _ in }, delete: { _ in })
        let model = AppModel(
          stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(
            "account-ui-\(UUID().uuidString).json"),
          scrobblePreferences: nil,
          homeRequest: {
            HomeFeedPage(shelves: [
              HomeShelf(
                title: "Reference tracks",
                items: ProcessInfo.processInfo.arguments.contains("--ui-test-account-management")
                  ? [
                    ShelfItem(
                      id: "owned-playlist", title: "Reference account playlist",
                      subtitle: "Playlist · Reference", browseId: "VLreference")
                  ]
                  : [
                    ShelfItem(
                      id: "account-fixture", title: "Account fixture song",
                      subtitle: "Reference artist", videoId: "account-fixture-song")
                  ])
            ])
          },
          homeSupplementRequest: { _ in [] },
          accountRequest: {
            YouTubeAccount(name: "Reference account", email: "@reference", thumbnailURL: nil)
          },
          accountPlaylistOperations: operations,
          sessionIsSignedIn: { true })
        if ProcessInfo.processInfo.arguments.contains("--ui-test-account-management") {
          model.playlistOwnership["VLreference"] = true
        }
        return model
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-browse-menu")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-search-browse-menu")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-pin-playlist")
      {
        return AppModel(
          stateURL: FileManager.default.temporaryDirectory.appendingPathComponent(
            "browse-menu-\(UUID().uuidString).json"),
          scrobblePreferences: nil,
          homeRequest: {
            HomeFeedPage(
              shelves: [
                HomeShelf(
                  title: "Reference releases",
                  items: ProcessInfo.processInfo.arguments.contains("--ui-test-pin-playlist")
                    ? [
                      ShelfItem(
                        id: "audit-playlist", title: "Reference playlist",
                        subtitle: "Playlist · Reference", browseId: "VLaudit-playlist")
                    ]
                    : [
                      ShelfItem(
                        id: "audit-release", title: "Hurry Up Tomorrow",
                        subtitle: "Album · The Weeknd", videoId: "wnTz65qqxI0",
                        browseId: "MPREb_YWjvGjCFaW6"),
                      ShelfItem(
                        id: "audit-song", title: "Blinding Lights", subtitle: "The Weeknd",
                        videoId: "fHI8X4OXluQ"),
                    ])
              ], continuation: nil)
          }, homeSupplementRequest: { _ in [] },
          searchRequest: { _, _ in
            SearchPage(rows: [
              .browse(
                BrowseItem(
                  browseId: "MPREb_YWjvGjCFaW6", title: "Hurry Up Tomorrow",
                  subtitle: "Album · The Weeknd", kind: .album))
            ])
          })
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-catalogue-loading") {
        let fixture = CatalogueLoadingFixture()
        return AppModel(
          stateURL: FileManager.default.temporaryDirectory.appendingPathComponent("catalogue-loading-\(UUID().uuidString).json"),
          scrobblePreferences: nil,
          homeRequest: {
            let items = [
              ShelfItem(id: "artist", title: "Reference artist", subtitle: "Artist", browseId: "UC-loading"),
              ShelfItem(id: "retry", title: "Retry artist", subtitle: "Artist", browseId: "UC-retry"),
              ShelfItem(id: "album", title: "Reference album", subtitle: "Album", browseId: "MPRE-loading"),
              ShelfItem(id: "playlist", title: "Reference playlist", subtitle: "Playlist", browseId: "VL-loading")
            ]
            return HomeFeedPage(shelves: items.map { HomeShelf(title: $0.title, items: [$0]) })
          }, homeSupplementRequest: { _ in [] },
          detailRequest: { try await fixture.detail($0) }, sessionIsSignedIn: { false })
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-selection-freeze") {
        let songs = [
          Song(videoId: "Ryg4YV4LmtY", title: "Boyfriend", artist: "Dove Cameron", durationText: "2:33",
            albumName: "Boyfriend - Single", videoThumbnail: false, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
          Song(videoId: "hpTidiFWepc", title: "DEHORS DANS LA NIGHT", artist: "Laylow", durationText: "4:17",
            albumName: "TRINITY", videoThumbnail: false, isExplicit: true, musicVideoType: "MUSIC_VIDEO_TYPE_ATV"),
          Song(videoId: "wU26xVT_vBU", title: "One More Time", artist: "Daft Punk", durationText: "5:20",
            albumName: "Discovery", videoThumbnail: false, isExplicit: false, musicVideoType: "MUSIC_VIDEO_TYPE_ATV")]
        return AppModel(stateURL: FileManager.default.temporaryDirectory.appendingPathComponent("selection-freeze-" + UUID().uuidString + ".json"),
          scrobblePreferences: nil, homeRequest: { HomeFeedPage(shelves: []) }, homeSupplementRequest: { _ in [] },
          searchRequest: { _, _ in SearchPage(rows: songs.map(SearchResult.song)) }, sessionIsSignedIn: { false })
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-search-transition") {
        let echoesQuery = ProcessInfo.processInfo.arguments.contains("--ui-test-search-echo-query")
        let slowAlbum = ProcessInfo.processInfo.arguments.contains("--ui-test-slow-search-album")
        let albumID = ProcessInfo.processInfo.arguments.contains("--ui-test-search-zoom")
          ? "MPRE-reference-release" : "reference-release"
        return AppModel(
          stateURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("search-transition-ui-\(UUID().uuidString).json"),
          scrobblePreferences: nil,
          homeRequest: { HomeFeedPage(shelves: []) }, homeSupplementRequest: { _ in [] },
          searchRequest: { query, filter in
            try await Task.sleep(for: .milliseconds(2500))
            if query == "Offline" { throw URLError(.notConnectedToInternet) }
            if query == "No match" { return SearchPage(rows: []) }
            if filter == .albums {
              return SearchPage(rows: [.browse(BrowseItem(browseId: albumID,
                title: "Reference album", subtitle: "Album · Reference artist · 2026", kind: .album))])
            }
            if filter == .artists {
              return SearchPage(rows: [.browse(BrowseItem(browseId: "UC-reference-artist",
                title: "Reference artist", subtitle: "Artist", kind: .artist))])
            }
            return SearchPage(rows: [.song(Song(videoId: "search-transition-track",
              title: echoesQuery ? query : "Reference song", artist: "Reference artist"))])
          }, suggestionsRequest: { _ in [] }, detailRequest: { id in
            if id == albumID {
              if slowAlbum { try await Task.sleep(for: .seconds(15)) }
              return DetailPage(browseId: id, title: "Reference album", subtitle: "Reference artist",
                kind: .album, songs: [Song(videoId: "search-transition-track", title: "Reference song",
                  artist: "Reference artist")], sections: [])
            }
            if id == "UC-reference-artist" {
              return DetailPage(browseId: id, title: "Reference artist", subtitle: "", kind: .artist,
                songs: [], sections: [])
            }
            return try await MusicRepository.shared.detail(id)
          }, sessionIsSignedIn: { false })
      }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-local-library")
        || ProcessInfo.processInfo.arguments.contains("--ui-test-download-library")
      {
        return AppModel(
          stateURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("local-library-ui-\(UUID().uuidString).json"),
          scrobblePreferences: nil, sessionIsSignedIn: { false })
      }
    #endif
    return AppModel()
  }
  @State private var player = makePlayerModel()
  @State private var liveActivities = LiveActivityController()

  private static func makePlayerModel() -> PlayerModel {
    #if DEBUG
      if LiveContainerPlaybackStress.enabled {
        LiveContainerPlaybackStress.journal.record("before-player-init")
        let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, soundPreferences: nil)
        player.volume = 0
        LiveContainerPlaybackStress.journal.record("after-player-init")
        return player
      }
      if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--ui-test-") }) {
        let haptics = ProcessInfo.processInfo.arguments.contains("--ui-test-haptics-supported")
          ? MusicHapticsController(preferences: nil, supported: true) : nil
        let suite = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--ui-test-sound-preferences=") }
          .map { String($0.dropFirst("--ui-test-sound-preferences=".count)) }
        let sound = suite.flatMap(UserDefaults.init(suiteName:))
        if let suite, ProcessInfo.processInfo.arguments.contains("--ui-test-reset-sound-preferences") {
          sound?.removePersistentDomain(forName: suite)
        }
        let checkpointSuite = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--ui-test-playback-checkpoint=") }
          .map { String($0.dropFirst("--ui-test-playback-checkpoint=".count)) }
        let checkpointPreferences = checkpointSuite.flatMap(UserDefaults.init(suiteName:))
        let player = PlayerModel(scrobblePreferences: nil, hapticsPreferences: nil, hapticsController: haptics,
          soundPreferences: sound, playbackPreferences: checkpointPreferences, preferredSong: { song in
            if ProcessInfo.processInfo.arguments.contains("--ui-test-background-preparation")
              || ProcessInfo.processInfo.arguments.contains("--ui-test-delayed-reference-audio") {
              try await Task.sleep(for: .seconds(12))
            }
            return try await MusicRepository.shared.preferredPlaybackSong(song)
          })
        if checkpointPreferences != nil, ProcessInfo.processInfo.arguments.contains("--ui-test-save-playback-checkpoint") {
          player.queue = [Song(videoId: "checkpoint-fixture", title: "Checkpoint Track", artist: "Test", durationText: "3:13")]
          player.index = 0
          player.duration = 193
          player.seek(42)
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-muted") { player.volume = 0 }
        return player
      }
    #endif
    return PlayerModel(playbackPreferences: .standard)
  }
  private var displayScheme: ColorScheme? {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-light") { return .light }
      if ProcessInfo.processInfo.arguments.contains("--ui-test-dark") { return .dark }
    #endif
    return app.settings.theme == .system ? nil : app.settings.theme == .light ? .light : .dark
  }
  var body: some Scene {
    WindowGroup {
      RootView().environment(app).environment(player)
        .font(.amber(size: 16))
        .background(InterfaceStyle(scheme: displayScheme).frame(width: 0, height: 0))
        .tint(app.accentColor)
        .task { await liveActivities.run(app: app, player: player) }
        .task { PlayerBridge.shared.attach(player: player) }
        .task { ListenTogether.shared.attach(player: player) }
        .task { await WidgetPublisher.shared.run(player: player) }
        .task {
          #if DEBUG
            if LiveContainerPlaybackStress.enabled {
              await LiveContainerPlaybackStress.run(player, app: app)
            }
          #endif
        }
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      app.setAccountSyncActive(phase != .background)
      player.setAppInBackground(phase == .background)
      if phase == .background, AmberPrefs.stopWhenBackgrounded() { player.pause() }
      CrashDiagnostics.shared.setForeground(phase == .active)
      if phase == .inactive { player.savePlaybackCheckpoint() }
      if phase == .active { Task { await NewReleaseNotifier.shared.checkIfDue() } }
      player.musicHaptics.setForeground(phase == .active)
    }
  }
}

#if DEBUG
@MainActor private enum LiveContainerPlaybackStress {
  static var enabled: Bool { Bundle.main.bundleIdentifier == "app.amber.Amber.lcstress" }
  static let journal = PlaybackStressJournal()
  private static var started = false

  static func run(_ player: PlayerModel, app: AppModel) async {
    guard !started else { return }
    started = true
    journal.record("start bundle=\(Bundle.main.bundleIdentifier ?? "")")
    let heartbeat = Task { @MainActor in
      while !Task.isCancelled {
        journal.beat()
        try? await Task.sleep(for: .milliseconds(10))
      }
    }
    defer { heartbeat.cancel(); player.stop(); journal.finish() }
    do {
      let targetsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("diagnostic-targets.json")
      if FileManager.default.fileExists(atPath: targetsURL.path) {
        let targets = try JSONDecoder().decode([Song].self, from: Data(contentsOf: targetsURL))
        for song in targets {
          journal.record("target-start id=\(song.id) title=\(song.title)")
          do {
            let selected = try await MusicRepository.shared.preferredPlaybackSong(song)
            journal.record("target-edition original=\(song.id) selected=\(selected.id) title=\(selected.title)")
            let stream = try await MusicRepository.shared.stream(selected.id)
            journal.record("target-stream id=\(selected.id) mime=\(stream.mime ?? "") bytes=\(stream.contentLength ?? 0)")
          } catch { journal.record("target-stream-error id=\(song.id) error=\(error)") }
          if song.title != "Dynasty" && song.title != "Blinding Lights" {
            do {
              let output = try await NetworkAudioDownloader.downloadRecording(song, progress: { _ in })
              let audio = try AVAudioFile(forReading: output)
              journal.record("target-download-success id=\(song.id) seconds=\(Double(audio.length) / audio.processingFormat.sampleRate)")
              try? FileManager.default.removeItem(at: output)
            } catch { journal.record("target-download-error id=\(song.id) error=\(error)") }
          }
          if song.title == "Dynasty" || song.title == "Blinding Lights" {
            do {
              try await LyricsRepository.shared.downloadAllSources(for: song)
              let saved = await OfflineLyricsStore.shared.load(song)
              for source in saved.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                let rows = try await LyricsRepository.shared.lyrics(for: song, sources: [source])
                journal.record("target-lyrics id=\(song.id) source=\(source.rawValue) saved=\(saved[source]?.count ?? 0) read=\(rows.count) wordLines=\(rows.filter { !$0.words.isEmpty }.count)")
              }
              let folder = await OfflineLyricsStore.shared.root
              let bytes = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
                .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
              journal.record("target-lyrics-complete id=\(song.id) sources=\(saved.count) totalStoreBytes=\(bytes)")
            } catch { journal.record("target-lyrics-error id=\(song.id) error=\(error)") }
          }
        }
        journal.record("target-audit-complete")
        return
      }
      let importURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("library-stress-import.json")
      if FileManager.default.fileExists(atPath: importURL.path) {
        let data = try await Task.detached { try Data(contentsOf: importURL) }.value
        let plan = try await LibraryImportPlan.prepare(data)
        try await app.importLibraryInBackground(plan)
        journal.record("bulk-import songs=\(app.musicLibrary.songs.count) playlists=\(app.playlists.count)")
        app.libraryDownload.start(app: app, useSystemTask: false)
        var reported = Set<String>()
        while app.libraryDownload.active {
          let space = try FileManager.default.attributesOfFileSystem(forPath: importURL.deletingLastPathComponent().path)
          if (space[.systemFreeSize] as? NSNumber)?.int64Value ?? 0 < 1_000_000_000 {
            app.libraryDownload.cancel(); journal.record("bulk-stopped low-device-storage"); return
          }
          for failure in app.libraryDownload.failures where reported.insert(failure.id).inserted {
            journal.record("bulk-failure id=\(failure.id) title=\(failure.song.title) artist=\(failure.song.artist) error=\(failure.message)")
          }
          journal.record("bulk-progress total=\(app.libraryDownload.total) completed=\(app.libraryDownload.completed) failed=\(app.libraryDownload.failed) percent=\(app.libraryDownload.percentage)")
          try await Task.sleep(for: .seconds(5))
        }
        for failure in app.libraryDownload.failures where reported.insert(failure.id).inserted {
          journal.record("bulk-failure id=\(failure.id) title=\(failure.song.title) artist=\(failure.song.artist) error=\(failure.message)")
        }
        let records = app.downloads
        let checked = await Task.detached {
          records.map { record -> String in
            do {
              let file = try AVAudioFile(forReading: record.fileURL)
              return "bulk-file id=\(record.id) decodedSeconds=\(Double(file.length) / file.processingFormat.sampleRate)"
            } catch { return "bulk-file-unreadable id=\(record.id) error=\(error)" }
          }
        }.value
        for line in checked { journal.record(line) }
        journal.record("bulk-finished completed=\(app.libraryDownload.completed) failed=\(app.libraryDownload.failed)")
        return
      }
      let seeds = try await Task.detached(priority: .userInitiated) {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        var values: [Song] = []
        for index in 0..<4 {
          let url = directory.appendingPathComponent("stress-\(index).caf")
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
          buffer.frameLength = buffer.frameCapacity
          for frame in 0..<44100 {
            let sample = Float(0.02 * sin(2 * .pi * Double(220 + index * 110) * Double(frame) / 44100))
            for channel in 0..<2 { buffer.floatChannelData![channel][frame] = sample }
          }
          do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            for _ in 0..<8 { try file.write(from: buffer) }
          }
          values.append(Song(videoId: "lc-stress-\(index)", title: "Stress \(index)", artist: "Diagnostic",
            durationText: "0:08", localFile: url.lastPathComponent))
        }
        return values
      }.value
      let downloaded = Song(videoId: "offline-lc-audit", title: "Saved file audit", artist: "Diagnostic",
        durationText: "0:08", musicVideoType: "MUSIC_VIDEO_TYPE_OMV")
      let saved = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(seeds[0].localFile!)
      player.downloadedFile = { $0 == downloaded.id ? saved : nil }
      player.play(downloaded, context: [downloaded])
      try await Task.sleep(for: .milliseconds(300))
      journal.record("offline-saved-file state=\(player.loadState) engine=\(player.isPlaybackEngineActive)")
      player.downloadedFile = nil
      let songs = (0..<512).map { index in
        let seed = seeds[index % seeds.count]
        return Song(videoId: "lc-stress-\(index)", title: "Stress \(index)", artist: seed.artist,
          durationText: seed.durationText, localFile: seed.localFile)
      }
      for step in 0..<1_200 {
        journal.record("before-local-operation=\(step) kind=\(step % 12)")
        switch step % 12 {
        case 0, 1, 9: player.play(songs[(step * 73) % songs.count], context: songs)
        case 2: player.next()
        case 3: player.previous()
        case 4: player.pause()
        case 5: player.resume()
        case 6: player.seek(Double(step % 7))
        case 7:
          player.pitch = step % 3 - 1
          player.speed = step % 2 == 0 ? 1 : 1.25
          player.effects = step % 24 == 7 ? ["echo", "reverb", "eightd"] : []
        case 8: player.setAppInBackground(true)
        case 10: player.setAppInBackground(false)
        default: player.simulateEngineConfigurationChangeForAudit()
        }
        journal.record("after-local-operation=\(step) state=\(player.loadState)")
        try await Task.sleep(for: .milliseconds([2, 8, 25, 45][step % 4]))
      }
      player.setAppInBackground(false)
      player.resetSound()
      player.play(seeds[0], context: seeds)
      try await Task.sleep(for: .milliseconds(500))
      journal.record("local-finish state=\(player.loadState) engine=\(player.isPlaybackEngineActive)")
      for step in 0..<80 {
        player.play(songs[step % songs.count], context: songs)
        try await Task.sleep(for: .milliseconds(35))
        player.seek(max(0, player.duration - 0.025))
        try await Task.sleep(for: .milliseconds(step % 2 == 0 ? 10 : 40))
        if step % 3 == 0 { player.next() }
        else if step % 3 == 1 { player.pause(); player.resume() }
        else { player.previous() }
      }
      journal.record("completion-races-finish actions=80 state=\(player.loadState)")
      let repository = MusicRepository.shared
      var networkSongs: [Song] = []
      for query in ["Boyfriend Dove Cameron", "Blinding Lights The Weeknd", "Cry For Me The Weeknd", "Sao Paulo The Weeknd"] {
        journal.record("before-search query=\(query)")
        do {
          if let song = try await repository.search(query, filter: .songs).compactMap(\.track).first {
            networkSongs.append(song)
            player.play(song, context: networkSongs)
            for _ in 0..<40 {
              if player.loadState == .ready { break }
              try await Task.sleep(for: .milliseconds(250))
            }
            journal.record("network-first id=\(song.id) state=\(player.loadState) engine=\(player.isPlaybackEngineActive)")
          }
        } catch { journal.record("search-failed query=\(query) error=\(error)") }
      }
      if !networkSongs.isEmpty {
        for step in 0..<160 {
          journal.record("before-network-operation=\(step)")
          player.play(networkSongs[(step * 3) % networkSongs.count], context: networkSongs)
          if step % 3 == 0 { player.pause(); player.resume() }
          if step % 7 == 0 { player.setAppInBackground(true) }
          if step % 7 == 1 { player.setAppInBackground(false) }
          if step % 11 == 0 { player.pitch = 1 } else if step % 11 == 1 { player.pitch = 0 }
          journal.record("after-network-operation=\(step) state=\(player.loadState)")
          try await Task.sleep(for: .milliseconds([10, 90, 300, 650][step % 4]))
        }
      }
      player.setAppInBackground(false)
      for (query, filter) in [("Pop Motivation", SearchFilter.playlists), ("Wide Open Country", .playlists), ("The Lightfoot Sessions", .albums)] {
        journal.record("before-collection-search query=\(query)")
        do {
          let rows = try await repository.search(query, filter: filter)
          let item = rows.compactMap { row -> BrowseItem? in
            if case .browse(let item) = row { return item }; return nil
          }.first
          guard let item else { journal.record("collection-not-found query=\(query)"); continue }
          let page = try await repository.detail(item.browseId)
          journal.record("before-collection-play query=\(query) firstPage=\(page.songs.count) continued=\(page.continuation != nil)")
          player.playCollection(page)
          try await Task.sleep(for: .milliseconds(20))
          player.next(); player.pause(); player.resume()
          try await Task.sleep(for: .seconds(3))
          journal.record("collection-after query=\(query) state=\(player.loadState) engine=\(player.isPlaybackEngineActive)")
          let state = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
          let app = AppModel(stateURL: state, scrobblePreferences: nil, sessionIsSignedIn: { false })
          let target = CollectionActionTarget(id: page.browseId, title: page.title, subtitle: "", songs: [], page: page)
          try await player.playCollection(target, app: app)
          try await Task.sleep(for: .seconds(3))
          journal.record("card-menu-after query=\(query) state=\(player.loadState) engine=\(player.isPlaybackEngineActive)")
          try? FileManager.default.removeItem(at: state)
        } catch { journal.record("collection-error query=\(query) error=\(error)") }
      }
      journal.record("completed localOperations=1200 networkOperations=160")
    } catch { journal.record("harness-error \(error)") }
  }
}

private final class PlaybackStressJournal: @unchecked Sendable {
  private let lock = NSLock()
  private let handle: FileHandle?
  private var lastBeat = Date.timeIntervalSinceReferenceDate
  private var lastWarning = 0.0
  private var timer: DispatchSourceTimer?
  init() {
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let url = directory.appendingPathComponent("playback-stress.log")
    FileManager.default.createFile(atPath: url.path, contents: nil)
    handle = try? FileHandle(forWritingTo: url)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Amber.stress-watchdog"))
    self.timer = timer
    timer.schedule(deadline: .now() + 1, repeating: .milliseconds(100))
    timer.setEventHandler { [weak self] in self?.checkHeartbeat() }
    timer.resume()
  }
  func record(_ value: String) {
    lock.lock(); defer { lock.unlock() }
    let text = "\(Date.timeIntervalSinceReferenceDate) \(value)\n"
    try? handle?.write(contentsOf: Data(text.utf8))
  }
  func beat() { lock.lock(); lastBeat = Date.timeIntervalSinceReferenceDate; lock.unlock() }
  private func checkHeartbeat() {
    lock.lock()
    let now = Date.timeIntervalSinceReferenceDate
    let gap = now - lastBeat
    let warns = gap > 0.5 && now - lastWarning > 1
    if warns { lastWarning = now }
    lock.unlock()
    if warns { record("main-actor-unresponsive seconds=\(gap)") }
  }
  func finish() {
    timer?.cancel(); timer = nil
    record("watchdog-finished")
    try? handle?.close()
  }
}

@MainActor private final class CatalogueLoadingFixture {
  private var attempts: [String: Int] = [:]
  func detail(_ id: String) async throws -> DetailPage {
    attempts[id, default: 0] += 1
    let attempt = attempts[id]!
    try await Task.sleep(for: .seconds(3))
    if id == "UC-retry", attempt == 1 { throw URLError(.notConnectedToInternet) }
    let kind: BrowseKind = id.hasPrefix("UC") ? .artist : id.hasPrefix("MPRE") ? .album : .playlist
    return DetailPage(browseId: id,
      title: kind == .artist ? "Reference artist" : kind == .album ? "Reference album" : "Reference playlist",
      subtitle: "", kind: kind, songs: [], sections: [])
  }
}
#endif

extension Color {
  static let amberRed = Color(red: 1, green: 0.16, blue: 0.28)
}

extension AppAccentColor {
  init?(color: Color) {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
    self.init(red: Double(r), green: Double(g), blue: Double(b))
  }
  var color: Color {
    guard red.isFinite, green.isFinite, blue.isFinite else { return .blue }
    return Color(.sRGB, red: min(1, max(0, red)), green: min(1, max(0, green)),
      blue: min(1, max(0, blue)), opacity: 1)
  }

  var readableUIColor: UIColor {
    let selected = UIColor(color)
    return UIColor { traits in
      let background = UIColor.secondarySystemBackground.resolvedColor(with: traits)
      let backgroundLuminance = Self.luminance(background)
      func readable(_ candidate: UIColor) -> Bool {
        let luma = Self.luminance(candidate)
        return (max(luma, backgroundLuminance) + 0.05) / (min(luma, backgroundLuminance) + 0.05) >= 4.5
      }
      guard !readable(selected) else { return selected }
      let end: CGFloat = backgroundLuminance < 0.179 ? 1 : 0
      let fallback: UIColor = end == 1 ? .white : .black
      var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
      guard selected.getRed(&r, green: &g, blue: &b, alpha: &alpha), max(r, g, b) - min(r, g, b) > 0.02 else {
        return fallback
      }
      var lower: CGFloat = 0
      var upper: CGFloat = 1
      var result = fallback
      for _ in 0..<12 {
        let amount = (lower + upper) / 2
        let blended = UIColor(red: r + (end - r) * amount, green: g + (end - g) * amount,
          blue: b + (end - b) * amount, alpha: 1)
        if readable(blended) {
          upper = amount
          result = blended
        } else {
          lower = amount
        }
      }
      return result
    }
  }

  var readableFillContentUIColor: UIColor {
    let fill = readableUIColor
    return UIColor { traits in
      Self.luminance(fill.resolvedColor(with: traits)) < 0.179 ? .white : .black
    }
  }

  private static func luminance(_ color: UIColor) -> Double {
    var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
    guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 0 }
    func linear(_ component: CGFloat) -> Double {
      let value = Double(component)
      return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }
}

extension AppModel {
  var accentColor: Color { settings.accentColor.map { Color(uiColor: $0.readableUIColor) } ?? .blue }
  var accentFillContentColor: Color {
    settings.accentColor.map { Color(uiColor: $0.readableFillContentUIColor) } ?? .white
  }
}

private struct InterfaceStyle: UIViewRepresentable {
  let scheme: ColorScheme?

  final class Probe: UIView {
    var style = UIUserInterfaceStyle.unspecified { didSet { apply() } }
    override func didMoveToWindow() {
      super.didMoveToWindow()
      apply()
    }
    private func apply() { window?.overrideUserInterfaceStyle = style }
  }

  func makeUIView(context: Context) -> Probe { Probe() }
  func updateUIView(_ view: Probe, context: Context) {
    view.style = scheme == .dark ? .dark : scheme == .light ? .light : .unspecified
  }
}
