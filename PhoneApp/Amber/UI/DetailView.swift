import AmberAudioCore
import SwiftUI

struct DetailView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let id: String
  private let preview: DetailPage?
  @State private var previewLoaded = false
  @State private var page: DetailPage?
  init(id: String, preview: DetailPage? = nil) {
    self.id = id
    self.preview = preview
    _page = State(initialValue: preview)
  }
  @State private var error: String?
  @State private var reloadAttempt = 0
  @State private var loadGeneration = 0
  @State private var loadingIndicatorVisible = false
  @State private var loadingMore = false
  @State private var moreError: String?
  @State private var wash = Color(white: 0.13)
  @State private var accent = Color.white
  @State private var searching = false
  @State private var query = ""
  @State private var sort: DetailSort = .original
  @State private var selectedSong: Song?
  @State private var searchFocused = false
  @State private var librarySaving = false
  @State private var libraryError: String?

  private enum DetailSort: String, CaseIterable {
    case original = "Default"
    case titleAscending = "Title (A–Z)"
    case titleDescending = "Title (Z–A)"
    case oldest = "Date added (oldest)"
    case newest = "Date added (newest)"
  }
  private func songs(_ page: DetailPage) -> [Song] {
    switch sort {
    case .original, .oldest: return page.songs
    case .newest: return page.songs.reversed()
    case .titleAscending:
      return page.songs.sorted { $0.title.caseInsensitiveCompare($1.title) == .orderedAscending }
    case .titleDescending:
      return page.songs.sorted { $0.title.caseInsensitiveCompare($1.title) == .orderedDescending }
    }
  }
  var body: some View {
    Group {
      if let page, page.kind == .album || page.kind == .playlist {
        release(page)
      } else if let page, page.kind == .artist {
        CatalogueArtistView(page: page, wash: wash)
      } else if page == nil {
        loadingContent
      } else {
        legacyContent
      }
    }
      .onChange(of: app.accountPlaylists) { old, playlists in
        if let renamed = playlists.first(where: { $0.browseID == id }) {
          page?.title = renamed.title
        } else if old.contains(where: { $0.browseID == id }) {
          dismiss()
        }
      }
      .alert("Library", isPresented: Binding(get: { libraryError != nil }, set: { if !$0 { libraryError = nil } })) {
        Button("OK", role: .cancel) { libraryError = nil }
      } message: { Text(libraryError ?? "") }
      .task(id: id + ":" + String(reloadAttempt)) {
        loadGeneration += 1
        let generation = loadGeneration
        page = preview
        previewLoaded = false
        error = nil
        loadingIndicatorVisible = false
        let indicator = Task { @MainActor in
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          guard generation == loadGeneration, !Task.isCancelled else { return }
          loadingIndicatorVisible = true
        }
        defer {
          indicator.cancel()
          if generation == loadGeneration { loadingIndicatorVisible = false }
        }
        do {
          let loaded = try await app.fetchDetail(id)
          try Task.checkCancellation()
          guard generation == loadGeneration else { return }
          withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeOut(duration: 0.18)) {
            page = loaded
            previewLoaded = true
          }
          await loadPalette(loaded.thumbnailURL, generation: generation)
        } catch is CancellationError {} catch {
          guard generation == loadGeneration, !Task.isCancelled else { return }
          self.page = nil
          self.error = error.localizedDescription
        }
      }
  }
  private func release(_ page: DetailPage) -> some View {
    let removal: ((Song) async throws -> Void)? =
      page.playlistOwned == true && app.signedIn ? { song in try await removeAccountEntry(song) } : nil
    return ReleaseDetailView(page: page, isLoadingPreview: preview != nil && !previewLoaded,
      moreError: moreError, loadMore: { await loadMore() }, onRemoveAccountEntry: removal)
  }
  private func removeAccountEntry(_ song: Song) async throws {
    try await app.removeFromAccountPlaylist(song, browseID: id)
    page?.songs.removeAll { $0.playlistEntryID == song.playlistEntryID && $0.id == song.id }
  }
  private var loadingContent: some View {
    ZStack {
      Color(.systemBackground).ignoresSafeArea()
      if let error {
        ContentUnavailableView {
          Label("Couldn’t open this page", systemImage: "exclamationmark.triangle")
        } description: { Text(error) } actions: {
          Button("Retry") { reloadAttempt += 1 }
        }
      } else if loadingIndicatorVisible {
        ProgressView().accessibilityLabel("Loading")
      }
    }.navigationTitle("").navigationBarTitleDisplayMode(.inline)
      .toolbar(.visible, for: .navigationBar)
      .toolbarBackground(.hidden, for: .navigationBar)
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("catalogue-loading-" + id)
  }
  private var legacyContent: some View {
    GeometryReader { geometry in
      ZStack(alignment: .top) {
        wash.ignoresSafeArea()
        if let page {
          ScrollView {
            let artHeight = min(
              geometry.size.width / 0.92, (geometry.size.height + geometry.safeAreaInsets.top) * 0.6
            )
            VStack(spacing: 0) {
              releaseHeader(page, height: artHeight)
              if searching {
                NativeSearchBar(
                  text: $query, focus: $searchFocused, placeholder: "Search this list",
                  onSubmit: { searchFocused = false }
                )
                .padding(.horizontal, 16).padding(.bottom, 10)
              }
              let ordered = songs(page)
              let filtered = ordered.enumerated().filter {
                query.isEmpty
                  || ($0.element.title + " " + $0.element.artist + " "
                    + ($0.element.albumName ?? "")).localizedCaseInsensitiveContains(
                      query)
              }
              LazyVStack(spacing: 0) {
                ForEach(filtered, id: \.offset) { index, song in
                  releaseRow(song, index: index, page: page, context: filtered.map(\.element))
                }
              }
              if page.continuation != nil {
                if let moreError {
                  VStack {
                    Text(moreError).font(.footnote)
                    Button("Retry") { Task { await loadMore() } }
                  }.padding()
                } else {
                  ProgressView().padding().task(id: page.continuation) { await loadMore() }
                }
              }
              if filtered.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
              }
              if let description = page.description, !description.isEmpty {
                Text(description).font(.amber(size: 14)).foregroundStyle(.white.opacity(0.8))
                  .frame(maxWidth: .infinity, alignment: .leading).padding(22)
              }
              ForEach(page.sections) { ShelfView(shelf: $0) }
            }.padding(.bottom, 24)
          }.ignoresSafeArea(edges: .top)
        } else if let error {
          ContentUnavailableView(
            "Couldn’t open this page", systemImage: "exclamationmark.triangle",
            description: Text(error))
        } else {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        topBar.padding(.horizontal, 16).padding(.top, 4)
      }.foregroundStyle(.white).tint(.white)
    }.toolbar(.hidden, for: .navigationBar)
      .overlay {
        if let selectedSong {
          SongOptionsDrawer(
            song: selectedSong,
            onDismiss: {
              self.selectedSong = nil
            })
        }
      }
  }
  private var topBar: some View {
    HStack {
      Button {
        dismiss()
      } label: {
        Image(systemName: "arrow.left").font(.amber(size: 22)).frame(width: 48, height: 48)
      }
      .background(.black.opacity(0.78), in: Circle()).accessibilityLabel("Back")
      Spacer()
      Menu {
        if let page, page.kind == .album || page.kind == .playlist {
          if !app.musicLibrary.containsCompleteCollection(MusicLibrary.collectionID(page.browseId), catalogue: page) {
            Button {
              guard !librarySaving else { return }
              librarySaving = true
              Task {
                defer { librarySaving = false }
                do { try await app.addToMusicLibrary(page) }
                catch { libraryError = error.localizedDescription }
              }
            } label: { Label("Add to Library", systemImage: "plus.circle") }
              .disabled(librarySaving)
          }
        }
        Picker("Sort", selection: $sort) {
          ForEach(DetailSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
      } label: {
        Image(systemName: "line.3.horizontal.decrease").font(.amber(size: 22)).frame(
          width: 48, height: 48)
      }
      .background(.black.opacity(0.78), in: Circle()).accessibilityLabel("Sort")
    }
  }
  private func headerLines(_ page: DetailPage) -> (String, String) {
    let parts = page.subtitle.components(separatedBy: CharacterSet(charactersIn: "•·"))
      .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let kinds = Set([
      "album", "single", "ep", "playlist", "artist", "podcast", "episode", "song", "video",
    ])
    let year = parts.last { $0.count == 4 && $0.allSatisfy(\.isNumber) }
    let kind = parts.first { kinds.contains($0.lowercased()) }
    let credit = parts.filter { $0 != year && $0 != kind }.joined(separator: ", ")
    let fallback = page.kind == .other ? nil : String(describing: page.kind)
    let meta = [kind ?? fallback, year, page.songs.isEmpty ? nil : "\(page.songs.count) tracks"]
      .compactMap { $0 }.joined(separator: " • ").uppercased()
    return (credit, meta)
  }
  private func releaseHeader(_ page: DetailPage, height: CGFloat) -> some View {
    let lines = headerLines(page)
    return ZStack(alignment: .top) {
      ZStack {
        Artwork(url: page.thumbnailURL, radius: 0)
        if !app.settings.reduceBlur {
          Artwork(url: page.thumbnailURL, radius: 0).blur(radius: 48, opaque: true)
            .mask(
              LinearGradient(colors: [.clear, .clear, .white], startPoint: .top, endPoint: .bottom))
        }
        LinearGradient(
          stops: [
            .init(color: .clear, location: 0.45), .init(color: wash.opacity(0.30), location: 0.65),
            .init(color: wash.opacity(0.72), location: 0.82),
            .init(color: wash.opacity(0.95), location: 0.94),
            .init(color: wash, location: 1),
          ], startPoint: .top, endPoint: .bottom)
      }.frame(height: height)
      VStack(spacing: 0) {
        Spacer(minLength: 0)
        Text(page.title).font(.amber(size: 24, weight: .bold)).multilineTextAlignment(.center)
          .lineLimit(2)
        if !lines.0.isEmpty {
          Group {
            if page.kind == .album, let artistID = page.songs.first?.artistBrowseId {
              NavigationLink(value: CatalogueDestination(id: artistID)) {
                Text(lines.0)
              }
              .buttonStyle(.plain).accessibilityLabel("Open artist " + lines.0)
            } else {
              Text(lines.0)
            }
          }.font(.amber(size: 16, weight: .medium)).foregroundStyle(accent)
            .lineLimit(1).padding(.top, 2)
        }
        if !lines.1.isEmpty {
          Text(lines.1).font(.amber(size: 11, weight: .medium)).tracking(0.7)
            .foregroundStyle(.white.opacity(0.8)).lineLimit(1).padding(.top, 5)
        }
        if !page.songs.isEmpty {
          HStack(spacing: 10) {
            circle("shuffle", label: "Shuffle") {
              let queue = songs(page)
              player.shuffle = true
              player.playQueue(queue, start: Int.random(in: queue.indices), source: page.title)
            }
            Button {
              player.playQueue(songs(page), source: page.title)
            } label: {
              Image("PlayerPlay").resizable().scaledToFit().frame(width: 28, height: 28)
                .foregroundStyle(.black).frame(width: 50, height: 50).background(
                  .white, in: Circle())
            }.accessibilityLabel("Play")
            circle(searching ? "xmark" : "magnifyingglass", label: "Search this list") {
              withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
                searching.toggle()
                if !searching { query = "" }
              }
              searchFocused = searching
            }
            circle("ellipsis", label: "More") {
              searchFocused = false
              app.songForActions = nil
              app.collectionForActions = CollectionActionTarget(
                id: page.browseId, title: page.title,
                subtitle: page.subtitle, thumbnailURL: page.thumbnailURL, songs: songs(page),
                page: page, fromCard: false)
            }
          }.padding(.top, 14)
        }
      }.padding(.horizontal, 24).padding(.bottom, 14).frame(height: height + 44)
    }.frame(height: height + 44)
  }
  private func circle(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.amber(size: 22)).frame(width: 50, height: 50).background(
        .black.opacity(0.52), in: Circle())
    }.accessibilityLabel(label)
  }
  private func releaseRow(_ song: Song, index: Int, page: DetailPage, context: [Song]) -> some View
  {
    let trackNumber = page.songs.firstIndex(where: { $0.videoId == song.videoId }).map { $0 + 1 }
    return HStack(spacing: 14) {
      Button {
        searchFocused = false
        player.play(song, context: context, source: page.title)
      } label: {
        HStack(spacing: 14) {
          if page.kind == .album {
            Text("\(trackNumber ?? index + 1)").font(.amber(size: 14)).foregroundStyle(
              .white.opacity(0.8)
            ).frame(
              width: 26)
          } else {
            Artwork(
              url: song.thumbnailURL, radius: 8,
              contentMode: song.videoThumbnail == true ? .fit : .fill
            ).frame(width: 52, height: 52)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(song.title).font(.amber(size: 16, weight: .semibold)).lineLimit(1)
            HStack(spacing: 4) {
              if song.isExplicit == true { ExplicitBadge() }
              Text(song.artist).font(.amber(size: 14)).foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(song.durationText ?? "").font(.amber(size: 12)).foregroundStyle(
            .white.opacity(0.8))
        }.contentShape(Rectangle())
      }
      Button {
        searchFocused = false
        selectedSong = song
      } label: {
        Image("AndroidMoreVert").resizable().frame(width: 24, height: 24).foregroundStyle(
          .white.opacity(0.5)
        ).frame(width: 40, height: 48).contentShape(Rectangle())
      }.accessibilityLabel("Options for " + song.title + " by " + song.artist)
        .accessibilityIdentifier("songOptions-" + song.videoId)
    }.padding(.horizontal, 16).padding(.vertical, 4)
      .overlay(alignment: .bottom) {
        Color.white.opacity(0.12).frame(height: 0.5).padding(
          .leading, page.kind == .album ? 56 : 82)
      }
      .buttonStyle(.plain)
      .songContextMenu(song: song, onPresent: { searchFocused = false })
  }
  private func loadMore() async {
    guard !loadingMore, let current = page, let token = current.continuation else { return }
    loadingMore = true
    moreError = nil
    defer { loadingMore = false }
    do {
      let next = try await MusicRepository.shared.detailContinuation(token, page: current)
      try Task.checkCancellation()
      guard page?.browseId == current.browseId, page?.continuation == token else { return }
      let preserveEntries = current.kind == .playlist
      var seen = Set(current.songs.map { preserveEntries ? $0.playlistEntryID ?? $0.id : $0.id })
      page?.songs.append(contentsOf: next.songs.filter {
        seen.insert(preserveEntries ? $0.playlistEntryID ?? $0.id : $0.id).inserted
      })

      page?.continuation = next.token == token ? nil : next.token
    } catch is CancellationError {} catch { moreError = error.localizedDescription }
  }
  private func loadPalette(_ url: URL?, generation: Int) async {
    guard let url, let colors = await ArtworkPaletteStore.shared.colors(for: url),
      !Task.isCancelled, generation == loadGeneration
    else { return }
    withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeOut(duration: 0.26)) {
      wash = Color(argb: colors.wash)
      accent = Color(argb: colors.accent)
    }
  }
}

