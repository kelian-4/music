import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
  @Environment(AppModel.self) var app
  let onAccount: () -> Void
  let onSignIn: () -> Void
  private let listening = ListeningHistory.shared
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 16) {
            Spacer()
            NavigationLink {
              DetailView(id: "FEmusic_history")
            } label: {
              Image("AndroidHistory").resizable().frame(width: 24, height: 24)
                .frame(width: 48, height: 48).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel("History")
            AccountButton(action: onAccount)
          }
          Text("Library").font(.amber(size: 34, weight: .heavy)).tracking(-0.8)
            .padding(.vertical, 8)
        }.padding(.horizontal, 16).padding(.top, 8)
        ReplayLibraryCards(
          summary: listening.summary(), memberMonth: listening.months.keys.sorted().first)
        VStack(spacing: 0) {
          NavigationLink {
            DownloadsView(onAccount: onAccount)
          } label: {
            LibraryFolderRow(icon: "AndroidDownload", title: "Downloads")
          }.buttonStyle(.plain)
          Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5).padding(.leading, 56)
          NavigationLink {
            NativeLocalMusicView(onImport: importFiles, onAccount: onAccount)
          } label: {
            LibraryFolderRow(icon: "AndroidFolder", title: "Local Music")
          }.buttonStyle(.plain)
        }.padding(.top, 4).padding(.bottom, 22)
        DeviceCollectionShelf(onAccount: onAccount)
        if !app.playlists.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("Your Playlists").font(.title2.bold()).padding(.horizontal, 20)
            ForEach(app.playlists) { playlist in
              NavigationLink {
                LocalPlaylistView(playlistID: playlist.id)
              } label: {
                HStack(spacing: 14) {
                  Image(systemName: "music.note.list").font(.title2).frame(width: 52, height: 52)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
                  VStack(alignment: .leading) {
                    Text(playlist.name).font(.headline)
                    Text("\(playlist.songs.count) tracks").font(.caption).foregroundStyle(
                      .secondary)
                  }
                  Spacer()
                  Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }.padding(.horizontal, 20)
              }.buttonStyle(.plain)
            }
          }
        }
        if !app.signedIn {
          libraryMessage(
            "Sign in to your Google account to see your liked songs, playlists, and YouTube Music history.",
            action: "Sign in", perform: onSignIn)
        } else {
          switch app.library {
          case .idle, .loading:
            ForEach(0..<3, id: \.self) { _ in ShelfSkeleton() }
          case .failed(let message):
            libraryMessage(message, action: "Retry") { Task { await app.loadLibrary(force: true) } }
          case .value(let shelves):
            ForEach(shelves) { shelf in
              let pins = app.settings.pinnedPlaylists ?? []
              ShelfView(
                shelf: shelf.title == "Playlists" ? shelf.pinnedFirst(pins) : shelf, pinnedIDs: pins
              )
            }
          }
        }
      }.padding(.bottom, 120)
        .animation(
          app.settings.reduceAnimation ? nil : .smooth(duration: 0.35),
          value: app.settings.pinnedPlaylists)
    }.task { await app.loadLibrary() }.refreshable { await app.loadLibrary(force: true) }
  }
  private func libraryMessage(_ message: String, action: String, perform: @escaping () -> Void)
    -> some View
  {
    VStack(spacing: 16) {
      Text(message).font(.amber(size: 16)).foregroundStyle(.secondary)
        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
      Button(action, action: perform).font(.amber(size: 14, weight: .semibold))
        .padding(.horizontal, 24).padding(.vertical, 12)
        .background(Color.primary, in: Capsule()).foregroundStyle(Color(.systemBackground))
    }.padding(.horizontal, 22).padding(.vertical, 48)
  }

  func importFiles(_ urls: [URL]) async -> [String] {
    await app.importLocalFiles(urls)
  }
}

