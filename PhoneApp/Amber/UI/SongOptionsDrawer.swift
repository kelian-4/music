import AmberAudioCore
import SwiftUI

struct FavoritePassageView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.dismiss) private var dismiss
  @State private var song: Song
  init(song: Song) { _song = State(initialValue: song) }
  @State private var start = 0.0
  @State private var end = 1.0
  @State private var cursor = 0.0
  @State private var editing = false
  @State private var previousTranslation: CGFloat?
  @State private var fineScrubbing = false
  private var french: Bool { Locale.current.language.languageCode?.identifier == "fr" }
  private func text(_ fr: String, _ en: String) -> String { french ? fr : en }
  private var saved: FavoritePassage? { app.settings.favoritePassages?[song.id] }
  private var length: Double { max(1, player.current?.id == song.id ? player.duration : song.durationSeconds) }
  private func stamp(_ value: Double) -> String { String(format: "%d:%02d.%01d", Int(value) / 60, Int(value) % 60, Int(value * 10) % 10) }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 28) {
        HStack(spacing: 14) {
          Artwork(url: song.thumbnailURL, radius: 8, pixels: 180).frame(width: 60, height: 60)
          VStack(alignment: .leading, spacing: 4) {
            Text(song.title).font(.headline)
            Text(song.artist).foregroundStyle(.secondary)
          }
        }
        if editing {
          if player.current?.id == song.id, app.playerLyrics.contains(where: { $0.time > 0 || !$0.words.isEmpty || ($0.sungUntil ?? 0) > 0 }) {
            TimelineView(.animation(paused: !player.isAuditioningPassage)) { context in
              passageLyrics(at: player.isAuditioningPassage ? player.presentationPosition(at: context.date) : cursor)
            }
            .containerRelativeFrame(.vertical) { length, _ in min(200, max(100, length * 0.26)) }
          }
          VStack(alignment: .leading, spacing: 18) {
            Text(text("Délimiter le passage", "Select passage")).font(.headline)
            GeometryReader { geometry in
              let width = max(1, geometry.size.width - 44)
              TimelineView(.animation(paused: !player.isAuditioningPassage)) { context in
                let position = player.isAuditioningPassage ? player.presentationPosition(at: context.date) : cursor
                let head = min(end, max(start, position))
                ZStack(alignment: .leading) {
                  RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.18)).frame(height: 44)
                  Canvas { context, size in
                    for index in 0...64 {
                      let height: CGFloat = index.isMultiple(of: 8) ? 28 : index.isMultiple(of: 4) ? 18 : 10
                      context.fill(Path(CGRect(x: 22 + CGFloat(index) / 64 * width, y: (size.height - height) / 2, width: 1, height: height)), with: .color(.white.opacity(0.35)))
                    }
                  }.frame(height: 44).allowsHitTesting(false)
                  RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.12))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 3) }
                    .frame(width: max(1, (end - start) / length * width), height: 44)
                    .offset(x: 22 + start / length * width)
                  Rectangle().fill(.white.opacity(0.18))
                    .frame(width: max(0, (head - start) / length * width), height: 38)
                    .offset(x: 22 + start / length * width)
                    .allowsHitTesting(false).accessibilityHidden(true)
                  Capsule().fill(.white)
                    .frame(width: 2, height: 38)
                    .offset(x: 21 + head / length * width)
                    .allowsHitTesting(false).accessibilityHidden(true)
                  handle(value: $start, width: width, lower: 0, upper: max(0, end - 0.25))
                  handle(value: $end, width: width, lower: min(length, start + 0.25), upper: length)
                }.frame(height: 44).coordinateSpace(name: "passageTrim")
              }
            }.frame(height: 44)
            HStack {
              VStack(alignment: .leading, spacing: 5) {
                Text(text("Début", "Start")).foregroundStyle(.secondary)
                Text(stamp(start)).monospacedDigit()
              }
              Spacer()
              Text(stamp(end - start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
              Spacer()
              VStack(alignment: .trailing, spacing: 5) {
                Text(text("Fin", "End")).foregroundStyle(.secondary)
                Text(stamp(end)).monospacedDigit()
              }
            }.font(.subheadline)
            Text(fineScrubbing ? text("Réglage précis", "Fine adjustment") : text("Maintenez une poignée pour affiner la sélection.", "Hold a handle to fine-tune your selection."))
              .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
          }.padding(20).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
        } else if let saved {
          VStack(alignment: .leading, spacing: 24) {
            Toggle(text("Passage préféré actif", "Favorite passage enabled"), isOn: Binding(
              get: { saved.enabled }, set: { value in
                app.settings.favoritePassages?[song.id]?.enabled = value
                player.favoritePassageDidChange(for: song.id)
                app.save()
              }))
            LabeledContent(text("Début", "Start"), value: stamp(saved.start))
            LabeledContent(text("Fin", "End"), value: stamp(saved.end))
            Button(text("Modifier", "Edit")) { withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) { editing = true } }
            Button(text("Supprimer", "Delete"), role: .destructive) {
              app.settings.favoritePassages?.removeValue(forKey: song.id)
              player.favoritePassageDidChange(for: song.id)
              app.save()
              dismiss()
            }
          }
        }
        }.padding(24).frame(maxWidth: 640).frame(maxWidth: .infinity)
      }
      .safeAreaInset(edge: .bottom) {
        if editing {
          VStack(spacing: 10) {
            Button {
              if player.isAuditioningPassage { player.endFavoritePassageAudition() }
              else { player.auditionFavoritePassage(start: start, end: end) }
            } label: {
              Image(systemName: player.isAuditioningPassage ? "pause.fill" : "play.fill")
                .font(.system(size: 23, weight: .regular))
                .contentTransition(.symbolEffect(.replace))
                .animation(app.settings.reduceAnimation ? nil : .default, value: player.isAuditioningPassage)
                .frame(width: 50, height: 50)
                .contentShape(Circle())
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(.white)
            .accessibilityLabel(player.isAuditioningPassage ? text("Suspendre la préécoute", "Pause preview") : text("Écouter le passage", "Preview passage"))
            .accessibilityIdentifier("favoritePassagePreview")
            .disabled(player.current?.id != song.id)
            Text(text("Préécoute", "Preview")).font(.caption).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 20)
        }
      }
      .background {
        Backdrop(url: song.thumbnailURL, canvasFrame: nil, preferCanvas: false, isActive: true)
          .ignoresSafeArea()
      }
      .preferredColorScheme(.dark)
      .navigationTitle(text("Passage préféré", "Favorite passage"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if editing {
          ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
              .accessibilityLabel(text("Annuler", "Cancel"))
          }
          ToolbarItem(placement: .confirmationAction) {
            Button {
              player.endFavoritePassageAudition()
              app.settings.favoritePassages = app.settings.favoritePassages ?? [:]
              app.settings.favoritePassages?[song.id] = FavoritePassage(start: start, end: end)
              player.favoritePassageDidChange(for: song.id)
              app.save()
              withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) { editing = false }
            } label: { Image(systemName: "checkmark") }
              .buttonStyle(.glassProminent).buttonBorderShape(.circle)
              .accessibilityLabel(text("Enregistrer", "Save"))
              .accessibilityIdentifier("favoritePassageSave")
              .disabled(end - start < 0.25)
          }
        } else {
          ToolbarItem(placement: .confirmationAction) {
            Button(text("Terminé", "Done")) { dismiss() }
          }
        }
      }
      .onChange(of: length) { previous, value in
        if saved == nil, start == 0, end == previous { end = value }
      }
      .onDisappear { player.endFavoritePassageAudition() }
      .onChange(of: start) { _, _ in player.endFavoritePassageAudition() }
      .onChange(of: end) { _, _ in player.endFavoritePassageAudition() }
      .onAppear {
        if player.current?.id == song.id { player.pause() }
        start = saved?.start ?? 0
        end = saved?.end ?? length
        cursor = start
        editing = saved == nil
      }
    }
  }
  @ViewBuilder private func passageLyrics(at position: Double) -> some View {
    let adjusted = app.settings.adjustedLyricsPosition(position)
    let lines = app.playerLyrics.filter { !$0.isGap }
    let active = lines.last(where: { $0.time <= adjusted })?.id ?? lines.first?.id
    ScrollViewReader { reader in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 22) {
          ForEach(lines) { line in
            Group {
              if line.id == active && !line.words.isEmpty {
                SweptLyricText(identity: line.id, text: line.text, words: line.words,
                  position: position, fontSize: 30, alignEnd: line.alignedEnd,
                  animate: !app.settings.reduceAnimation, glow: !app.settings.reduceAnimation,
                  lyricsOffset: Double(app.settings.lyricsOffsetMs ?? 0) / 1000)
              } else {
                Text(line.text).font(.system(size: 30, weight: .bold))
                  .opacity(line.id == active && adjusted >= line.time ? 1 : 0.35)
              }
            }.frame(maxWidth: .infinity, alignment: .leading).id(line.id)
          }
        }.padding(.vertical, 70)
      }
      .scrollIndicators(.hidden)
      .mask { LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom) }
      .onAppear { if let active { reader.scrollTo(active, anchor: .center) } }
      .onChange(of: active) { _, value in
        if let value {
          withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.35)) {
            reader.scrollTo(value, anchor: .center)
          }
        }
      }
    }.foregroundStyle(.white).accessibilityIdentifier("favoritePassageLyrics")
  }
  private func handle(value: Binding<Double>, width: Double, lower: Double, upper: Double) -> some View {
    RoundedRectangle(cornerRadius: 5).fill(app.accentColor)
      .frame(width: 22, height: 44)
      .overlay { Capsule().fill(app.accentFillContentColor).frame(width: 3, height: 20) }
      .offset(x: (lower == 0 ? 0 : 22) + value.wrappedValue / length * width)
      .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("passageTrim")).onChanged { drag in
        let previous = previousTranslation ?? 0
        previousTranslation = drag.translation.width
        value.wrappedValue = min(upper, max(lower, value.wrappedValue + (drag.translation.width - previous) / width * length * (fineScrubbing ? 0.1 : 1)))
        cursor = value.wrappedValue
      }.onEnded { _ in
        previousTranslation = nil
        fineScrubbing = false
      })
      .simultaneousGesture(LongPressGesture(minimumDuration: 0.45, maximumDistance: 6).onEnded { _ in fineScrubbing = true })
      .accessibilityElement()
      .accessibilityLabel(lower == 0 ? text("Début du passage", "Passage start") : text("Fin du passage", "Passage end"))
      .accessibilityValue(Text(stamp(value.wrappedValue)))
      .accessibilityAdjustableAction { direction in
        value.wrappedValue = min(upper, max(lower, value.wrappedValue + (direction == .increment ? 0.1 : -0.1)))
        cursor = value.wrappedValue
      }
  }
}