struct ReleaseDetailView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let page: DetailPage
  var libraryCollection: LibraryCollectionRecord? = nil
  var localPlaylistID: UUID? = nil
  var savePlaylistPreview: (() -> Void)? = nil
  var favoritesPlaylist = false
  var isLoadingPreview = false
  var moreError: String? = nil
  var loadMore: (() async -> Void)? = nil
  var onTransfers: (() -> Void)? = nil
  var onRemoveAccountEntry: ((Song) async throws -> Void)? = nil
  var networkAvailable: () -> Bool? = { ConnectionCost.shared.isAvailable }
  var loadCanvas: @Sendable (Song) async -> CanvasArtwork? = { await CanvasRepository.shared.canvas(for: $0) }
  @State private var canvas: CanvasArtwork?
  @State private var canvasRecordingKey: String?
  @State private var rendered = false
  @State private var sampledMotion = false
  @State private var visible = false
  @State private var wash = Color(white: 0.08)
  @State private var motionTone: ReleaseArtworkTone?
  @State private var query = ""
  @State private var searching = false
  @State private var searchFocused = false
  @State private var sort: ReleaseSort = .original
  @State private var expandedDescription = false
  @State private var working = false
  @State private var error: String?
  @State private var removing = false
  @State private var editingPlaylist = false
  @State private var addingMusic = false
  @State private var downloadRequest: Task<Void, Never>?
  @State private var downloadRequestGeneration = 0
  @State private var removingDownload = false
  @State private var management: PlaylistManagementTarget?
  private struct PlaylistSelection: Identifiable { let id = UUID(); let songs: [Song] }
  @State private var playlistSelection: PlaylistSelection?
  @State private var metadata: DetailPage?
  @State private var headerCollapsed = false
  @State private var descriptionWidth: CGFloat = 350
  private enum ReleaseSort: String, CaseIterable {
    case original = "Default", title = "Title (A–Z)", reverseTitle = "Title (Z–A)"
    case oldest = "Date added (oldest)", newest = "Date added (newest)"
  }
  private var collectionID: String {
    if let localPlaylistID { return LibraryPlaylistEntry.localID(localPlaylistID) }
    if favoritesPlaylist { return LibraryPlaylistEntry.favoritesID }
    return libraryCollection?.id ?? MusicLibrary.collectionID(page.browseId)
  }
  private var fullyAdded: Bool {
    localPlaylistID != nil || favoritesPlaylist
      || app.browsingMusicLibrary.containsCompleteCollection(collectionID, catalogue: libraryCollection == nil ? page : metadata)
  }
  private var savedCollection: LibraryCollectionRecord? {
    app.browsingMusicLibrary.recentCollections.first { $0.id == collectionID }
  }
  private var favorite: Bool { favoritesPlaylist || app.musicLibrary.favoriteCollectionIDs?.contains(collectionID) == true }
  private var localPlaylist: UserPlaylist? { app.playlists.first { $0.id == localPlaylistID } }
  private var nextCatalogueSong: Song? {
    guard libraryCollection == nil, localPlaylistID == nil, !favoritesPlaylist,
      let song = page.songs.dropFirst().first, song.isYouTube, song.localFile == nil else { return nil }
    return song
  }
  private var animatedArtAllowed: Bool {
    app.settings.animatedCanvas && ((app.settings.canvasOverCellular && !UserDefaults.standard.bool(forKey: "data_saver")) || ConnectionCost.shared.isMetered != true)
  }
  private var activeCanvas: CanvasArtwork? {
    guard animatedArtAllowed, canvasRecordingKey == seed?.artworkRecordingKey else { return nil }
    return canvas
  }
  private var immersive: Bool { UIDevice.current.userInterfaceIdiom != .pad && (page.kind == .playlist || activeCanvas != nil) }
  private var contentScheme: ColorScheme {
    guard page.kind == .album, colorScheme == .light else { return .dark }
    return motionTone?.lightScheme ?? .light
  }
  private var surfaceWash: Color {
    if page.kind == .album, colorScheme == .light {
      return motionTone?.lightColor ?? Color(.systemBackground)
    }
    return wash
  }
  private var downloadIDs: [String] {
    let downloaded = app.downloadedSongIDs
    let visible = page.songs.filter { !$0.isLocal || downloaded.contains($0.id) }.map(\.id)
    return visible + (page.continuation == nil ? [] : app.downloadCollections.first { $0.id == page.browseId }?.videoIDs ?? [])
  }
  private var downloadCatalogueComplete: Bool {
    page.continuation == nil || app.downloadCollections.first { $0.id == page.browseId }?.catalogueComplete == true
  }
  private var downloadProgress: CollectionDownloadProgress {
    CollectionDownloadProgress(songIDs: downloadIDs, downloadedIDs: app.downloadedSongIDs, statuses: app.downloadStates)
  }
  private var remoteID: String? {
    guard localPlaylistID == nil, !favoritesPlaylist, !page.browseId.hasPrefix("local:") else { return nil }
    if let libraryCollection {
      return LibraryAlbumTrackOrder.browseID(for: libraryCollection, tracks: page.songs)
    }
    return page.browseId
  }
  private var shareURL: URL? {
    remoteID.flatMap { id in
      URL(string: id.hasPrefix("VL") ? "https://music.youtube.com/playlist?list=" + id.dropFirst(2)
        : "https://music.youtube.com/browse/" + id)
    }
  }
  private var shareText: String {
    ([page.title] + page.songs.map { song in
      song.title + " - " + song.artist + (song.isYouTube ? "\nhttps://music.youtube.com/watch?v=" + song.videoId : "")
    }).joined(separator: "\n\n")
  }
  private var artistName: String { InnertubeParser.artistFromSubtitle(page.subtitle) ?? page.subtitle }
  private var year: Int? {
    libraryCollection?.releaseYear ?? (metadata?.subtitle ?? page.subtitle).components(separatedBy: CharacterSet(charactersIn: "•·"))
      .map { $0.trimmingCharacters(in: .whitespaces) }.compactMap { $0.count == 4 ? Int($0) : nil }
      .first { (1900...2100).contains($0) }
  }
  private var albumOrder: [String] {
    libraryCollection.flatMap { app.musicLibrary.catalogueAlbumOrders?[$0.id] ?? $0.catalogueSongIDs }
      ?? page.songs.map(\.id)
  }
  private var original: [Song] {
    guard libraryCollection != nil, page.kind == .album else { return page.songs }
    return LibraryAlbumTrackOrder.sorted(page.songs, by: albumOrder, id: \.id)
  }
  private var toolbarTint: Color { contentScheme == .dark ? .white : .black }
  private var ordered: [Song] {
    if page.kind == .album { return original }
    return switch sort {
    case .original: original
    case .oldest: page.songs
    case .newest: page.songs.reversed()
    case .title: page.songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    case .reverseTitle: page.songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedDescending }
    }
  }
  private var tracks: [Song] {
    ordered.filter { query.isEmpty || ($0.title + " " + $0.artist).localizedCaseInsensitiveContains(query) }
  }
  private var seed: Song? {
    guard page.kind == .album, var song = page.songs.first else { return nil }
    song.albumName = page.title
    song.albumBrowseId = remoteID
    if song.thumbnailURL == nil { song.thumbnailURL = page.thumbnailURL }
    return song
  }
  private var description: String? { page.description ?? metadata?.description }
  private var descriptionNeedsExpansion: Bool {
    guard let description else { return false }
    let font = UIFont.systemFont(ofSize: 15)
    let bounds = (description as NSString).boundingRect(with: CGSize(width: descriptionWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
    return bounds.height > font.lineHeight * 2 + 1
  }
  private var sections: [HomeShelf] { page.sections.isEmpty ? metadata?.sections ?? [] : page.sections }
  private var animation: Animation? { app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.42) }

  var body: some View {
    GeometryReader { geometry in
      let divided = MusicDisplayLayout.usesColumns(in: geometry, sizeClass: horizontalSizeClass)
      releaseContents(width: geometry.size.width, divided: divided)
      .coordinateSpace(name: "releaseScroll")
      .onChange(of: geometry.size.width, initial: true) { _, width in
        descriptionWidth = max(1, (divided ? width / 2 : width) - (UIDevice.current.userInterfaceIdiom == .pad ? 68 : 40))
      }
      .onPreferenceChange(ReleaseHeaderOffset.self) { offset in
        let width = divided ? geometry.size.width / 2 : geometry.size.width
        let collapsed = offset < (UIDevice.current.userInterfaceIdiom == .pad ? -300 : immersive ? -width * 0.85 : -width * 0.65)
        if collapsed != headerCollapsed { headerCollapsed = collapsed }
      }
      .ignoresSafeArea(edges: immersive ? .top : [])
      .environment(\.colorScheme, contentScheme)
    }
    .background {
      surfaceWash.ignoresSafeArea()
    }
    .foregroundStyle(.primary).tint(page.kind == .playlist ? .white : .primary)
    .preference(key: ChromeSchemePreference.self, value: contentScheme)
    .navigationTitle(headerCollapsed ? page.title : "").navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .toolbarBackground(immersive && !headerCollapsed ? .hidden : .automatic, for: .navigationBar)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        if let savePlaylistPreview {
          Button(action: savePlaylistPreview) { Image(systemName: "plus").foregroundStyle(toolbarTint) }
            .tint(toolbarTint).disabled(page.songs.isEmpty).accessibilityLabel("Add to Library")
            .accessibilityIdentifier("annualReplaySavePlaylist")
        } else if !fullyAdded && remoteID != nil {
          Button(action: addAlbum) { Image(systemName: working ? "ellipsis" : "plus").foregroundStyle(toolbarTint) }
            .tint(toolbarTint).disabled(working || isLoadingPreview)
            .accessibilityLabel(page.kind == .album ? "Add album to Library" : "Add to Library")
            .accessibilityIdentifier("release-add-full")
        }
        if let shareURL { ShareLink(item: shareURL) { Image(systemName: "square.and.arrow.up").foregroundStyle(toolbarTint) }.tint(toolbarTint) }
        else if localPlaylistID != nil || favoritesPlaylist || savePlaylistPreview != nil {
          ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up").foregroundStyle(toolbarTint) }.tint(toolbarTint)
        }
        releaseMenu
          .disabled(isLoadingPreview)
          .environment(\.colorScheme, contentScheme)
      }
    }
    .playlistManagement($management)
    .sheet(item: $playlistSelection) { selection in NavigationStack { AddToPlaylistView(songs: selection.songs) } }
    .sheet(isPresented: $editingPlaylist) {
      if let localPlaylistID { NavigationStack { NewMusicPlaylistView(playlistID: localPlaylistID) }.tint(app.accentColor) }
    }
    .sheet(isPresented: $addingMusic) {
      if let localPlaylistID {
        PlaylistMusicPicker(playlistName: page.title, existingSongs: page.songs) { songs in
          app.add(songs, to: localPlaylistID)
        }
      }
    }
    .alert("Library", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
    .background {
      ReleaseDownloadRemovalDialog(isPresented: $removingDownload, playlist: page.kind == .playlist,
        scheme: contentScheme,
        canDeleteFromLibrary: localPlaylistID != nil || savedCollection != nil, removeFiles: {
        let ids = Set(downloadIDs)
        perform { try await app.removeDownloads(ids) }
      }, deleteFromLibrary: removeReleaseFromLibrary)
    }
    .task(id: page.thumbnailURL) {
      guard localPlaylist?.appearance?.style == nil, let url = page.thumbnailURL,
        let colors = await ArtworkPaletteStore.shared.colors(for: url), !Task.isCancelled else { return }
      withAnimation(animation) { wash = Color(argb: colors.background) }
    }
    .task(id: nextCatalogueSong?.lyricsRecordingKey, priority: .utility) {
      guard networkAvailable() != false, let song = nextCatalogueSong else { return }
      _ = try? await MusicRepository.shared.preferredPlaybackSong(song)
    }
    .task(id: localPlaylist?.appearance?.style) {
      if let style = localPlaylist?.appearance?.style {
        withAnimation(animation) { wash = PlaylistCoverArtwork.background(style: style) }
      }
    }
    .task(id: CanvasLookupKey(recording: seed?.artworkRecordingKey, allowed: animatedArtAllowed,
      connected: networkAvailable() != false)) {
      let recordingKey = seed?.artworkRecordingKey
      if canvasRecordingKey != recordingKey || !animatedArtAllowed {
        canvasRecordingKey = recordingKey
        canvas = nil
        rendered = false
        sampledMotion = false
        motionTone = nil
      }
      guard animatedArtAllowed, networkAvailable() != false, canvas == nil, let seed else { return }
      let result = await loadCanvas(seed)
      guard !Task.isCancelled, result?.matches(seed) == true else { return }
      withAnimation(animation) { canvas = result }
    }
    .task(id: libraryCollection == nil ? nil : remoteID) {
      guard let libraryCollection, let remoteID else { return }
      let result: DetailPage?
      if page.kind == .album {
        result = await app.libraryAlbumCatalogue(libraryCollection, tracks: page.songs)
      } else {
        result = try? await app.fetchDetail(remoteID)
      }
      guard let result, !Task.isCancelled, result.browseId == remoteID, result.kind == page.kind else { return }

      metadata = result
    }
    .onAppear { visible = true }.onDisappear { visible = false }
  }

  @ViewBuilder private func releaseContents(width: CGFloat, divided: Bool) -> some View {
    if #available(iOS 27.1, *), divided {
      ArrangementView {
        GeometryReader { column in
          ScrollView {
            releaseHeader(width: column.size.width, divided: true)
              .frame(width: column.size.width).padding(.bottom, 24)
          }.accessibilityIdentifier("releasePresentation")
        }
      } secondary: {
        ScrollView { releaseTracks }
          .accessibilityIdentifier("releaseTracks")
      }.arrangementViewStyle(.split.axes(.horizontal))
    } else {
      ScrollView {
        VStack(spacing: 0) {
          releaseHeader(width: width)
          releaseTracks
        }
      }
    }
  }

  private var releaseTracks: some View {
    VStack(spacing: 0) {
      if isLoadingPreview {
        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
          .accessibilityIdentifier("releasePreviewLoading")
      } else {
        trackContents.padding(.horizontal, UIDevice.current.userInterfaceIdiom == .pad ? 34 : 20)
        ForEach(sections) { ShelfView(shelf: $0) }
      }
    }.padding(.bottom, 24)
  }

  private var trackContents: some View {
    let tracks = self.tracks
    let playbackContext = page.kind == .album ? original : tracks
    let albumPositions = Dictionary(albumOrder.enumerated().map { ($0.element, $0.offset + 1) },
      uniquingKeysWith: { first, _ in first })
    return VStack(spacing: 0) {
      if searching {
        NativeSearchBar(text: $query, focus: $searchFocused, placeholder: "Search this list",
          onSubmit: { searchFocused = false }).padding(.bottom, 16)
      }
      if let description, !description.isEmpty {
        Group {
        if descriptionNeedsExpansion {
          Button { withAnimation(animation) { expandedDescription.toggle() } } label: {
          VStack(alignment: .trailing, spacing: 4) {
            Text(description).font(.system(size: 15)).lineLimit(expandedDescription ? nil : 2)
              .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading).foregroundStyle(.secondary)
            if !expandedDescription { Text("More").font(.system(size: 12, weight: .semibold)).textCase(.uppercase) }
          }
          }.buttonStyle(.plain)
        } else {
          Text(description).font(.system(size: 15)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        }.padding(.bottom, 20)
      }
      Divider()
      LazyVStack(spacing: 0) {
        ForEach(Array(tracks.enumerated()), id: \.offset) { index, song in
          ReleaseTrackRow(song: song, number: albumPositions[song.id] ?? index + 1,
            album: page.kind == .album, albumArtist: artistName, context: playbackContext, source: page.title,
            localPlaylistID: localPlaylistID, contextIndex: page.kind == .album ? nil : index,
            removeAccountEntry: song.playlistEntryID == nil ? nil : onRemoveAccountEntry.map { remove in
              { perform { try await remove(song) } }
            })
          Divider().padding(.leading, page.kind == .album ? 30 : 60)
        }
        if page.continuation != nil, let loadMore {
          if let moreError {
            Text(moreError).font(.footnote).foregroundStyle(.secondary).padding(.top, 12)
            Button("Retry") { Task { await loadMore() } }.padding()
          } else { ProgressView().padding().task(id: page.continuation) { await loadMore() } }
        }
        if tracks.isEmpty && !query.isEmpty { ContentUnavailableView.search(text: query) }
      }
      if localPlaylistID != nil {
        Button { addingMusic = true } label: { Label("Add Music", systemImage: "plus") }
          .font(.system(size: 17)).foregroundStyle(.primary)
          .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 52)
        Divider()
      }
      VStack(alignment: .leading, spacing: 4) {
        if let year { Text(String(year)) }
        Text("\(page.songs.count) songs")
        if !page.songs.isEmpty && page.songs.allSatisfy({ $0.durationSeconds > 0 }) {
          Text(Duration.seconds(page.songs.reduce(0) { $0 + $1.durationSeconds })
            .formatted(.units(allowed: [.hours, .minutes], width: .wide)))
        }
      }.font(.system(size: 14)).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 18).padding(.bottom, 28)
      if libraryCollection != nil, let remoteID {
        NavigationLink(value: CatalogueDestination(id: remoteID)) {
          HStack {
            Text("View in catalogue")
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
          }.font(.system(size: 17)).padding(.vertical, 16)
        }.buttonStyle(.plain)
      }
    }
  }

  @ViewBuilder private func releaseHeader(width: CGFloat, divided: Bool = false) -> some View {
    if UIDevice.current.userInterfaceIdiom == .pad && width >= 650 {
      tabletReleaseHeader(width: width)
    } else {
      phoneReleaseHeader(width: width, divided: divided)
    }
  }

  private func tabletReleaseHeader(width: CGFloat) -> some View {
    let side = min(300, max(200, (width - 102) / 2))
    return HStack(spacing: 34) {
      ZStack {
        if favoritesPlaylist {
          PlaylistLibraryArtwork(url: nil, favoriteSongs: true)
        } else if let localPlaylist {
          PlaylistCoverArtwork(name: localPlaylist.name, style: localPlaylist.appearance?.style,
            url: localPlaylist.artworkURL, header: true)
        } else {
          Artwork(url: page.thumbnailURL, radius: 7, pixels: 720)
        }
        if let canvas = activeCanvas {
          CanvasView(url: canvas.url, fallbackURL: canvas.fallbackURL,
            isPlaying: visible && scenePhase == .active && !headerCollapsed,
            onFrame: { frame in
              guard let tone = ReleaseArtworkTone.sample(frame) else { return }
              withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .linear(duration: sampledMotion ? 3 : 0.4)) {
                wash = tone.darkColor
                motionTone = tone
              }
              sampledMotion = true
            }, onRenderedChanged: { rendered = $0 })
            .opacity(rendered ? 1 : 0).animation(animation, value: rendered)
        }
      }.frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 7))
      VStack(alignment: .leading, spacing: 0) {
        Spacer(minLength: 0)
        VStack(alignment: .leading, spacing: 4) {
          Text(page.title).font(.system(size: 21, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
          if page.kind == .album, let id = page.songs.compactMap(\.artistBrowseId).first {
            NavigationLink(value: CatalogueDestination(id: id)) {
              Text(artistName).font(.system(size: 20))
            }.buttonStyle(.plain)
          } else if !artistName.isEmpty {
            Text(artistName).font(.system(size: page.kind == .album ? 20 : 17))
          }
          if let year { Text(String(year)).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        Spacer(minLength: 0)
        releaseControls
      }.frame(maxWidth: .infinity, alignment: .leading).frame(height: side)
    }.padding(.horizontal, 34).padding(.top, 14).padding(.bottom, 40)
      .background {
        GeometryReader { geometry in
          Color.clear.preference(key: ReleaseHeaderOffset.self, value: geometry.frame(in: .named("releaseScroll")).minY)
        }
      }
  }

  private var releaseControls: some View {
    let progress = downloadProgress
    let downloaded = progress.isComplete && downloadCatalogueComplete
    return
      HStack(spacing: 14) {
        Button { play(shuffled: true) } label: {
          Image(systemName: "shuffle").font(.system(size: 20)).frame(width: 48, height: 48)
            .background(.primary.opacity(0.08), in: Circle())
        }.accessibilityLabel("Shuffle")
        Button { play(shuffled: false) } label: {
          HStack(spacing: 6) {
            Image(systemName: "play.fill").font(.system(size: 14, weight: .semibold))
            Text("Play").font(.system(size: 17, weight: .semibold))
          }.frame(width: 160, height: 48)
            .foregroundStyle(Color(.systemBackground)).background(Color.primary, in: Capsule())
        }
        Button(action: downloadAction) {
          Group {
            if progress.isActive || downloadRequest != nil {
              ZStack {
                DownloadProgressRing(fraction: progress.activeIDs.isEmpty && downloadRequest != nil ? 0 : progress.fraction,
                  diameter: 28, indeterminate: progress.fraction == 0 || (progress.activeIDs.isEmpty && downloadRequest != nil))
                RoundedRectangle(cornerRadius: 2.2).frame(width: 9, height: 9)
              }
            } else if downloaded { DownloadCompletionGlyph() }
            else { Image(systemName: "arrow.down").font(.system(size: 21)) }
          }.frame(width: 48, height: 48)
            .animation(app.settings.reduceAnimation || reduceMotion ? nil : .easeInOut(duration: 0.24), value: downloaded)
            .background(.primary.opacity(0.08), in: Circle())
        }.accessibilityLabel(Text(LocalizedStringKey(progress.isActive || downloadRequest != nil ? "Cancel download"
          : downloaded ? "Remove Download" : page.kind == .album ? "Download album" : "Download playlist")))
          .accessibilityIdentifier("collectionDownload-" + page.browseId)
          .accessibilityValue(progress.isActive ? String(Int(progress.fraction * 100)) + "%" : "")
      }.buttonStyle(.plain).disabled(page.songs.isEmpty || working)
  }

  private func phoneReleaseHeader(width: CGFloat, divided: Bool = false) -> some View {
    return VStack(spacing: 0) {
      if immersive {
        ZStack(alignment: .bottom) {
          if favoritesPlaylist {
            PlaylistLibraryArtwork(url: nil, favoriteSongs: true)
          } else if let localPlaylist {
            PlaylistCoverArtwork(name: localPlaylist.name, style: localPlaylist.appearance?.style, url: localPlaylist.artworkURL, header: true)
          } else { Artwork(url: page.thumbnailURL, radius: 0, pixels: 1200) }
          if let canvas = activeCanvas {
            CanvasView(url: canvas.portraitURL ?? canvas.url,
              fallbackURL: canvas.portraitURL == nil ? canvas.fallbackURL : canvas.url,
              isPlaying: visible && scenePhase == .active && !headerCollapsed,
              onFrame: { frame in
                guard let tone = ReleaseArtworkTone.sample(frame) else { return }
                withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .linear(duration: sampledMotion ? 3 : 0.4)) {
                  wash = tone.darkColor
                  motionTone = tone
                }
                sampledMotion = true
              }, onRenderedChanged: { rendered = $0 })
              .opacity(rendered ? 1 : 0).animation(animation, value: rendered)
          }
          LinearGradient(stops: [.init(color: .clear, location: 0.62), .init(color: surfaceWash.opacity(0.12), location: 0.74),
            .init(color: surfaceWash.opacity(0.8), location: 0.93), .init(color: surfaceWash, location: 1)],
            startPoint: .top, endPoint: .bottom)
        }.frame(width: width, height: width * 1.04).clipped()
          .mask {
            if divided {
              LinearGradient(stops: [
                .init(color: .white, location: 0),
                .init(color: .white, location: 0.8),
                .init(color: .clear, location: 1),
              ], startPoint: .leading, endPoint: .trailing)
            } else { Rectangle() }
          }
      } else {
        Artwork(url: page.thumbnailURL, radius: 7, pixels: 1200)
          .frame(width: width * 2 / 3, height: width * 2 / 3).padding(.top, 14).padding(.bottom, 20)
      }
      VStack(spacing: 4) {
        Text(page.title).font(.system(size: 21, weight: .semibold)).multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        if page.kind == .album, let id = page.songs.compactMap(\.artistBrowseId).first {
          NavigationLink(value: CatalogueDestination(id: id)) { Text(artistName).font(.system(size: 20)) }
            .buttonStyle(.plain).multilineTextAlignment(.center)
        } else if !artistName.isEmpty {
          Text(artistName).font(.system(size: page.kind == .album ? 20 : 17)).multilineTextAlignment(.center)
        }
        if let year { Text(String(year)).font(.system(size: 12)).foregroundStyle(.secondary) }
      }.padding(.horizontal, 20).padding(.top, immersive ? 2 : 0)
      releaseControls.padding(.top, 16).padding(.bottom, 24)
    }.background {
      GeometryReader { geometry in
        Color.clear.preference(key: ReleaseHeaderOffset.self, value: geometry.frame(in: .named("releaseScroll")).minY)
      }
    }
  }

  private var releaseMenu: some View {
    let progress = downloadProgress
    let downloaded = progress.isComplete && downloadCatalogueComplete
    return Menu {
      ControlGroup {
        Button(action: downloadAction) {
          Label(LocalizedStringKey(progress.isActive ? "Cancel download" : downloaded ? "Remove Download" : "Download"),
            systemImage: downloaded ? "checkmark.circle.fill" : "arrow.down.circle.fill")
        }
        if !favoritesPlaylist && savePlaylistPreview == nil {
          Button(action: toggleFavorite) { Label(LocalizedStringKey(favorite ? "Undo Favorite" : "Favorite"), systemImage: "star.fill") }
        }
        if let shareURL { ShareLink(item: shareURL) { Label("Share", systemImage: "square.and.arrow.up.fill") } }
        else if localPlaylistID != nil || favoritesPlaylist || savePlaylistPreview != nil {
          ShareLink(item: shareText) { Label("Share", systemImage: "square.and.arrow.up.fill") }
        }
      }
      Divider()
      if let savePlaylistPreview {
        Button(action: savePlaylistPreview) { Label("Add to Library", systemImage: "plus.circle") }
          .disabled(page.songs.isEmpty)
      } else if !fullyAdded && remoteID != nil {
        Button(action: addAlbum) { Label("Add to Library", systemImage: "plus.circle") }
      }
      if page.kind == .album, savedCollection != nil {
        LibraryAlbumPinControl(collectionID: collectionID)
      }
      if page.kind == .playlist, !favoritesPlaylist, let pinID = localPlaylistID.map(LibraryPlaylistEntry.localID) ?? remoteID {
        let pinned = app.settings.pinnedPlaylists?.contains(pinID) == true
        Button {
          if !app.togglePinnedPlaylist(pinID) && !pinned { error = "You can pin up to \(AppModel.maximumPinnedPlaylists) playlists. Unpin one to add another." }
        } label: { Label(LocalizedStringKey(pinned ? "Unpin Playlist" : "Pin Playlist"), systemImage: "pin") }
      }
      Button {
        perform { playlistSelection = PlaylistSelection(songs: try await app.songsForCollection(page)) }
      } label: { Label("Add to playlist", systemImage: "text.badge.plus") }
      Divider()
      Button { perform { player.addToQueue(try await app.songsForCollection(page), playNext: true) } } label: {
        Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
      }
      Button { perform { player.addToQueue(try await app.songsForCollection(page)) } } label: { Label("Add to queue", systemImage: "text.badge.plus") }
      Divider()
      Button {
        withAnimation(animation) { searching.toggle(); if !searching { query = "" } }
        searchFocused = searching
      } label: { Label("Search this list", systemImage: "magnifyingglass") }
      if page.kind != .album {
        Picker("Sort", selection: $sort) {
          ForEach(ReleaseSort.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
        }.pickerStyle(.menu)
      }
      if let onTransfers {
        Divider()
        Button("Transfers", systemImage: "arrow.down.circle", action: onTransfers)
      }
      if let remoteID, let editable = app.editableAccountPlaylist(remoteID) {
        Divider()
        Button { management = .init(playlist: editable, kind: .rename) } label: { Label("Rename", systemImage: "pencil") }
        Button(role: .destructive) { management = .init(playlist: editable, kind: .delete) } label: { Label("Delete playlist", systemImage: "trash") }
      }
      if localPlaylistID != nil {
        Divider()
        Button { editingPlaylist = true } label: { Label("Edit Playlist", systemImage: "pencil") }
        Button(role: .destructive) { removing = true } label: { Label("Delete playlist", systemImage: "trash") }
      }
      if savedCollection != nil {
        Divider()
        Button(role: .destructive) { removing = true } label: { Label("Remove from Library", systemImage: "trash") }
      }
    } label: { Image(systemName: "ellipsis").foregroundStyle(toolbarTint) }.tint(toolbarTint).disabled(working)
      .accessibilityLabel(page.kind == .album ? "Album options" : "Playlist options").accessibilityIdentifier("release-options")
      .confirmationDialog(localPlaylistID != nil ? "Delete playlist?" : "Remove from Library?", isPresented: $removing, titleVisibility: .visible) {
        Button(localPlaylistID != nil ? "Delete playlist" : "Remove from Library", role: .destructive) {
          removeReleaseFromLibrary()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text(localPlaylistID != nil ? "This deletes the playlist. Songs in your library and downloaded files are kept."
          : page.kind == .playlist ? "This removes the playlist from your library. Your downloaded files are kept."
          : "This removes the album from your library. Your downloaded files and local imports are kept.")
      }
  }
  private func fullPageForAddition() async throws -> DetailPage {
    if libraryCollection != nil, let remoteID { return try await app.fetchDetail(remoteID) }
    return page
  }
  private func removeReleaseFromLibrary() {
    if let localPlaylistID { app.deletePlaylist(localPlaylistID); dismiss() }
    else {
      if let savedCollection { app.removeFromMusicLibrary(savedCollection) }
      if libraryCollection != nil { dismiss() }
    }
  }
  private func downloadAction() {
    let progress = downloadProgress
    if progress.isActive || downloadRequest != nil {
      downloadRequestGeneration += 1
      downloadRequest?.cancel(); downloadRequest = nil
      for id in progress.activeIDs { app.cancelDownload(id) }
    } else if progress.isComplete && downloadCatalogueComplete { removingDownload = true }
    else {
      downloadRequestGeneration += 1
      let generation = downloadRequestGeneration
      downloadRequest = Task {
        defer { if generation == downloadRequestGeneration { downloadRequest = nil } }
        do { try await app.downloadAll(page) }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
      }
    }
  }
  private func addAlbum() { perform { try await app.addToMusicLibrary(try await fullPageForAddition()) } }
  private func toggleFavorite() {
    perform {
      if localPlaylistID != nil { app.toggleMusicLibraryCollectionFavorite(id: collectionID); return }
      if savedCollection == nil { try await app.addToMusicLibrary(try await fullPageForAddition()) }
      if let savedCollection { app.toggleMusicLibraryCollectionFavorite(savedCollection) }
    }
  }
  private func play(shuffled: Bool) {
    searchFocused = false
    perform {
      if let libraryCollection {
        let songs = await app.libraryTracksInAlbumOrder(libraryCollection, tracks: ordered)
        try Task.checkCancellation()
        if shuffled { player.playShuffled(songs, source: page.title) }
        else { player.playQueue(songs, source: page.title) }
      } else {
        player.playCollection(page, shuffled: shuffled)
      }
    }
  }
  private func perform(_ action: @escaping @MainActor () async throws -> Void) {
    guard !working else { return }
    working = true
    Task {
      defer { working = false }
      do { try await action() } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}

private struct ReleaseHeaderOffset: PreferenceKey {
  static var defaultValue: CGFloat { 0 }
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ReleaseDownloadRemovalDialog: UIViewControllerRepresentable {
  @Binding var isPresented: Bool
  let playlist: Bool
  let scheme: ColorScheme
  let canDeleteFromLibrary: Bool
  let removeFiles: () -> Void
  let deleteFromLibrary: () -> Void

  func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
  func updateUIViewController(_ controller: UIViewController, context: Context) {
    controller.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
    guard isPresented, controller.presentedViewController == nil, controller.view.window != nil else { return }
    let message = String(localized: playlist
      ? "Do you want to remove this playlist from your downloads or delete it from your library?"
      : "Do you want to remove this album from your downloads or delete it from your library?")
    let sheet = UIAlertController(title: nil, message: message, preferredStyle: .actionSheet)
    sheet.overrideUserInterfaceStyle = controller.overrideUserInterfaceStyle
    sheet.view.tintColor = .label
    sheet.addAction(UIAlertAction(title: String(localized: "Only Remove Download"), style: .default) { _ in
      isPresented = false; removeFiles()
    })
    if canDeleteFromLibrary {
      sheet.addAction(UIAlertAction(title: String(localized: "Delete from Library"), style: .destructive) { _ in
        isPresented = false; deleteFromLibrary()
      })
    }
    sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in isPresented = false })
    if controller.traitCollection.userInterfaceIdiom == .pad, let popover = sheet.popoverPresentationController {
      popover.sourceView = controller.view
      popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.maxY, width: 0, height: 0)
      popover.permittedArrowDirections = []
    }
    controller.present(sheet, animated: !UIAccessibility.isReduceMotionEnabled)
  }
}

private struct DownloadCompletionGlyph: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    if #available(iOS 26, *), !reduceMotion, !app.settings.reduceAnimation {
      Image(systemName: "checkmark").font(.system(size: 21))
        .transition(.symbolEffect(.drawOn, options: .speed(2)))
    } else { Image(systemName: "checkmark").font(.system(size: 21)) }
  }
}