enum LocalAudioTags {
  static func song(at url: URL, localFile: String, fallbackTitle: String) async -> Song {
    let asset = AVURLAsset(url: url)
    let items = (try? await asset.load(.commonMetadata)) ?? []
    func text(_ key: AVMetadataKey) async -> String? {
      for item in AVMetadataItem.metadataItems(from: items, withKey: key, keySpace: .common) {
        if let value = try? await item.load(.stringValue) {
          let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
          if !trimmed.isEmpty { return trimmed }
        }
      }
      return nil
    }
    let title = await text(.commonKeyTitle) ?? fallbackTitle
    let artist = await text(.commonKeyArtist) ?? "Unknown Artist"
    let album = await text(.commonKeyAlbumName)
    let seconds = (try? await asset.load(.duration).seconds) ?? 0
    let duration =
      seconds.isFinite && seconds > 0
      ? String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) : nil
    var artworkURL: URL?
    for item in AVMetadataItem.metadataItems(
      from: items, withKey: AVMetadataKey.commonKeyArtwork,
      keySpace: .common)
    {
      guard let data = try? await item.load(.dataValue), !data.isEmpty,
        UIImage(data: data) != nil
      else { continue }
      let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalArtwork", isDirectory: true)
      let target = folder.appendingPathComponent(UUID().uuidString + ".image")
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        artworkURL = target
      } catch {}
      break
    }
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    return Song(
      videoId: "local:\(UUID().uuidString)", title: title, artist: artist,
      thumbnailURL: artworkURL, durationText: duration, albumName: album, localFile: localFile,
      localDateAddedSeconds: Date().timeIntervalSince1970,
      localDateModifiedSeconds: (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970)
  }
}

