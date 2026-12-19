import SwiftUI

struct PlaylistMusicPicker: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  let playlistName: String
  let existingSongs: [Song]
  var onAdd: ([Song]) -> Void
  @State private var selection: [Song] = []
  @State private var query = ""
  @State private var searchFocus = false
  @State private var results: [SearchResult] = []
  @State private var searching = false
  @State private var searchError: String?
  @State private var suggestions: [Song] = []
  private var library: MusicLibrary { app.browsingMusicLibrary }
  private var selectedIDs: Set<String> { Set(existingSongs.map(\.id) + selection.map(\.id)) }
  private var title: String { String(localized: "Add to “\(playlistName)”") }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          NativeSearchBar(text: $query, focus: $searchFocus,
            placeholder: String(localized: "Artists, songs, lyrics, and more"))
            .padding(.horizontal, 8).padding(.bottom, 16)
          if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rootContents
          } else { searchContents }
        }.padding(.bottom, 24)
      }.scrollDismissesKeyboard(.interactively)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(Color.primary) }.tint(.primary)
              .accessibilityLabel("Cancel")
          }
          ToolbarItem(placement: .confirmationAction) { doneButton }
        }
        .background(Color(.systemBackground))
        .task(id: query) { await search() }
        .task {
          guard let seed = existingSongs.first(where: \.isYouTube) else { return }
          guard let songs = try? await MusicRepository.shared.radio(seed.videoId), !Task.isCancelled else { return }
          var seen = selectedIDs
          suggestions = songs.filter { seen.insert($0.id).inserted }
        }
    }.padding(.top, 32).background(Color(.systemBackground)).tint(app.accentColor)
  }

  private var doneButton: some View {
    Button {
      searchFocus = false
      onAdd(selection)
      dismiss()
    } label: { Image(systemName: "checkmark").font(.system(size: 20, weight: .medium)).foregroundStyle(.white) }
      .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
      .accessibilityLabel("Done").accessibilityIdentifier("playlist-picker-done")
  }
  private var rootContents: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Library").font(.system(size: 17, weight: .semibold)).padding(.bottom, 10)
      folder("Artists", icon: "music.mic") { artists }
      folder("Albums", icon: "square.stack") { albums }
      folder("Songs", icon: "music.note") {
        songList(library.songs.map(\.song).sorted(by: titleOrder), title: "Songs")
      }
      folder("Playlists", icon: "music.note.list") { playlists }
      folder("Downloaded", icon: "arrow.down.circle") {
        let downloads = Set(app.downloads.map(\.id))
        songList(library.songs.map(\.song).filter { $0.isLocal || downloads.contains($0.id) }, title: "Downloaded")
      }
      folder("Recently Added", icon: "clock", separator: false) {
        songList(library.songs.sorted { $0.addedAt > $1.addedAt }.map(\.song), title: "Recently Added")
      }
    }.padding(.horizontal, 20)
      .padding(.bottom, 24)
      .appendSuggestedSongs(suggestions, selected: selectedIDs, toggle: toggle)
  }
  private func folder<Destination: View>(_ title: String, icon: String, separator: Bool = true,
    @ViewBuilder destination: () -> Destination
  ) -> some View {
      NavigationLink {
        destination().toolbar {
          ToolbarItem(placement: .principal) {
            VStack(spacing: 2) {
              Text(self.title).font(.system(size: 12)).lineLimit(1)
              Text(LocalizedStringKey(title)).font(.system(size: 17, weight: .semibold))
            }
          }
          ToolbarItem(placement: .confirmationAction) { doneButton }
        }
      } label: {
      HStack(spacing: 16) {
        Image(systemName: icon).font(.system(size: 24)).foregroundStyle(app.accentColor).frame(width: 24)
        VStack(spacing: 0) {
          HStack {
            Text(LocalizedStringKey(title)).font(.system(size: 20)).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
          }.frame(height: 52)
          if separator { Divider() }
        }
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("playlist-picker-" + title)
  }
  private var artists: some View {
    List(library.artists.sorted { LibraryCollation.key($0.name) < LibraryCollation.key($1.name) }) { artist in
      NavigationLink {
        songList(artist.songs.sorted(by: titleOrder), title: artist.name, localizeTitle: false)
          .toolbar { ToolbarItem(placement: .confirmationAction) { doneButton } }
      } label: {
        HStack(spacing: 12) {
          let profile = artist.browseID.flatMap { app.libraryArtistProfiles[$0] }
          Artwork(url: profile?.thumbnailURL, radius: 24).frame(width: 48, height: 48)
          Text(artist.name).foregroundStyle(.primary).font(.system(size: 17))
        }
      }.task { await app.loadLibraryArtistProfile(artist) }
    }.listStyle(.plain).scrollContentBackground(.hidden).navigationTitle("Artists")
  }
  private var albums: some View {
    List(library.albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }) { album in
      NavigationLink {
        PlaylistPickerAlbumSongs(collection: album, songs: library.tracks(in: album), selected: selectedIDs,
          toggle: toggle, addAll: select)
          .toolbar { ToolbarItem(placement: .confirmationAction) { doneButton } }
      } label: {
        HStack(spacing: 12) {
          Artwork(url: album.artworkURL, radius: 5).frame(width: 48, height: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text(album.title).foregroundStyle(.primary)
            Text(album.artistName).foregroundStyle(.secondary)
          }.font(.system(size: 17)).lineLimit(1)
        }
      }
    }.listStyle(.plain).scrollContentBackground(.hidden).navigationTitle("Albums")
  }
  private var playlists: some View {
    let favorites = library.songs.map(\.song).filter { app.isMusicLibraryFavorite($0) }
    let entries = LibraryPlaylistEntry.merged(library: library, local: app.playlists,
      account: app.accountPlaylists, favorites: favorites)
    return List(entries) { entry in
      NavigationLink {
        Group {
          switch entry {
          case .favorites(let songs): songList(songs, title: "Favorite Songs")
          case .saved(let row): songList(library.tracks(in: row), title: row.title, localizeTitle: false)
          case .local(let row): songList(row.songs, title: row.name, localizeTitle: false)
          case .account(let row): PlaylistPickerCataloguePage(id: row.browseID, selected: selectedIDs, toggle: toggle)
          }
        }.toolbar { ToolbarItem(placement: .confirmationAction) { doneButton } }
      } label: {
        HStack(spacing: 12) {
          Group {
            if case .local(let row) = entry {
              PlaylistCoverArtwork(name: row.name, style: row.appearance?.style, url: row.artworkURL)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            } else { PlaylistLibraryArtwork(url: entry.artwork, favoriteSongs: entry.isFavorites) }
          }.frame(width: 48, height: 48)
          Text(entry.isFavorites ? String(localized: "Favorite Songs") : entry.title).foregroundStyle(.primary)
        }
      }
    }.listStyle(.plain).scrollContentBackground(.hidden).navigationTitle("Playlists")
  }
  private func songList(_ songs: [Song], title: String, localizeTitle: Bool = true) -> some View {
    PlaylistPickerSongs(songs: songs, selected: selectedIDs, toggle: toggle)
      .navigationTitle(localizeTitle ? String(localized: String.LocalizationValue(title)) : title)
  }
  private var searchContents: some View {
    LazyVStack(spacing: 0) {
      if searching { ProgressView().padding() }
      if let searchError { Text(searchError).font(.footnote).foregroundStyle(.secondary).padding() }
      ForEach(results) { result in
        if let song = result.track {
          PlaylistPickerSongRow(song: song, selected: selectedIDs.contains(song.id)) { toggle(song) }
            .frame(minHeight: 64)
          Divider().padding(.leading, 64)
        } else if case .browse(let browse) = result {
          NavigationLink {
            PlaylistPickerCataloguePage(id: browse.browseId, selected: selectedIDs, toggle: toggle)
              .toolbar { ToolbarItem(placement: .confirmationAction) { doneButton } }
          } label: {
            HStack(spacing: 12) {
              Artwork(url: browse.thumbnailURL, radius: browse.kind == .artist ? 24 : 4).frame(width: 48, height: 48)
              VStack(alignment: .leading, spacing: 2) {
                Text(browse.title).foregroundStyle(.primary)
                Text(browse.subtitle).font(.system(size: 14)).foregroundStyle(.secondary)
              }.lineLimit(1)
              Spacer()
              Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }.padding(.vertical, 8)
          }.buttonStyle(.plain)
          Divider().padding(.leading, 64)
        }
      }
      if !searching && results.isEmpty && searchError == nil { ContentUnavailableView.search(text: query) }
    }.padding(.horizontal, 20)
  }
  private func toggle(_ song: Song) {
    searchFocus = false
    guard !existingSongs.contains(where: { $0.id == song.id }) else { return }
    if selection.contains(where: { $0.id == song.id }) { selection.removeAll { $0.id == song.id } }
    else { selection.append(song) }
  }
  private func select(_ songs: [Song]) {
    searchFocus = false
    var seen = selectedIDs
    selection.append(contentsOf: songs.filter { seen.insert($0.id).inserted })
  }
  private func titleOrder(_ lhs: Song, _ rhs: Song) -> Bool {
    let comparison = LibraryCollation.key(lhs.title).localizedStandardCompare(LibraryCollation.key(rhs.title))
    return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
  }
  private func search() async {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    results = []; searchError = nil; searching = false
    guard !text.isEmpty else { return }
    do {
      try await Task.sleep(for: .milliseconds(280))
      searching = true
      let rows = try await MusicRepository.shared.search(text, filter: .all)
      try Task.checkCancellation()
      results = rows; searching = false
    } catch is CancellationError {} catch {
      guard !Task.isCancelled else { return }
      searching = false; searchError = error.localizedDescription
    }
  }
}