struct DownloadProgressRing: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let fraction: Double
  let diameter: CGFloat
  var indeterminate = false
  @State private var spinning = false
  private var maySpin: Bool { indeterminate && !reduceMotion && !app.settings.reduceAnimation }
  var body: some View {
    ZStack {
      Circle().strokeBorder(.primary.opacity(0.24), lineWidth: 2)
      Circle().trim(from: 0, to: indeterminate ? 0.015 : min(1, max(0, fraction)))
        .stroke(.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .padding(1).rotationEffect(.degrees(spinning ? 270 : -90))
        .animation(maySpin ? .linear(duration: 1).repeatForever(autoreverses: false) : nil, value: spinning)
    }.frame(width: diameter, height: diameter)
      .animation(app.settings.reduceAnimation || reduceMotion ? nil : .linear(duration: 0.16), value: fraction)
      .onChange(of: maySpin, initial: true) { _, value in spinning = value }
      .accessibilityHidden(true)
  }
}

struct SongDownloadIndicator: View {
  @Environment(AppModel.self) private var app
  let songID: String
  var body: some View {
    Group {
      if app.downloadedSongIDs.contains(songID) {
        Image(systemName: "arrow.down.circle.fill").font(.system(size: 13)).foregroundStyle(.secondary)
          .accessibilityLabel("Downloaded")
      } else if let status = app.downloadStates[songID] {
        switch status {
        case .queued:
          DownloadProgressRing(fraction: 0, diameter: 13)
            .accessibilityElement(children: .ignore).accessibilityHidden(false).accessibilityLabel("Queued")
        case .downloading(let value):
          DownloadProgressRing(fraction: value.isFinite ? min(1, max(0, value)) : 0,
            diameter: 13, indeterminate: value <= 0 || !value.isFinite)
            .accessibilityElement(children: .ignore).accessibilityHidden(false).accessibilityLabel("Downloading")
            .accessibilityValue(String(Int((value.isFinite ? min(1, max(0, value)) : 0) * 100)) + "%")
        default: EmptyView()
        }
      }
    }.allowsHitTesting(false).accessibilityIdentifier("songDownload-" + songID)
  }
}