struct SongOptionsDrawer: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let song: Song
  let onDismiss: () -> Void
  var showPlayerExtras = false
  var onLyricsOffset: (() -> Void)? = nil
  @State private var sleepMinutes: Int?
  @State private var height: CGFloat = 400
  @State private var offset: CGFloat = 0
  @State private var background = Color(white: 0.13)
  @State private var accent = Color.white.opacity(0.8)
  @State private var passage = false
  @State private var playlist = false
  @State private var shown = false
  @State private var dismissing = false
  @State private var afterDismiss: (() -> Void)?

  var body: some View {
    sheetBody
      .sheet(isPresented: $passage) { FavoritePassageView(song: song) }
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }

  }
  private var actionRows: some View {
    VStack(spacing: 0) {
      if !song.isLocal {
        action(app.containsMusicLibrarySong(song.id) ? "Remove from Library" : "Add to Library",
          icon: "AndroidPlaylistAdd") {
          if app.containsMusicLibrarySong(song.id) { app.removeFromMusicLibrary(song) }
          else { app.addToMusicLibrary(song) }
          dismiss()
        }
      }
      if app.signedIn && song.isYouTube {
        action(
          "Like", icon: "AndroidFavoriteBorder",
          value: app.ratings[song.id] == "LIKE" ? "On" : nil
        ) {
          Task {
            await app.rate(
              song, as: app.ratings[song.id] == "LIKE" ? "INDIFFERENT" : "LIKE")
          }
        }
        action(
          "Dislike", icon: "AndroidThumbDown",
          value: app.ratings[song.id] == "DISLIKE" ? "On" : nil
        ) {
          Task {
            await app.rate(
              song, as: app.ratings[song.id] == "DISLIKE" ? "INDIFFERENT" : "DISLIKE")
          }
        }
        action("Add to playlist", icon: "AndroidPlaylistAdd") { playlist = true }
      }
      if !song.isLocal || app.downloads.contains(where: { $0.id == song.id }) {
        action(downloadTitle, icon: "AndroidDownload", value: downloadProgress) {
          switch app.downloadStates[song.id] {
          case .queued, .downloading: app.cancelDownload(song.id)
          case .complete:
            if let record = app.downloads.first(where: { $0.id == song.id }) {
              app.removeDownload(record)
            }
          default: app.download(song)
          }
        }
      }
      action("Start radio", icon: "AndroidRadio") {
        player.playRadio(song)
        dismiss()
      }
      action("Play next", icon: "AndroidPlaylistPlay") {
        player.addToQueue([song], playNext: true)
        dismiss()
      }
      action("Add to queue", icon: "AndroidQueueMusic") {
        player.addToQueue([song])
        dismiss()
      }
      if let album = song.albumBrowseId {
        action("Open album", icon: "AndroidAlbum") { openAfterClosing(album) }
      }
      if let artist = song.artistBrowseId {
        action("Open artist", icon: "AndroidPerson") { openAfterClosing(artist) }
      }
      if song.isYouTube,
        let url = URL(string: "https://music.youtube.com/watch?v=" + song.videoId)
      {
        ShareLink(item: url) { row("Share", icon: "AndroidShare") }
      }
      if showPlayerExtras {
        action(Locale.current.language.languageCode?.identifier == "fr" ? "Passage préféré" : "Favorite passage", icon: "FavoritePassage") { passage = true }
      }
      if showPlayerExtras {
        Menu {
          ForEach([15, 30, 45, 60, 90, 120], id: \.self) { minutes in
            Button("\(minutes) minutes") {
              player.setSleepTimer(minutes: minutes)
              sleepMinutes = minutes
            }
          }
          Button("Off") {
            player.setSleepTimer(minutes: nil)
            sleepMinutes = nil
          }
        } label: {
          row("Sleep timer", icon: "AudioSpeed", value: sleepMinutes.map { "\($0) min" })
        }
      }
      if let onLyricsOffset {
        action("Lyrics offset", icon: "AndroidHistory") {
          afterDismiss = onLyricsOffset
          dismiss()
        }
      }
    }
  }
  private var sheetBody: some View {
    GeometryReader { geometry in
      ZStack(alignment: .bottom) {
        Color.black.opacity(shown && !dismissing ? 0.5 * max(0, 1 - offset / max(1, height)) : 0)
          .ignoresSafeArea().onTapGesture { dismiss() }
          .animation(
            app.settings.reduceAnimation ? nil : .easeInOut(duration: dismissing ? 0.18 : 0.26),
            value: shown && !dismissing)
        VStack(spacing: 0) {
          Capsule().fill(.white.opacity(0.35)).frame(width: 34, height: 4)
            .padding(.top, 8).padding(.bottom, 4)
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .gesture(
              DragGesture(coordinateSpace: .global).onChanged {
                offset = max(0, $0.translation.height)
              }
              .onEnded { value in
                if offset > 140 || value.velocity.height > 400 {
                  dismiss()
                } else {
                  withAnimation(.spring(response: 0.4, dampingFraction: 1)) { offset = 0 }
                }
              }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Close song options")
            .accessibilityIdentifier("songOptionsHandle")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { dismiss() }
          ScrollView {
            VStack(spacing: 0) {
              HStack(spacing: 14) {
                Artwork(url: song.thumbnailURL, radius: 8).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                  Text(song.title).font(.amber(size: 16, weight: .medium))
                  Text(song.artist).font(.amber(size: 14)).foregroundStyle(.white.opacity(0.8))
                }.lineLimit(1)
                Spacer(minLength: 0)
              }.padding(.horizontal, 20).padding(.vertical, 10)
              divider
              actionRows
              Color.clear.frame(height: 18)
            }.background(
              GeometryReader { proxy in
                Color.clear.preference(key: SongOptionsHeight.self, value: proxy.size.height)
              })
          }.scrollIndicators(.hidden).onPreferenceChange(SongOptionsHeight.self) {
            height = $0 + 16
          }
        }
        .frame(
          width: min(640, geometry.size.width), height: min(height, geometry.size.height * 0.85)
        )
        .background {
          ZStack {
            background
            if !app.settings.reduceBlur {
              AsyncImage(url: song.thumbnailURL) {
                $0.resizable().scaledToFill()
              } placeholder: {
                Color.clear
              }
              .frame(width: geometry.size.width, height: min(height, geometry.size.height * 0.85))
              .blur(radius: 72)
            }
            LinearGradient(
              colors: [background.opacity(0.4), background.opacity(0.55), background],
              startPoint: .top, endPoint: .bottom)
          }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .offset(y: offset)
        .modifier(
          PlayerDrawerEntrance(dismissing: dismissing) {
            onDismiss()
            afterDismiss?()
          }
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songOptionsDrawer")
      }.ignoresSafeArea(edges: .bottom)
    }.foregroundStyle(.white).buttonStyle(.plain)
      .allowsHitTesting(!dismissing)
      .onAppear { shown = true }
      .task(id: song.thumbnailURL) {
        guard let url = song.thumbnailURL,
          let colors = await ArtworkPaletteStore.shared.colors(for: url), !Task.isCancelled
        else { return }
        withAnimation(
          app.settings.reduceAnimation ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 0.26)
        ) {
          background = Color(argb: colors.background)
          accent = Color(argb: colors.accent)
        }
      }
  }
  private func openAfterClosing(_ id: String) {
    afterDismiss = { app.actionBrowseID = id }
    dismiss()
  }
  private func dismiss() {
    guard !dismissing else { return }
    dismissing = true
  }
  private var divider: some View { Color.white.opacity(0.12).frame(height: 0.5) }
  private var downloadTitle: String {
    switch app.downloadStates[song.id] {
    case .queued: "Queued"
    case .downloading: "Downloading"
    case .complete: "Saved to downloads"
    case .failed: "Retry download"
    default: "Download"
    }
  }
  private var downloadProgress: String? {
    switch app.downloadStates[song.id] {
    case .queued: return "Cancel"
    case .complete: return "Delete"
    case .failed: return "Retry"
    case .downloading(let progress): return progress > 0 ? "\(Int(progress * 100))%" : nil
    default: return nil
    }
  }
  private func action(
    _ title: String, icon: String, value: String? = nil, run: @escaping () -> Void
  ) -> some View {
    Button(action: run) { row(title, icon: icon, value: value) }.accessibilityLabel(title)
  }
  private func row(_ title: String, icon: String, value: String? = nil) -> some View {
    HStack(spacing: 18) {
      Group {
        if icon == "FavoritePassage" { Image(systemName: "music.note").font(.system(size: 22)) }
        else { Image(icon).resizable() }
      }.frame(width: 22, height: 22)
      Text(title).font(.amber(size: 16))
      Spacer()
      if let value { Text(value).font(.amber(size: 16)).foregroundStyle(accent) }
    }.padding(.horizontal, 22).padding(.vertical, 15).contentShape(Rectangle())
  }
}
private struct SongOptionsHeight: PreferenceKey {
  static let defaultValue: CGFloat = 384
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct CollectionOptionsDrawer: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let target: CollectionActionTarget
  var onDismiss: () -> Void
  @State private var height: CGFloat = 350
  @State private var offset: CGFloat = 0
  @State private var shown = false
  @State private var dismissing = false
  @State private var background = Color.black
  @State private var preparingDownload = false
  @State private var downloadError: String?
  @State private var pinLimit = false
  @State private var management: PlaylistManagementTarget?
  @State private var confirmingDelete = false
  @State private var fetchedPage: DetailPage?
  @State private var loadingPage = false
  @State private var pageError: String?
  @State private var preparingAction = false
  @State private var openAfterDismissal = false
  private var currentPage: DetailPage? { target.page ?? fetchedPage }
  private var resolvedSongs: [Song] {
    target.songs.isEmpty ? currentPage?.songs ?? [] : target.songs
  }

