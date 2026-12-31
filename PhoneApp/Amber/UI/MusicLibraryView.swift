import SwiftUI
import UniformTypeIdentifiers

struct LibraryDestination: Hashable {
  enum Target {
    case imports
    case category(MusicLibraryCategory)
    case collection(LibraryCollectionRecord)
    case artist(LibraryArtistRecord)
    case playlist(LibraryPlaylistEntry)
  }
  private enum Identity: Hashable {
    case imports
    case category(MusicLibraryCategory)
    case collection(String)
    case artist(String)
    case playlist(String)
  }
  let target: Target
  let namespace: Namespace.ID?
  let importsOnly: Bool
  private let identity: Identity

  init(_ target: Target, namespace: Namespace.ID? = nil, importsOnly: Bool = false) {
    self.target = target
    self.namespace = namespace
    self.importsOnly = importsOnly
    switch target {
    case .imports: identity = .imports
    case .category(let category): identity = .category(category)
    case .collection(let collection): identity = .collection(collection.id)
    case .artist(let artist): identity = .artist(artist.id)
    case .playlist(let playlist): identity = .playlist(playlist.id)
    }
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.identity == rhs.identity && lhs.namespace == rhs.namespace && lhs.importsOnly == rhs.importsOnly
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(identity)
    hasher.combine(namespace)
    hasher.combine(importsOnly)
  }
}

private struct GridRoute: Identifiable, Hashable {
  let id: String
  let screen: () -> AnyView
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
  func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct LibraryDestinationView: View {
  @Environment(AppModel.self) private var app
  let destination: LibraryDestination
  var onAccount: () -> Void = {}
  private var library: MusicLibrary {
    app.librarySnapshot(importsOnly: destination.importsOnly).library
  }
  var body: some View {
    switch destination.target {
    case .imports: NativeLocalMusicView(onImport: app.importLocalFiles, onAccount: onAccount)
    case .category(let category): MusicLibraryBrowser(category: category, importsOnly: destination.importsOnly)
    case .collection(let collection):
      if let namespace = destination.namespace {
        MusicLibraryAlbumView(collection: collection, importsOnly: destination.importsOnly)
          .modifier(LibraryZoomDestination(id: collection.id, namespace: namespace))
      } else { MusicLibraryAlbumView(collection: collection, importsOnly: destination.importsOnly) }
    case .artist(let artist):
      if artist.songs.isEmpty, let id = artist.browseID { DetailView(id: id) }
      else {
        MusicLibraryArtistView(artist: app.librarySnapshot(importsOnly: destination.importsOnly).artists.first { $0.id == artist.id }
          ?? LibraryArtistRecord(id: artist.id, browseID: artist.browseID, name: artist.name, songs: []),
          importsOnly: destination.importsOnly)
      }
    case .playlist(let playlist):
      switch playlist {
      case .favorites: FavoriteSongsPlaylistView()
      case .saved(let saved): MusicLibraryAlbumView(collection: saved)
      case .local(let local): LocalPlaylistView(playlistID: local.id)
      case .account(let account): DetailView(id: account.browseID)
      }
    }
  }
}

struct MusicLibraryView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let onAccount: () -> Void
  let onSignIn: () -> Void
  @Namespace private var albumTransitions
  @Namespace private var sectionTransitions
  @Namespace private var gridTransitions
  @State private var tabletColumnCount = 4
  @State private var tabletGridMeasured = false
  @State private var editingSections = false
  @AppStorage("show_cached_songs_in_library") private var showsCachedSongs = false
  @State private var sectionOrder = LibraryRootSection.allCases
  @State private var selectedSections = Set(LibraryRootSection.allCases)
  @State private var creatingPlaylist = false
  @State private var importingSpotify = false
  @State private var importingAppleMusic = false
  @State private var confirmingDownload = false
  @State private var showingLibraryDownload = false
  private var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var columns: [GridItem] {
    tablet ? Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: tabletColumnCount)
      : [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]
  }

  var body: some View {
    Group {
      if editingSections { sectionsEditor }
      else { libraryContent }
    }.navigationTitle(Text(LocalizedStringKey(tablet ? "Recently Added" : "Library"))).toolbarTitleDisplayMode(.inlineLarge)
      .toolbar {
        if editingSections {
          ToolbarItem(placement: .topBarTrailing) {
            Button(action: finishEditingSections) {
              Image(systemName: "checkmark").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.circle)
              .accessibilityLabel("Done").accessibilityIdentifier("librarySectionsDone")
          }
        } else {
          ToolbarItem(placement: .topBarTrailing) {
            Menu {
              Button { creatingPlaylist = true } label: { Label("New Playlist", systemImage: "text.badge.plus") }
              Button { importingSpotify = true } label: { Label("Import from Spotify", systemImage: "square.and.arrow.down") }
              Button { importingAppleMusic = true } label: { Label("Import from Apple Music", systemImage: "square.and.arrow.down") }
              Button(action: beginEditingSections) { Label("Edit Sections", systemImage: "checklist") }
              Divider()
              if app.libraryDownload.active {
                Button { showingLibraryDownload = true } label: {
                  Label("Downloading library", systemImage: "arrow.down.circle")
                }
              } else {
                Button { confirmingDownload = true } label: {
                  Label("Download Entire Library", systemImage: "arrow.down.circle")
                }.accessibilityIdentifier("download-entire-library")
                if app.libraryDownload.status != .idle {
                  Button { showingLibraryDownload = true } label: {
                    Label("Download progress", systemImage: "list.bullet")
                  }
                }
              }
              Divider()
              NavigationLink { ReplayScreen() } label: { Label("Replay", systemImage: "clock.arrow.circlepath") }
              NavigationLink(value: CatalogueDestination(id: "FEmusic_history")) {
                Label("History", systemImage: "clock")
              }
            } label: { Image(systemName: "ellipsis").foregroundStyle(.primary) }.tint(.primary).accessibilityLabel("Library options")
          }
          if !tablet {
            if #available(iOS 26.0, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
            ToolbarItem(placement: .topBarTrailing) { AccountButton(action: onAccount, inToolbar: true) }
          }
        }
      }
      .sheet(isPresented: $creatingPlaylist) { NavigationStack { NewMusicPlaylistView() }.tint(app.accentColor) }
      .fullScreenCover(isPresented: $importingSpotify) { SpotifyImportView() }
      .fullScreenCover(isPresented: $importingAppleMusic) { SpotifyImportView(platform: .appleMusic) }
      .alert("Download Entire Library?", isPresented: $confirmingDownload) {
        Button("Cancel", role: .cancel) {}
        Button("Download") {
          app.libraryDownload.start(app: app)
          showingLibraryDownload = true
        }.accessibilityIdentifier("confirm-download-entire-library")
      } message: {
        Text("All songs in your library and playlists will be downloaded. This can use a lot of storage, data and battery. Existing downloads are kept. You can cancel at any time from download progress.")
      }
      .sheet(isPresented: $showingLibraryDownload) { LibraryDownloadProgressView() }
      .task(id: app.signedIn) { await app.refreshAccountLibrary() }
  }
  private var libraryContent: some View {
    let recentCollections = app.browsingLibrarySnapshot.recentCollections
    let pins = app.pinnedLibraryItems
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        if !pins.isEmpty {
          LibraryPinnedItems(pins: pins)
            .padding(.top, 12).padding(.bottom, 28)
            .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
        }
        if !tablet { VStack(spacing: 0) {
          ForEach((app.settings.libraryRootLayout ?? LibraryRootLayout()).visibleSections) { section in
            rootFolder(section)
          }
          cachedFolder
        } }
        if let error = app.accountLibraryError {
          VStack(alignment: .leading, spacing: 8) {
            Text(error).font(.footnote).foregroundStyle(.secondary)
            Button("Retry") { Task { await app.refreshAccountLibrary() } }
          }.padding(.top, 16)
        }
        if !tablet { Text("Recently Added").font(.system(size: 22, weight: .bold))
          .padding(.top, 24).padding(.bottom, 16)
        }
        if recentCollections.isEmpty {
          ContentUnavailableView("Your music belongs here", systemImage: "music.note.house",
            description: Text("Add songs and albums from their menus to find them in your library."))
            .padding(.vertical, 16)
        } else {
          LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(recentCollections) { collection in
              if tablet {
                collectionLink(collection).matchedGeometryEffect(id: collection.id, in: gridTransitions)
              } else {
                collectionLink(collection)
              }
            }
          }
          .onGeometryChange(for: Int.self) { geometry in
            max(2, Int((geometry.size.width + 16) / 192))
          } action: { count in
            guard tablet, count != tabletColumnCount || !tabletGridMeasured else { return }
            withAnimation(!tabletGridMeasured || app.settings.reduceAnimation || reduceMotion
              ? nil : .spring(response: 0.42, dampingFraction: 1)) {
              tabletColumnCount = count
            }
            tabletGridMeasured = true
          }
        }
      }.padding(.horizontal, tablet ? 34 : 20).padding(.bottom, 28)
    }
      .refreshable {
        async let songs: Void = app.refreshAccountLibrary()
        async let playlists: Void = app.loadAccountPlaylists(force: true)
        _ = await (songs, playlists)
      }
      .animation(app.settings.reduceAnimation || reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.88),
        value: pins.map(\.id))
  }
  @ViewBuilder private var cachedFolder: some View {
    if showsCachedSongs {
      NavigationLink { CachedSongsView() } label: {
        folderLabel("Cached Songs", icon: "internaldrive")
      }.buttonStyle(.plain)
    }
  }
  @ViewBuilder private func rootFolder(_ section: LibraryRootSection) -> some View {
    switch section {
    case .playlists: folder(section.title, icon: section.symbol, destination: .playlists)
    case .artists: folder(section.title, icon: section.symbol, destination: .artists)
    case .albums: folder(section.title, icon: section.symbol, destination: .albums)
    case .songs: folder(section.title, icon: section.symbol, destination: .songs)
    case .downloads:
      NavigationLink { DownloadsView(onAccount: onAccount) } label: {
        folderLabel(section.title, icon: section.symbol)
      }.buttonStyle(.plain)
    case .localFiles:
      NavigationLink(value: LibraryDestination(.imports)) {
        folderLabel(section.title, icon: section.symbol)
      }.buttonStyle(.plain)
    case .webdav:
      NavigationLink(value: WebDavDestination()) {
        folderLabel(section.title, icon: section.symbol)
      }.buttonStyle(.plain)
    }
  }
  private var sectionsEditor: some View {
    List {
      ForEach(sectionOrder) { section in
        Button {
          if selectedSections.contains(section) { selectedSections.remove(section) }
          else { selectedSections.insert(section) }
        } label: {
          HStack(spacing: 20) {
            Image(systemName: selectedSections.contains(section) ? "checkmark.circle.fill" : "circle")
              .font(.system(size: 22)).symbolRenderingMode(.palette)
              .foregroundStyle(selectedSections.contains(section) ? app.accentFillContentColor : Color(.systemGray3),
                app.accentColor)
              .frame(width: 24)
            HStack(spacing: 16) {
              Image(systemName: section.symbol).font(.system(size: 24)).foregroundStyle(.tint).frame(width: 24)
              Text(LocalizedStringKey(section.title)).font(.system(size: 17)).foregroundStyle(.primary)
              Spacer()
            }.matchedGeometryEffect(id: section.title, in: sectionTransitions)
          }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(Text(LocalizedStringKey(section.title)))
          .accessibilityAddTraits(selectedSections.contains(section) ? .isSelected : [])
          .accessibilityIdentifier("librarySection-" + section.rawValue)
          .listRowBackground(Color(.systemBackground))
          .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 24))
          .listRowSeparator(section == sectionOrder.first ? .hidden : .automatic, edges: .top)
      }.onMove { source, destination in sectionOrder.move(fromOffsets: source, toOffset: destination) }
    }.listStyle(.plain).scrollContentBackground(.hidden)
      .background(Color(.systemBackground)).environment(\.editMode, .constant(.active))
      .accessibilityIdentifier("librarySectionsEditor")
  }
  private func beginEditingSections() {
    let layout = app.settings.libraryRootLayout ?? LibraryRootLayout()
    sectionOrder = layout.orderedSections
    selectedSections = Set(layout.visibleSections)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) { editingSections = true }
  }
  private func finishEditingSections() {
    app.settings.libraryRootLayout = LibraryRootLayout(order: sectionOrder.map(\.rawValue),
      hidden: Set(sectionOrder.filter { !selectedSections.contains($0) }.map(\.rawValue)))
    app.save()
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) { editingSections = false }
  }
  private func folder(_ title: String, icon: String, destination: MusicLibraryCategory) -> some View {
    NavigationLink(value: LibraryDestination(.category(destination))) {
      folderLabel(title, icon: icon)
    }.buttonStyle(.plain)
  }
  private func folderLabel(_ title: String, icon: String) -> some View {
    HStack(spacing: 16) {
      Image(systemName: icon).font(.system(size: 24)).foregroundStyle(.tint).frame(width: 24)
      VStack(spacing: 0) {
        HStack {
          Text(LocalizedStringKey(title)).font(.system(size: 17))
          Spacer()
          Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.tertiary)
        }.frame(minHeight: 52)
        Divider()
      }
    }.contentShape(Rectangle()).matchedGeometryEffect(id: title, in: sectionTransitions)
  }
  private func collectionLink(_ collection: LibraryCollectionRecord) -> some View {
    NavigationLink(value: LibraryDestination(.collection(collection), namespace: albumTransitions)) {
      VStack(alignment: .leading, spacing: 4) {
        Artwork(url: collection.artworkURL, radius: 6).aspectRatio(1, contentMode: .fit)
          .modifier(LibraryZoomSource(id: collection.id, namespace: albumTransitions))
        Text(collection.title).font(.system(size: 13)).lineLimit(1)
        Text(collection.artistName).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
      }
    }.buttonStyle(.plain).accessibilityIdentifier("libraryAlbum-" + collection.id)
      .modifier(LibraryCollectionContextMenu(collection: collection))
  }
}