private struct ReleaseTrackRow: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let song: Song
  let number: Int
  let album: Bool
  let albumArtist: String
  let context: [Song]
  let source: String
  var localPlaylistID: UUID? = nil
  var contextIndex: Int? = nil
  var removeAccountEntry: (() -> Void)? = nil
  @State private var playlist = false
  @State private var removingFromPlaylist = false
  private var removeFromPlaylist: (() -> Void)? {
    localPlaylistID == nil && removeAccountEntry == nil ? nil : { removingFromPlaylist = true }
  }
  var body: some View {
    HStack(spacing: 10) {
      Button {
        if let contextIndex { player.playQueue(context, start: contextIndex, source: source) }
        else { player.play(song, context: context, source: source) }
      } label: {
        HStack(spacing: 12) {
          if album {
            Group {
              if player.current?.id == song.id { PlaybackWaveform().frame(width: 14, height: 18) }
              else { Text(String(number)).font(.system(size: 16)).foregroundStyle(.secondary) }
            }.frame(width: 18, alignment: .leading)
          } else {
            Artwork(url: song.thumbnailURL, radius: 4).frame(width: 48, height: 48)
              .overlay { SongArtworkPlaybackOverlay(songID: song.id, radius: 4) }
          }
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
              Text(song.title).font(.system(size: 16)).lineLimit(1)
              if song.isExplicit == true { ExplicitBadge() }
            }
            if !album || song.artist != albumArtist { Text(song.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1) }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityIdentifier(app.downloadedSongIDs.contains(song.id) ? "downloadTrack-" + song.id : "releaseTrack-" + song.id)
      SongDownloadIndicator(songID: song.id)
      Menu {
        SongNativeActions(song: song, onPlaylist: { playlist = true }, beforeAction: {},
          onRemoveFromPlaylist: removeFromPlaylist)
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 16)).foregroundStyle(.secondary).frame(width: 28, height: album ? 50 : 56)
      }.accessibilityLabel("Options for " + song.title + " by " + song.artist).accessibilityIdentifier("songOptions-" + song.id)
    }.frame(minHeight: album ? 50 : 56)
      .foregroundStyle(.primary)
      .overlay(alignment: .leading) {
        if app.isMusicLibraryFavorite(song) { Circle().fill(.secondary).frame(width: 5, height: 5).offset(x: -12) }
      }.songContextMenu(song: song, onRemoveFromPlaylist: removeFromPlaylist)
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }
      .confirmationDialog("Remove from Playlist?", isPresented: $removingFromPlaylist, titleVisibility: .visible) {
        Button("Remove from Playlist", role: .destructive) {
          if let localPlaylistID { app.remove(song.id, from: localPlaylistID) }
          else { removeAccountEntry?() }
        }
        Button("Cancel", role: .cancel) {}
      } message: { Text("The song stays in your library and any other playlists.") }
  }
}

