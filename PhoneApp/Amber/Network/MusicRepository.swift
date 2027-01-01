import Foundation

actor MusicRepository {
  static let shared = MusicRepository()
  private let api: InnertubeClient
  private var moodCache: [String: [HomeShelf]] = [:]
  private var explicitEditionCache: [String: (song: Song, expires: ContinuousClock.Instant)] = [:]
  private var editionLookups: [String: Task<Song?, Error>] = [:]

  init(api: InnertubeClient = .shared) { self.api = api }

  func account() async throws -> YouTubeAccount {
    guard let account = InnertubeParser.account(try await api.accountMenu()) else {
      throw NetworkError.unplayable("YouTube Music did not return your account details.")
    }
    return account
  }

  func preferredPlaybackSong(_ song: Song) async throws -> Song {
    guard song.isYouTube else { return song }
    let prefs = UserDefaults.standard
    if song.isMusicVideo, !(prefs.object(forKey: "convert_video_to_audio") as? Bool ?? true),
      !prefs.bool(forKey: "prefer_music_only")
    { return song }
    if song.isOfficialAudio && song.isExplicit == true { return song }
    try Task.checkCancellation()
    let key = song.lyricsRecordingKey
    if let cached = explicitEditionCache[key], cached.expires > .now { return cached.song }
    let task: Task<Song?, Error>
    if let pending = editionLookups[key] {
      task = pending
    } else {
      task = Task {
        defer { editionLookups[key] = nil }
        guard let selected = try await lookupPlaybackEdition(song) else { return nil }
        if explicitEditionCache.count >= 128,
          let oldest = explicitEditionCache.min(by: { $0.value.expires < $1.value.expires })?.key {
          explicitEditionCache[oldest] = nil
        }
        explicitEditionCache[key] = (selected, ContinuousClock.now.advanced(by: .seconds(600)))
        return selected
      }
      editionLookups[key] = task
    }
    do {
      let selected = try await task.value
      try Task.checkCancellation()
      return selected ?? song
    } catch is CancellationError { throw CancellationError() }
    catch {
      try Task.checkCancellation()
      return song
    }
  }

  private func lookupPlaybackEdition(_ song: Song) async throws -> Song? {
    var target = song
    let candidates = try await search(song.title + " " + song.artist, filter: .songs).compactMap(
      \.track)
    try Task.checkCancellation()
    if let exact = candidates.first(where: { $0.id == song.id }) {
      if target.durationSeconds <= 0 { target.durationText = exact.durationText }
      target.albumName = target.albumName ?? exact.albumName
      target.isExplicit = target.isExplicit ?? exact.isExplicit
      target.musicVideoType = exact.musicVideoType ?? target.musicVideoType
      target.videoThumbnail = exact.videoThumbnail ?? target.videoThumbnail
    }
    if target.durationSeconds <= 0, target.musicVideoType == nil,
      let exact = try? await radio(song.videoId).first(where: { $0.videoId == song.videoId }) {
      target.durationText = exact.durationText
      target.albumName = target.albumName ?? exact.albumName
      target.isExplicit = target.isExplicit ?? exact.isExplicit
      target.musicVideoType = exact.musicVideoType ?? target.musicVideoType
      target.videoThumbnail = exact.videoThumbnail ?? target.videoThumbnail
    }
    var preferred = AudioEditionPolicy.preferred(target, among: candidates)
    if preferred == nil, target.musicVideoType == nil,
      let exact = try? await radio(song.videoId).first(where: { $0.id == song.id }) {
      target.musicVideoType = exact.musicVideoType
      target.videoThumbnail = exact.videoThumbnail ?? target.videoThumbnail
      preferred = AudioEditionPolicy.preferred(target, among: candidates)
    }
    return preferred
  }

  func home() async throws -> [HomeShelf] {
    try await homePage().shelves
  }
  func homePage() async throws -> HomeFeedPage {
    let response = try await api.browse("FEmusic_home")
    return HomeFeedPage(
      shelves: InnertubeParser.home(response), continuation: InnertubeParser.continuation(response))
  }
  func homeSupplement(_ id: String) async throws -> [HomeShelf] {
    InnertubeParser.home(try await api.browse(id))
  }
  func moreHome(_ token: String) async throws -> HomeFeedPage {
    let response = try await api.continuation(token)
    return HomeFeedPage(
      shelves: InnertubeParser.home(response), continuation: InnertubeParser.continuation(response))
  }
  func moodsAndGenres() async throws -> [MoodGenreSection] {
    InnertubeParser.moodsAndGenres(try await api.browse("FEmusic_moods_and_genres"))
  }
  func moodShelves(_ category: MoodGenre) async throws -> [HomeShelf] {
    if let cached = moodCache[category.id] { return cached }
    let shelves = InnertubeParser.home(
      try await api.browse(category.browseId, params: category.params))
    moodCache[category.id] = shelves
    return shelves
  }
  func explore() async throws -> [HomeShelf] {
    async let explore = exploreShelves("FEmusic_explore")
    async let releases = exploreShelves("FEmusic_new_releases_albums")
    async let charts = exploreShelves("FEmusic_charts")
    let (primary, newReleases, supplemental) = await (explore, releases, charts)
    try Task.checkCancellation()
    let base = (try? primary.get()) ?? []
    let known = Set(base.map { $0.title.lowercased() })
    let extra = ((try? newReleases.get()) ?? []).filter { !known.contains($0.title.lowercased()) }
    var available = base + extra + ((try? supplemental.get()) ?? [])
    if available.count < 3 {
      available += await searchShelves([
        ("Nouveaux albums", "New Albums", "nouveautés", "new albums", .albums),
        ("Nouveaux titres", "New Songs", "nouveautés", "new music", .songs),
        ("Playlists du moment", "Trending Playlists", "top hits", "top hits", .playlists),
        ("Succès", "Top Hits", "hits du moment", "today's hits", .songs),
      ])
    }
    if !available.isEmpty { return available }
    return try primary.get() + supplemental.get()
  }
  private func searchShelves(_ topics: [(String, String, String, String, SearchFilter?)]) async -> [HomeShelf] {
    let french = Locale.current.language.languageCode?.identifier == "fr"
    var shelves: [HomeShelf] = []
    for (frenchTitle, title, frenchQuery, query, filter) in topics {
      if Task.isCancelled { break }
      let term = french ? frenchQuery : query
      let response: JSON?
      if let filter { response = try? await api.search(term, filter: filter) }
      else { response = try? await api.podcastSearch(term) }
      guard let response else { continue }
      let items = InnertubeParser.podcastShows(response)
      if !items.isEmpty { shelves.append(HomeShelf(title: french ? frenchTitle : title, items: items)) }
    }
    return shelves
  }
  private func exploreShelves(_ id: String) async -> Result<[HomeShelf], Error> {
    do { return .success(InnertubeParser.home(try await api.browse(id))) }
    catch { return .failure(error) }
  }
  func search(_ query: String, filter: SearchFilter) async throws -> [SearchResult] {
    InnertubeParser.search(try await api.search(query, filter: filter), filter: filter)
  }
  func searchPage(_ query: String, filter: SearchFilter) async throws -> SearchPage {
    let response = try await api.search(query, filter: filter)
    return SearchPage(
      rows: InnertubeParser.search(response, filter: filter),
      continuation: InnertubeParser.continuation(response))
  }
  func searchContinuation(_ token: String, filter: SearchFilter) async throws -> SearchPage {
    let response = try await api.searchContinuation(token)
    return SearchPage(
      rows: InnertubeParser.search(response, filter: filter),
      continuation: InnertubeParser.continuation(response))
  }
  func suggestions(_ input: String) async throws -> [String] {
    InnertubeParser.suggestions(try await api.suggestions(input))
  }
  func typeahead(_ input: String) async -> ([String], [SearchResult]) {
    let suggestions = try? await api.suggestions(input)
    guard !Task.isCancelled else { return ([], []) }
    let completions = suggestions.map(InnertubeParser.suggestions) ?? []
    let cards = suggestions.map { InnertubeParser.search($0, filter: .all) } ?? []
    if !cards.isEmpty { return (completions, cards) }
    let fallback = try? await search(input, filter: .all)
    return (completions, fallback ?? [])
  }
  func detail(_ id: String, params: String? = nil) async throws -> DetailPage {
    let response = try await api.browse(id, params: params)
    var album = InnertubeParser.detail(response, browseId: id)
    guard album.kind == .album, let playlistID = InnertubeParser.albumPlaylistBrowseID(response)
    else { return album }
    let playlist: DetailPage
    do {
      playlist = InnertubeParser.detail(try await api.browse(playlistID), browseId: playlistID)
    } catch {
      try Task.checkCancellation()
      return album
    }
    guard !playlist.songs.isEmpty,
      playlist.songs.count >= album.songs.count || playlist.continuation != nil else { return album }
    album.songs = playlist.songs.map { track in
      var song = track
      song.albumName = album.title
      song.albumBrowseId = album.browseId
      song.thumbnailURL = album.thumbnailURL ?? song.thumbnailURL
      song.allowsOriginalVideoPlayback = nil
      return song
    }
    album.continuation = playlist.continuation
    return album
  }
  func catalogueShelf(_ endpoint: BrowseEndpoint) async throws -> CatalogueShelfPage {
    InnertubeParser.catalogueShelf(try await api.browse(endpoint.id, params: endpoint.params))
  }
  func catalogueShelfContinuation(_ token: String) async throws -> CatalogueShelfPage {
    InnertubeParser.catalogueShelf(try await api.continuation(token))
  }
  func detailContinuation(_ token: String, page: DetailPage) async throws -> (
    songs: [Song], token: String?
  ) {
    InnertubeParser.detailContinuation(try await api.continuation(token), page: page)
  }
  func radio(_ id: String) async throws -> [Song] {
    guard !id.hasPrefix("src:") else { return [] }
    return InnertubeParser.watchQueue(try await api.next(id))
  }
  func history() async throws -> [Song] {
    InnertubeParser.songsDeep(try await api.browse("FEmusic_history"))
  }
  func library() async throws -> [HomeShelf] {
    InnertubeParser.home(try await api.browse("FEmusic_library_landing", requiresAccount: true))
  }
  func podcasts() async throws -> [HomeShelf] {
    var shelves: [HomeShelf] = []
    var failure: Error?
    if let response = try? await api.browse("FEmusic_library_non_music_audio_list", requiresAccount: true) {
      let page = InnertubeParser.catalogueShelf(response)
      if !page.items.isEmpty { shelves.append(HomeShelf(title: String(localized: "Your Podcasts"), items: page.items)) }
    }
    var discovery: [HomeShelf] = []
    do {
      let front = try await api.browse("FEmusic_home")
      if let chip = InnertubeParser.podcastChip(front) {
        discovery = InnertubeParser.home(try await api.browse(chip.id, params: chip.params))
      }
    } catch { failure = error }
    for id in ["FEmusic_non_music_audio", "FEmusic_podcasts"] where discovery.isEmpty {
      do { discovery = InnertubeParser.home(try await api.browse(id)) } catch { failure = failure ?? error }
    }
    if discovery.isEmpty {
      do {
        let items = InnertubeParser.podcastShows(try await api.podcastSearch("podcast"))
        if !items.isEmpty { discovery = [HomeShelf(title: String(localized: "Podcasts"), items: items)] }
      } catch { failure = failure ?? error }
    }
    shelves += discovery
    shelves += await searchShelves([
      ("Actualités", "News", "podcast actualités", "news podcast", nil),
      ("Société", "Society", "podcast société", "society podcast", nil),
      ("Humour", "Comedy", "podcast humour", "comedy podcast", nil),
      ("Culture", "Culture", "podcast culture", "culture podcast", nil),
      ("Technologie", "Technology", "podcast technologie", "technology podcast", nil),
      ("Sport", "Sports", "podcast sport", "sports podcast", nil),
    ])
    if shelves.isEmpty, let failure { throw failure }
    return shelves
  }
  func accountLibrarySongs() async throws -> MusicLibrary {
    async let added = librarySongPages("FEmusic_liked_videos")
    async let liked = librarySongPages("VLLM")
    async let albums = accountAlbums()
    let (songs, favorites, releases) = try await (added, liked, albums)
    var library = MusicLibrary(accountSongs: songs, favorites: favorites)
    library.setAccountAlbums(releases)
    return library
  }
  private func accountAlbums() async throws -> [ShelfItem] {
    var response = try await api.browse("FEmusic_liked_albums", requiresAccount: true)
    var albums: [ShelfItem] = []
    var seen = Set<String>()
    var tokens = Set<String>()
    while true {
      try Task.checkCancellation()
      let page = InnertubeParser.catalogueShelf(response)
      albums.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
      guard let token = page.continuation else { return albums }
      guard tokens.insert(token).inserted else {
        throw NetworkError.unplayable("The rest of your library could not be loaded.")
      }
      response = try await api.continuation(token, requiresAccount: true)
    }
  }
  private func librarySongPages(_ browseID: String) async throws -> [Song] {
    var response = try await api.browse(browseID, requiresAccount: true)
    var songs: [Song] = []
    var tokens = Set<String>()
    while true {
      try Task.checkCancellation()
      songs.append(contentsOf: InnertubeParser.songsDeep(response))
      guard let token = InnertubeParser.continuation(response) else { return songs }
      guard tokens.insert(token).inserted else {
        throw NetworkError.unplayable("The rest of your library could not be loaded.")
      }
      response = try await api.continuation(token, requiresAccount: true)
    }
  }
  func setAccountLibrarySong(_ videoID: String, saved: Bool, searchQuery: String? = nil) async throws {
    let response = try await api.next(videoID)
    var found = AccountSongLibraryAction.parse(response, videoID: videoID)
    if found == nil, let row = response.values(named: "playlistPanelVideoRenderer").first(where: {
      $0["videoId"]?.string == videoID
    }), let title = row["title"]?.text() {
      let artist = row["shortBylineText"]?.text() ?? row["longBylineText"]?.text() ?? ""
      found = AccountSongLibraryAction.parse(try await api.librarySongActions(query: searchQuery ?? (title + " " + artist)), videoID: videoID)
    }
    guard let action = found else {
      #if DEBUG
      let icons = response.values(named: "playlistPanelVideoRenderer")
        .filter { $0["videoId"]?.string == videoID }
        .flatMap { $0.values(named: "toggleMenuServiceItemRenderer") }
        .compactMap { $0["defaultIcon"]?["iconType"]?.string }
      print("Amber library action id=\(videoID) icons=\(icons)")
      #endif
      throw NetworkError.libraryUnavailable
    }
    if action.saved != saved { try await api.sendLibraryFeedback(action.token) }
  }
  func setAccountRelease(_ browseID: String, saved: Bool) async throws {
    let response = try await api.browse(browseID)
    let buttons = response.values(named: "musicResponsiveHeaderRenderer").first?["buttons"]?.array ?? []
    let save = buttons.compactMap { $0["toggleButtonRenderer"] }.first {
      $0["defaultIcon"]?["iconType"]?.string == "BOOKMARK_BORDER"
        || $0["toggledIcon"]?["iconType"]?.string == "BOOKMARK"
    }
    let play = buttons.compactMap { $0["musicPlayButtonRenderer"]?["playNavigationEndpoint"] }.first
    guard let save,
      let playlistID = play?["watchPlaylistEndpoint"]?["playlistId"]?.string
        ?? play?["watchEndpoint"]?["playlistId"]?.string
    else { throw NetworkError.unplayable("YouTube Music did not return a library action for this release.") }
    if case .bool(true) = save["isDisabled"] {
      throw NetworkError.unplayable("This release cannot be saved to YouTube Music.")
    }
    if case .bool(let current) = save["isToggled"], current == saved { return }
    try await api.ratePlaylist(playlistID, saved: saved)
  }
  func stream(_ id: String, prepareFirstRange: Bool = false) async throws -> ResolvedStream {
    if id.hasPrefix("src:") {
      guard let key = SourceTrackKey(id) else { throw AudioSourceFailure.missing }
      if key.sourceID == WebDavSource.sourceID { return try WebDavSource.stream(key) }
      let stream = try await AudioSourceRegistry.shared.stream(key)
      return try stream.resolved()
    }
    return try await api.stream(for: id, prepareFirstRange: prepareFirstRange)
  }
  func downloadStream(_ id: String) async throws -> ResolvedStream {
    if id.hasPrefix("src:") {
      guard let key = SourceTrackKey(id) else { throw AudioSourceFailure.missing }
      if key.sourceID == WebDavSource.sourceID { return try WebDavSource.stream(key) }
      return try await AudioSourceRegistry.shared.stream(key, download: true).resolved()
    }
    return try await api.downloadStream(for: id)
  }
  func stream(_ id: String, variant: Int) async throws -> ResolvedStream {
    if id.hasPrefix("src:") { return try await stream(id) }
    return try await api.stream(for: id, variant: variant)
  }
  func rate(_ id: String, status: String) async throws { try await api.rate(id, status: status) }
  func createPlaylist(_ title: String, songs: [Song]) async throws -> String? {
    try await api.createPlaylist(title: title, videoIds: songs.map(\.videoId))
  }
  func accountPlaylists() async throws -> [AccountPlaylist] {
    var response = try await api.browse("FEmusic_liked_playlists", requiresAccount: true)
    var result: [AccountPlaylist] = []
    var seen = Set<String>()
    var tokens = Set<String>()
    while true {
      for playlist in InnertubeParser.accountPlaylists(response)
      where seen.insert(playlist.id).inserted {
        result.append(playlist)
      }
      guard let token = InnertubeParser.continuation(response) else { return result }
      guard tokens.insert(token).inserted else {
        throw NetworkError.unplayable("The rest of your playlists could not be loaded.")
      }
      response = try await api.continuation(token, requiresAccount: true)
    }
  }
  func renamePlaylist(_ id: String, title: String) async throws {
    try await api.renamePlaylist(id, title: title)
  }
  func deletePlaylist(_ id: String) async throws { try await api.deletePlaylist(id) }
  func add(_ songs: [Song], to playlistId: String) async throws {
    try await api.addToPlaylist(playlistId, videoIds: songs.map(\.videoId))
  }
  func remove(_ song: Song, fromAccountPlaylist playlistID: String) async throws {
    guard let entryID = song.playlistEntryID else {
      throw NetworkError.unplayable("YouTube Music did not identify this playlist entry.")
    }
    try await api.removeFromPlaylist(playlistID, videoID: song.videoId, entryID: entryID)
  }
}

