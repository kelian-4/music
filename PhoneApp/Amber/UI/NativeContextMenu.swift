import SwiftUI
import UIKit

struct CatalogueDestination: Hashable {
  let id: String
  var preview: DetailPage? = nil
  var namespace: Namespace.ID? = nil
  init(id: String, preview: DetailPage? = nil, namespace: Namespace.ID? = nil) {
    self.id = id
    self.preview = preview
    self.namespace = namespace
  }
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.namespace == rhs.namespace }
  func hash(into hasher: inout Hasher) {
    hasher.combine(id)
    hasher.combine(namespace)
  }
}

struct ArtistSongsDestination: Hashable {
  let artistID: String
  let artistName: String
  let endpoint: BrowseEndpoint?
  let preview: [Song]
  private let identity = UUID()
  init(page: DetailPage, preview: [Song]) {
    artistID = page.browseId
    artistName = page.title
    endpoint = page.artistSongsEndpoint
    self.preview = preview
  }
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.identity == rhs.identity }
  func hash(into hasher: inout Hasher) { hasher.combine(identity) }
}

struct CatalogueShelfDestination: Hashable {
  let shelf: HomeShelf
  private let identity = UUID()
  init(shelf: HomeShelf) { self.shelf = shelf }
  static func == (lhs: Self, rhs: Self) -> Bool { lhs.identity == rhs.identity }
  func hash(into hasher: inout Hasher) { hasher.combine(identity) }
}

extension View {
  func catalogueDestinations(onAccount: @escaping () -> Void = {}) -> some View {
    navigationDestination(for: CatalogueDestination.self) { destination in
      DetailView(id: destination.id, preview: destination.preview)
        .modifier(CatalogueAlbumZoomDestination(id: destination.id, namespace: destination.namespace))
    }
    .navigationDestination(for: LibraryDestination.self) { LibraryDestinationView(destination: $0, onAccount: onAccount) }
    .navigationDestination(for: ArtistSongsDestination.self) { ArtistSongsView(destination: $0) }
    .navigationDestination(for: WebDavDestination.self) { _ in WebDavView() }
    .navigationDestination(for: CatalogueShelfDestination.self) { NewMusicShelfContents(shelf: $0.shelf) }
    .navigationDestination(for: MoodGenre.self) { MoodGenreView(category: $0).id($0.id) }
  }
  func songContextMenu(
    song: Song, selectionHold: (() -> Void)? = nil, onPresent: (() -> Void)? = nil,
    onRemoveFromPlaylist: (() -> Void)? = nil, playbackSong: Song? = nil
  ) -> some View {
    modifier(SongNativeContextMenu(song: song, selectionHold: selectionHold, onPresent: onPresent,
      onRemoveFromPlaylist: onRemoveFromPlaylist, playbackSong: playbackSong))
  }

  func collectionActionsMenu(
    target: CollectionActionTarget, onPresent: (() -> Void)? = nil
  ) -> some View {
    modifier(CollectionNativeContextMenu(target: target, onPresent: onPresent, asMenu: true))
  }

  func collectionContextMenu(
    target: CollectionActionTarget, selectionHold: (() -> Void)? = nil,
    onPresent: (() -> Void)? = nil
  ) -> some View {
    modifier(
      CollectionNativeContextMenu(
        target: target, selectionHold: selectionHold, onPresent: onPresent))
  }
}

@MainActor private func dismissMenuKeyboard(_ action: (() -> Void)?) {
  action?()
  UIApplication.shared.sendAction(
    #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}


private struct SongNativeContextMenu: ViewModifier {
  @Environment(AppModel.self) private var app
  let song: Song
  var selectionHold: (() -> Void)?
  var onPresent: (() -> Void)?
  var onRemoveFromPlaylist: (() -> Void)?
  var playbackSong: Song?
  @State private var playlist = false

  @ViewBuilder func body(content: Content) -> some View {
    if let selectionHold {
      content.highPriorityGesture(
        LongPressGesture(minimumDuration: 0.5).onEnded { _ in
          dismissMenuKeyboard(onPresent)
          selectionHold()
        })
    } else {
      content.contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12))
        .contextMenu {
          SongNativeActions(
            song: song, onPlaylist: { playlist = true },
            beforeAction: { dismissMenuKeyboard(onPresent) }, onRemoveFromPlaylist: onRemoveFromPlaylist,
            playbackSong: playbackSong)
        }
        .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }
    }
  }
}

