import SwiftUI
import os

struct SearchView: View {
  @Environment(AppModel.self) var app
  @Environment(PlayerModel.self) private var player
  @State private var searchingLibrary = false
  @State private var librarySubmitted = false
  @State private var searchPresented = false
  @State private var tabletSearchFocused = false
  @State private var requestedSearch: SearchSubmission?
  @State private var pinnedFilterQuery: String?
  @State private var resultsVisible = false
  @State private var playlistSong: Song?
  @Namespace private var transitions
  var focusRequest = 0
  let onAccount: () -> Void
  @FocusState private var searchFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var isTablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var currentSearch: SearchSubmission {
    SearchSubmission(query: app.searchQuery, filter: app.searchFilter)
  }
  private var submitted: Bool { app.isCurrentSearchSubmitted || requestedSearch == currentSearch }
  private var responseIdentity: SearchSubmission? {
    guard app.isCurrentSearchSubmitted else { return nil }
    switch app.searchResults {
    case .value, .failed: return currentSearch
    case .idle, .loading: return nil
    }
  }
  private var waitingForResponse: Bool { submitted && responseIdentity == nil }
  private var scopeVisible: Bool {
    if isTablet { return tabletSearchFocused }
    if searchFocused { return true }
    guard searchPresented else { return false }
    if searchingLibrary { return !librarySubmitted }
    return !submitted || (waitingForResponse && pinnedFilterQuery != app.searchQuery)
  }
  private var filtersVisible: Bool {
    !searchingLibrary && !scopeVisible && submitted
      && (responseIdentity != nil || pinnedFilterQuery == app.searchQuery)
  }
  var body: some View {
    @Bindable var app = app
    VStack(spacing: 0) {
      if isTablet {
        HStack(spacing: 12) {
          NativeSearchBar(text: $app.searchQuery, focus: $tabletSearchFocused,
            placeholder: String(localized: "Artists, songs, lyrics and more"), onSubmit: submit)
            .frame(height: 44)
          NativeSearchScope(selection: $searchingLibrary)
            .frame(width: 220, height: 32)
            .opacity(scopeVisible ? 1 : 0)
            .allowsHitTesting(scopeVisible)
            .accessibilityHidden(!scopeVisible)
        }.padding(.horizontal, 12).padding(.bottom, 8)
      }
      if scopeVisible && !isTablet {
        NativeSearchScope(selection: $searchingLibrary)
          .frame(height: 36).padding(.horizontal, 20).padding(.vertical, 6)
      }
      if filtersVisible {
        filters.opacity(pinnedFilterQuery == app.searchQuery || resultsVisible ? 1 : 0)
      }
      ZStack(alignment: .top) {
      if isTablet {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            recentSearches
            SearchCategoryGrid(active: app.searchQuery.isEmpty)
          }.padding(.bottom, 28)
        }.scrollDismissesKeyboard(.interactively)
          .opacity(app.searchQuery.isEmpty ? 1 : 0)
          .allowsHitTesting(app.searchQuery.isEmpty)
          .accessibilityHidden(!app.searchQuery.isEmpty)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          if app.searchQuery.isEmpty {
            if !isTablet {
              if searchPresented || searchFocused { recentSearches }
              else { SearchCategoryGrid() }
            }
          } else if searchingLibrary {
            libraryResults
          } else if !submitted {
            ForEach(Array(app.suggestions.prefix(3)), id: \.self) { suggestion in
              Button {
                app.searchQuery = suggestion
                submit()
              } label: {
                HStack(spacing: 8) {
                  Image(systemName: "magnifyingglass").font(.system(size: 18))
                  Text(suggestion).font(.system(size: 16)).lineLimit(1)
                  Spacer(minLength: 0)
                }.foregroundStyle(.primary).frame(height: 52).contentShape(Rectangle())
              }.buttonStyle(.plain).padding(.horizontal, 20)
              Divider().padding(.leading, 44)
            }
            resultRows(app.typeaheadResults)
            if !app.typeaheadResults.isEmpty {
              Button("Show All Results", action: submit).font(.system(size: 16))
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 20)
              Divider().padding(.horizontal, 20)
            }
          } else {
            if app.searchFilter == .songs && responseIdentity != nil {
              ForEach(app.addonSearchResults) { section in
                Text(section.name).font(.system(size: 17, weight: .semibold))
                  .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
                ForEach(section.songs) { song in
                  songRow(song, context: section.songs, radio: false)
                }
                if let error = section.error {
                  Text(error).font(.system(size: 13)).foregroundStyle(.secondary)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                }
              }
              if app.addonSearchLoading { ProgressView().frame(maxWidth: .infinity).padding(12) }
            }
            content.opacity(responseIdentity == nil || resultsVisible ? 1 : 0)
            if app.isCurrentSearchSubmitted {
              Color.clear.frame(height: 1).task { await app.loadMoreSearch() }
              if app.searchLoadingMore { ProgressView().frame(maxWidth: .infinity).padding(16) }
            }
          }
        }.padding(.bottom, 28)
      }.scrollDismissesKeyboard(.interactively)
        .opacity(isTablet && app.searchQuery.isEmpty ? 0 : 1)
        .allowsHitTesting(!isTablet || !app.searchQuery.isEmpty)
        .accessibilityHidden(isTablet && app.searchQuery.isEmpty)
      }
    }
    .background(Color(.systemBackground))
    .navigationTitle("Search").toolbarTitleDisplayMode(.inlineLarge)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        AccountButton(action: { dismissKeyboard(); onAccount() }, inToolbar: true)
      }
    }
    .modifier(PhoneSearchPresentation(text: $app.searchQuery, presented: $searchPresented, focus: $searchFocused))
    .onSubmit(of: .search) { submit() }
    .onChange(of: focusRequest) { _, _ in
      if isTablet { tabletSearchFocused = true }
      else { searchPresented = true; searchFocused = true }
    }
    .onChange(of: searchingLibrary) { _, _ in
      librarySubmitted = false
      app.suggestions = []
      app.typeaheadResults = []
      if !isTablet, searchPresented { searchFocused = true }
    }
    .onChange(of: app.searchQuery) { _, query in
      #if DEBUG
      traceSearchInput("query-length=\(query.count)")
      #endif
      librarySubmitted = false
      if requestedSearch?.query != query { requestedSearch = nil }
      if pinnedFilterQuery != query { pinnedFilterQuery = nil }
      app.suggestions = []
      app.typeaheadResults = []
    }
    .onChange(of: responseIdentity, initial: true) { _, response in
      if response == nil {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { resultsVisible = false }
      } else {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { resultsVisible = true }
      }
    }
    .sheet(item: $playlistSong) { song in NavigationStack { AddToPlaylistView(song: song) } }
    .onDisappear {
      #if DEBUG
      Logger(subsystem: "app.amber.Amber", category: "SearchInput").notice("Search view disappeared")
      #endif
      dismissKeyboard()
    }
    #if DEBUG
    .onChange(of: searchFocused) { _, value in
      traceSearchInput("focus=\(value)")
      Logger(subsystem: "app.amber.Amber", category: "SearchInput").notice("Search focus: \(value)")
    }
    .onChange(of: searchPresented) { _, value in
      traceSearchInput("presented=\(value)")
      Logger(subsystem: "app.amber.Amber", category: "SearchInput").notice("Search presentation: \(value)")
    }
    #endif
    .task(id: "\(searchingLibrary):\(app.isCurrentSearchSubmitted):\(app.searchQuery)") {
      do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
      guard !searchingLibrary, !app.isCurrentSearchSubmitted else { return }
      await app.updateSuggestions()
    }
  }
  private var filters: some View {
    VStack(spacing: 0) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 16) {
          ForEach([SearchFilter.all, .artists, .albums, .songs, .playlists]) { filter in
            let selected = app.searchFilter == filter
            Button {
              guard !selected else { return }
              pinnedFilterQuery = app.searchQuery
              app.searchFilter = filter
              submit()
            } label: {
              Text(LocalizedStringKey(filter == .all ? "Top Results" : filter.rawValue))
                .font(.system(size: 15, weight: selected ? .semibold : .regular))
                .padding(.horizontal, selected ? 12 : 0).frame(height: 36)
                .foregroundStyle(selected ? app.accentFillContentColor : Color.primary)
                .background(selected ? app.accentColor : .clear, in: Capsule())
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("searchFilter-" + filter.rawValue)
          }
        }.padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 10)
      }
      Divider()
    }
  }
  private func dismissKeyboard(_ reason: String = "action") {
    #if DEBUG
    traceSearchInput("dismiss=\(reason)")
    Logger(subsystem: "app.amber.Amber", category: "SearchInput").notice("Dismiss keyboard: \(reason), focused: \(searchFocused)")
    #endif
    searchFocused = false
    if isTablet { tabletSearchFocused = false }
    else { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
  }
  #if DEBUG
  private func traceSearchInput(_ event: String) {
    guard ProcessInfo.processInfo.arguments.contains("--ui-test-search-input-log") else { return }
    SearchResponderAudit.install()
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("search-input-audit.log")
    let data = Data("\(Date().timeIntervalSince1970) \(event)\n".utf8)
    if !FileManager.default.fileExists(atPath: url.path) { try? data.write(to: url); return }
    guard let file = try? FileHandle(forWritingTo: url) else { return }
    defer { try? file.close() }
    _ = try? file.seekToEnd()
    try? file.write(contentsOf: data)
  }
  #endif
  private func submit() {
    dismissKeyboard()
    if searchingLibrary { librarySubmitted = true }
    else {
      requestedSearch = currentSearch
      Task { await app.runSearch() }
    }
  }
  @ViewBuilder private var content: some View {
    if waitingForResponse {
      Color.clear.frame(height: 260).accessibilityIdentifier("searchResultsLoading")
    } else {
    switch app.searchResults {
    case .idle, .loading: Color.clear.frame(height: 260).accessibilityIdentifier("searchResultsLoading")
    case .failed(let error):
      ContentUnavailableView {
        Label("Search failed", systemImage: "wifi.exclamationmark")
      } description: { Text(error) } actions: { Button("Retry", action: submit) }
    case .value(let rows):
      resultRows(rows)
      if rows.isEmpty && app.addonSearchResults.allSatisfy({ $0.songs.isEmpty }) {
        ContentUnavailableView.search(text: app.searchQuery)
      }
    }
    }
  }
  @ViewBuilder private var libraryResults: some View {
    let query = app.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let songs = app.browsingMusicLibrary.songs.map(\.song).filter {
      ($0.title + " " + $0.artist + " " + ($0.albumName ?? "")).localizedCaseInsensitiveContains(query)
    }
    ForEach(songs) { song in songRow(song, context: songs, radio: false) }
    if songs.isEmpty { ContentUnavailableView.search(text: query).padding(.top, 24) }
  }
  @ViewBuilder private var recentSearches: some View {
    if !app.searchHistory.isEmpty {
      HStack {
        Text("Recent searches").font(.system(size: 20, weight: .bold))
        Spacer()
        Button("Clear", action: app.clearSearchHistory).font(.system(size: 16))
      }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 16)
      if isTablet {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 20)], spacing: 12) {
          ForEach(app.searchHistory) { item in
            tabletRecentSearch(item)
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      } else {
        Divider().padding(.horizontal, 20)
        ForEach(app.searchHistory) { item in
          if let song = item.song {
            SearchSongResultRow(song: song, context: [song], radio: !song.isLocal, onSelect: { dismissKeyboard() },
              onPlaylist: { playlistSong = song }, onRemoveRecent: { app.removeSearchHistory(item.id) })
          } else if let browse = item.browse {
            browseRow(browse).contextMenu {
              Button("Remove from recent searches", role: .destructive) { app.removeSearchHistory(item.id) }
            }
          } else {
            Button { app.searchQuery = item.query; submit() } label: {
              HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 18)).frame(width: 24)
                Text(item.title).font(.system(size: 16)).lineLimit(1)
                Spacer()
              }.foregroundStyle(.primary).frame(height: 52).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 20)
              .contextMenu {
                Button("Remove from recent searches", role: .destructive) { app.removeSearchHistory(item.id) }
              }
          }
          Divider().padding(.leading, item.thumbnailURL == nil ? 44 : 88)
        }
      }
    }
  }
  @ViewBuilder private func tabletRecentSearch(_ item: SearchHistoryItem) -> some View {
    Group {
      if let song = item.song {
        Button {
          dismissKeyboard()
          if song.isLocal { player.play(song, context: [song]) }
          else { player.playRadio(song, source: "Search") }
        } label: { tabletRecentSearchLabel(item) }
          .accessibilityLabel(song.title + ", " + song.artist)
          .accessibilityIdentifier("searchSong-" + song.id)
          .accessibilityValue(song.id == player.current?.id ? (player.isPlaying ? "Playing" : "Paused") : "")
          .contextMenu {
            SongNativeActions(song: song, onPlaylist: { playlistSong = song }, beforeAction: { dismissKeyboard() })
            Divider()
            Button("Remove from recent searches", role: .destructive) { app.removeSearchHistory(item.id) }
          }
      } else if let browse = item.browse {
        NavigationLink(value: CatalogueDestination(id: browse.browseId,
          preview: browse.searchAlbumPreview, namespace: transitions)) {
          tabletRecentSearchLabel(item)
        }.simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
          .contextMenu {
            Button("Remove from recent searches", role: .destructive) { app.removeSearchHistory(item.id) }
          }
      } else {
        Button { app.searchQuery = item.query; submit() } label: { tabletRecentSearchLabel(item) }
          .contextMenu {
            Button("Remove from recent searches", role: .destructive) { app.removeSearchHistory(item.id) }
          }
      }
    }.buttonStyle(.plain)
  }
  private func tabletRecentSearchLabel(_ item: SearchHistoryItem) -> some View {
    HStack(spacing: 10) {
      Artwork(url: item.thumbnailURL, radius: item.browse?.kind == .artist ? 21 : 4, pixels: 120)
        .frame(width: 42, height: 42)
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title).font(.system(size: 14)).foregroundStyle(.primary).lineLimit(1)
        Text(LocalizedStringKey(item.song != nil ? "Song" : item.browse?.kind.searchLabel ?? "Search"))
          .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.padding(12).frame(height: 66)
      .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
      .contentShape(RoundedRectangle(cornerRadius: 14))
  }
  private func songRow(_ song: Song, context: [Song], radio: Bool = true) -> some View {
    SearchSongResultRow(song: song, context: context, radio: radio,
      showsMediaKind: !app.isCurrentSearchSubmitted || ![.songs, .videos].contains(app.searchFilter),
      onSelect: { dismissKeyboard(); app.recordSearch(query: app.searchQuery, song: song) },
      onPlaylist: { playlistSong = song })
  }
  private func browseRow(_ item: BrowseItem) -> some View {
    NavigationLink(value: CatalogueDestination(id: item.browseId,
      preview: item.searchAlbumPreview, namespace: transitions)) {
      HStack(spacing: 12) {
        Artwork(url: item.thumbnailURL, radius: item.kind == .artist ? 28 : 4)
          .frame(width: 56, height: 56)
          .modifier(CatalogueAlbumZoomSource(id: item.browseId, namespace: transitions))
        VStack(alignment: .leading, spacing: 2) {
          Text(item.title).font(.system(size: 16)).lineLimit(1)
          browseSubtitle(item).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
          .foregroundStyle(.tertiary).frame(width: 28)
      }.foregroundStyle(.primary).frame(minHeight: 76).padding(.leading, 20).padding(.trailing, 12)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).simultaneousGesture(TapGesture().onEnded {
      dismissKeyboard(); app.recordSearch(query: app.searchQuery, browse: item)
    })
    .accessibilityIdentifier("browseResult-" + item.browseId)
    .collectionContextMenu(target: CollectionActionTarget(
      id: item.browseId, title: item.title, subtitle: item.subtitle,
      thumbnailURL: item.thumbnailURL, songs: [], browseID: item.browseId, kind: item.kind,
      onOpen: { app.recordSearch(query: app.searchQuery, browse: item); app.actionBrowseID = item.browseId }),
      onPresent: { dismissKeyboard() })
  }
  private func browseSubtitle(_ item: BrowseItem) -> Text {
    let parts = item.subtitle.components(separatedBy: CharacterSet(charactersIn: "•·"))
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let year = parts.last { $0.count == 4 && $0.allSatisfy(\.isNumber) }
    let kindNames: Set<String> = ["album", "single", "ep", "artist", "playlist"]
    let credit = parts.first { !kindNames.contains($0.lowercased()) && $0 != year }
    if app.isCurrentSearchSubmitted, app.searchFilter == .albums, item.kind == .album {
      return Text([credit, year].compactMap { $0 }.joined(separator: " · "))
    }
    let label = Text(LocalizedStringKey(item.kind.searchLabel))
    guard item.kind != .artist, let credit else { return label }
    return label + Text(" · " + credit)
  }
  private func resultRows(_ rows: [SearchResult]) -> some View {
    let context = rows.compactMap(\.track)
    return ForEach(rows) { row in
      Group {
        switch row {
        case .song(let song), .topSong(let song): songRow(song, context: context)
        case .browse(let item): browseRow(item)
        }
      }
      Divider().padding(.leading, row.track?.videoThumbnail == true ? 132 : 88)
    }
  }
}