struct LibraryDownloadProgressView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack {
            Text(app.libraryDownload.status == .queued
              ? String(localized: "Waiting to download") : String(localized: "Downloading library"))
            Spacer()
            Text("\(app.libraryDownload.percentage) %").monospacedDigit()
          }
          ProgressView(value: app.libraryDownload.fraction)
          LabeledContent("Songs downloaded", value: "\(app.libraryDownload.completed) / \(app.libraryDownload.total)")
          if app.libraryDownload.failed > 0 {
            LabeledContent("Failed downloads", value: "\(app.libraryDownload.failed)")
            Button("Download Failed Songs") { app.libraryDownload.retryFailed(app: app) }
              .disabled(app.libraryDownload.active)
              .accessibilityIdentifier("retry-failed-library-downloads")
          }
          if app.libraryDownload.active {
            Button("Cancel Download", role: .destructive) { app.libraryDownload.cancel() }
          } else if app.libraryDownload.status == .cancelled {
            Text("Download cancelled")
          } else {
            Label("Downloads finished", systemImage: "checkmark.circle")
          }
        } footer: {
          if app.libraryDownload.active {
            Text(app.libraryDownload.systemProgressAvailable
              ? String(localized: "You can leave the app. Progress is also shown in the Live Activity.")
              : String(localized: "You can keep using the app. Keep Amber open until downloads finish."))
          } else if app.libraryDownload.failed > 0 {
            Text("You can start again to retry missing songs. Completed downloads will be kept.")
          }
        }
        if !app.libraryDownload.failures.isEmpty {
          Section("Failed downloads") {
            ForEach(app.libraryDownload.failures) { failure in
              VStack(alignment: .leading, spacing: 4) {
                Text(failure.song.title).font(.headline)
                Text(failure.song.artist).font(.subheadline).foregroundStyle(.secondary)
                Text(failure.message).font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
      }.navigationTitle("Library Downloads").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }.tint(app.accentColor)
  }
}

struct LibraryAlbumPinControl: View {
  @Environment(AppModel.self) private var app
  let collectionID: String
  private var pinned: Bool { app.isLibraryAlbumPinned(collectionID) }
  var body: some View {
    Button { app.toggleLibraryAlbumPin(collectionID) } label: {
      Label(LocalizedStringKey(pinned ? "Unpin Album" : "Pin Album"),
        systemImage: pinned ? "pin.slash" : "pin")
    }.accessibilityIdentifier("libraryPinToggle-" + collectionID)
  }
}

private struct LibraryPinnedItems: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Namespace private var transitions
  @State private var availableWidth: CGFloat = 350
  @State private var working: String?
  @State private var failure: String?
  let pins: [PinnedLibraryItem]
  private var tileWidth: CGFloat { min(109, max(64, (availableWidth - 24) / 3)) }
  var body: some View {
    VStack(spacing: 20) {
      ForEach(stride(from: 0, to: pins.count, by: 3).map { $0 }, id: \.self) { offset in
        HStack(spacing: 0) {
          Spacer(minLength: 0)
          HStack(alignment: .top, spacing: 12) {
            ForEach(Array(pins[offset..<min(offset + 3, pins.count)])) { item in
              pinLink(item)
            }
          }
          Spacer(minLength: 0)
        }
      }
    }.frame(maxWidth: .infinity).background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in availableWidth = width }
      }
    }.accessibilityElement(children: .contain).accessibilityIdentifier("libraryPinnedAlbums")
      .alert("Couldn’t start playback", isPresented: Binding(
        get: { failure != nil }, set: { if !$0 { failure = nil } })) {
          Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
  }
  private func pinLink(_ item: PinnedLibraryItem) -> some View {
    Group {
      if item.action == .view {
        switch item {
        case .album(let album):
          NavigationLink(value: LibraryDestination(.collection(album.collection), namespace: transitions)) {
            tile(item)
          }
        case .playlist(let playlist, _):
          NavigationLink(value: LibraryDestination(.playlist(playlist))) { tile(item) }
        }
      } else {
        Button { perform(item, shuffled: item.action == .shuffle) } label: { tile(item) }
      }
    }.buttonStyle(.plain).accessibilityIdentifier("libraryPin-" + item.id)
      .accessibilityValue(Text(LocalizedStringKey(item.title(for: item.action))))
      .disabled(working != nil)
      .contextMenu {
        Button { perform(item, shuffled: false) } label: { Label("Play", systemImage: "play") }
        Button { perform(item, shuffled: true) } label: { Label("Shuffle", systemImage: "shuffle") }
        Divider()
        Button { perform(item, playNext: true) } label: {
          Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Divider()
        Menu {
          Picker("Tap Action", selection: Binding(get: { item.action }, set: { setAction($0, for: item) })) {
            ForEach(LibraryPinAction.allCases) { action in
              Text(LocalizedStringKey(item.title(for: action))).tag(action)
            }
          }
        } label: {
          Label("Tap Action", systemImage: "hand.tap")
          Text(LocalizedStringKey(item.title(for: item.action)))
        }.accessibilityIdentifier("libraryPinTapAction")
        Divider()
        switch item {
        case .album(let album): LibraryAlbumPinControl(collectionID: album.id)
        case .playlist(let playlist, _):
          Button { app.togglePinnedPlaylist(playlist.id) } label: {
            Label("Unpin Playlist", systemImage: "pin.slash")
          }.accessibilityIdentifier("libraryPlaylistUnpin-" + playlist.id)
        }
      } preview: {
        HStack(spacing: 16) {
          artwork(item).frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 14))
          VStack(alignment: .leading, spacing: 3) {
            Text(item.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
            Text(item.subtitle).font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }.padding(16).frame(width: 344).background(Color(.systemBackground))
      }.tint(.primary)
  }
  @ViewBuilder private func artwork(_ item: PinnedLibraryItem) -> some View {
    switch item {
    case .album(let album): Artwork(url: album.collection.artworkURL, radius: 8)
    case .playlist(let playlist, _):
      if case .local(let row) = playlist {
        PlaylistCoverArtwork(name: row.name, style: row.appearance?.style, url: row.artworkURL)
      } else { PlaylistLibraryArtwork(url: playlist.artwork, favoriteSongs: playlist.isFavorites) }
    }
  }
  private func tile(_ item: PinnedLibraryItem) -> some View {
    VStack(spacing: 4) {
      artwork(item).frame(width: tileWidth, height: tileWidth)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .modifier(LibraryZoomSource(id: item.id, namespace: transitions))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
      HStack(spacing: 3) {
        if item.action != .view {
          Image(systemName: item.action == .play ? "play.fill" : "shuffle").font(.system(size: 9))
        }
        Text(item.title).font(.system(size: 12)).lineLimit(1)
      }
    }.frame(width: tileWidth).contentShape(Rectangle())
  }
  private func setAction(_ action: LibraryPinAction, for item: PinnedLibraryItem) {
    switch item {
    case .album(let album): app.setLibraryAlbumPinAction(action, id: album.id)
    case .playlist(let playlist, _): app.setPinnedPlaylistAction(action, id: playlist.id)
    }
  }
  private func perform(_ item: PinnedLibraryItem, shuffled: Bool = false, playNext: Bool = false) {
    guard working == nil else { return }
    working = item.id
    Task { @MainActor in
      defer { working = nil }
      do {
        let songs: [Song]
        switch item {
        case .album(let album):
          let saved = app.browsingLibrarySnapshot.tracks(in: album.collection)
          songs = await app.libraryTracksInAlbumOrder(album.collection, tracks: saved)
        case .playlist(let playlist, _): songs = try await app.songsForPinnedPlaylist(playlist)
        }
        try Task.checkCancellation()
        guard !songs.isEmpty else { return }
        if playNext { player.addToQueue(songs, playNext: true) }
        else {
          player.shuffle = shuffled
          player.playQueue(songs, start: shuffled ? Int.random(in: songs.indices) : 0, source: item.title)
        }
      } catch is CancellationError {} catch { failure = error.localizedDescription }
    }
  }
}

enum MusicLibraryCategory: String, CaseIterable {
  case playlists = "Playlists", artists = "Artists", albums = "Albums", songs = "Songs"
}