struct SongNativeActions: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let song: Song
  var onPlaylist: () -> Void
  var beforeAction: () -> Void
  var onRemoveFromPlaylist: (() -> Void)? = nil
  var playbackSong: Song? = nil

  var body: some View {
    ControlGroup {
      if !song.isLocal {
        if app.containsMusicLibrarySong(song.id) {
          Button(action: download) { Label(LocalizedStringKey(downloadTitle), systemImage: "arrow.down.circle.fill") }
        } else {
          Button {
            beforeAction()
            app.addToMusicLibrary(song)
          } label: { Label("Add", systemImage: "plus.circle.fill") }
        }
      }
      Button {
        beforeAction()
        app.toggleMusicLibraryFavorite(song)
      } label: {
        Label(LocalizedStringKey(app.isMusicLibraryFavorite(song) ? "Undo Favorite" : "Favorite"), systemImage: "star.fill")
      }
      if song.isYouTube, let url = URL(string: "https://music.youtube.com/watch?v=" + song.videoId) {
        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up.fill") }
      }
    }.controlGroupStyle(.automatic)
    Divider()
    Button(action: {
      beforeAction()
      onPlaylist()
    }) { menuLabel("Add to playlist", icon: "AndroidPlaylistAdd") }
    if !song.isLocal && !app.containsMusicLibrarySong(song.id) {
      Button(action: download) { menuLabel(downloadTitle, icon: "AndroidDownload") }
    }
    Divider()
    Button {
      beforeAction()
      player.addToQueue([playbackSong ?? song], playNext: true)
    } label: { menuLabel("Play next", icon: "AndroidPlaylistPlay") }
    if song.isYouTube {
      Button {
        beforeAction()
        player.playRadio(song)
      } label: { menuLabel("Start radio", icon: "AndroidRadio") }
    }
    Button {
      beforeAction()
      player.addToQueue([playbackSong ?? song])
    } label: { menuLabel("Add to queue", icon: "AndroidQueueMusic") }
    if song.albumBrowseId != nil || song.artistBrowseId != nil { Divider() }
    if let album = song.albumBrowseId {
      Button {
        beforeAction()
        app.actionBrowseID = album
      } label: {
        Label("View Album", systemImage: "music.note.square")
        if let name = song.albumName { Text(name) }
      }
    }
    if let artist = song.artistBrowseId {
      Button {
        beforeAction()
        app.actionBrowseID = artist
      } label: { Label("View Artist", systemImage: "music.mic") }
    }
    if app.signedIn && song.isYouTube {
      Divider()
      Button {
        beforeAction()
        Task { await app.rate(song, as: app.ratings[song.id] == "DISLIKE" ? "INDIFFERENT" : "DISLIKE") }
      } label: { Label("Suggest Less", systemImage: "hand.thumbsdown") }
    }
    if !song.isLocal && app.containsMusicLibrarySong(song.id) {
      Divider()
      Button(role: .destructive) {
        beforeAction()
        app.songForLibraryRemoval = song
      } label: { Label("Remove from Library", systemImage: "trash") }
    }
    if let onRemoveFromPlaylist {
      Divider()
      Button(role: .destructive) { beforeAction(); onRemoveFromPlaylist() } label: {
        Label("Remove from Playlist", systemImage: "minus.circle")
      }
    }
  }

  private var downloadTitle: String {
    switch app.downloadStates[song.id] {
    case .queued, .downloading: "Cancel download"
    case .complete: "Delete download"
    case .failed: "Retry download"
    default: "Download"
    }
  }
  private func download() {
    beforeAction()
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

private struct CollectionNativeContextMenu: ViewModifier {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let target: CollectionActionTarget
  var selectionHold: (() -> Void)?
  var onPresent: (() -> Void)?
  var asMenu = false
  @State private var error: String?
  @State private var errorTitle = "Couldn’t load the whole list"
  @State private var management: PlaylistManagementTarget?

  @ViewBuilder func body(content: Content) -> some View {
    if let selectionHold {
      content.highPriorityGesture(
        LongPressGesture(minimumDuration: 0.5).onEnded { _ in
          dismissMenuKeyboard(onPresent)
          selectionHold()
        })
    } else {
      Group {
        if asMenu {
          Menu { menuActions } label: { content }.tint(.primary)
        } else {
          content.contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12))
            .contextMenu { menuActions.tint(.primary) }
        }
      }
        .playlistManagement($management)
        .alert(
          errorTitle,
          isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } })
        ) {
          Button("OK", role: .cancel) { error = nil }
        } message: {
          Text(error ?? "")
        }
    }
  }
  @ViewBuilder private var menuActions: some View {
    if let id = target.remoteActionID,
      target.actionKind == .album || target.actionKind == .playlist
    {
      let saved = app.musicLibrary.containsCompleteCollection(MusicLibrary.collectionID(id), catalogue: target.page)
      if !saved {
        Button {
          perform {
            guard let page = try await app.pageForActionTarget(target) else { return }
            try await app.addToMusicLibrary(page)
          }
        } label: { Label("Add to Library", systemImage: "plus.circle") }
          .disabled(app.collectionActionsInFlight.contains(target.id))
      }
    }
    if target.fromCard {
      playAction("Play", icon: "AndroidPlayArrow", shuffled: false)
      playAction("Shuffle", icon: "AndroidShuffle", shuffled: true)
    }
    queueAction("Play next", icon: "AndroidPlaylistPlay") {
      player.addToQueue($0, playNext: true)
    }
    queueAction("Add to queue", icon: "AndroidQueueMusic") { player.addToQueue($0) }
    if target.remoteActionID != nil {
      Button {
        perform {
          guard let page = try await app.pageForActionTarget(target) else { return }
          try await app.downloadAll(page)
        }
      } label: {
        menuLabel("Download all", icon: "AndroidDownload")
      }
      .disabled(app.collectionActionsInFlight.contains(target.id))
    }
    if let open = target.onOpen {
      Button(action: {
        dismissMenuKeyboard(onPresent)
        open()
      }) { menuLabel(target.openActionTitle, icon: "AndroidChevronRight") }
    } else if let id = target.remoteActionID {
      NavigationLink(value: CatalogueDestination(id: id)) {
        menuLabel(target.openActionTitle, icon: "AndroidChevronRight")
      }
    }
    if let url = target.actionShareURL {
      ShareLink(item: url) { menuLabel("Share", icon: "AndroidShare") }
    }
    if let id = target.pinnableID {
      let pinned = app.settings.pinnedPlaylists?.contains(id) == true
      Button {
        dismissMenuKeyboard(onPresent)
        if !app.togglePinnedPlaylist(id) && !pinned {
          errorTitle = "Pin limit reached"
          error =
            "You can pin up to \(AppModel.maximumPinnedPlaylists) playlists. Unpin one to add another."
        }
      } label: {
        menuLabel(pinned ? "Unpin Playlist" : "Pin Playlist", icon: "AndroidPin")
      }
    }
    if let playlist = app.editableAccountPlaylist(target.remoteActionID) {
      Button {
        management = PlaylistManagementTarget(playlist: playlist, kind: .rename)
      } label: {
        menuLabel("Rename", icon: "AndroidEdit")
      }
      Button(role: .destructive) {
        management = PlaylistManagementTarget(playlist: playlist, kind: .delete)
      } label: {
        menuLabel("Delete playlist", icon: "AndroidDelete")
      }
    }
    if let collection = savedCollection {
      Menu {
        Button(role: .destructive) {
          app.removeDownloadedCollection(collection.id)
        } label: {
          menuLabel("Delete download", icon: "AndroidDelete")
        }
        Button("Cancel", role: .cancel) {}
      } label: {
        menuLabel("Delete download", icon: "AndroidDelete")
      }
    }
  }
  private var savedCollection: SavedDownloadCollection? {
    let id = target.id.hasPrefix("saved:") ? String(target.id.dropFirst(6)) : target.id
    return app.downloadCollections.first {
      $0.id == id && !$0.availableSongs(in: app.downloads).isEmpty
    }
  }
  private func queueAction(_ title: String, icon: String, action: @escaping ([Song]) -> Void)
    -> some View
  {
    Button {
      perform { action(try await app.songsForActionTarget(target)) }
    } label: {
      menuLabel(title, icon: icon)
    }
    .disabled(app.collectionActionsInFlight.contains(target.id))
  }
  private func playAction(_ title: String, icon: String, shuffled: Bool) -> some View {
    Button {
      perform { try await player.playCollection(target, app: app, shuffled: shuffled) }
    } label: { menuLabel(title, icon: icon) }
      .disabled(app.collectionActionsInFlight.contains(target.id))
  }
  private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
    dismissMenuKeyboard(onPresent)
    guard app.collectionActionsInFlight.insert(target.id).inserted else { return }
    Task { @MainActor in
      defer { app.collectionActionsInFlight.remove(target.id) }
      do { try await operation() } catch is CancellationError {} catch {
        errorTitle = "Couldn’t load the whole list"
        self.error = error.localizedDescription
      }
    }
  }
}