  private var savedCollection: SavedDownloadCollection? {
    let id = target.id.hasPrefix("saved:") ? String(target.id.dropFirst(6)) : target.id
    return app.downloadCollections.first {
      $0.id == id && !$0.availableSongs(in: app.downloads).isEmpty
    }
  }
  private var shareURL: URL? {
    guard let page = currentPage, page.kind == .album || page.kind == .playlist else { return nil }
    if page.browseId.hasPrefix("VL") {
      return URL(string: "https://music.youtube.com/playlist?list=\(page.browseId.dropFirst(2))")
    }
    return URL(string: "https://music.youtube.com/browse/\(page.browseId)")
  }

  var body: some View {
    sheetBody
      .playlistManagement($management, onSuccess: { dismissing = true })
      .task(id: app.accountPlaylists) { await app.resolvePlaylistOwnership(target.remoteActionID) }
      .task(id: target.browseID) { await loadPage() }
      .alert("Pin limit reached", isPresented: $pinLimit) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(
          "You can pin up to \(AppModel.maximumPinnedPlaylists) playlists. Unpin one to add another."
        )
      }
      .alert(
        "Couldn’t load the whole list",
        isPresented: Binding(
          get: { downloadError != nil }, set: { if !$0 { downloadError = nil } })
      ) {
        Button("OK", role: .cancel) { downloadError = nil }
      } message: {
        Text(downloadError ?? "")
      }
  }
  private var actionRows: some View {
    VStack(spacing: 0) {
      if loadingPage || preparingAction {
        ProgressView().frame(maxWidth: .infinity).padding(12)
          .accessibilityLabel("Loading collection tracks")
      }
      if let pageError {
        Text(pageError).font(.amber(size: 14)).foregroundStyle(.secondary).padding(12)
        Button("Retry") { Task { await loadPage() } }.padding(10)
      }
      if target.fromCard {
        queueAction("Play", icon: "AndroidPlayArrow") { songs in
          player.playQueue(songs, source: target.title)
        }
        queueAction("Shuffle", icon: "AndroidShuffle") { songs in
          guard !songs.isEmpty else { return }
          player.shuffle = true
          player.playQueue(
            songs, start: Int.random(in: songs.indices), source: target.title)
        }
      }
      queueAction("Play next", icon: "AndroidPlaylistPlay") { songs in
        player.addToQueue(songs, playNext: true)
      }
      queueAction("Add to queue", icon: "AndroidQueueMusic") { songs in
        player.addToQueue(songs)
      }
      if let page = currentPage, !page.browseId.hasPrefix("local:") {
        Button {
          preparingDownload = true
          Task {
            defer { preparingDownload = false }
            do {
              try await app.downloadAll(page)
              dismissing = true
            } catch is CancellationError {} catch {
              downloadError = error.localizedDescription
            }
          }
        } label: {
          drawerRow(
            preparingDownload ? "Preparing downloads…" : "Download all",
            icon: "AndroidDownload")
        }.disabled(preparingDownload).accessibilityLabel("Download all")
      }
      if target.onOpen != nil {
        let title =
          currentPage?.kind == .album
          ? "Open album" : currentPage?.kind == .artist ? "Open artist" : "Open playlist"
        Button {
          openAfterDismissal = true
          dismissing = true
        } label: {
          drawerRow(title, icon: "AndroidChevronRight")
        }.accessibilityLabel(title)
      }
      if let shareURL {
        ShareLink(item: shareURL) { drawerRow("Share", icon: "AndroidShare") }
          .accessibilityLabel("Share")
      }
      if let id = target.pinnableID
        ?? (currentPage?.kind == .playlist ? currentPage?.browseId : nil)
      {
        let pinned = app.settings.pinnedPlaylists?.contains(id) == true
        Button {
          if !app.togglePinnedPlaylist(id) && !pinned { pinLimit = true } else { dismissing = true }
        } label: {
          drawerRow(pinned ? "Unpin" : "Pin", icon: "AndroidPin")
        }
      }
      if let playlist = app.editableAccountPlaylist(target.remoteActionID) {
        Button {
          management = PlaylistManagementTarget(playlist: playlist, kind: .rename)
        } label: {
          drawerRow("Rename", icon: "AndroidEdit")
        }
        Button {
          management = PlaylistManagementTarget(playlist: playlist, kind: .delete)
        } label: {
          drawerRow("Delete playlist", icon: "AndroidDelete")
        }
      }
      if let collection = savedCollection {
        if confirmingDelete {
          Text("Delete this download?").font(.amber(size: 16, weight: .semibold))
            .padding(.top, 14)
          Button {
            app.removeDownloadedCollection(collection.id)
            dismissing = true
          } label: {
            drawerRow("Delete download", icon: "AndroidDelete")
          }
          .foregroundStyle(.red).accessibilityLabel("Confirm delete download")
          Button("Cancel") {
            withAnimation(.smooth(duration: 0.25)) { confirmingDelete = false }
          }
          .padding(14)
        } else {
          Button {
            withAnimation(.smooth(duration: 0.25)) { confirmingDelete = true }
          } label: {
            drawerRow("Delete download", icon: "AndroidDelete")
          }
          .accessibilityLabel("Delete download")
        }
      }
    }
  }
  private var sheetBody: some View {
    GeometryReader { geometry in
      ZStack(alignment: .bottom) {
        Color.black.opacity(shown && !dismissing ? 0.5 * max(0, 1 - offset / max(1, height)) : 0)
          .ignoresSafeArea().onTapGesture { dismissing = true }
          .animation(
            app.settings.reduceAnimation ? nil : .easeInOut(duration: 0.2),
            value: shown && !dismissing)
        VStack(spacing: 0) {
          Capsule().fill(.white.opacity(0.35)).frame(width: 34, height: 4)
            .padding(.top, 8).padding(.bottom, 4).frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
              DragGesture(coordinateSpace: .global).onChanged {
                offset = max(0, $0.translation.height)
              }.onEnded {
                if offset > 140 || $0.velocity.height > 400 {
                  dismissing = true
                } else {
                  withAnimation(.smooth(duration: 0.3)) { offset = 0 }
                }
              }
            )
            .accessibilityElement(children: .ignore).accessibilityLabel("Close collection options")
            .accessibilityIdentifier("collectionOptionsHandle").accessibilityAddTraits(.isButton)
            .accessibilityAction { dismissing = true }
          ScrollView {
            VStack(spacing: 0) {
              HStack(spacing: 14) {
                Artwork(url: target.thumbnailURL, radius: 8, showPlaceholderIcon: false).frame(
                  width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                  Text(target.title).font(.amber(size: 16, weight: .semibold))
                  Text(target.subtitle).font(.amber(size: 14)).foregroundStyle(
                    .secondary)
                }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
              }.padding(.horizontal, 20).padding(.vertical, 10)
              Color.white.opacity(0.12).frame(height: 0.5)
              actionRows
              Color.clear.frame(height: 24)
            }.background(
              GeometryReader { proxy in
                Color.clear.preference(key: CollectionDrawerHeight.self, value: proxy.size.height)
              })
          }.scrollIndicators(.hidden).onPreferenceChange(CollectionDrawerHeight.self) {
            height = $0 + 16
          }
        }
        .frame(
          width: min(640, geometry.size.width), height: min(height, geometry.size.height * 0.85)
        )
        .background {
          ZStack {
            background
            if !app.settings.reduceBlur, target.thumbnailURL != nil {
              Artwork(url: target.thumbnailURL, radius: 0)
                .frame(width: geometry.size.width, height: min(height, geometry.size.height * 0.85))
                .blur(radius: 72).opacity(0.3)
            }
            LinearGradient(
              colors: [background.opacity(0.4), background], startPoint: .top, endPoint: .bottom)
          }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28))
        .offset(y: offset).modifier(
          PlayerDrawerEntrance(
            dismissing: dismissing,
            onDismissed: {
              onDismiss()
              if openAfterDismissal { target.onOpen?() }
            })
        )
        .accessibilityElement(children: .contain).accessibilityIdentifier("collectionOptionsDrawer")
      }.ignoresSafeArea(edges: .bottom)
    }.foregroundStyle(.white).buttonStyle(.plain).allowsHitTesting(!dismissing)
      .onAppear { shown = true }
      .task(id: target.thumbnailURL) {
        guard let url = target.thumbnailURL,
          let colors = await ArtworkPaletteStore.shared.colors(for: url),
          !Task.isCancelled
        else { return }
        withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
          background = Color(argb: colors.background)
        }
      }
  }

  private func loadPage() async {
    guard target.page == nil, let id = target.browseID else { return }
    loadingPage = true
    pageError = nil
    defer { loadingPage = false }
    do { fetchedPage = try await app.fetchDetail(id) } catch is CancellationError {} catch {
      pageError = error.localizedDescription
    }
  }
  private func drawerRow(_ title: String, icon: String) -> some View {
    HStack(spacing: 18) {
      Image(icon).resizable().frame(width: 22, height: 22)
      Text(title).font(.amber(size: 16))
      Spacer(minLength: 0)
    }.padding(.horizontal, 22).padding(.vertical, 15).contentShape(Rectangle())
  }
  private func queueAction(_ title: String, icon: String, perform: @escaping ([Song]) -> Void)
    -> some View
  {
    Button {
      preparingAction = true
      Task {
        defer { preparingAction = false }
        do {
          var selected = target
          selected.page = currentPage
          selected.songs = resolvedSongs
          let songs = try await app.songsForActionTarget(selected)
          try Task.checkCancellation()
          perform(songs)
          dismissing = true
        } catch is CancellationError {} catch { downloadError = error.localizedDescription }
      }
    } label: {
      drawerRow(title, icon: icon)
    }.disabled(
      loadingPage || preparingAction || preparingDownload
        || (resolvedSongs.isEmpty && currentPage?.continuation == nil)
    ).accessibilityLabel(title)
  }
}
private struct CollectionDrawerHeight: PreferenceKey {
  static let defaultValue: CGFloat = 334
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