private struct PlaylistPickerAlbumSongs: View {
  @Environment(AppModel.self) private var app
  let collection: LibraryCollectionRecord
  let songs: [Song]
  let selected: Set<String>
  var toggle: (Song) -> Void
  var addAll: ([Song]) -> Void
  @State private var catalogueOrder: [String] = []
  private var order: [String] { catalogueOrder.isEmpty ? collection.catalogueSongIDs ?? songs.map(\.id) : catalogueOrder }
  var body: some View {
    List {
      HStack(spacing: 16) {
        Artwork(url: collection.artworkURL, radius: 5).frame(width: 102, height: 102)
        VStack(alignment: .leading, spacing: 3) {
          Text(collection.title).font(.system(size: 17)).lineLimit(2)
          Text(collection.artistName).font(.system(size: 17)).foregroundStyle(app.accentColor).lineLimit(1)
          Text("\(songs.count) songs").font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Button { addAll(songs) } label: {
          Image(systemName: !songs.isEmpty && songs.allSatisfy({ selected.contains($0.id) }) ? "checkmark.circle.fill" : "plus.circle")
            .font(.system(size: 20)).foregroundStyle(app.accentColor)
        }.buttonStyle(.plain).disabled(songs.isEmpty).accessibilityLabel("Add album to playlist")
      }.padding(.vertical, 16).listRowBackground(Color.clear)
      ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
        Button { toggle(song) } label: {
          HStack(spacing: 12) {
            Text(String(order.firstIndex(of: song.id).map { $0 + 1 } ?? index + 1))
              .foregroundStyle(.secondary).frame(width: 24, alignment: .center)
            Text(song.title).foregroundStyle(.primary).lineLimit(1)
            if song.isExplicit == true { ExplicitBadge() }
            Spacer(minLength: 8)
            Image(systemName: selected.contains(song.id) ? "checkmark.circle.fill" : "plus.circle")
              .font(.system(size: 20)).foregroundStyle(app.accentColor)
          }.font(.system(size: 17)).frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain).listRowBackground(Color.clear)
          .accessibilityIdentifier("playlist-picker-song-" + song.id)
      }
    }.listStyle(.plain).scrollContentBackground(.hidden).navigationTitle("")
      .task(id: collection.browseID) {
        guard let id = collection.browseID, collection.catalogueSongIDs == nil,
          let page = try? await app.fetchDetail(id), !Task.isCancelled,
          page.kind == .album, page.browseId == id else { return }
        catalogueOrder = page.songs.map(\.id)
      }
  }
}