#if DEBUG
@MainActor private enum SearchResponderAudit {
  private static var observer: NSObjectProtocol?
  static func install() {
    guard observer == nil else { return }
    observer = NotificationCenter.default.addObserver(
      forName: UITextField.textDidEndEditingNotification, object: nil, queue: nil
    ) { notification in
      guard notification.object is UISearchTextField else { return }
      let trace = "\(Date().timeIntervalSince1970) search field ended editing\n"
        + Thread.callStackSymbols.joined(separator: "\n") + "\n\n"
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("search-responder-audit.log")
      try? Data(trace.utf8).write(to: url, options: .atomic)
    }
  }
}
#endif

private struct SearchSongResultRow: View {
  @Environment(PlayerModel.self) private var player
  let song: Song
  let context: [Song]
  var radio = true
  var showsMediaKind = true
  var onSelect: () -> Void
  var onPlaylist: () -> Void
  var onRemoveRecent: (() -> Void)? = nil
  var body: some View {
    HStack(spacing: 0) {
      Button {
        onSelect()
        if radio { player.playRadio(song, source: "Search") }
        else { player.play(song, context: context) }
      } label: {
        HStack(spacing: 12) {
          Artwork(url: song.thumbnailURL, radius: 4,
            contentMode: song.videoThumbnail == true ? .fit : .fill,
            showPlaceholderIcon: !song.isLocal).frame(width: song.videoThumbnail == true ? 100 : 56, height: 56)
            .overlay { SongArtworkPlaybackOverlay(songID: song.id, radius: 4) }
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
              Text(song.title).font(.system(size: 16)).lineLimit(1)
              if song.isExplicit == true { ExplicitBadge() }
            }
            HStack(spacing: 0) {
              if showsMediaKind {
                Text(LocalizedStringKey(song.videoThumbnail == true ? "Video" : "Song"))
                Text(" · ")
              }
              Text(song.artist)
              if !showsMediaKind, song.videoThumbnail != true, let album = song.albumName {
                Text(" · " + album)
              }
            }.font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(.primary).frame(minHeight: 76).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(song.title + ", " + song.artist)
        .accessibilityIdentifier("searchSong-" + song.id)
        .accessibilityValue(song.id == player.current?.id ? (player.isPlaying ? "Playing" : "Paused") : "")
      Menu {
        SongNativeActions(song: song, onPlaylist: onPlaylist, beforeAction: onSelect)
        if let onRemoveRecent {
          Divider()
          Button("Remove from recent searches", role: .destructive, action: onRemoveRecent)
        }
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
          .foregroundStyle(.primary).frame(width: 44, height: 76).contentShape(Rectangle())
      }.tint(.primary).accessibilityLabel("Options for " + song.title + " by " + song.artist)
        .accessibilityIdentifier("songOptions-" + song.videoId)
    }.padding(.leading, 20).padding(.trailing, 12)
      .songContextMenu(song: song, onPresent: onSelect)
  }
}

private struct SearchSubmission: Equatable {
  let query: String
  let filter: SearchFilter
}

private extension BrowseKind {
  var searchLabel: String {
    switch self {
    case .album: "Album"
    case .artist: "Artist"
    case .playlist: "Playlist"
    case .other: "Music"
    }
  }
}
private extension BrowseItem {
  var searchAlbumPreview: DetailPage? {
    guard kind == .album else { return nil }
    return DetailPage(browseId: browseId, title: title, subtitle: subtitle, thumbnailURL: thumbnailURL,
      kind: .album, songs: [], sections: [])
  }
}

private struct SearchCategoryGrid: View {
  var active = true
  @State private var state: AppModel.FeedState<[MoodGenre]> = .idle
  @State private var retry = 0
  private var isTablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var columns: [GridItem] {
    isTablet
      ? [GridItem(.adaptive(minimum: 180), spacing: 20)]
      : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
  }
  var body: some View {
    Group {
      switch state {
      case .idle, .loading:
        if active { ProgressView().frame(maxWidth: .infinity).padding(32) }
        else { Color.clear.frame(height: 84) }
      case .failed(let error):
        ContentUnavailableView {
          Label("Couldn’t load categories", systemImage: "wifi.exclamationmark")
        } description: { Text(error) } actions: { Button("Retry") { retry += 1 } }
      case .value(let categories):
        if isTablet {
          Text("Browse Categories").font(.title3.weight(.bold))
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).padding(.bottom, 8)
        }
        LazyVGrid(columns: columns, spacing: isTablet ? 20 : 12) {
          ForEach(categories) { category in
            NavigationLink(value: category) {
              MoodGenreCard(category: category, searchStyle: true, artworkActive: active)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("searchCategory-" + category.id)
          }
        }
      }
    }.padding(.horizontal, 20).padding(.top, 4).task(id: active ? retry : nil) {
      guard active else { return }
      if case .value = state { return }
      await load()
    }
  }
  private func load() async {
    state = .loading
    do {
      let sections = try await MusicRepository.shared.moodsAndGenres()
      try Task.checkCancellation()
      var seen = Set<String>()
      state = .value(sections.flatMap(\.items).filter { seen.insert($0.id).inserted })
    } catch {
      guard !Task.isCancelled else { return }
      state = .failed(error.localizedDescription)
    }
  }
}

private struct NativeSearchFocus: ViewModifier {
  var focus: FocusState<Bool>.Binding
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *) { content.searchFocused(focus) }
    else { content }
  }
}

private struct PhoneSearchPresentation: ViewModifier {
  @Binding var text: String
  @Binding var presented: Bool
  var focus: FocusState<Bool>.Binding
  @ViewBuilder func body(content: Content) -> some View {
    if UIDevice.current.userInterfaceIdiom == .pad {
      content
    } else {
      content.searchable(text: $text, isPresented: $presented,
        placement: .navigationBarDrawer(displayMode: .always), prompt: "Artists, songs, lyrics and more")
        .modifier(NativeSearchFocus(focus: focus))
    }
  }
}