struct AccountPlaylistOperations: Sendable {
  var list: @Sendable () async throws -> [AccountPlaylist]
  var create: @Sendable (String, [Song]) async throws -> String
  var add: @Sendable ([Song], String) async throws -> Void
  var ownership: @Sendable (String) async throws -> Bool?
  var rename: @Sendable (String, String) async throws -> Void
  var delete: @Sendable (String) async throws -> Void
  var contents: @Sendable (String) async throws -> [Song] = { id in
    let repository = MusicRepository.shared
    let page = try await repository.detail("VL" + PlaylistEditRequest.rawID(id))
    var songs = page.songs
    var token = page.continuation
    var seen = Set<String>()
    while let next = token {
      try Task.checkCancellation()
      guard seen.insert(next).inserted else {
        throw NetworkError.unplayable("The rest of this playlist could not be loaded.")
      }
      let more = try await repository.detailContinuation(next, page: page)
      songs.append(contentsOf: more.songs)
      token = more.token
    }
    return songs
  }
  var remove: @Sendable (Song, String) async throws -> Void = {
    try await MusicRepository.shared.remove($0, fromAccountPlaylist: $1)
  }
  var reorder: @Sendable ([Song], String) async throws -> Void = {
    try await InnertubeClient.shared.reorderPlaylist($1, songs: $0)
  }
  static let live = Self(
    list: { try await MusicRepository.shared.accountPlaylists() },
    create: { name, songs in
      guard let id = try await MusicRepository.shared.createPlaylist(name, songs: songs) else {
        throw NetworkError.unplayable("YouTube Music returned no playlist ID.")
      }
      return PlaylistEditRequest.rawID(id)
    },
    add: { try await MusicRepository.shared.add($0, to: $1) },
    ownership: { try await MusicRepository.shared.detail($0).playlistOwned },
    rename: { try await MusicRepository.shared.renamePlaylist($0, title: $1) },
    delete: { try await MusicRepository.shared.deletePlaylist($0) })
}