struct ReleaseArtworkTone {
  let red: Double
  let green: Double
  let blue: Double
  var lightColor: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: 1) }
  var darkColor: Color {
    Color(.sRGB, red: max(0.025, red * 0.28), green: max(0.025, green * 0.28),
      blue: max(0.025, blue * 0.28), opacity: 1)
  }
  var lightScheme: ColorScheme {
    func linear(_ value: Double) -> Double {
      value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue) > 0.35 ? .light : .dark
  }
  static func sample(_ image: UIImage) -> ReleaseArtworkTone? {
    guard let source = image.cgImage,
      let edge = source.cropping(to: CGRect(x: CGFloat(source.width) * 0.15,
        y: CGFloat(source.height) * 0.82, width: CGFloat(source.width) * 0.7,
        height: CGFloat(source.height) * 0.18)) else { return nil }
    var pixels = [UInt8](repeating: 0, count: 16 * 8 * 4)
    let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
      guard let context = CGContext(data: bytes.baseAddress, width: 16, height: 8,
        bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      context.interpolationQuality = .low
      context.draw(edge, in: CGRect(x: 0, y: 0, width: 16, height: 8))
      return true
    }
    guard drawn else { return nil }
    let rgb = (0..<3).map { channel in
      Double((0..<128).reduce(0) { $0 + Int(pixels[$1 * 4 + channel]) }) / (128 * 255)
    }
    return ReleaseArtworkTone(red: rgb[0], green: rgb[1], blue: rgb[2])
  }
}