private func menuLabel(_ title: String, icon: String) -> some View {
  Label {
    Text(LocalizedStringKey(title))
  } icon: {
    Image(systemName: [
      "AndroidFavoriteBorder": "star", "AndroidThumbDown": "hand.thumbsdown",
      "AndroidPlaylistAdd": "text.badge.plus", "AndroidDownload": "arrow.down.circle",
      "AndroidRadio": "dot.radiowaves.left.and.right", "AndroidPlaylistPlay": "text.line.first.and.arrowtriangle.forward",
      "AndroidQueueMusic": "text.line.last.and.arrowtriangle.forward", "AndroidAlbum": "square.stack",
      "AndroidPerson": "person", "AndroidShare": "square.and.arrow.up", "AndroidChevronRight": "chevron.right",
      "AndroidPin": "pin", "AndroidEdit": "pencil", "AndroidDelete": "trash",
      "AndroidPlayArrow": "play.fill", "AndroidShuffle": "shuffle",
    ][icon] ?? "ellipsis")
  }
}

struct PlaylistManagementTarget: Identifiable {
  enum Kind: String { case rename, delete }
  var playlist: AccountPlaylist
  var kind: Kind
  var id: String { playlist.id + ":" + kind.rawValue }
}

extension View {
  func playlistManagement(
    _ target: Binding<PlaylistManagementTarget?>, onSuccess: @escaping () -> Void = {}
  ) -> some View {
    modifier(PlaylistManagementPresentation(target: target, onSuccess: onSuccess))
  }
}