private struct PlaylistPickerSongs: View {
  let songs: [Song]
  let selected: Set<String>
  var toggle: (Song) -> Void
  var body: some View {
    List(songs) { song in
      PlaylistPickerSongRow(song: song, selected: selected.contains(song.id)) { toggle(song) }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }.listStyle(.plain).scrollContentBackground(.hidden)
      .overlay { if songs.isEmpty { ContentUnavailableView("No Songs", systemImage: "music.note") } }
  }
}
private struct PlaylistPickerSongRow: View {
  @Environment(AppModel.self) private var app
  let song: Song
  let selected: Bool
  var action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 16) {
        Artwork(url: song.thumbnailURL, radius: 4).frame(width: 48, height: 48)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 4) {
            Text(song.title).font(.system(size: 17)).foregroundStyle(.primary).lineLimit(1)
            if song.isExplicit == true { ExplicitBadge() }
          }
          Text(song.artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 8)
        Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle")
          .font(.system(size: 20)).foregroundStyle(app.accentColor).frame(width: 30, height: 44)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("playlist-picker-song-" + song.id)
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
private struct PlaylistPickerCataloguePage: View {
  @Environment(AppModel.self) private var app
  let id: String
  let selected: Set<String>
  var toggle: (Song) -> Void
  @State private var page: DetailPage?
  @State private var songs: [Song] = []
  @State private var error: String?
  var body: some View {
    Group {
      if let error { ContentUnavailableView("Couldn’t open this page", systemImage: "exclamationmark.triangle", description: Text(error)) }
      else if let page {
        if page.kind == .artist {
          List {
            ForEach(page.sections) { shelf in
              Section(shelf.title) {
                ForEach(shelf.items) { item in
                  if let track = item.catalogueSong {
                    PlaylistPickerSongRow(song: track, selected: selected.contains(track.id)) { toggle(track) }
                  } else if let browseID = item.browseId {
                    NavigationLink(item.title) { PlaylistPickerCataloguePage(id: browseID, selected: selected, toggle: toggle) }
                  }
                }
              }
            }
          }.listStyle(.plain).scrollContentBackground(.hidden)
        } else { PlaylistPickerSongs(songs: songs, selected: selected, toggle: toggle) }
      } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
    }.navigationTitle(page?.title ?? "").navigationBarTitleDisplayMode(.inline)
      .task(id: id) {
        do {
          let loaded = try await app.fetchDetail(id)
          let tracks = loaded.kind == .artist ? loaded.songs : try await app.songsForCollection(loaded)
          try Task.checkCancellation()
          songs = tracks; page = loaded
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
      }
  }
}

private extension View {
  func appendSuggestedSongs(_ songs: [Song], selected: Set<String>, toggle: @escaping (Song) -> Void) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      self
      if !songs.isEmpty {
        Text("Suggested Songs").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 20).padding(.bottom, 16)
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(alignment: .top, spacing: 12) {
            ForEach(0..<((min(24, songs.count) + 3) / 4), id: \.self) { column in
              VStack(spacing: 0) {
                ForEach(Array(songs.dropFirst(column * 4).prefix(4))) { song in
                  PlaylistPickerSongRow(song: song, selected: selected.contains(song.id)) { toggle(song) }
                    .frame(minHeight: 64)
                  Divider().padding(.leading, 64)
                }
              }.containerRelativeFrame(.horizontal) { length, _ in max(240, length - 52) }
            }
          }.scrollTargetLayout().padding(.horizontal, 20)
        }.scrollTargetBehavior(.viewAligned)
      }
    }
  }
}