struct MusicLibraryBrowser: View {
  @State private var gridRoute: GridRoute?
  @Environment(AppModel.self) private var app
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let category: MusicLibraryCategory
  var importsOnly = false
  @State private var query = ""
  @State private var creatingPlaylist = false
  private var preferences: LibraryPlaylistPreferences { app.settings.libraryPlaylistPreferences ?? .init() }
  private var favoriteSongs: [Song] {
    app.browsingMusicLibrary.songs.map(\.song).filter { app.isMusicLibraryFavorite($0) }
  }
  private var playlists: [LibraryPlaylistEntry] {
    let rows = LibraryPlaylistEntry.merged(library: app.musicLibrary, local: app.playlists,
      account: app.accountPlaylists, favorites: favoriteSongs)
    let downloadedCollections = Set(app.downloadCollections.filter {
      !$0.availableSongs(in: app.downloads).isEmpty
    }.map(\.id))
    return preferences.selectPlaylists(rows, query: query,
      favorites: app.musicLibrary.favoriteCollectionIDs ?? [],
      downloadedSongIDs: Set(app.downloads.map(\.id)), downloadedCollectionIDs: downloadedCollections,
      library: app.browsingMusicLibrary)
  }
  private var toolbarTint: Color { colorScheme == .dark ? .white : .black }
  var body: some View {
    if category == .songs { LibrarySongsBrowser(importsOnly: importsOnly) }
    else if category == .artists { LibraryArtistsBrowser(importsOnly: importsOnly) }
    else if category == .albums { LibraryAlbumsBrowser(importsOnly: importsOnly) }
    else { playlistBrowser }
  }
  private var playlistBrowser: some View {
    let playlists = self.playlists
    return List {
      if preferences.grid == true {
        ForEach(stride(from: 0, to: playlists.count, by: 2).map { $0 }, id: \.self) { offset in
          HStack(alignment: .top, spacing: 12) {
            playlistLink(playlists[offset], grid: true)
            if offset + 1 < playlists.count { playlistLink(playlists[offset + 1], grid: true) }
            else { Color.clear.frame(maxWidth: .infinity) }
          }.listRowSeparator(.hidden).listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 20, trailing: 20))
        }
      } else {
        ForEach(playlists) { playlist in
          playlistLink(playlist, grid: false)
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            .listRowSeparator(.hidden, edges: .top)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + 76 }
        }
      }
    }.listStyle(.plain)
      .navigationDestination(item: $gridRoute) { $0.screen() }
      .navigationTitle("Playlists").navigationBarTitleDisplayMode(.large)
      .searchable(text: $query, prompt: "Search playlists")
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button { creatingPlaylist = true } label: { Image(systemName: "plus").foregroundStyle(toolbarTint) }
            .accessibilityLabel("New Playlist").accessibilityIdentifier("library-playlists-create")
          Menu {
            ForEach(LibraryPlaylistFilter.allCases) { filter in
              Toggle(isOn: Binding(get: { preferences.filter == filter }, set: { _ in update { $0.filter = filter } })) {
                Label(LocalizedStringKey(filter.rawValue), systemImage: filter.symbol)
              }
            }
          } label: { Image(systemName: "line.3.horizontal.decrease").foregroundStyle(toolbarTint) }
            .accessibilityLabel("Filter playlists").accessibilityIdentifier("library-playlists-filter")
        }
        if #available(iOS 26.0, *) { ToolbarSpacer(.fixed, placement: .topBarTrailing) }
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            Toggle(isOn: Binding(get: { preferences.grid == true }, set: { _ in update { $0.grid = true } })) {
              Label("Grid", systemImage: "square.grid.2x2")
            }
            Toggle(isOn: Binding(get: { preferences.grid != true }, set: { _ in update { $0.grid = false } })) {
              Label("List", systemImage: "list.bullet")
            }
            Divider()
            ForEach(LibraryPlaylistSort.allCases) { sort in
              Button { update { $0.select(sort) } } label: {
                if preferences.sort == sort {
                  Label(LocalizedStringKey(sort.rawValue), systemImage: preferences.descending ? "arrow.down" : "arrow.up")
                } else { Text(LocalizedStringKey(sort.rawValue)) }
              }
            }
          } label: { Image(systemName: "ellipsis").foregroundStyle(toolbarTint) }
            .accessibilityLabel("Sort playlists").accessibilityIdentifier("library-playlists-sort")
        }
      }.tint(toolbarTint)
      .task { await app.loadAccountPlaylists() }
      .overlay {
        if playlists.isEmpty {
          if !query.isEmpty { ContentUnavailableView.search(text: query) }
          else {
            ContentUnavailableView(preferences.filter == .downloaded ? "No Downloaded Playlists" : "No Favorite Playlists",
              systemImage: preferences.filter.symbol,
              description: Text("Playlists matching this library filter will appear here."))
          }
        }
      }
      .sheet(isPresented: $creatingPlaylist) { NavigationStack { NewMusicPlaylistView() }.tint(app.accentColor) }
  }
  @ViewBuilder private func playlistLink(_ playlist: LibraryPlaylistEntry, grid: Bool) -> some View {
    Group {
      if grid {
        Button {
          gridRoute = GridRoute(id: playlist.id) {
            AnyView(LibraryDestinationView(destination: LibraryDestination(.playlist(playlist))))
          }
        } label: {
          LibraryPlaylistSummary(playlist: playlist, grid: true).contentShape(Rectangle())
        }.buttonStyle(.plain)
      } else {
        NavigationLink(value: LibraryDestination(.playlist(playlist))) {
          LibraryPlaylistSummary(playlist: playlist, grid: false)
        }.buttonStyle(.plain)
      }
    }.accessibilityIdentifier("libraryPlaylist-" + playlist.id)
      .modifier(LibraryPlaylistContextMenu(playlist: playlist))
  }
  private func update(_ edit: (inout LibraryPlaylistPreferences) -> Void) {
    var value = preferences
    edit(&value)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
      app.settings.libraryPlaylistPreferences = value
    }
    app.save()
  }
}

private struct LibraryPlaylistSummary: View {
  @Environment(AppModel.self) private var app
  let playlist: LibraryPlaylistEntry
  let grid: Bool
  private var favorite: Bool {
    playlist.isFavorites || app.musicLibrary.favoriteCollectionIDs?.contains(playlist.favoriteID) == true
  }
  private var title: String { playlist.isFavorites ? String(localized: "Favorite Songs") : playlist.title }
  var body: some View {
    if grid {
      VStack(alignment: .leading, spacing: 6) {
        artwork.aspectRatio(1, contentMode: .fit)
        HStack(spacing: 4) {
          Text(title).font(.system(size: 13)).foregroundStyle(.primary).lineLimit(1)
          if favorite { star }
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    } else {
      HStack(spacing: 12) {
        artwork.frame(width: 64, height: 64)
        Text(title).font(.system(size: 17)).foregroundStyle(.primary).lineLimit(2)
      }.overlay(alignment: .leading) { if favorite { star.offset(x: -13) } }
    }
  }
  private var star: some View {
    Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(app.accentColor)
  }
  @ViewBuilder private var artwork: some View {
    if case .local(let row) = playlist {
      PlaylistCoverArtwork(name: row.name, style: row.appearance?.style, url: row.artworkURL)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    } else { PlaylistLibraryArtwork(url: playlist.artwork, favoriteSongs: playlist.isFavorites) }
  }
}

struct PlaylistLibraryArtwork: View {
  @Environment(AppModel.self) private var app
  let url: URL?
  var favoriteSongs = false
  var body: some View {
    if favoriteSongs {
      GeometryReader { geometry in
        RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.94))
          .overlay { Image(systemName: "star.fill").resizable().scaledToFit()
            .foregroundStyle(app.accentColor).padding(geometry.size.width * 0.2) }
      }
    } else { Artwork(url: url, radius: 5) }
  }
}

private struct FavoriteSongsPlaylistView: View {
  @Environment(AppModel.self) private var app
  private var songs: [Song] { app.browsingMusicLibrary.songs.map(\.song).filter { app.isMusicLibraryFavorite($0) } }
  var body: some View {
    ReleaseDetailView(page: DetailPage(browseId: LibraryPlaylistEntry.favoritesID,
      title: String(localized: "Favorite Songs"), subtitle: "", kind: .playlist,
      songs: songs, sections: []), favoritesPlaylist: true)
  }
}

struct MusicLibraryAlbumView: View {
  @Environment(AppModel.self) private var app
  let collection: LibraryCollectionRecord
  var importsOnly = false
  private var currentCollection: LibraryCollectionRecord {
    app.librarySnapshot(importsOnly: importsOnly).collectionsByID[collection.id] ?? collection
  }
  private var scopedLibrary: MusicLibrary {
    app.librarySnapshot(importsOnly: importsOnly).library
  }
  var body: some View {
    if !importsOnly, collection.kind == .album, let id = collection.browseID,
      collection.songIDs.isEmpty, collection.isEntireAlbumRequested == true,
      app.accountLibrary.collections.contains(where: { $0.id == collection.id }) {
      DetailView(id: id)
    } else {
      ReleaseDetailView(page: DetailPage(
      browseId: currentCollection.browseID ?? currentCollection.id,
      title: currentCollection.title, subtitle: currentCollection.artist,
      thumbnailURL: currentCollection.artworkURL, kind: currentCollection.kind,
      songs: app.librarySnapshot(importsOnly: importsOnly).tracks(in: currentCollection), sections: [], description: nil),
      libraryCollection: currentCollection)
    }
  }
}

private struct DownloadedReleaseView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  let collection: DownloadedMusicCollection
  var onTransfers: (() -> Void)? = nil
  var body: some View {
    let records = Dictionary(app.downloads.map { ($0.id, $0.song) }, uniquingKeysWith: { first, _ in first })
    let local = app.playlists.first { LibraryPlaylistEntry.localID($0.id) == collection.id }
    let ids = local?.songs.map(\.id) ?? app.downloadCollections.first { $0.id == collection.id }?.videoIDs ?? collection.songs.map(\.id)
    let songs = ids.compactMap { records[$0] }
    let known = app.browsingLibrarySnapshot.collectionsByID[MusicLibrary.collectionID(collection.id)]
      ?? app.browsingLibrarySnapshot.collectionsByID[collection.id]
    let catalogueID = collection.id.hasPrefix("MPRE") || collection.id.hasPrefix("OLAK") || collection.id.hasPrefix("VL")
      ? collection.id : nil
    let metadata = known ?? LibraryCollectionRecord(id: catalogueID.map(MusicLibrary.collectionID) ?? collection.id,
      browseID: catalogueID, kind: collection.kind, title: collection.title, artist: collection.subtitle,
      artworkURL: collection.artworkURL, songIDs: songs.map(\.id), addedAt: .distantPast)
    ReleaseDetailView(page: DetailPage(browseId: collection.id, title: local?.name ?? collection.title,
      subtitle: collection.subtitle, thumbnailURL: collection.artworkURL, kind: collection.kind,
      songs: songs, sections: []), libraryCollection: metadata, localPlaylistID: local?.id, onTransfers: onTransfers)
      .accessibilityIdentifier("downloadedRelease-" + collection.id)
      .onChange(of: songs.map(\.id), initial: true) { _, ids in if ids.isEmpty { dismiss() } }
  }
}