struct AccountSongLibraryAction: Sendable {
  let saved: Bool
  let token: String
  static func parse(_ root: JSON, videoID: String) -> Self? {
    let icons: Set<String> = ["LIBRARY_ADD", "LIBRARY_REMOVE", "LIBRARY_SAVED", "BOOKMARK_BORDER", "BOOKMARK"]
    let queue = root.values(named: "playlistPanelVideoRenderer").filter { $0["videoId"]?.string == videoID }
    let catalogue = root.values(named: "musicResponsiveListItemRenderer").filter { row in
      let id = row["playlistItemData"]?["videoId"]?.string
        ?? row["overlay"]?.values(named: "watchEndpoint").first?["videoId"]?.string
        ?? row["navigationEndpoint"]?["watchEndpoint"]?["videoId"]?.string
      return id == videoID
    }
    for row in queue + catalogue {
      for toggle in row.values(named: "toggleMenuServiceItemRenderer") {
        let current = toggle["defaultIcon"]?["iconType"]?.string ?? ""
        let inverse = toggle["toggledIcon"]?["iconType"]?.string ?? ""
        guard icons.contains(current) || icons.contains(inverse),
          let token = toggle["defaultServiceEndpoint"]?["feedbackEndpoint"]?["feedbackToken"]?.string
        else { continue }
        return Self(saved: !["LIBRARY_ADD", "BOOKMARK_BORDER"].contains(current), token: token)
      }
      for item in row.values(named: "menuServiceItemRenderer") {
        guard let icon = item["icon"]?["iconType"]?.string, icons.contains(icon),
          let token = item["serviceEndpoint"]?["feedbackEndpoint"]?["feedbackToken"]?.string else { continue }
        return Self(saved: !["LIBRARY_ADD", "BOOKMARK_BORDER"].contains(icon), token: token)
      }
    }
    return nil
  }
}