struct LocalMusicView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.colorScheme) private var colorScheme
  var onImport: ([URL]) async -> [String]
  var onAccount: () -> Void
  var isDownloads = false
  var onTransfers: (() -> Void)? = nil
  @State private var importer = false
  @State private var importing = false
  @State private var failedImports: [String] = []
  @State private var tab = "Songs"
  @State private var query = ""
  @State private var group: String?
  @Namespace private var tabIndicator
  @State private var viewportWidth: CGFloat = 0
  @State private var backDrag: CGFloat = 0
  @State private var selectedDownloadIDs: Set<String> = []
  @State private var selectedCollections: Set<String> = []
  @State private var searching = false
  init(
    onImport: @escaping ([URL]) async -> [String], onAccount: @escaping () -> Void,
    isDownloads: Bool = false, onTransfers: (() -> Void)? = nil, initialCollectionID: String? = nil
  ) {
    self.onImport = onImport
    self.onAccount = onAccount
    self.isDownloads = isDownloads
    self.onTransfers = onTransfers
    _tab = State(initialValue: initialCollectionID == nil ? "Songs" : "Albums")
    _group = State(initialValue: initialCollectionID.map { "saved:" + $0 })
  }
  private var selectingDownloads: Bool { isDownloads && !selectedDownloadIDs.isEmpty }
  private var grid: Bool {
    (isDownloads ? app.settings.downloadedMusicGrid : app.settings.localMusicGrid) ?? false
  }
  private var sort: LocalMusicSort {
    (isDownloads ? app.settings.downloadedMusicSort : app.settings.localMusicSort)
      ?? .titleAscending
  }
  private var matches: [Song] {
    sort.ordered(
      (isDownloads ? app.downloads.map(\.offlineSong) : app.localSongs).filter {
        tab != "Albums" || $0.albumName?.isEmpty == false
      })
  }
  private var savedCollections: [String: SavedDownloadCollection] {
    guard isDownloads, tab == "Albums" else { return [:] }
    return Dictionary(
      app.downloadCollections.map { ("saved:" + $0.id, $0) },
      uniquingKeysWith: { first, _ in first })
  }
  private var allCollections: [String: [Song]] {
    var result = Dictionary(grouping: matches, by: key)
    let available = savedCollections.compactMapValues { record -> [Song]? in
      let songs = record.availableSongs(in: app.downloads)
      return songs.isEmpty ? nil : songs
    }
    let claimed = Set(available.keys.compactMap { savedCollections[$0]?.title.lowercased() })
    result = result.filter { !claimed.contains($0.key.lowercased()) }
    for (id, songs) in available { result[id] = songs }
    return result
  }
  private func collectionTitle(_ id: String) -> String { savedCollections[id]?.title ?? id }
  private var collections: [String: [Song]] {
    allCollections.filter { id, songs in
      query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || collectionTitle(id).localizedCaseInsensitiveContains(query)
        || (tab == "Albums" && songs.first?.artist.localizedCaseInsensitiveContains(query) == true)
    }
  }
  private var rootSongs: [Song] {
    matches.filter {
      query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        || [$0.title, $0.artist, $0.albumName ?? ""].contains {
          $0.localizedCaseInsensitiveContains(query)
        }
    }
  }
  private func key(_ song: Song) -> String {
    tab == "Artists" ? song.artist : (song.albumName ?? "")
  }
  var body: some View {
    let groups = collections
    let shown = group.map { allCollections[$0] ?? [] } ?? rootSongs
    VStack(spacing: 0) {
      if selectingDownloads { downloadSelectionBar } else { localSearchField }
      localTabs
      ZStack(alignment: .top) {
        ScrollView {
          LazyVStack(spacing: 0) {
            sectionHeading(count: tab == "Songs" ? rootSongs.count : groups.count)
            libraryRows(groups: groups, shown: rootSongs, drillDown: false)
          }.padding(.bottom, 120)
        }
        .id("tab:" + tab)
        .offset(x: group == nil ? 0 : (-viewportWidth + backDrag) / 3)
        .allowsHitTesting(group == nil)
        .accessibilityHidden(group != nil)
        if let group {
          ScrollView {
            LazyVStack(spacing: 0) {
              drillDownHeader(group, songs: shown)
              libraryRows(groups: groups, shown: shown, drillDown: true)
            }.padding(.bottom, 120)
          }
          .background(Color(.systemBackground))
          .offset(x: backDrag)
          .transition(.move(edge: .trailing))
          .simultaneousGesture(collectionBackGesture)
        }
      }.clipped()
    }.background(
      GeometryReader { geometry in
        Color.clear.onAppear { viewportWidth = geometry.size.width }
          .onChange(of: geometry.size.width) { _, width in viewportWidth = width }
      }
    ).navigationTitle("").navigationBarTitleDisplayMode(.inline)
      .navigationBarBackButtonHidden(group != nil || selectingDownloads)
      .scrollDismissesKeyboard(.interactively)
      .toolbar {
        if group != nil || selectingDownloads {
          ToolbarItem(placement: .topBarLeading) {
            Button("Back", systemImage: "chevron.left") {
              backFromCollection()
            }
          }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
          if let onTransfers {
            Button("Transfers", systemImage: "arrow.down.circle") { onTransfers() }
          }
          if importing {
            ProgressView().accessibilityLabel("Importing audio files")
          } else if !isDownloads {
            Button("Import", systemImage: "plus") { importer = true }
          }
          AccountButton(
            action: {
              searching = false
              onAccount()
            }, inToolbar: true)
        }
      }
      .fileImporter(
        isPresented: $importer, allowedContentTypes: [.audio], allowsMultipleSelection: true
      ) {
        switch $0 {
        case .success(let urls):
          importing = true
          Task {
            failedImports = await onImport(urls)
            importing = false
          }
        case .failure(let error): failedImports = [error.localizedDescription]
        }
      }
      .alert(
        "Some files couldn’t be imported",
        isPresented: Binding(
          get: { !failedImports.isEmpty }, set: { if !$0 { failedImports = [] } })
      ) {
        Button("OK", role: .cancel) { failedImports = [] }
      } message: {
        Text(failedImports.joined(separator: "\n"))
      }
  }

  private var collectionBackGesture: some Gesture {
    DragGesture(minimumDistance: 12, coordinateSpace: .local)
      .onChanged { value in
        guard !selectingDownloads, value.startLocation.x < 28, value.translation.width > 0,
          abs(value.translation.width) > abs(value.translation.height)
        else { return }
        searching = false
        backDrag = min(viewportWidth, value.translation.width)
      }
      .onEnded { value in
        let complete =
          backDrag > viewportWidth * 0.32
          || (backDrag > 12 && value.predictedEndTranslation.width > viewportWidth * 0.55)
        withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
          if complete { group = nil }
          backDrag = 0
        }
      }
  }

  private func backFromCollection() {
    searching = false
    withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
      if selectingDownloads {
        selectedDownloadIDs = []
        selectedCollections = []
      } else {
        group = nil
      }
    }
  }

  @ViewBuilder private func libraryRows(groups: [String: [Song]], shown: [Song], drillDown: Bool)
    -> some View
  {
    if (tab == "Songs" || drillDown) ? shown.isEmpty : groups.isEmpty {
      ContentUnavailableView(
        query.isEmpty ? (isDownloads ? "No Downloads" : "No local music") : "No matches",
        systemImage: isDownloads ? "arrow.down.circle" : "music.note",
        description: Text(
          query.isEmpty
            ? (isDownloads
              ? "Download songs from their menu to listen offline."
              : "Import audio files to listen on this device.")
            : "Try another title, artist or album."))
    } else if tab == "Songs" || drillDown {
      if grid {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 16) {
          ForEach(shown) { song in localSongCard(song, context: shown) }
        }.padding(.horizontal, 16)
      } else {
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, song in
          SongRow(
            song: song, context: shown, searchStyle: true,
            trackNumber: drillDown ? index + 1 : nil, onSelect: { searching = false },
            selectionAction: selectingDownloads ? { toggleDownloadSelection(song) } : nil,
            onHold: isDownloads ? { toggleDownloadSelection(song) } : nil,
            selected: selectedDownloadIDs.contains(song.id))
          if song.id != shown.last?.id {
            Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5)
              .padding(.leading, drillDown ? 56 : 84)
          }
        }
      }
    } else {
      let keys = groups.keys.sorted {
        if (savedCollections[$0] != nil) != (savedCollections[$1] != nil) {
          return savedCollections[$0] != nil
        }
        return collectionTitle($0).caseInsensitiveCompare(collectionTitle($1)) == .orderedAscending
      }
      if grid {
        LazyVGrid(
          columns: [
            GridItem(.adaptive(minimum: tab == "Artists" ? 130 : 140), spacing: 12)
          ], spacing: 16
        ) {
          ForEach(keys, id: \.self) { id in
            collection(id, songs: groups[id] ?? [], grid: true)
          }
        }.padding(.horizontal, 16)
      } else {
        ForEach(keys, id: \.self) { id in
          collection(id, songs: groups[id] ?? [], grid: false)
          rowDivider
        }
      }
    }
  }

  private func toggleDownloadSelection(_ song: Song) {
    searching = false
    withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.25)) {
      if !selectedDownloadIDs.insert(song.id).inserted { selectedDownloadIDs.remove(song.id) }
    }
  }

  private func toggleCollectionSelection(_ id: String, songs: [Song]) {
    searching = false
    withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.25)) {
      let ids = Set(songs.map(\.id))
      if selectedCollections.remove(id) != nil {
        selectedDownloadIDs.subtract(ids)
      } else {
        selectedCollections.insert(id)
        selectedDownloadIDs.formUnion(ids)
      }
    }
  }

  private var downloadSelectionBar: some View {
    HStack(spacing: 4) {
      Button {
        selectedDownloadIDs = Set(app.downloads.map(\.id))
      } label: {
        Image("AndroidCheck").resizable().frame(width: 20, height: 20).frame(width: 40, height: 40)
      }.accessibilityLabel("Select all downloads")
        .disabled(selectedDownloadIDs.isSuperset(of: app.downloads.map(\.id)))
      Text("\(selectedDownloadIDs.count) selected").font(.amber(size: 14, weight: .semibold))
      Spacer(minLength: 0)
      Button {
        let records = app.downloads.filter { selectedDownloadIDs.contains($0.id) }
        selectedDownloadIDs = []
        selectedCollections = []
        for record in records { app.removeDownload(record) }
      } label: {
        HStack(spacing: 4) {
          Image("AndroidDelete").resizable().frame(width: 18, height: 18)
          Text("Delete").font(.amber(size: 14, weight: .medium))
        }.foregroundStyle(Color(red: 1, green: 69 / 255, blue: 58 / 255))
      }.accessibilityLabel("Delete selected downloads").padding(.horizontal, 8)
      Button("Cancel") {
        withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.25)) {
          selectedDownloadIDs = []
          selectedCollections = []
        }
      }.font(.amber(size: 14, weight: .medium)).padding(.horizontal, 8)
    }.buttonStyle(.plain).foregroundStyle(.primary).padding(.horizontal, 4).frame(height: 44)
      .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 11))
      .padding(.horizontal, 16).padding(.bottom, 4)
  }

  private var localSearchField: some View {
    HStack(spacing: 10) {
      NativeSearchBar(
        text: $query, focus: $searching, placeholder: "Search this folder",
        accessibilityLabel: isDownloads ? "Search downloads" : "Search local music",
        onSubmit: { searching = false })
      Button {
        searching = false
        withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
          if isDownloads {
            app.settings.downloadedMusicGrid = !grid
          } else {
            app.settings.localMusicGrid = !grid
          }
        }
        app.save()
      } label: {
        Image(grid ? "AndroidListView" : "AndroidGridView")
          .resizable().frame(width: 19, height: 19)
          .frame(width: 32, height: 32)
      }.accessibilityLabel(
        grid ? "Switch to list view" : "Switch to grid view")
      Menu {
        Picker(
          "Sort music",
          selection: Binding(
            get: { sort },
            set: {
              if isDownloads {
                app.settings.downloadedMusicSort = $0
              } else {
                app.settings.localMusicSort = $0
              }
              app.save()
            })
        ) {
          ForEach(LocalMusicSort.allCases, id: \.self) { Text($0.label).tag($0) }
        }
      } label: {
        Image("AndroidSort").resizable().frame(width: 19, height: 19).frame(width: 32, height: 32)
      }.accessibilityLabel("Sort music")
    }.padding(.leading, 8).padding(.trailing, 16)
      .foregroundStyle(.secondary).padding(.bottom, 4)
  }

  private var localTabs: some View {
    HStack(spacing: 0) {
      ForEach(["Songs", "Artists", "Albums"], id: \.self) { name in
        Button {
          searching = false
          withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) {
            tab = name
            group = nil
          }
        } label: {
          HStack(spacing: 6) {
            Image(
              name == "Songs"
                ? "AndroidMusicNote" : name == "Artists" ? "AndroidPerson" : "AndroidAlbum"
            )
            .resizable().frame(width: 18, height: 18)
            Text(name).font(.amber(size: 14, weight: .medium))
          }.frame(maxWidth: .infinity).padding(.vertical, 12)
            .foregroundStyle(tab == name ? Color.primary : Color.secondary)
            .overlay(alignment: .bottom) {
              if tab == name {
                Capsule().fill(Color.primary).frame(height: 3)
                  .matchedGeometryEffect(id: "localTabIndicator", in: tabIndicator)
              }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
          .accessibilityLabel(name)
      }
    }
  }

  private func localSongCard(_ song: Song, context: [Song]) -> some View {
    Button {
      if selectingDownloads {
        toggleDownloadSelection(song)
        return
      }
      searching = false
      player.play(song, context: context, source: isDownloads ? "Downloads" : "Local Music")
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        Artwork(url: song.thumbnailURL, radius: 12, placeholderAsset: "AndroidMusicNote")
          .aspectRatio(1, contentMode: .fit)
          .overlay {
            SongArtworkPlaybackOverlay(songID: song.id, radius: 12)
          }
          .overlay(alignment: .topTrailing) {
            if selectedDownloadIDs.contains(song.id) {
              Image("AndroidCheckCircle").resizable().frame(width: 24, height: 24)
                .foregroundStyle(.white).background(.black.opacity(0.5), in: Circle()).padding(6)
            }
          }
          .padding(.bottom, 8)
        HStack(spacing: 4) {
          if song.isExplicit == true { ExplicitBadge() }
          Text(song.title).font(.amber(size: 16, weight: .medium)).lineLimit(1)
        }
        Text(song.artist).font(.amber(size: 14)).foregroundStyle(.secondary).lineLimit(1)
      }.padding(4).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("Play " + song.title)
      .songContextMenu(
        song: song,
        selectionHold: isDownloads ? { toggleDownloadSelection(song) } : nil,
        onPresent: { searching = false }
      )
      .accessibilityAction(named: "Song options") { app.songForActions = song }
  }

  private func collection(_ id: String, songs: [Song], grid: Bool) -> some View {
    Button {
      searching = false
      if selectingDownloads && tab == "Albums" {
        toggleCollectionSelection(id, songs: songs)
        return
      }
      withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.3)) { group = id }
    } label: {
      Group {
        if grid {
          VStack(spacing: 8) {
            GeometryReader { geometry in
              let width = geometry.size.width * (tab == "Artists" ? 0.88 : 1)
              collectionArtwork(
                songs: songs, size: width, grid: true, cover: savedCollections[id]?.thumbnailURL,
                playlist: savedCollections[id]?.isPlaylist == true
              )
              .frame(width: width, height: width)
              .frame(width: geometry.size.width, height: geometry.size.height)
            }.aspectRatio(tab == "Artists" ? 1 / 0.88 : 1, contentMode: .fit)
            collectionCaption(
              collectionTitle(id), count: songs.count, artist: songs.first?.artist,
              centered: tab == "Artists", playlist: savedCollections[id]?.isPlaylist == true)
          }.padding(4)
        } else {
          HStack(spacing: 14) {
            collectionArtwork(
              songs: songs, size: 48, grid: false, cover: savedCollections[id]?.thumbnailURL,
              playlist: savedCollections[id]?.isPlaylist == true
            )
            .frame(width: 48, height: 48)
            collectionCaption(
              collectionTitle(id), count: songs.count, artist: songs.first?.artist,
              playlist: savedCollections[id]?.isPlaylist == true)
            Image(selectedCollections.contains(id) ? "AndroidCheckCircle" : "AndroidPlayArrow")
              .resizable().scaledToFit().frame(width: 20, height: 20)
              .foregroundStyle(.secondary)
          }.padding(.horizontal, 16).padding(.vertical, 10)
        }
      }.contentShape(Rectangle())
        .background(selectedCollections.contains(id) ? Color.primary.opacity(0.14) : .clear)
    }.buttonStyle(.plain).accessibilityLabel(
      "Open " + (tab == "Artists" ? "artist " : "album ") + collectionTitle(id)
    )
    .collectionContextMenu(
      target: collectionActionTarget(id, songs: songs),
      selectionHold: isDownloads && tab == "Albums"
        ? { toggleCollectionSelection(id, songs: songs) } : nil,
      onPresent: { searching = false })
  }

  private func collectionActionTarget(_ id: String, songs: [Song]) -> CollectionActionTarget {
    CollectionActionTarget(
      id: id, title: collectionTitle(id),
      subtitle: songs.first?.artist != collectionTitle(id)
        ? (songs.first?.artist ?? "") : "\(songs.count) song\(songs.count == 1 ? "" : "s")",
      thumbnailURL: savedCollections[id]?.thumbnailURL
        ?? songs.first(where: { $0.thumbnailURL != nil })?.thumbnailURL,
      songs: songs)
  }

  private func collectionArtwork(
    songs: [Song], size: CGFloat, grid: Bool, cover: URL? = nil, playlist: Bool = false
  )
    -> some View
  {
    let artist = tab == "Artists"
    let radius = artist ? size / 2 : grid ? CGFloat(12) : 10
    let url = cover ?? songs.first(where: { $0.thumbnailURL != nil })?.thumbnailURL
    return ZStack {
      artist ? localContainer(primary: true) : localContainer(primary: false)
      Image(artist ? "AndroidPerson" : playlist ? "AndroidQueueMusic" : "AndroidAlbum").resizable()
        .frame(width: grid ? (artist ? 44 : 36) : 26, height: grid ? (artist ? 44 : 36) : 26)
        .foregroundStyle(localContainerForeground(primary: artist))
      if !artist, let url { Artwork(url: url, radius: radius) }
    }.clipShape(RoundedRectangle(cornerRadius: radius))
      .overlay {
        if !artist {
          RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.15), lineWidth: 1)
        }
      }
  }


  private func localContainer(primary: Bool) -> Color {
    let rgb =
      colorScheme == .dark ? (primary ? 0x4F378B : 0x4A4458) : (primary ? 0xEADDFF : 0xE8DEF8)
    return Color(
      red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  private func localContainerForeground(primary: Bool) -> Color {
    let rgb =
      colorScheme == .dark ? (primary ? 0xEADDFF : 0xE8DEF8) : (primary ? 0x21005D : 0x1D192B)
    return Color(
      red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }

  private func drillDownHeader(_ id: String, songs: [Song]) -> some View {
    let title = collectionTitle(id)
    let artwork =
      tab == "Albums"
      ? (savedCollections[id]?.thumbnailURL
        ?? songs.first(where: { $0.thumbnailURL != nil })?.thumbnailURL) : nil
    return VStack(spacing: 0) {
      HStack {
        Button {
          backFromCollection()
        } label: {
          Image("AndroidArrowBack").resizable().frame(width: 24, height: 24).frame(
            width: 44, height: 44)
        }
        .accessibilityLabel("Back to collections")
        Spacer()
        Image(systemName: "ellipsis").font(.system(size: 21, weight: .medium))
          .foregroundStyle(.primary).frame(width: 44, height: 44).contentShape(Rectangle())
          .collectionActionsMenu(target: collectionActionTarget(id, songs: songs),
            onPresent: { searching = false })
          .accessibilityLabel("Collection options")
      }.padding(.horizontal, 6)
      Group {
        if let artwork {
          Artwork(url: artwork, radius: 16)
        } else {
          ZStack {
            RoundedRectangle(cornerRadius: 16).fill(localContainer(primary: false))
            Image("AndroidPerson").resizable().frame(width: 64, height: 64).foregroundStyle(
              localContainerForeground(primary: false))
          }
        }
      }.frame(width: 188, height: 188).padding(.top, 4)
      Text(title).font(.amber(size: 22, weight: .bold)).tracking(-0.4).lineLimit(1).padding(
        .horizontal, 16
      ).padding(.top, 14)
      Text((artwork == nil ? "Artist · " : "") + "\(songs.count) tracks")
        .font(.amber(size: 14)).foregroundStyle(.secondary)
      HStack(spacing: 10) {
        Button {
          guard !songs.isEmpty else { return }
          player.shuffle = true
          player.playQueue(songs, start: Int.random(in: songs.indices), source: title)
        } label: {
          Image("AndroidShuffle").resizable().frame(width: 18, height: 18).frame(
            width: 50, height: 50)
        }.accessibilityLabel("Shuffle collection")
        Button {
          player.playQueue(songs, source: title)
        } label: {
          HStack(spacing: 6) {
            Image("AndroidPlayArrow").resizable().frame(width: 18, height: 18)
            Text("Play").font(.amber(size: 16, weight: .medium))
          }.padding(.horizontal, 32).frame(height: 50)
        }.accessibilityLabel("Play collection")
      }.buttonStyle(LocalCollectionPlayButtonStyle()).padding(.top, 22).padding(.bottom, 14)
    }.buttonStyle(.plain).padding(.top, 6)
  }

  private func collectionCaption(
    _ title: String, count: Int, artist: String?, centered: Bool = false, playlist: Bool = false
  ) -> some View {
    let credit =
      playlist
      ? "Playlist · " : tab == "Albums" && artist != title ? artist.map { $0 + " · " } ?? "" : ""
    return VStack(alignment: centered ? .center : .leading, spacing: 0) {
      Text(title).font(.amber(size: 16, weight: .medium)).lineLimit(1)
      Text(credit + "\(count) song\(count == 1 ? "" : "s")").font(.amber(size: 12))
        .foregroundStyle(.secondary).lineLimit(1)
    }.frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
  }

  private var rowDivider: some View {
    Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5).padding(.leading, 84)
  }

  private func sectionHeading(count: Int) -> some View {
    let unit = tab == "Artists" ? "artist" : tab == "Albums" ? "album" : "song"
    return HStack(spacing: 8) {
      Image(
        tab == "Artists"
          ? "AndroidPerson" : tab == "Albums" ? "AndroidAlbum" : "AndroidLibraryMusic"
      )
      .resizable().frame(width: 16, height: 16)
      Text("\(count) \(unit)\(count == 1 ? "" : "s")").font(.amber(size: 12, weight: .medium))
      Spacer(minLength: 0)
    }.foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 14)
  }
}