private struct LibraryArtistsBrowser: View {
  @Environment(AppModel.self) private var app
  var importsOnly = false
  @Environment(PlayerModel.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  private var filter: LibrarySongFilter { app.settings.libraryArtistFilter ?? .all }
  private var artists: [LibraryArtistRecord] {
    let downloads = Set(app.downloads.map(\.id))
    return app.librarySnapshot(importsOnly: importsOnly).artists.compactMap { artist in
      let name = artist.browseID.flatMap { app.libraryArtistProfiles[$0]?.title } ?? artist.name
      guard query.isEmpty || name.localizedCaseInsensitiveContains(query) else { return nil }
      if filter == .favorites && app.musicLibrary.favoriteArtistIDs?.contains(artist.id) != true { return nil }
      if filter == .downloaded && !artist.songs.contains(where: { $0.isLocal || downloads.contains($0.id) }) { return nil }
      return LibraryArtistRecord(id: artist.id, browseID: artist.browseID, name: name, songs: artist.songs)
    }.sorted {
      let comparison = LibraryCollation.key($0.name).localizedStandardCompare(LibraryCollation.key($1.name))
      return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
    }
  }
  private var sections: [(letter: String, artists: [LibraryArtistRecord])] {
    let grouped = Dictionary(grouping: artists) { LibraryCollation.letter($0.name) }
    return grouped.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }
      .map { ($0, grouped[$0] ?? []) }
  }
  private var scopedLibrary: MusicLibrary {
    app.librarySnapshot(importsOnly: importsOnly).library
  }
  var body: some View {
    List {
      ForEach(sections, id: \.letter) { section in
        Section {
          ForEach(section.artists) { artist in
            NavigationLink(value: LibraryDestination(.artist(artist), importsOnly: importsOnly)) {
              HStack(spacing: 12) {
                LibraryArtistPortrait(artist: artist).frame(width: 48, height: 48)
                Text(artist.name).font(.system(size: 17)).lineLimit(1)
              }
            }.accessibilityIdentifier("libraryArtist-" + artist.id)
              .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
              .overlay(alignment: .leading) {
                if app.musicLibrary.favoriteArtistIDs?.contains(artist.id) == true {
                  Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(app.accentColor).offset(x: -13)
                }
              }
              .contextMenu {
                Button { app.toggleMusicLibraryArtistFavorite(artist) } label: {
                  Label(LocalizedStringKey(app.musicLibrary.favoriteArtistIDs?.contains(artist.id) == true
                    ? "Undo Favorite" : "Favorite"), systemImage: "star.fill")
                }
                if let id = artist.browseID {
                  NavigationLink(value: CatalogueDestination(id: id)) { Label("View artist", systemImage: "music.mic") }
                }
                Divider()
                Button { player.addToQueue(artist.songs, playNext: true) } label: {
                  Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
                }.disabled(artist.songs.isEmpty)
                Button { player.addToQueue(artist.songs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
                  .disabled(artist.songs.isEmpty)
              }
          }
        } header: {
          Text(section.letter).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.primary).textCase(nil)
        }.modifier(LibrarySectionIndex(letter: section.letter))
      }
    }.listStyle(.plain)
      .navigationTitle("Artists").navigationBarTitleDisplayMode(.large)
      .searchable(text: $query, prompt: "Search artists")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            filterOption(.all, title: "All Artists", symbol: "music.mic")
            Divider()
            filterOption(.favorites, title: "Favorites", symbol: "star")
            filterOption(.downloaded, title: "Downloads", symbol: "arrow.down.circle")
          } label: {
            Image(systemName: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
          }.tint(.primary).accessibilityLabel("Filter artists")
        }
      }
      .overlay {
        if artists.isEmpty {
          if !query.isEmpty { ContentUnavailableView.search(text: query) }
          else { ContentUnavailableView("No Artists", systemImage: "music.mic", description: Text("Artists in your library will appear here.")) }
        }
      }
  }
  private func filterOption(_ value: LibrarySongFilter, title: String, symbol: String) -> some View {
    Toggle(isOn: Binding(get: { filter == value }, set: { _ in
      withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
        app.settings.libraryArtistFilter = value
      }
      app.save()
    })) { Label(LocalizedStringKey(title), systemImage: symbol) }
  }
}

private struct LibraryArtistPortrait: View {
  @Environment(AppModel.self) private var app
  let artist: LibraryArtistRecord
  private var url: URL? {
    artist.browseID.flatMap { app.libraryArtistProfiles[$0]?.thumbnailURL }
      ?? app.musicLibrary.favoriteArtistProfiles?[artist.id]?.thumbnailURL
  }
  var body: some View {
    ZStack {
      Circle().fill(Color(.secondarySystemBackground))
      Image(systemName: "person.fill").font(.system(size: 24)).foregroundStyle(.secondary)
      if let url { Artwork(url: url, radius: 0, showPlaceholderIcon: false).clipShape(Circle()) }
    }.clipShape(Circle()).task(id: artist.browseID) { await app.loadLibraryArtistProfile(artist) }
  }
}

private struct MusicLibraryArtistView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let artist: LibraryArtistRecord
  var importsOnly = false
  var downloadsOnly = false
  var onTransfers: (() -> Void)? = nil
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var preferences: LibraryArtistAlbumPreferences { app.settings.libraryArtistAlbums ?? LibraryArtistAlbumPreferences() }
  @Namespace private var transitions
  private var albums: [LibraryCollectionRecord] {
    let ids = Set(artist.songs.map(\.id))
    return snapshot.albums.filter { $0.songIDs.contains(where: ids.contains) }
      .sorted {
        let comparison = LibraryCollation.key($0.title).localizedStandardCompare(LibraryCollation.key($1.title))
        if comparison == .orderedSame { return $0.id < $1.id }
        return comparison == (preferences.descending ? .orderedDescending : .orderedAscending)
      }
  }
  private var scopedLibrary: MusicLibrary {
    snapshot.library
  }
  private var snapshot: MusicLibrarySnapshot {
    downloadsOnly ? app.downloadedMusicSnapshot.librarySnapshot : app.librarySnapshot(importsOnly: importsOnly)
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        VStack(spacing: 10) {
          LibraryArtistPortrait(artist: artist).frame(width: 88, height: 88)
          if let id = artist.browseID {
            NavigationLink(value: CatalogueDestination(id: id)) {
              HStack(spacing: 4) {
                Text(artist.name).font(.system(size: 28, weight: .bold))
                Image(systemName: "chevron.right").font(.system(size: 22, weight: .semibold)).foregroundStyle(.secondary)
              }
            }.buttonStyle(.plain)
          } else { Text(artist.name).font(.system(size: 28, weight: .bold)) }
        }.frame(maxWidth: .infinity).padding(.bottom, 16)
        HStack(spacing: 16) {
          artistPlayButton("Play", symbol: "play.fill") { player.playQueue(artist.songs, source: artist.name) }
          artistPlayButton("Shuffle", symbol: "shuffle") { player.playShuffled(artist.songs, source: artist.name) }
        }.padding(.bottom, 24)
        if preferences.grid {
          LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 20) {
          ForEach(albums) { album in
            albumLink(album, grid: true) {
              VStack(alignment: .leading, spacing: 4) {
                Artwork(url: album.artworkURL, radius: 6).aspectRatio(1, contentMode: .fit)
                  .modifier(LibraryZoomSource(id: album.id, namespace: transitions))
                Text(album.title).font(.system(size: 13)).lineLimit(1)
                if let year = album.releaseYear {
                  Text(String(year)).font(.system(size: 13)).foregroundStyle(.secondary)
                }
              }
            }.buttonStyle(.plain).accessibilityIdentifier("libraryArtistAlbum-" + album.id)
          }
          }
        } else {
          LazyVStack(spacing: 0) {
            ForEach(albums) { album in
              albumLink(album, grid: false) {
                HStack(spacing: 12) {
                  Artwork(url: album.artworkURL, radius: 5).frame(width: 60, height: 60)
                  Text(album.title).font(.system(size: 17)).lineLimit(2)
                  Spacer()
                  Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
                }.padding(.vertical, 8)
              }.buttonStyle(.plain).accessibilityIdentifier("libraryArtistAlbum-" + album.id)
              Divider().padding(.leading, 72)
            }
          }
        }
      }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 20)
    }.navigationBarTitleDisplayMode(.inline)
      .modifier(DownloadedArtistNavigation(enabled: downloadsOnly))
      .modifier(DownloadedTransfersToolbar(onTransfers: onTransfers))
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          Button { app.toggleMusicLibraryArtistFavorite(artist) } label: {
            Image(systemName: app.musicLibrary.favoriteArtistIDs?.contains(artist.id) == true ? "star.fill" : "star").foregroundStyle(Color.primary)
          }.accessibilityLabel(app.musicLibrary.favoriteArtistIDs?.contains(artist.id) == true ? "Undo Favorite" : "Favorite")
          Menu {
            ControlGroup {
              Button { app.toggleMusicLibraryArtistFavorite(artist) } label: {
                Label(LocalizedStringKey(app.musicLibrary.favoriteArtistIDs?.contains(artist.id) == true ? "Undo Favorite" : "Favorite"), systemImage: "star.fill")
              }
              if let id = artist.browseID, let url = URL(string: "https://music.youtube.com/channel/" + id) {
                ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up.fill") }
              }
            }
            if let seed = artist.songs.first(where: \.isYouTube) {
              Divider()
              Button { player.playRadio(seed) } label: { Label("Create Station", systemImage: "dot.radiowaves.left.and.right") }
            }
            if let id = artist.browseID {
              Divider()
              NavigationLink(value: CatalogueDestination(id: id)) { Label("View artist", systemImage: "music.mic") }
            }
            Divider()
            Toggle(isOn: Binding(get: { preferences.grid }, set: { _ in update { $0.grid = true } })) {
              Label("Grid", systemImage: "square.grid.2x2")
            }
            Toggle(isOn: Binding(get: { !preferences.grid }, set: { _ in update { $0.grid = false } })) {
              Label("List", systemImage: "list.bullet")
            }
            Divider()
            Toggle(isOn: Binding(get: { true }, set: { _ in update { $0.descending.toggle() } })) {
              Text("Title")
              Text(preferences.descending ? "Z–A" : "A–Z")
            }
            Divider()
            Button { player.addToQueue(artist.songs, playNext: true) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
            Button { player.addToQueue(artist.songs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
          } label: { Image(systemName: "ellipsis") }.tint(.primary).accessibilityLabel("Artist options")
        }
      }
  }
  @ViewBuilder
  private func albumLink<Label: View>(_ album: LibraryCollectionRecord, grid: Bool,
    @ViewBuilder label: () -> Label) -> some View {
    if downloadsOnly {
      NavigationLink {
        let snapshot = app.downloadedMusicSnapshot
        let downloaded = snapshot.albums.first { $0.id == (album.browseID ?? album.id) }
          ?? DownloadedMusicCollection(id: album.browseID ?? album.id, title: album.title,
            subtitle: album.artist, artworkURL: album.artworkURL, kind: album.kind,
            songs: snapshot.librarySnapshot.tracks(in: album))
        DownloadedReleaseView(collection: downloaded, onTransfers: onTransfers)
      } label: { label() }
    } else {
      NavigationLink(value: LibraryDestination(.collection(album), namespace: grid ? transitions : nil,
        importsOnly: importsOnly)) { label() }
    }
  }
  private func update(_ edit: (inout LibraryArtistAlbumPreferences) -> Void) {
    var next = preferences
    edit(&next)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
      app.settings.libraryArtistAlbums = next
    }
    app.save()
  }
  private func artistPlayButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
        Text(LocalizedStringKey(title)).font(.system(size: 17, weight: .semibold))
      }.foregroundStyle(app.accentColor).frame(maxWidth: .infinity).frame(height: 46)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }.buttonStyle(.plain)
  }
}

private struct DownloadedArtistNavigation: ViewModifier {
  let enabled: Bool
  @ViewBuilder func body(content: Content) -> some View {
    if enabled { content.catalogueDestinations() }
    else { content }
  }
}