private struct PlaylistManagementPresentation: ViewModifier {
  @Environment(AppModel.self) private var app
  @Binding var target: PlaylistManagementTarget?
  var onSuccess: () -> Void
  @State private var deleting = false
  @State private var error: String?

  private var rename: Binding<PlaylistManagementTarget?> {
    Binding(
      get: { target?.kind == .rename ? target : nil },
      set: { target = $0 })
  }
  private var deletePresented: Binding<Bool> {
    Binding(
      get: { target?.kind == .delete },
      set: { if !$0 && target?.kind == .delete { target = nil } })
  }
  func body(content: Content) -> some View {
    content
      .sheet(item: rename) { PlaylistManagementSheet(target: $0, onSuccess: onSuccess) }
      .alert(
        "Delete playlist?", isPresented: deletePresented,
        presenting: target?.playlist
      ) { playlist in
        Button("Delete playlist", role: .destructive) { delete(playlist) }
        Button("Cancel", role: .cancel) {}
      } message: { playlist in
        Text("“\(playlist.title)” will be deleted from your YouTube Music account.")
      }
      .alert(
        "Couldn’t delete playlist",
        isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button("OK", role: .cancel) { error = nil }
      } message: {
        Text(error ?? "")
      }
  }
  private func delete(_ playlist: AccountPlaylist) {
    guard !deleting else { return }
    deleting = true
    Task { @MainActor in
      defer { deleting = false }
      do {
        try await app.deleteAccountPlaylist(playlist.id)
        onSuccess()
      } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}

struct PlaylistManagementSheet: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  let target: PlaylistManagementTarget
  var onSuccess: () -> Void = {}
  @State private var name: String
  @State private var working = false
  @State private var error: String?
  @FocusState private var focused: Bool
  init(target: PlaylistManagementTarget, onSuccess: @escaping () -> Void = {}) {
    self.target = target
    self.onSuccess = onSuccess
    _name = State(initialValue: target.playlist.title)
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Button {
          dismiss()
        } label: {
          Image(systemName: "arrow.left").frame(width: 44, height: 44)
        }.accessibilityLabel("Back")
        Text("Rename playlist")
          .font(.amber(size: 22)).frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.leading, 8).padding(.trailing, 22)
      Divider()
      TextField("Playlist name", text: $name).focused($focused).submitLabel(.done)
        .onSubmit(save).font(.amber(size: 16))
        .padding(12).background(
          Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 11)
        )
        .padding(.horizontal, 22).padding(.vertical, 16)
      if let error {
        Text(error).font(.amber(size: 14)).foregroundStyle(.red).padding(.horizontal, 22)
          .padding(.bottom, 12)
      }
      Button(action: save) {
        HStack {
          if working { ProgressView().tint(Color(.systemBackground)) }
          Text("Save name")
        }.font(.amber(size: 16, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 44)
          .background(Color.primary, in: Capsule())
          .foregroundStyle(Color(.systemBackground))
      }.disabled(
        working || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || name == target.playlist.title
      )
      .padding(.horizontal, 22)
      Spacer(minLength: 28)
    }.buttonStyle(.plain).padding(.top, 8).disabled(working)
      .presentationDetents([.height(300)]).presentationDragIndicator(.visible)
      .interactiveDismissDisabled(working)
      .onAppear { focused = true }
  }
  private func save() {
    guard !working, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      name != target.playlist.title
    else { return }
    focused = false
    working = true
    error = nil
    Task { @MainActor in
      defer { working = false }
      do {
        try await app.renameAccountPlaylist(target.playlist.id, title: name)
        onSuccess()
        dismiss()
      } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
  }
}