private struct LocalCollectionPlayButtonStyle: ButtonStyle {
  @Environment(\.colorScheme) private var colorScheme
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.background(
      (colorScheme == .dark
        ? Color(red: 13 / 255, green: 13 / 255, blue: 15 / 255)
        : Color(red: 247 / 255, green: 247 / 255, blue: 249 / 255))
        .opacity(configuration.isPressed ? 0.9 : 0.6), in: Capsule()
    )
    .overlay(Capsule().stroke(.white.opacity(0.1), lineWidth: 0.5))
    .scaleEffect(configuration.isPressed ? 0.97 : 1)
  }
}

struct LocalPlaylistView: View {
  @Environment(AppModel.self) var app
  let playlistID: UUID
  var preview: UserPlaylist? = nil
  private var savedPlaylist: UserPlaylist? { app.playlists.first { $0.id == playlistID } }
  var body: some View {
    if let playlist = savedPlaylist ?? preview {
      ReleaseDetailView(page: DetailPage(browseId: LibraryPlaylistEntry.localID(playlist.id),
        title: playlist.name, subtitle: "", thumbnailURL: playlist.artworkURL,
        kind: .playlist, songs: playlist.songs, sections: [], description: playlist.appearance?.description),
        localPlaylistID: savedPlaylist?.id, savePlaylistPreview: savedPlaylist == nil ? {
          app.createPlaylist(named: playlist.name, songs: playlist.songs, appearance: playlist.appearance, id: playlist.id)
        } : nil)
    }
  }
}
struct LibraryFolderRow: View {
  let icon: String, title: String
  var body: some View {
    HStack(spacing: 16) {
      Image(icon).resizable().frame(width: 24, height: 24)
      Text(title).font(.amber(size: 16)).frame(maxWidth: .infinity, alignment: .leading)
      LibraryChevron().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        .foregroundStyle(.secondary.opacity(0.6)).frame(width: 20, height: 20)
    }.foregroundStyle(.primary).padding(.horizontal, 16).frame(minHeight: 54)
      .contentShape(Rectangle())
  }
}