private struct LibrarySongsBrowser: View {
  @Environment(AppModel.self) private var app
  var importsOnly = false
  @Environment(PlayerModel.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  private var preferences: LibrarySongPreferences { app.settings.librarySongPreferences ?? LibrarySongPreferences() }
  private var records: [LibrarySongRecord] { scopedLibrary.songs }
  private var songs: [Song] {
    let favorites = Set(records.filter { app.isMusicLibraryFavorite($0.song) }.map(\.id))
    let selected = preferences.selectSongs(records, query: query, favorites: favorites, downloads: Set(app.downloads.map(\.id)))
    return importsOnly ? (app.settings.localMusicSort ?? .titleAscending).ordered(selected) : selected
  }
  private func sections(for songs: [Song]) -> [(letter: String, songs: [Song])] {
    let grouped = Dictionary(grouping: songs) {
      LibraryCollation.letter(!importsOnly && preferences.sort == .artist ? $0.artist : $0.title)
    }
    let sorted = grouped.keys.sorted {
      if $0 == "#" { return false }; if $1 == "#" { return true }
      return $0.localizedStandardCompare($1) == .orderedAscending
    }
    let descending = importsOnly ? app.settings.localMusicSort == .titleDescending : preferences.descending
    return (descending ? sorted.reversed() : sorted).map { ($0, grouped[$0] ?? []) }
  }
  private var scopedLibrary: MusicLibrary {
    app.librarySnapshot(importsOnly: importsOnly).library
  }
  var body: some View {
    let songs = self.songs
    List {
      if !songs.isEmpty {
        HStack(spacing: 16) {
          playButton("Play", symbol: "play.fill") { player.playQueue(songs, source: importsOnly ? "Local Music" : "Library") }
          playButton("Shuffle", symbol: "shuffle") { player.playShuffled(songs, source: importsOnly ? "Local Music" : "Library") }
        }.listRowSeparator(.hidden).listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
      }
      if importsOnly && app.settings.localMusicGrid == true {
        ForEach(stride(from: 0, to: songs.count, by: 2).map { $0 }, id: \.self) { index in
          HStack(alignment: .top, spacing: 16) {
            importedSongCard(songs[index])
            if index + 1 < songs.count { importedSongCard(songs[index + 1]) }
            else { Color.clear.frame(maxWidth: .infinity) }
          }.listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 8, trailing: 20))
            .listRowSeparator(.hidden)
        }
      } else if orderedByDate {
        ForEach(songs) { song in LibraryMusicRow(song: song, context: songs, source: importsOnly ? "Local Music" : "Library") }
      } else {
        ForEach(sections(for: songs), id: \.letter) { section in
          Section {
            ForEach(section.songs) { song in LibraryMusicRow(song: song, context: songs, source: importsOnly ? "Local Music" : "Library") }
          } header: {
            Text(section.letter).font(.system(size: 16, weight: .semibold))
              .foregroundStyle(Color.primary).textCase(nil)
          }.modifier(LibrarySectionIndex(letter: section.letter))
        }
      }
    }.listStyle(.plain)
      .navigationTitle("Songs").navigationBarTitleDisplayMode(.large)
      .searchable(text: $query, prompt: "Search songs")
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          Menu {
            filterChoice(.all)
            Divider()
            filterChoice(.favorites)
            filterChoice(.downloaded)
          } label: {
            Image(systemName: preferences.filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
          }.accessibilityLabel("Filter songs").accessibilityIdentifier("librarySongsFilter")
          if importsOnly { ImportedLibraryOptions() }
          else { Menu {
            ForEach(LibrarySongSort.allCases) { option in
              Toggle(isOn: Binding(get: { preferences.sort == option }, set: { _ in
                update { $0.select(option) }
              })) {
                Text(LocalizedStringKey(option.rawValue))
                if preferences.sort == option {
                  Text(option == .dateAdded
                    ? (preferences.descending ? "Newest First" : "Oldest First")
                    : (preferences.descending ? "Z–A" : "A–Z"))
                }
              }
            }
          } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel("Sort songs").accessibilityIdentifier("librarySongsSort") }
        }
      }.tint(.primary)
      .overlay {
        if songs.isEmpty {
          if !query.isEmpty { ContentUnavailableView.search(text: query) }
          else {
            ContentUnavailableView(
              preferences.filter == .favorites ? "No Favorite Songs" : preferences.filter == .downloaded ? "No Downloaded Songs" : "No Songs",
              systemImage: preferences.filter.symbol,
              description: Text("Songs matching this library filter will appear here."))
          }
        }
      }
  }
  private var orderedByDate: Bool {
    importsOnly ? (app.settings.localMusicSort == .dateAdded || app.settings.localMusicSort == .dateModified)
      : preferences.sort == .dateAdded
  }
  private func importedSongCard(_ song: Song) -> some View {
    Button {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      player.play(song, context: songs, source: "Local Music")
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        Artwork(url: song.thumbnailURL, radius: 6).aspectRatio(1, contentMode: .fit)
          .overlay { SongArtworkPlaybackOverlay(songID: song.id, radius: 6) }
        HStack(spacing: 4) {
          Text(song.title).font(.system(size: 13)).lineLimit(1)
          if song.isExplicit == true { ExplicitBadge() }
        }
        Text(song.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
      }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("importedSong-" + song.id)
      .accessibilityLabel("Play " + song.title).songContextMenu(song: song)
  }
  private func filterChoice(_ filter: LibrarySongFilter) -> some View {
    Toggle(isOn: Binding(get: { preferences.filter == filter }, set: { _ in update { $0.filter = filter } })) {
      Label(LocalizedStringKey(filter.rawValue), systemImage: filter.symbol)
    }
  }
  private func update(_ edit: (inout LibrarySongPreferences) -> Void) {
    var value = preferences
    edit(&value)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
      app.settings.librarySongPreferences = value
    }
    app.save()
  }
  private func playButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
        Text(LocalizedStringKey(title)).font(.system(size: 17, weight: .semibold))
      }.foregroundStyle(app.accentColor).frame(maxWidth: .infinity).frame(height: 46)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }.buttonStyle(.plain)
  }
}

private struct LibraryMusicRow: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let song: Song
  let context: [Song]
  var source = "Library"
  var playbackSong: Song? = nil
  var selecting = false
  var selected = false
  var onSelect: () -> Void = {}
  var downloaded = false
  @State private var playlist = false
  var body: some View {
    HStack(spacing: 12) {
      Button {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if selecting { onSelect() }
        else { player.play(playbackSong ?? song, context: context, source: source) }
      } label: {
        HStack(spacing: 12) {
          if selecting {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle").foregroundStyle(app.accentColor)
          }
          Artwork(url: song.thumbnailURL, radius: 4).frame(width: 44, height: 44)
            .overlay { SongArtworkPlaybackOverlay(songID: song.id, radius: 4) }
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
              Text(song.title).lineLimit(1)
              if song.isExplicit == true { ExplicitBadge() }
            }.font(.system(size: 17))
            Text(song.artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier((downloaded ? "downloadTrack-" : "libraryTrack-") + song.id)
        .accessibilityValue(selecting ? (selected ? "Selected" : "Not selected")
          : player.current?.id == song.id ? (player.isPlaying ? "Playing" : "Paused") : "")
      if !selecting { Menu {
        SongNativeActions(song: song, onPlaylist: { playlist = true }, beforeAction: {
          UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }, playbackSong: playbackSong)
        if downloaded && song.isLocal {
          Button("Delete download", systemImage: "trash", role: .destructive) {
            if let record = app.downloads.first(where: { $0.id == song.id }) { app.removeDownload(record) }
          }
        }
      } label: { Image(systemName: "ellipsis").foregroundStyle(.primary).frame(width: 28, height: 44) }
        .tint(.primary).accessibilityLabel("Options for " + song.title)
        .accessibilityIdentifier("songOptions-" + song.id)
      }
    }.overlay(alignment: .leading) {
      if !selecting && app.isMusicLibraryFavorite(song) {
        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(app.accentColor).offset(x: -13)
      }
    }.songContextMenu(song: song, selectionHold: selecting ? onSelect : nil, playbackSong: playbackSong)
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }
      .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
  }
}

private struct LibraryZoomSource: ViewModifier {
  let id: String
  let namespace: Namespace.ID
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *) { content.matchedTransitionSource(id: id, in: namespace) }
    else { content }
  }
}
private struct LibraryZoomDestination: ViewModifier {
  let id: String
  let namespace: Namespace.ID
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *) { content.navigationTransition(.zoom(sourceID: id, in: namespace)) }
    else { content }
  }
}

private struct LibrarySectionIndex: ViewModifier {
  let letter: String?
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 26.0, *) { content.sectionIndexLabel(letter) }
    else { content }
  }
}

private struct LibraryAlbumSummary: View {
  @Environment(AppModel.self) private var app
  let title: String
  let artist: String
  let artworkURL: URL?
  var explicit = false
  var favorite = false
  let grid: Bool
  var zoomID: String? = nil
  var namespace: Namespace.ID? = nil
  var body: some View {
    Group {
      if grid {
        VStack(alignment: .leading, spacing: 4) {
          artwork.aspectRatio(1, contentMode: .fit)
          titleLabel(size: 13)
          Text(artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
      } else {
        HStack(spacing: 12) {
          artwork.frame(width: 60, height: 60)
          VStack(alignment: .leading, spacing: 2) {
            titleLabel(size: 17)
            Text(artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
        }
      }
    }.foregroundStyle(.primary)
  }
  @ViewBuilder private var artwork: some View {
    if let zoomID, let namespace {
      Artwork(url: artworkURL, radius: grid ? 6 : 5)
        .modifier(LibraryZoomSource(id: zoomID, namespace: namespace))
    } else { Artwork(url: artworkURL, radius: grid ? 6 : 5) }
  }
  private func titleLabel(size: CGFloat) -> some View {
    HStack(spacing: 4) {
      if favorite { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(app.accentColor) }
      Text(title).font(.system(size: size)).lineLimit(1)
      if explicit { ExplicitBadge() }
    }
  }
}

private struct LibraryAlbumsBrowser: View {
  @State private var gridRoute: GridRoute?
  @Environment(AppModel.self) private var app
  var importsOnly = false
  @Environment(PlayerModel.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  @State private var availableWidth: CGFloat = 390
  private var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var columnCount: Int { tablet ? max(2, Int((availableWidth - 52) / 176)) : 2 }
  private var sideMargin: CGFloat { tablet ? 34 : 20 }
  @Namespace private var transitions
  private var preferences: LibraryAlbumPreferences {
    var value = app.settings.libraryAlbumPreferences ?? LibraryAlbumPreferences()
    if importsOnly {
      value.grid = app.settings.localMusicGrid ?? false
      value.sort = (app.settings.localMusicSort == .dateAdded || app.settings.localMusicSort == .dateModified) ? .dateAdded : .title
      value.descending = app.settings.localMusicSort == .titleDescending || value.sort == .dateAdded
    }
    return value
  }
  private var library: MusicLibrary { scopedLibrary }
  private var albums: [LibraryCollectionRecord] {
    let downloads = Set(app.downloads.map(\.id) + app.localSongs.map(\.id))
    let selected = preferences.selectAlbums(app.librarySnapshot(importsOnly: importsOnly).albums, query: query,
      favorites: app.musicLibrary.favoriteCollectionIDs ?? [], downloads: downloads)
    guard importsOnly, app.settings.localMusicSort == .dateModified else { return selected }
    return selected.sorted {
      let first = library.tracks(in: $0).compactMap(\.localDateModifiedSeconds).max() ?? -Double.greatestFiniteMagnitude
      let second = library.tracks(in: $1).compactMap(\.localDateModifiedSeconds).max() ?? -Double.greatestFiniteMagnitude
      return first == second ? LibraryCollation.key($0.title) < LibraryCollation.key($1.title) : first > second
    }
  }
  private var songs: [Song] {
    var seen = Set<String>()
    return albums.flatMap { library.tracks(in: $0) }.filter { seen.insert($0.id).inserted }
  }
  private var sections: [(letter: String, albums: [LibraryCollectionRecord])] {
    guard preferences.sort == .title || preferences.sort == .artist else { return [("", albums)] }
    let grouped = Dictionary(grouping: albums) {
      LibraryCollation.letter(preferences.sort == .artist ? $0.artistName : $0.title)
    }
    let letters = grouped.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }
    return (preferences.descending ? letters.reversed() : letters).map { ($0, grouped[$0] ?? []) }
  }
  private var scopedLibrary: MusicLibrary {
    app.librarySnapshot(importsOnly: importsOnly).library
  }
  var body: some View {
    List {
      if !albums.isEmpty && !tablet {
        HStack(spacing: 16) {
          playButton("Play", symbol: "play.fill") { player.playQueue(songs, source: "Library") }
          playButton("Shuffle", symbol: "shuffle") { player.playShuffled(songs, source: "Library") }
        }.listRowSeparator(.hidden).listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
      }
      ForEach(sections, id: \.letter) { section in
        Section {
          if preferences.grid {
            ForEach(stride(from: 0, to: section.albums.count, by: columnCount).map { $0 }, id: \.self) { offset in
              HStack(alignment: .top, spacing: 16) {
                ForEach(0..<columnCount, id: \.self) { column in
                  if offset + column < section.albums.count { albumLink(section.albums[offset + column], grid: true) }
                  else { Color.clear.frame(maxWidth: .infinity) }
                }
              }.listRowSeparator(.hidden).listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: sideMargin, bottom: 20, trailing: sideMargin))
            }
          } else {
            ForEach(section.albums) { album in
              albumLink(album, grid: false)
                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
            }
          }
        } header: {
          if !section.letter.isEmpty {
            Text(section.letter).font(.system(size: 16, weight: .semibold))
              .foregroundStyle(Color.primary).textCase(nil)
          }
        }.modifier(LibrarySectionIndex(letter: section.letter.isEmpty ? nil : section.letter))
      }
    }.listStyle(.plain)
      .navigationDestination(item: $gridRoute) { $0.screen() }
      .background {
        GeometryReader { geometry in
          Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in availableWidth = width }
        }
      }
      .navigationTitle("Albums").navigationBarTitleDisplayMode(.large)
      .searchable(text: $query, prompt: "Search albums")
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          Menu {
            filterChoice(.all, title: "All Albums", symbol: "square.stack")
            Divider()
            filterChoice(.favorites, title: "Favorites", symbol: "star")
            filterChoice(.downloaded, title: "Downloads", symbol: "arrow.down.circle")
          } label: {
            Image(systemName: preferences.filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
          }.accessibilityLabel("Filter albums")
          if importsOnly { ImportedLibraryOptions() }
          else { Menu {
            Toggle(isOn: Binding(get: { preferences.grid }, set: { _ in update { $0.grid = true } })) { Label("Grid", systemImage: "square.grid.2x2") }
            Toggle(isOn: Binding(get: { !preferences.grid }, set: { _ in update { $0.grid = false } })) { Label("List", systemImage: "list.bullet") }
            Divider()
            ForEach(LibraryAlbumSort.allCases) { option in
              Toggle(isOn: Binding(get: { preferences.sort == option }, set: { _ in update { $0.select(option) } })) {
                Text(LocalizedStringKey(option.rawValue))
                if preferences.sort == option {
                  Text(option == .dateAdded || option == .year
                    ? (preferences.descending ? "Newest First" : "Oldest First")
                    : (preferences.descending ? "Z–A" : "A–Z"))
                }
              }
            }
          } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Sort albums") }
        }
      }.tint(.primary)
      .overlay {
        if albums.isEmpty {
          if !query.isEmpty { ContentUnavailableView.search(text: query) }
          else { ContentUnavailableView("No Albums", systemImage: "square.stack", description: Text("Albums in your library will appear here.")) }
        }
      }
  }
  private func filterChoice(_ value: LibrarySongFilter, title: String, symbol: String) -> some View {
    Toggle(isOn: Binding(get: { preferences.filter == value }, set: { _ in update { $0.filter = value } })) {
      Label(LocalizedStringKey(title), systemImage: symbol)
    }
  }
  private func update(_ edit: (inout LibraryAlbumPreferences) -> Void) {
    var next = preferences
    edit(&next)
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
      if importsOnly {
        var shared = app.settings.libraryAlbumPreferences ?? LibraryAlbumPreferences()
        shared.filter = next.filter
        app.settings.libraryAlbumPreferences = shared
      } else { app.settings.libraryAlbumPreferences = next }
    }
    app.save()
  }
  private func playButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
        Text(LocalizedStringKey(title)).font(.system(size: 17, weight: .semibold))
      }.foregroundStyle(app.accentColor).frame(maxWidth: .infinity).frame(height: 46)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }.buttonStyle(.plain)
  }
  private func albumSummary(_ album: LibraryCollectionRecord, grid: Bool) -> some View {
    LibraryAlbumSummary(title: album.title, artist: album.artistName, artworkURL: album.artworkURL,
      explicit: app.librarySnapshot(importsOnly: importsOnly).tracks(in: album).contains { $0.isExplicit == true },
      favorite: app.musicLibrary.favoriteCollectionIDs?.contains(album.id) == true,
      grid: grid, zoomID: album.id, namespace: transitions)
  }
  @ViewBuilder private func albumLink(_ album: LibraryCollectionRecord, grid: Bool) -> some View {
    let destination = LibraryDestination(.collection(album), namespace: transitions, importsOnly: importsOnly)
    Group {
      if grid {
        Button {
          gridRoute = GridRoute(id: album.id) { AnyView(LibraryDestinationView(destination: destination)) }
        } label: {
          albumSummary(album, grid: true).contentShape(Rectangle())
        }.buttonStyle(.plain)
      } else {
        NavigationLink(value: destination) { albumSummary(album, grid: false) }
          .buttonStyle(.plain).navigationLinkIndicatorVisibility(.hidden)
      }
    }.accessibilityIdentifier("libraryAlbums-" + album.id)
      .modifier(LibraryCollectionContextMenu(collection: album))
  }
}

private struct LibraryPlaylistContextMenu: ViewModifier {
  let playlist: LibraryPlaylistEntry
  @ViewBuilder func body(content: Content) -> some View {
    switch playlist {
    case .saved(let collection): content.modifier(LibraryCollectionContextMenu(collection: collection))
    case .local(let playlist): content.modifier(LocalLibraryPlaylistContextMenu(playlist: playlist))
    case .account(let playlist):
      content.collectionContextMenu(target: CollectionActionTarget(id: playlist.browseID,
        title: playlist.title, subtitle: playlist.subtitle, thumbnailURL: playlist.thumbnailURL,
        songs: [], browseID: playlist.browseID, kind: .playlist))
    case .favorites: content
    }
  }
}

private struct LocalLibraryPlaylistContextMenu: ViewModifier {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let playlist: UserPlaylist
  @State private var editing = false
  @State private var addingToPlaylist = false
  @State private var deleting = false
  @State private var pinLimit = false
  @State private var downloading = false
  @State private var downloadError: String?
  private var current: UserPlaylist { app.playlists.first { $0.id == playlist.id } ?? playlist }
  private var id: String { LibraryPlaylistEntry.localID(playlist.id) }
  private var pinned: Bool { app.settings.pinnedPlaylists?.contains(id) == true }
  private var favorite: Bool { app.musicLibrary.favoriteCollectionIDs?.contains(id) == true }
  func body(content: Content) -> some View {
    content.contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 5))
      .contextMenu {
        ControlGroup {
          if current.songs.contains(where: { !$0.isLocal }) {
            Button(action: download) { Label("Download", systemImage: "arrow.down.circle.fill") }
              .disabled(downloading)
          }
          Button { app.toggleMusicLibraryCollectionFavorite(id: id) } label: {
            Label(LocalizedStringKey(favorite ? "Undo Favorite" : "Favorite"), systemImage: "star.fill")
          }
          ShareLink(item: ([current.name] + current.songs.map { $0.title + " - " + $0.artist }).joined(separator: "\n")) {
            Label("Share", systemImage: "square.and.arrow.up.fill")
          }
        }
        Divider()
        Button { player.playQueue(current.songs, source: current.name) } label: {
          Label("Play", systemImage: "play")
        }.disabled(current.songs.isEmpty)
        Button {
          guard !current.songs.isEmpty else { return }
          player.shuffle = true
          player.playQueue(current.songs, start: Int.random(in: current.songs.indices), source: current.name)
        } label: { Label("Shuffle", systemImage: "shuffle") }.disabled(current.songs.isEmpty)
        Divider()
        Button {
          let wasPinned = pinned
          if !app.togglePinnedPlaylist(id) && !wasPinned { pinLimit = true }
        } label: { Label(LocalizedStringKey(pinned ? "Unpin Playlist" : "Pin Playlist"), systemImage: "pin") }
          .accessibilityIdentifier("libraryPlaylistPinToggle-" + id)
        Button { addingToPlaylist = true } label: { Label("Add to playlist", systemImage: "text.badge.plus") }
          .disabled(current.songs.isEmpty)
        Divider()
        Button { player.addToQueue(current.songs, playNext: true) } label: {
          Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }.disabled(current.songs.isEmpty)
        Button { player.addToQueue(current.songs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
          .disabled(current.songs.isEmpty)
        Divider()
        Button { editing = true } label: { Label("Edit Playlist", systemImage: "pencil") }
        Button(role: .destructive) { deleting = true } label: { Label("Delete playlist", systemImage: "trash") }
          .tint(.red)
      }.tint(.primary)
      .sheet(isPresented: $editing) {
        NavigationStack { NewMusicPlaylistView(playlistID: playlist.id) }.tint(app.accentColor)
      }
      .sheet(isPresented: $addingToPlaylist) {
        NavigationStack { AddToPlaylistView(songs: current.songs) }.tint(app.accentColor)
      }
      .alert("Delete playlist?", isPresented: $deleting) {
        Button("Delete playlist", role: .destructive) { app.deletePlaylist(playlist.id) }
        Button("Cancel", role: .cancel) {}
      } message: { Text("This deletes the playlist. Songs in your library and downloaded files are kept.") }
      .alert("Pin limit reached", isPresented: $pinLimit) {
        Button("OK", role: .cancel) {}
      } message: { Text("You can pin up to \(AppModel.maximumPinnedPlaylists) playlists. Unpin one to add another.") }
      .alert("Couldn’t download", isPresented: Binding(
        get: { downloadError != nil }, set: { if !$0 { downloadError = nil } })) {
          Button("OK", role: .cancel) { downloadError = nil }
        } message: { Text(downloadError ?? "") }
  }
  private func download() {
    guard !downloading else { return }
    let snapshot = current
    downloading = true
    Task { @MainActor in
      defer { downloading = false }
      do {
        try await app.downloadAll(DetailPage(browseId: id, title: snapshot.name, subtitle: "",
          thumbnailURL: snapshot.artworkURL, kind: .playlist, songs: snapshot.songs, sections: []))
      } catch is CancellationError {} catch { downloadError = error.localizedDescription }
    }
  }
}