private struct LibraryChevron: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.width * 9.5 / 24, y: rect.height * 6.2 / 24))
    path.addLine(to: CGPoint(x: rect.width * 15.3 / 24, y: rect.height / 2))
    path.addLine(to: CGPoint(x: rect.width * 9.5 / 24, y: rect.height * 17.8 / 24))
    return path
  }
}


private struct DeviceCollectionShelf: View {
  @Environment(AppModel.self) private var app
  var onAccount: () -> Void
  @State private var showAll = false
  private var records: [SavedDownloadCollection] {
    app.downloadCollections.filter { !$0.availableSongs(in: app.downloads).isEmpty }
  }
  var body: some View {
    if !records.isEmpty {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Text("On device").font(.amber(size: 22, weight: .bold)).tracking(-0.4)
          Spacer()
          if records.count > 5 {
            Button("Show all") { showAll = true }
              .font(.amber(size: 14, weight: .semibold)).foregroundStyle(.secondary)
              .accessibilityIdentifier("showAllOfflineCollections")
          }
        }.padding(.horizontal, 16).padding(.vertical, 10)
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 14) {
            ForEach(Array(records.prefix(5))) { card($0, width: 150) }
          }.padding(.horizontal, 16)
        }
      }.padding(.bottom, 26)
        .navigationDestination(isPresented: $showAll) {
          GeometryReader { geometry in
            let columns = max(2, Int((geometry.size.width - 32) / 150))
            let width = max(
              1, (geometry.size.width - 32 - CGFloat(columns - 1) * 14) / CGFloat(columns))
            ScrollView {
              LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: columns),
                spacing: 20
              ) {
                ForEach(records) { card($0, width: width) }
              }.padding(16).padding(.bottom, 100)
            }
          }.navigationTitle("On device").navigationBarTitleDisplayMode(.inline)
        }
    }
  }
  private func card(_ record: SavedDownloadCollection, width: CGFloat) -> some View {
    NavigationLink {
      DownloadsView(onAccount: onAccount, initialCollectionID: record.id)
    } label: {
      MediaCard(
        item: ShelfItem(
          id: record.id, title: record.title,
          subtitle: record.subtitle, thumbnailURL: record.thumbnailURL), width: width)
    }.buttonStyle(.plain)
      .accessibilityLabel("Open downloaded " + record.title)
      .accessibilityIdentifier("offlineCollection-" + record.id)
      .collectionContextMenu(
        target: CollectionActionTarget(
          id: "saved:" + record.id, title: record.title, subtitle: record.subtitle,
          thumbnailURL: record.thumbnailURL, songs: record.availableSongs(in: app.downloads)))
  }
}

extension AppModel {
  func importLocalFiles(_ urls: [URL]) async -> [String] {
    var failures: [String] = []
    for url in urls {
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      let name = "\(UUID().uuidString)-\(url.lastPathComponent)"
      let dest = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(name)
      do {
        try await Task.detached(priority: .userInitiated) {
          try FileManager.default.copyItem(at: url, to: dest)
        }.value
        localSongs.append(
          await LocalAudioTags.song(
            at: dest, localFile: name,
            fallbackTitle: url.deletingPathExtension().lastPathComponent))
      } catch { failures.append(url.lastPathComponent) }
    }
    save()
    return failures
  }
}