private struct LibraryCollectionContextMenu: ViewModifier {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let collection: LibraryCollectionRecord
  @State private var playlist = false
  @State private var removing = false
  @State private var working = false
  @State private var error: String?
  private var current: LibraryCollectionRecord {
    app.browsingLibrarySnapshot.collectionsByID[collection.id] ?? collection
  }
  private var songs: [Song] { app.browsingLibrarySnapshot.tracks(in: current) }
  private var favorite: Bool { app.musicLibrary.favoriteCollectionIDs?.contains(current.id) == true }
  private var removable: Bool {
    app.musicLibrary.containsCollection(current.id)
      || app.musicLibrary.songs.contains { current.songIDs.contains($0.id) }
  }
  private var page: DetailPage {
    DetailPage(browseId: current.browseID ?? current.id, title: current.title,
      subtitle: current.artist, thumbnailURL: current.artworkURL, kind: current.kind,
      songs: songs, sections: [])
  }
  private var shareURL: URL? {
    current.browseID.flatMap { id in
      URL(string: id.hasPrefix("VL")
        ? "https://music.youtube.com/playlist?list=" + id.dropFirst(2)
        : "https://music.youtube.com/browse/" + id)
    }
  }
  func body(content: Content) -> some View {
    content.contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 6))
      .contextMenu {
        ControlGroup {
          if songs.contains(where: { !$0.isLocal }) {
            Button { perform { try await app.downloadAll(page) } } label: {
              Label("Download", systemImage: "arrow.down.circle.fill")
            }
          }
          Button { app.toggleMusicLibraryCollectionFavorite(current) } label: {
            Label(LocalizedStringKey(favorite ? "Undo Favorite" : "Favorite"), systemImage: "star.fill")
          }
          if let shareURL { ShareLink(item: shareURL) { Label("Share", systemImage: "square.and.arrow.up.fill") } }
          else {
            ShareLink(item: ([current.title] + songs.map { $0.title + " - " + $0.artist }).joined(separator: "\n")) {
              Label("Share", systemImage: "square.and.arrow.up.fill")
            }
          }
        }
        Divider()
        Button {
          perform {
            let ordered = await app.libraryTracksInAlbumOrder(current, tracks: songs)
            try Task.checkCancellation()
            player.playQueue(ordered, source: current.title)
          }
        } label: { Label("Play", systemImage: "play") }
          .disabled(songs.isEmpty)
        Button {
          perform {
            let ordered = await app.libraryTracksInAlbumOrder(current, tracks: songs)
            try Task.checkCancellation()
            player.playShuffled(ordered, source: current.title)
          }
        } label: { Label("Shuffle", systemImage: "shuffle") }.disabled(songs.isEmpty)
        Divider()
        if current.kind == .album { LibraryAlbumPinControl(collectionID: current.id) }
        else if current.kind == .playlist, let pinID = current.browseID {
          let pinned = app.settings.pinnedPlaylists?.contains(pinID) == true
          Button {
            if !app.togglePinnedPlaylist(pinID) && !pinned {
              error = "You can pin up to \(AppModel.maximumPinnedPlaylists) playlists. Unpin one to add another."
            }
          } label: {
            Label(LocalizedStringKey(pinned ? "Unpin Playlist" : "Pin Playlist"), systemImage: "pin")
          }.accessibilityIdentifier("libraryPlaylistPinToggle-" + pinID)
        }
        if let id = current.browseID, !app.musicLibrary.containsCompleteCollection(current.id) {
          Button {
            perform {
              let complete = try await app.fetchDetail(id)
              try await app.addToMusicLibrary(complete)
            }
          } label: { Label("Add to Library", systemImage: "plus.circle") }
        }
        Button { playlist = true } label: { Label("Add to playlist", systemImage: "text.badge.plus") }
          .disabled(songs.isEmpty)
        Divider()
        Button { player.addToQueue(songs, playNext: true) } label: {
          Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }.disabled(songs.isEmpty)
        Button { player.addToQueue(songs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
          .disabled(songs.isEmpty)
        if removable {
          Divider()
          Button(role: .destructive) { removing = true } label: {
            Label("Remove from Library", systemImage: "trash")
          }.tint(.red)
        }
      }.tint(.primary).disabled(working)
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(songs: songs) }.tint(app.accentColor) }
      .confirmationDialog("Remove from Library?", isPresented: $removing, titleVisibility: .visible) {
        Button("Remove from Library", role: .destructive) { app.removeFromMusicLibrary(current) }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(current.kind == .playlist
          ? "This removes the playlist from your library. Your downloaded files are kept."
          : "This removes the album from your library. Your downloaded files and local imports are kept.")
      }
      .alert("Couldn’t update library", isPresented: Binding(
        get: { error != nil }, set: { if !$0 { error = nil } })) {
          Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
  }
  private func perform(_ action: @escaping @MainActor () async throws -> Void) {
    guard !working else { return }
    working = true
    Task { @MainActor in
      defer { working = false }
      do { try await action() } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}

struct DownloadedMusicView: View {
  @Environment(AppModel.self) private var app
  var initialCollectionID: String? = nil
  var onTransfers: (() -> Void)? = nil
  private var snapshot: DownloadedMusicSnapshot { app.downloadedMusicSnapshot }
  var body: some View {
    Group {
      if let id = initialCollectionID, let saved = app.downloadCollections.first(where: { $0.id == id }),
        let collection = snapshot.collection(saved) {
        DownloadedReleaseView(collection: collection, onTransfers: onTransfers)
      } else {
        ScrollView {
          VStack(spacing: 0) {
            folder(.playlists, icon: "music.note.list")
            folder(.artists, icon: "music.mic")
            folder(.albums, icon: "square.stack")
            folder(.songs, icon: "music.note")
            downloadedAlbums
          }.padding(.horizontal, 20).padding(.bottom, 28)
        }.navigationTitle("Downloads").navigationBarTitleDisplayMode(.large)
          .modifier(DownloadedTransfersToolbar(onTransfers: onTransfers))
      }
    }
  }
  private var recentAlbums: [DownloadedMusicCollection] {
    let dates = Dictionary(app.downloads.map { ($0.id, $0.downloadedAt) }, uniquingKeysWith: { first, _ in first })
    return snapshot.albums.map { ($0, $0.songs.compactMap { dates[$0.id] }.max() ?? .distantPast) }
      .sorted { $0.1 > $1.1 }.map { $0.0 }
  }
  @ViewBuilder private var downloadedAlbums: some View {
    let albums = recentAlbums
    if !albums.isEmpty {
      Text("Recently Added").font(.system(size: 22, weight: .bold))
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 24).padding(.bottom, 16)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
        ForEach(albums) { album in
          NavigationLink { DownloadedReleaseView(collection: album, onTransfers: onTransfers) } label: {
            VStack(alignment: .leading, spacing: 4) {
              Artwork(url: album.artworkURL, radius: 6).aspectRatio(1, contentMode: .fit)
              Text(album.title).font(.system(size: 15)).foregroundStyle(.primary).lineLimit(1)
              Text(album.subtitle).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("downloadRecentAlbum-" + album.id)
        }
      }
    }
  }
  private func folder(_ category: MusicLibraryCategory, icon: String) -> some View {
    NavigationLink { DownloadedMusicBrowser(category: category, onTransfers: onTransfers) } label: {
      HStack(spacing: 16) {
        Image(systemName: icon).font(.system(size: 24)).foregroundStyle(app.accentColor).frame(width: 24)
        VStack(spacing: 0) {
          HStack {
            Text(LocalizedStringKey(category.rawValue)).font(.system(size: 17)).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
          }.frame(minHeight: 52)
          Divider()
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("downloadFolder-" + category.rawValue)
  }
}

private struct DownloadedTransfersToolbar: ViewModifier {
  var onTransfers: (() -> Void)?
  func body(content: Content) -> some View {
    content.toolbar {
      if let onTransfers {
        ToolbarItem(placement: .topBarTrailing) {
          Button("Transfers", systemImage: "arrow.down.circle", action: onTransfers).tint(.primary)
        }
      }
    }
  }
}

private struct DownloadedMusicBrowser: View {
  @State private var gridRoute: GridRoute?
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var category: MusicLibraryCategory = .songs
  var collection: DownloadedMusicCollection? = nil
  var onTransfers: (() -> Void)? = nil
  @State private var query = ""
  @State private var selecting = false
  @State private var selectedIDs = Set<String>()
  @State private var confirmingRemoval = false
  @State private var removalError: String?
  private var snapshot: DownloadedMusicSnapshot { app.downloadedMusicSnapshot }
  private var sort: LocalMusicSort { app.settings.downloadedMusicSort ?? .titleAscending }
  private var grid: Bool { app.settings.downloadedMusicGrid ?? (category == .albums) }
  private var source: String { collection?.title ?? String(localized: "Downloads") }
  private var songs: [Song] {
    let available = Set(app.downloads.map(\.id))
    let all = collection.map { $0.songs.filter { available.contains($0.id) } } ?? snapshot.songs
    let ordered = collection == nil ? sort.ordered(all) : all
    return ordered.filter { query.isEmpty || [$0.title, $0.artist, $0.albumName ?? ""].contains { $0.localizedCaseInsensitiveContains(query) } }
  }
  private var collections: [DownloadedMusicCollection] {
    let values: [DownloadedMusicCollection]
    switch category {
    case .albums: values = snapshot.albums
    case .artists: values = snapshot.artists
    case .playlists: values = snapshot.playlists
    case .songs: values = []
    }
    let dates = Dictionary(app.downloads.map { ($0.id, $0.downloadedAt) }, uniquingKeysWith: { first, _ in first })
    return values.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query) }
      .sorted { first, second in
        if sort == .dateAdded || sort == .dateModified {
          let a = first.songs.compactMap { dates[$0.id] }.max() ?? .distantPast
          let b = second.songs.compactMap { dates[$0.id] }.max() ?? .distantPast
          if a != b { return a > b }
        }
        let comparison = LibraryCollation.key(first.title).localizedStandardCompare(LibraryCollation.key(second.title))
        if comparison == .orderedSame { return first.id < second.id }
        return comparison == (sort == .titleDescending ? .orderedDescending : .orderedAscending)
      }
  }
  private var songList: Bool { collection != nil || category == .songs }
  private var displaySongs: [Song] { songList ? songs : collections.flatMap(\.songs) }
  private func songSections(for songs: [Song]) -> [(String, [Song])] {
    guard collection == nil, sort == .titleAscending || sort == .titleDescending else { return [("", songs)] }
    let groups = Dictionary(grouping: songs) { LibraryCollation.letter($0.title) }
    let letters = groups.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }
    return (sort == .titleDescending ? letters.reversed() : letters).map { ($0, groups[$0] ?? []) }
  }
  var body: some View {
    let songs = self.songs
    let collections = self.collections
    List {
      if let collection { collectionHeader(collection) }
      if songList, !songs.isEmpty {
        HStack(spacing: 16) {
          playButton("Play", symbol: "play.fill") { player.playQueue(songs, source: source) }
          playButton("Shuffle", symbol: "shuffle") { player.playShuffled(songs, source: source) }
        }.listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20)).listRowSeparator(.hidden)
      }
      if songList {
        ForEach(songSections(for: songs), id: \.0) { section in
          Section {
            ForEach(section.1) { song in songRow(song, context: songs) }
          } header: {
            if !section.0.isEmpty { Text(section.0).font(.system(size: 16, weight: .semibold)).foregroundStyle(.primary).textCase(nil) }
          }.modifier(LibrarySectionIndex(letter: section.0.isEmpty ? nil : section.0))
        }
      } else if grid, category != .artists {
        ForEach(stride(from: 0, to: collections.count, by: 2).map { $0 }, id: \.self) { index in
          HStack(alignment: .top, spacing: category == .playlists ? 12 : 16) {
            collectionLink(collections[index], grid: true)
            if index + 1 < collections.count { collectionLink(collections[index + 1], grid: true) }
            else { Color.clear.frame(maxWidth: .infinity) }
          }.listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 20, trailing: 20)).listRowSeparator(.hidden)
        }
      } else {
        ForEach(collections) { collectionLink($0, grid: false) }
      }
    }.listStyle(.plain)
      .navigationDestination(item: $gridRoute) { $0.screen() }
      .navigationTitle(collection?.title ?? String(localized: String.LocalizationValue(category.rawValue)))
      .navigationBarTitleDisplayMode(collection == nil ? .large : .inline)
      .searchable(text: $query, prompt: Text(LocalizedStringKey(searchPrompt)))
      .scrollDismissesKeyboard(.interactively)
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          if selecting {
            Button("Select all") { selectedIDs = Set(displaySongs.map(\.id)) }.accessibilityIdentifier("downloadSelectAll")
            Button("Done") { selecting = false; selectedIDs = [] }
          } else {
            Menu {
              if collection == nil {
                if !songList && category != .artists {
                  Toggle(isOn: Binding(get: { grid }, set: { _ in setGrid(true) })) { Label("Grid", systemImage: "square.grid.2x2") }
                  Toggle(isOn: Binding(get: { !grid }, set: { _ in setGrid(false) })) { Label("List", systemImage: "list.bullet") }
                  Divider()
                }
                Picker("Sort music", selection: Binding(get: { sort }, set: { app.settings.downloadedMusicSort = $0; app.save() })) {
                  ForEach(LocalMusicSort.allCases, id: \.self) { Text(LocalizedStringKey($0.label)).tag($0) }
                }
              }
              Button("Select", systemImage: "checkmark.circle") { selecting = true }
              if collection != nil {
                Button { player.addToQueue(songs, playNext: true) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
                Button { player.addToQueue(songs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
                Divider()
                Button("Delete download", systemImage: "trash", role: .destructive) { selectedIDs = Set(songs.map(\.id)); confirmingRemoval = true }
              }
            } label: { Image(systemName: "ellipsis") }.tint(.primary)
              .accessibilityLabel(collection == nil ? "Download options" : "Collection options")
          }
        }
      }.modifier(DownloadedTransfersToolbar(onTransfers: onTransfers))
      .safeAreaInset(edge: .bottom) {
        if selecting {
          HStack {
            Text("\(selectedIDs.count) selected").font(.subheadline)
            Spacer()
            Button("Delete", systemImage: "trash", role: .destructive) { confirmingRemoval = true }
              .disabled(selectedIDs.isEmpty).accessibilityIdentifier("downloadDeleteSelected")
          }.padding().background(.regularMaterial)
        }
      }
      .confirmationDialog("Delete download?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
        Button("Delete download", role: .destructive) {
          let ids = selectedIDs
          Task {
            do {
              try await app.removeDownloads(ids)
              selectedIDs = []; selecting = false
              if collection != nil, songs.isEmpty { dismiss() }
            } catch { removalError = error.localizedDescription }
          }
        }
        Button("Cancel", role: .cancel) {}
      } message: { Text("Downloaded files are removed from this device. Songs in your library and playlists are kept.") }
      .alert("Couldn’t remove downloads", isPresented: Binding(
        get: { removalError != nil }, set: { if !$0 { removalError = nil } })) {
          Button("OK", role: .cancel) { removalError = nil }
        } message: { Text(removalError ?? "") }
      .overlay {
        if displaySongs.isEmpty {
          if !query.isEmpty { ContentUnavailableView.search(text: query) }
          else { ContentUnavailableView("Download music to listen offline", systemImage: "icloud.and.arrow.down", description: Text("Downloaded music will appear here.")) }
        }
      }
  }
  private var searchPrompt: String {
    switch category {
    case .playlists: "Search playlists"
    case .artists: "Search artists"
    case .albums: "Search albums"
    case .songs: "Search songs"
    }
  }
  private func setGrid(_ value: Bool) {
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) { app.settings.downloadedMusicGrid = value }
    app.save()
  }
  private func toggle(_ ids: Set<String>) {
    if ids.isSubset(of: selectedIDs) { selectedIDs.subtract(ids) } else { selectedIDs.formUnion(ids) }
  }
  private func songRow(_ song: Song, context: [Song]) -> some View {
    LibraryMusicRow(song: snapshot.originalsByID[song.id] ?? song, context: context, source: source,
      playbackSong: song, selecting: selecting, selected: selectedIDs.contains(song.id),
      onSelect: { toggle([song.id]) }, downloaded: true)
  }
  private func collectionScreen(_ value: DownloadedMusicCollection) -> AnyView {
    value.kind == .artist
      ? AnyView(MusicLibraryArtistView(artist: artistRecord(value), downloadsOnly: true, onTransfers: onTransfers))
      : AnyView(DownloadedReleaseView(collection: value, onTransfers: onTransfers))
  }
  private func collectionLabel(_ value: DownloadedMusicCollection, grid: Bool) -> some View {
      Group {
        if value.kind == .artist {
          HStack(spacing: 12) {
            LibraryArtistPortrait(artist: artistRecord(value)).frame(width: 48, height: 48)
            Text(value.title).font(.system(size: 17)).lineLimit(1)
          }
        } else if value.kind == .playlist {
          LibraryPlaylistSummary(playlist: playlistEntry(value), grid: grid)
        } else {
          LibraryAlbumSummary(title: value.title, artist: value.subtitle, artworkURL: value.artworkURL,
            explicit: value.songs.contains { $0.isExplicit == true },
            favorite: app.musicLibrary.favoriteCollectionIDs?.contains(MusicLibrary.collectionID(value.id)) == true,
            grid: grid)
        }
      }.foregroundStyle(.primary).overlay(alignment: .topTrailing) {
        if selecting {
          Image(systemName: Set(value.songs.map(\.id)).isSubset(of: selectedIDs) ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(app.accentColor)
        }
      }
  }
  private func collectionLink(_ value: DownloadedMusicCollection, grid: Bool) -> some View {
    Group {
      if grid && value.kind != .artist {
        Button {
          gridRoute = GridRoute(id: value.id) { collectionScreen(value) }
        } label: {
          collectionLabel(value, grid: true).contentShape(Rectangle())
        }.buttonStyle(.plain)
      } else {
        NavigationLink { collectionScreen(value) } label: { collectionLabel(value, grid: grid) }
          .navigationLinkIndicatorVisibility(grid || value.kind == .album ? .hidden : .visible)
      }
    }.disabled(selecting)
      .overlay { if selecting { Color.clear.contentShape(Rectangle()).onTapGesture { toggle(Set(value.songs.map(\.id))) } } }
      .accessibilityIdentifier("downloadCollection-" + value.id)
      .listRowInsets(EdgeInsets(top: value.kind == .playlist ? 8 : 4, leading: 20,
        bottom: value.kind == .playlist ? 8 : 4, trailing: 20))
  }
  private func artistRecord(_ value: DownloadedMusicCollection) -> LibraryArtistRecord {
    let artist = snapshot.librarySnapshot.artists.first { $0.id == value.id }
    return LibraryArtistRecord(id: value.id, browseID: artist?.browseID, name: value.title,
      songs: value.songs.map { snapshot.originalsByID[$0.id] ?? $0 })
  }
  private func playlistEntry(_ value: DownloadedMusicCollection) -> LibraryPlaylistEntry {
    if let local = app.playlists.first(where: { LibraryPlaylistEntry.localID($0.id) == value.id }) { return .local(local) }
    return .saved(LibraryCollectionRecord(id: MusicLibrary.collectionID(value.id), browseID: value.id,
      kind: .playlist, title: value.title, artist: value.subtitle, artworkURL: value.artworkURL,
      songIDs: value.songs.map(\.id), addedAt: .distantPast))
  }
  private func collectionHeader(_ value: DownloadedMusicCollection) -> some View {
    VStack(spacing: 14) {
      if value.kind != .artist { Artwork(url: value.artworkURL, radius: 8).frame(width: 230, height: 230) }
      Text(value.title).font(.system(size: 24, weight: .bold)).multilineTextAlignment(.center)
      if !value.subtitle.isEmpty { Text(value.subtitle).font(.system(size: 17)).foregroundStyle(.secondary) }
    }.frame(maxWidth: .infinity).padding(.vertical, 20).listRowSeparator(.hidden)
  }
  private func playButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
        Text(LocalizedStringKey(title)).font(.system(size: 17, weight: .semibold))
      }.foregroundStyle(app.accentColor).frame(maxWidth: .infinity).frame(height: 46)
        .background(Color(.secondarySystemBackground), in: Capsule())
    }.buttonStyle(.plain)
  }
}

struct NativeLocalMusicView: View {
  @Environment(AppModel.self) private var app
  let onImport: ([URL]) async -> [String]
  let onAccount: () -> Void
  @State private var importer = false
  @State private var importing = false
  @State private var failedImports: [String] = []

  var body: some View {
    ScrollView {
      VStack(spacing: 0) {
        folder(.artists, icon: "music.mic")
        folder(.albums, icon: "square.stack")
        folder(.songs, icon: "music.note")
        if app.localSongs.isEmpty {
          ContentUnavailableView("No local music", systemImage: "music.note",
            description: Text("Import audio files to listen on this device."))
            .padding(.top, 28)
        }
      }.padding(.horizontal, 20)
    }.navigationTitle("Local Music").navigationBarTitleDisplayMode(.large)
      .toolbar {
        ToolbarItemGroup(placement: .topBarTrailing) {
          ImportedLibraryOptions()
          if importing { ProgressView().accessibilityLabel("Importing audio files") }
          else { Button("Import", systemImage: "plus") { importer = true } }
          AccountButton(action: onAccount, inToolbar: true)
        }
      }
      .fileImporter(isPresented: $importer, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
        switch result {
        case .success(let urls):
          importing = true
          Task {
            failedImports = await onImport(urls)
            importing = false
          }
        case .failure(let error):
          if (error as? CocoaError)?.code != .userCancelled { failedImports = [error.localizedDescription] }
        }
      }
      .alert("Some files couldn’t be imported", isPresented: Binding(
        get: { !failedImports.isEmpty }, set: { if !$0 { failedImports = [] } })) {
          Button("OK", role: .cancel) { failedImports = [] }
        } message: { Text(failedImports.joined(separator: "\n")) }
  }
  private func folder(_ category: MusicLibraryCategory, icon: String) -> some View {
    NavigationLink(value: LibraryDestination(.category(category), importsOnly: true)) {
      HStack(spacing: 16) {
        Image(systemName: icon).font(.system(size: 24)).foregroundStyle(app.accentColor).frame(width: 24)
        VStack(spacing: 0) {
          HStack {
            Text(LocalizedStringKey(category.rawValue)).font(.system(size: 17)).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
          }.frame(minHeight: 52)
          Divider()
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("importedFolder-" + category.rawValue)
  }
}

private struct ImportedLibraryOptions: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    Menu {
      Picker("View", selection: Binding(get: { app.settings.localMusicGrid ?? false }, set: { grid in
        withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.35)) {
          app.settings.localMusicGrid = grid
        }
        app.save()
      })) {
        Label("Grid", systemImage: "square.grid.2x2").tag(true)
        Label("List", systemImage: "list.bullet").tag(false)
      }
      Divider()
      Picker("Sort music", selection: Binding(get: { app.settings.localMusicSort ?? .titleAscending }, set: {
        app.settings.localMusicSort = $0
        app.save()
      })) {
        ForEach(LocalMusicSort.allCases, id: \.self) { Text(LocalizedStringKey($0.label)).tag($0) }
      }
    } label: { Image(systemName: "ellipsis") }.tint(.primary)
      .accessibilityLabel("Local Music options").accessibilityIdentifier("importedMusicOptions")
  }
}
