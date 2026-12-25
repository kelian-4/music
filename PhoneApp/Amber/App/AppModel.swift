import Foundation
import CryptoKit
import Darwin
import OSLog
import Observation

@MainActor @Observable
final class AppModel {
  enum FeedState<T> {
    case idle, loading
    case value(T)
    case failed(String)
  }
  var home: FeedState<[HomeShelf]> = .idle
  var homeLoadingMore = false
  private var homeGeneration = 0
  private var homeRefreshInProgress = false
  private var exploreGeneration = 0
  private var homeContinuation: String?
  private var usedHomeContinuations = Set<String>()
  private let homeSupplementIDs = ["FEmusic_new_releases", "FEmusic_explore"]
  var explore: FeedState<[HomeShelf]> = .idle
  var podcasts: FeedState<[HomeShelf]> = .idle
  var library: FeedState<[HomeShelf]> = .idle
  var searchResults: FeedState<[SearchResult]> = .idle
  var addonSearchResults: [AudioSourceSearchSection] = []
  var addonSearchLoading = false
  let audioSources: AudioSourceRegistry
  private var searchGeneration = 0
  @ObservationIgnored private var searchOperation: Task<SearchPage, Error>?
  @ObservationIgnored private var searchPageOperation: Task<SearchPage, Error>?
  @ObservationIgnored private var addonSearchOperation: Task<Void, Never>?
  @ObservationIgnored private var suggestionOperation: Task<([String], [SearchResult]), Never>?
  private var suggestionGeneration = 0
  private var submittedQuery: String?
  var isCurrentSearchSubmitted: Bool {
    !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && searchQuery == submittedQuery && searchFilter == searchedFilter
  }

  var suggestions: [String] = []
  var typeaheadResults: [SearchResult] = []
  var searchHistory: [SearchHistoryItem] = [] { didSet { persistenceRevision &+= 1 } }
  var collectionActionsInFlight: Set<String> = []
  var actionBrowseID: String?
  var songForActions: Song?
  var songForLibraryRemoval: Song?
  var libraryNotice: LibraryNotice?
  var collectionForActions: CollectionActionTarget?
  var searchLoadingMore = false
  private var searchContinuation: String?
  private var searchedFilter: SearchFilter = .all
  var searchQuery = "" {
    didSet { if searchQuery != oldValue { invalidateSearchRequests() } }
  }
  var searchFilter: SearchFilter = .all {
    didSet { if searchFilter != oldValue { invalidateSearchRequests() } }
  }
  var localSongs: [Song] = [] {
    didSet { browsingSnapshotCache = nil; importedSnapshotCache = nil; persistenceRevision &+= 1 }
  }
  var playlists: [UserPlaylist] = [] { didSet { persistenceRevision &+= 1 } }
  var accountPlaylists: [AccountPlaylist] = []
  var accountPlaylistsLoading = false
  var accountPlaylistsError: String?
  var playlistOwnership: [String: Bool] = [:]
  private var accountGeneration = 0
  private var accountLibraryRefreshTask: Task<Void, Never>?
  private var accountSessionRefreshTask: Task<Void, Never>?
  private var accountSyncTask: Task<Void, Never>?
  private var accountSyncActive = false
  private var accountSongDrainTask: Task<Void, Never>?
  private var accountPlaylistSyncTask: Task<Void, Never>?
  private var accountPlaylistSyncRequested = false
  private var accountSyncJournal = AccountSyncJournal()
  private let accountIdentifier: @Sendable () -> String?
  private let automaticallySyncLocalLibrary: Bool
  private let accountSyncInterval: Duration
  private let accountRetryDelay: TimeInterval
  private var accountLibraryFetch: (id: UUID, revision: Int, task: Task<MusicLibrary, Error>)?
  private var ownershipInFlight = Set<String>()
  private let accountPlaylistOperations: AccountPlaylistOperations
  private let accountRequest: @Sendable () async throws -> YouTubeAccount
  private let accountLibraryRequest: @Sendable () async throws -> MusicLibrary
  private let accountSongWrite: @Sendable (Song, Bool) async throws -> Void
  var accountProfile: YouTubeAccount?
  var accountProfileLoading = false
  var accountProfileError: String?
  private let sessionIsSignedIn: @Sendable () -> Bool
  var downloads: [DownloadRecord] = [] {
    didSet { downloadedIDCache = nil; downloadedSnapshotCache = nil; persistenceRevision &+= 1 }
  }
  @ObservationIgnored private var downloadedIDCache: Set<String>?
  @ObservationIgnored private var downloadedSnapshotCache: DownloadedMusicSnapshot?
  var downloadedSongIDs: Set<String> {
    let records = downloads
    if let downloadedIDCache { return downloadedIDCache }
    let ids = Set(records.map(\.id))
    downloadedIDCache = ids
    return ids
  }
  var downloadCollections: [SavedDownloadCollection] = [] {
    didSet { downloadedSnapshotCache = nil; persistenceRevision &+= 1 }
  }
  var downloadedMusicSnapshot: DownloadedMusicSnapshot {
    let records = downloads
    let saved = downloadCollections
    if let downloadedSnapshotCache { return downloadedSnapshotCache }
    let snapshot = DownloadedMusicSnapshot(records: records, saved: saved)
    downloadedSnapshotCache = snapshot
    return snapshot
  }
  var downloadStates: [String: DownloadStatus] = [:]
  var downloadSongs: [String: Song] = [:]
  var history: [Song] = []
  var ratings: [String: String] = [:]
  var settings = Settings() { didSet { persistenceRevision &+= 1 } }
  var musicLibrary = MusicLibrary() {
    didSet {
      if !signedIn, let cached = browsingSnapshotCache, musicLibrary.hasSameProjectionContent(as: oldValue) {
        browsingSnapshotCache = cached.replacingMetadata(from: musicLibrary)
      } else {
        browsingSnapshotCache = nil
      }
      persistenceRevision &+= 1
    }
  }
  @ObservationIgnored private var browsingSnapshotCache: MusicLibrarySnapshot?
  var accountLibrary = MusicLibrary() {
    didSet { browsingSnapshotCache = nil }
  }
  var accountLibraryError: String?
  private var accountSongSyncError: String?
  private var accountLibraryRevision = 0
  @ObservationIgnored private var importedSnapshotCache: MusicLibrarySnapshot?
  var browsingLibrarySnapshot: MusicLibrarySnapshot { librarySnapshot(importsOnly: false) }
  func librarySnapshot(importsOnly: Bool) -> MusicLibrarySnapshot {
    let local = localSongs
    if importsOnly {
      if let importedSnapshotCache { return importedSnapshotCache }
      let snapshot = MusicLibrarySnapshot(MusicLibrary().includingLocalMusic(local))
      importedSnapshotCache = snapshot
      return snapshot
    }
    var library = musicLibrary
    if let browsingSnapshotCache { return browsingSnapshotCache }
    if signedIn { library.mergeLibrary(accountLibrary) }
    let snapshot = MusicLibrarySnapshot(library.includingLocalMusic(local))
    browsingSnapshotCache = snapshot
    return snapshot
  }
  let libraryImport = LibraryImportOperation()
  let libraryDownload = LibraryDownloadOperation()
  var libraryArtistProfiles: [String: BrowseItem] = [:]
  var libraryArtistRequests: Set<String> = []
  var playerLyrics: [LyricLine] = []
  var lyricsProviderStates: [LyricsSource: LyricsProviderState] = [:]
  var currentLyricsSource: LyricsSource?
  private var lyricsProviderRows: [LyricsSource: [LyricLine]] = [:]
  private var requestedLyricsSource: LyricsSource?
  private var lyricsGeneration = 0
  var lyricsLoading = false
  var lyricsError: String?
  private struct LyricsRequestKey: Equatable {
    let recording: String
    let configuration: String
  }
  private var lyricsTrack: LyricsRequestKey?
  var signedIn: Bool {
    accountSessionActive ?? sessionIsSignedIn()
  }
  private var accountSessionActive: Bool?
  private let repo = MusicRepository.shared
  private let homeRequest: @Sendable () async throws -> HomeFeedPage
  private let homeSupplementRequest: @Sendable (String) async throws -> [HomeShelf]
  private let homeContinuationRequest: @Sendable (String) async throws -> HomeFeedPage
  private let exploreRequest: @Sendable () async throws -> [HomeShelf]
  private let searchRequest: @Sendable (String, SearchFilter) async throws -> SearchPage
  private let typeaheadRequest: @Sendable (String) async -> ([String], [SearchResult])
  private let searchContinuationRequest: @Sendable (String, SearchFilter) async throws -> SearchPage
  private let detailRequest: @Sendable (String) async throws -> DetailPage
  @ObservationIgnored private var persistenceRevision = 0
  private let store: PersistenceStore
  private let scrobblePreferences: UserDefaults?
  private let networkMetered: () -> Bool?
  var downloadsAllowedNow: Bool {
    !((settings.wifiOnlyDownloads ?? true) || UserDefaults.standard.bool(forKey: "data_saver")) || networkMetered() != true
  }
  static let wifiOnlyDownloadRefusal =
    "Downloads are limited to Wi-Fi. Turn that off in Settings to use mobile data."
  private let downloadAudio:
    @Sendable (Song, @escaping @Sendable (Double) -> Void) async throws -> URL
  private let downloadLyrics: @Sendable (Song) async throws -> Void
  private let prepareDownloadAudio: @Sendable (URL, Song) async throws -> URL
  @ObservationIgnored private var downloadMetadataTask: Task<Void, Never>?
  private var downloadTasks: [String: Task<Void, Never>] = [:]
  private var pendingDownloads: [Song] = []
  private var downloadGenerations: [String: UUID] = [:]
  private let cacheArtwork: @Sendable (URL) async -> URL?
  private var collectionArtworkTasks: [String: Task<Void, Never>] = [:]

  init(
    stateURL: URL? = nil,
    scrobblePreferences: UserDefaults? = .standard,
    audioSources: AudioSourceRegistry? = nil,
    networkMetered: @escaping () -> Bool? = { ConnectionCost.shared.isMetered },
    homeRequest: @escaping @Sendable () async throws -> HomeFeedPage = {
      try await MusicRepository.shared.homePage()
    },
    homeSupplementRequest: @escaping @Sendable (String) async throws -> [HomeShelf] = {
      try await MusicRepository.shared.homeSupplement($0)
    },
    homeContinuationRequest: @escaping @Sendable (String) async throws -> HomeFeedPage = {
      try await MusicRepository.shared.moreHome($0)
    },
    exploreRequest: @escaping @Sendable () async throws -> [HomeShelf] = {
      try await MusicRepository.shared.explore()
    },
    searchRequest: (@Sendable (String, SearchFilter) async throws -> SearchPage)? = nil,
    suggestionsRequest: (@Sendable (String) async throws -> [String])? = nil,
    searchContinuationRequest:
      @escaping @Sendable (String, SearchFilter) async throws -> SearchPage = {
        try await MusicRepository.shared.searchContinuation($0, filter: $1)
      },
    detailRequest: @escaping @Sendable (String) async throws -> DetailPage = {
      try await MusicRepository.shared.detail($0)
    },
    cacheArtwork: @escaping @Sendable (URL) async -> URL? = { await OfflineArtworkCache.copy($0) },
    prepareDownloadAudio: (@Sendable (URL, Song) async throws -> URL)? = nil,
    downloadLyrics: (@Sendable (Song) async throws -> Void)? = nil,
    downloadAudio:
      @escaping @Sendable (Song, @escaping @Sendable (Double) -> Void) async throws -> URL = {
        song, progress in
        if song.isAddon {
          guard let key = SourceTrackKey(song.id) else { throw AudioSourceFailure.missing }
          let stream = try await AudioSourceRegistry.shared.stream(key, download: true)
          return try await NetworkAudioDownloader.downloadAddon(try stream.resolved(), progress: progress)
        }
        return try await NetworkAudioDownloader.downloadRecording(song, progress: progress)
      },
    accountRequest: @escaping @Sendable () async throws -> YouTubeAccount = {
      try await MusicRepository.shared.account()
    },
    accountLibraryRequest: @escaping @Sendable () async throws -> MusicLibrary = {
      try await MusicRepository.shared.accountLibrarySongs()
    },
    accountSongWrite: (@Sendable (String, Bool) async throws -> Void)? = nil,
    accountPlaylistOperations: AccountPlaylistOperations = .live,
    accountSyncInterval: Duration = .seconds(60),
    accountRetryDelay: TimeInterval = 60,
    automaticallySyncLocalLibrary: Bool? = nil,
    accountIdentifier: @escaping @Sendable () -> String? = {
      guard let session = YouTubeAccountSession.current else { return nil }
      let identity = session.identity.pageID ?? session.identity.dataSyncID ?? session.cookie
      return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    },
    sessionIsSignedIn: @escaping @Sendable () -> Bool = {
      YouTubeAccountSession.launchSession?.canSignRequests == true
    }
  ) {
    self.accountPlaylistOperations = accountPlaylistOperations
    self.accountSyncInterval = accountSyncInterval
    self.accountRetryDelay = accountRetryDelay
    self.automaticallySyncLocalLibrary = automaticallySyncLocalLibrary ?? (stateURL == nil)
    self.accountIdentifier = accountIdentifier
    self.audioSources = audioSources ?? (stateURL == nil ? .shared : AudioSourceRegistry())
    self.accountRequest = accountRequest
    self.accountLibraryRequest = accountLibraryRequest
    if let accountSongWrite {
      self.accountSongWrite = { song, saved in try await accountSongWrite(song.id, saved) }
    } else {
      self.accountSongWrite = { song, saved in
        try await MusicRepository.shared.setAccountLibrarySong(song.id, saved: saved,
          searchQuery: song.title + " " + song.artist)
      }
    }
    self.scrobblePreferences = scrobblePreferences
    self.networkMetered = networkMetered
    self.sessionIsSignedIn = sessionIsSignedIn
    store = PersistenceStore(url: stateURL ?? PersistenceStore.defaultURL)
    self.homeRequest = homeRequest
    self.homeSupplementRequest = homeSupplementRequest
    self.homeContinuationRequest = homeContinuationRequest
    self.exploreRequest = exploreRequest
    self.downloadAudio = downloadAudio
    if let prepareDownloadAudio { self.prepareDownloadAudio = prepareDownloadAudio }
    else if stateURL == nil { self.prepareDownloadAudio = { try await DownloadAudioMetadata.prepare($0, song: $1) } }
    else { self.prepareDownloadAudio = { url, _ in url } }
    if let downloadLyrics { self.downloadLyrics = downloadLyrics }
    else if stateURL == nil { self.downloadLyrics = { try await LyricsRepository.shared.downloadAllSources(for: $0) } }
    else { self.downloadLyrics = { _ in } }
    self.cacheArtwork = cacheArtwork
    let search = searchRequest ?? { try await MusicRepository.shared.searchPage($0, filter: $1) }
    self.searchRequest = search
    if searchRequest != nil || suggestionsRequest != nil {
      let completions = suggestionsRequest ?? { try await MusicRepository.shared.suggestions($0) }
      self.typeaheadRequest = { query in
        async let rows = try? completions(query)
        async let hits = try? search(query, .all)
        let (suggestions, page) = await (rows, hits)
        return (suggestions ?? [], page?.rows ?? [])
      }
    } else {
      self.typeaheadRequest = { await MusicRepository.shared.typeahead($0) }
    }
    self.searchContinuationRequest = searchContinuationRequest
    self.detailRequest = detailRequest
    let state = store.load()
    localSongs = state.localSongs
    playlists = state.playlists
    downloads = state.downloads
    downloadCollections = state.downloadCollections ?? []
    settings = state.settings
    musicLibrary = state.musicLibrary ?? MusicLibrary()
    accountSyncJournal = state.accountSyncJournal ?? AccountSyncJournal()
    searchHistory = state.searchHistory ?? []
    for record in downloads { downloadStates[record.id] = .complete }
    if stateURL == nil {
      downloadMetadataTask = Task { [weak self] in await self?.upgradeDownloadedAudioMetadata() }
    }
  }

  func upgradeDownloadedAudioMetadata() async {
    for record in downloads where record.audioMetadataVersion != DownloadAudioMetadata.version {
      guard !Task.isCancelled else { return }
      guard FileManager.default.fileExists(atPath: record.fileURL.path) else { continue }
      do {
        var song = record.song
        if let source = song.thumbnailURL, let cached = await cacheArtwork(source) { song.thumbnailURL = cached }
        let prepared = try await prepareDownloadAudio(record.fileURL, song)
        guard prepared != record.fileURL else { continue }
        defer { try? FileManager.default.removeItem(at: prepared) }
        try Task.checkCancellation()
        guard let index = downloads.firstIndex(where: { $0.id == record.id && $0.fileName == record.fileName }) else { continue }
        let directory = record.fileURL.deletingLastPathComponent()
        let destination = try DownloadAudioMetadata.install(prepared, song: song, extension: prepared.pathExtension, directory: directory)
        let name = destination.lastPathComponent
        downloads[index].fileName = name
        downloads[index].song = song
        downloads[index].audioMetadataVersion = DownloadAudioMetadata.version
        do {
          while true {
            let revision = persistenceRevision
            let state = persistedState
            let store = store
            let saved = try await Task.detached(priority: .utility) { try store.prepare(state) }.value
            guard revision == persistenceRevision else { continue }
            try store.commit(saved)
            break
          }
          if !downloads.contains(where: { $0.fileURL == record.fileURL }) {
            try? FileManager.default.removeItem(at: record.fileURL)
          }
        } catch {
          if let current = downloads.firstIndex(where: { $0.id == record.id && $0.fileName == name }) {
            downloads[current] = record
          }
          try? FileManager.default.removeItem(at: destination)
          throw error
        }
      } catch {
        Logger(subsystem: "app.amber.Amber", category: "Downloads")
          .warning("Audio metadata preparation failed: \(error.localizedDescription, privacy: .public)")
      }
    }
  }
  func loadHome(force: Bool = false) async {
    if !force {
      if case .value = home { return }
      if case .loading = home { return }
    }
    homeGeneration += 1
    let generation = homeGeneration
    let retainsContent: Bool
    if case .value(let shelves) = home { retainsContent = !shelves.isEmpty } else { retainsContent = false }
    homeRefreshInProgress = true
    if !retainsContent {
      home = .loading
      homeContinuation = nil
      usedHomeContinuations = []
    }
    homeLoadingMore = false
    var pendingSupplements: [HomeShelf] = []
    var receivedCore = false
    defer {
      if homeGeneration == generation {
        homeRefreshInProgress = false
        if case .loading = home { home = Task.isCancelled ? .idle : .value([]) }
      }
    }
    await withTaskGroup(of: HomeResponse.self) { group in
      group.addTask { [homeRequest] in
        do { return .core(try await homeRequest()) } catch {
          return .failure(error.localizedDescription)
        }
      }
      for id in homeSupplementIDs {
        group.addTask { [homeSupplementRequest] in
          .supplement(id, (try? await homeSupplementRequest(id)) ?? [])
        }
      }
      for await response in group {
        guard homeGeneration == generation, !Task.isCancelled else {
          group.cancelAll()
          return
        }
        switch response {
        case .core(let page):
          guard !retainsContent || !page.shelves.isEmpty else { continue }
          receivedCore = true
          homeRefreshInProgress = false
          homeContinuation = page.continuation
          usedHomeContinuations = []
          if retainsContent {
            home = .value([])
            publishHome(page.shelves + pendingSupplements)
            pendingSupplements.removeAll()
          } else {
            publishHome(page.shelves)
          }
        case .supplement(_, let shelves):
          if retainsContent && !receivedCore { pendingSupplements.append(contentsOf: shelves) }
          else { publishHome(shelves) }
        case .failure(let message):
          if case .value = home {} else { home = .failed(message) }
        }
      }
    }
  }
  private enum HomeResponse: Sendable {
    case core(HomeFeedPage)
    case supplement(String, [HomeShelf])
    case failure(String)
  }
  private func publishHome(_ shelves: [HomeShelf]) {
    let existing: [HomeShelf]
    if case .value(let rows) = home { existing = rows } else { existing = [] }
    var seen = Set(existing.map { $0.title.lowercased() })
    let additions = shelves.filter { seen.insert($0.title.lowercased()).inserted }
    if !additions.isEmpty { home = .value(existing + additions) }
  }
  func loadMoreHome() async {
    guard !homeRefreshInProgress, !homeLoadingMore, let token = homeContinuation,
      !usedHomeContinuations.contains(token), case .value = home
    else { return }
    let generation = homeGeneration
    homeLoadingMore = true
    defer { if homeGeneration == generation { homeLoadingMore = false } }
    do {
      let page = try await homeContinuationRequest(token)
      try Task.checkCancellation()
      guard homeGeneration == generation, homeContinuation == token else { return }
      usedHomeContinuations.insert(token)
      homeContinuation = page.continuation.flatMap { usedHomeContinuations.contains($0) ? nil : $0 }
      publishHome(page.shelves)
    } catch {                                                                  }
  }
  func loadExplore(force: Bool = false) async {
    if !force {
      if case .value = explore { return }
      if case .loading = explore { return }
    }
    exploreGeneration += 1
    let generation = exploreGeneration
    if case .value = explore {} else { explore = .loading }
    defer {
      if generation == exploreGeneration, Task.isCancelled, case .loading = explore { explore = .idle }
    }
    do {
      let shelves = try await exploreRequest()
      guard generation == exploreGeneration, !Task.isCancelled else { return }
      if shelves.isEmpty, case .value(let visible) = explore, !visible.isEmpty { return }
      explore = .value(shelves)
    } catch {
      guard generation == exploreGeneration, !Task.isCancelled else { return }
      if case .value = explore { return }
      explore = .failed(error.localizedDescription)
    }
  }
  func loadPodcasts(force: Bool = false) async {
    if !force {
      if case .value = podcasts { return }
      if case .loading = podcasts { return }
    }
    let generation = accountGeneration
    if case .value = podcasts {} else { podcasts = .loading }
    do {
      let shelves = try await repo.podcasts()
      guard generation == accountGeneration, !Task.isCancelled else { return }
      podcasts = .value(shelves)
    } catch {
      guard generation == accountGeneration, !Task.isCancelled else { return }
      if case .value = podcasts { return }
      podcasts = .failed(error.localizedDescription)
    }
  }
  func loadLibrary(force: Bool = false) async {
    guard signedIn else {
      library = .idle
      return
    }
    if !force, case .value = library { return }
    let generation = accountGeneration
    library = .loading
    do {
      let shelves = try await repo.library()
      guard generation == accountGeneration, !Task.isCancelled else { return }
      library = .value(shelves)
    } catch {
      if generation == accountGeneration, !Task.isCancelled {
        library = .failed(error.localizedDescription)
      }
    }
  }
  private func invalidateSearchRequests() {
    searchOperation?.cancel()
    searchOperation = nil
    searchPageOperation?.cancel()
    searchPageOperation = nil
    addonSearchOperation?.cancel()
    addonSearchOperation = nil
    suggestionOperation?.cancel()
    suggestionOperation = nil
    searchGeneration += 1
    suggestionGeneration += 1
    searchLoadingMore = false
    searchContinuation = nil
    addonSearchLoading = false
    suggestions = []
    typeaheadResults = []
    if searchQuery.isEmpty { searchResults = .idle }
  }
  func runSearch() async {
    invalidateSearchRequests()
    let generation = searchGeneration
    let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    let filter = searchFilter
    submittedQuery = searchQuery
    addonSearchResults = []
    guard !q.isEmpty else {
      searchResults = .idle
      return
    }
    searchedFilter = filter
    searchResults = .loading
    let request = searchRequest
    let operation = Task { try await request(q, filter) }
    searchOperation = operation
    let sourceSearch = Task { await searchAddons(q, filter: filter, generation: generation) }
    addonSearchOperation = sourceSearch
    defer {
      sourceSearch.cancel()
      if generation == searchGeneration {
        searchOperation = nil
        addonSearchOperation = nil
      }
    }
    do {
      let page = try await withTaskCancellationHandler {
        try await operation.value
      } onCancel: {
        operation.cancel()
        sourceSearch.cancel()
      }
      var seen = Set<String>()
      let rows = page.rows.filter { seen.insert($0.id).inserted }
      guard generation == searchGeneration,
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == q,
        !Task.isCancelled
      else { return }
      searchResults = .value(rows)
      searchContinuation = page.continuation
      let firstSong = rows.compactMap(\.track).first
      recordSearch(query: q, song: firstSong)
    } catch {
      guard generation == searchGeneration,
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == q,
        !Task.isCancelled
      else { return }
      searchResults = .failed(error.localizedDescription)
    }
    await withTaskCancellationHandler {
      await sourceSearch.value
    } onCancel: { sourceSearch.cancel() }
  }
  private func searchAddons(_ query: String, filter: SearchFilter, generation: Int) async {
    guard generation == searchGeneration, !Task.isCancelled, filter == .songs,
      !audioSources.configurations.isEmpty else { return }
    addonSearchLoading = true
    defer { if generation == searchGeneration { addonSearchLoading = false } }
    let sections = await audioSources.search(query)
    guard generation == searchGeneration, searchFilter == filter,
      searchQuery.trimmingCharacters(in: .whitespacesAndNewlines) == query, !Task.isCancelled
    else { return }
    addonSearchResults = sections
  }
  func updateSuggestions() async {
    suggestionOperation?.cancel()
    suggestionOperation = nil
    suggestionGeneration += 1
    let generation = suggestionGeneration
    let query = searchQuery
    guard query.count > 1, query != submittedQuery else {
      suggestions = []
      typeaheadResults = []
      if query.isEmpty { searchResults = .idle }
      return
    }
    let operation = Task { [typeaheadRequest] in await typeaheadRequest(query) }
    suggestionOperation = operation
    defer { if generation == suggestionGeneration { suggestionOperation = nil } }
    let (rows, hits) = await withTaskCancellationHandler {
      await operation.value
    } onCancel: { operation.cancel() }
    guard generation == suggestionGeneration, query == searchQuery,
      query != submittedQuery, !Task.isCancelled
    else { return }
    var seenSuggestions = Set<String>()
    var seenResults = Set<String>()
    suggestions = rows.filter { seenSuggestions.insert($0).inserted }
    typeaheadResults = Array(hits.filter { seenResults.insert($0.id).inserted }.prefix(6))
  }
  func loadMoreSearch() async {
    guard !searchLoadingMore, let token = searchContinuation,
      case .value = searchResults, searchQuery == submittedQuery
    else { return }
    let generation = searchGeneration
    let filter = searchedFilter
    let request = searchContinuationRequest
    let operation = Task { try await request(token, filter) }
    searchPageOperation = operation
    searchLoadingMore = true
    defer {
      if generation == searchGeneration {
        searchLoadingMore = false
        searchPageOperation = nil
      }
    }
    do {
      let page = try await withTaskCancellationHandler {
        try await operation.value
      } onCancel: { operation.cancel() }
      guard generation == searchGeneration, searchQuery == submittedQuery,
        !Task.isCancelled, case .value(var rows) = searchResults
      else { return }
      var seen = Set(rows.map(\.id))
      rows.append(contentsOf: page.rows.filter { seen.insert($0.id).inserted })
      searchResults = .value(rows)
      searchContinuation = page.continuation == token ? nil : page.continuation
    } catch {                                                                  }
  }
  func recordSearch(query: String, song: Song? = nil, browse: BrowseItem? = nil) {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return }
    let id = song?.videoId ?? browse?.browseId ?? "q:" + query
    searchHistory.removeAll { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    searchHistory.insert(.init(id: id, query: query, song: song, browse: browse), at: 0)
    searchHistory = Array(searchHistory.prefix(20))
    save()
  }
  func removeSearchHistory(_ id: String) {
    searchHistory.removeAll { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    save()
  }
  func clearSearchHistory() {
    searchHistory = []
    save()
  }
  func fetchDetail(_ id: String) async throws -> DetailPage {
    let generation = accountGeneration
    let page = try await detailRequest(id)
    if generation == accountGeneration, signedIn, let owned = page.playlistOwned,
      accountPlaylists.contains(where: { $0.browseID == id })
    {
      playlistOwnership[id] = owned
    }
    return page
  }
  func songsForCollection(
    _ page: DetailPage,
    continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) async throws -> [Song] {
    var result: [Song] = []
    var seen = Set<String>()
    var tokens = Set<String>()
    var rows = page.songs
    var token = page.continuation
    while true {
      try Task.checkCancellation()
      for var song in rows where seen.insert(song.id).inserted {
        if page.kind == .album {
          song.albumName = song.albumName ?? page.title
          song.albumBrowseId = song.albumBrowseId ?? page.browseId
        }
        result.append(song)
      }
      guard let next = token else { return result }
      guard tokens.insert(next).inserted else {
        throw NSError(
          domain: "Amber.Collections", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey:
              "The rest of this list could not be loaded. Please try again."
          ])
      }
      let more = try await continuation(next, page)
      rows = more.songs
      token = more.token
    }
  }
  func pageForActionTarget(_ target: CollectionActionTarget) async throws -> DetailPage? {
    if let page = target.page { return page }
    guard let id = target.browseID else { return nil }
    return try await fetchDetail(id)
  }
  func songsForActionTarget(
    _ target: CollectionActionTarget,
    continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) async throws -> [Song] {
    guard var page = try await pageForActionTarget(target) else { return target.songs }
    if page.continuation == nil && !target.songs.isEmpty { page.songs = target.songs }
    return try await songsForCollection(page, continuation: continuation)
  }
  func fetchRadio(_ id: String) async -> [Song] { (try? await repo.radio(id)) ?? [] }
  func loadHistory() async { history = (try? await repo.history()) ?? [] }
  func setYouTubeSession(_ value: YouTubeAccountSession?) async throws {
    try await InnertubeClient.shared.setAccountSession(value)
    accountSessionActive = value != nil
    invalidateAccountSession()
    let generation = accountGeneration
    setAccountSyncActive(accountSyncActive)
    accountSessionRefreshTask = Task {
      defer { if generation == accountGeneration { accountSessionRefreshTask = nil } }
      async let home: Void = loadHome(force: true)
      async let library: Void = loadLibrary(force: true)
      async let playlists: Void = loadAccountPlaylists(force: true)
      async let profile: Void = loadAccount(force: true)
      async let accountSongs: Void = refreshAccountLibrary()
      _ = await (home, library, playlists, profile, accountSongs)
    }
  }
  func setAccountSyncActive(_ active: Bool) {
    accountSyncActive = active
    guard active, signedIn else {
      accountSyncTask?.cancel()
      accountSyncTask = nil
      return
    }
    guard accountSyncTask == nil else { return }
    let generation = accountGeneration
    let interval = accountSyncInterval
    accountSyncTask = Task { [weak self] in
      while !Task.isCancelled {
        guard let model = self, generation == model.accountGeneration, model.signedIn else { return }
        await model.refreshAccountSnapshot()
        do { try await Task.sleep(for: interval) } catch { return }
      }
    }
  }
  func refreshAccountSnapshot() async {
    guard signedIn else { return }
    async let songs: Void = refreshAccountLibrary()
    async let playlists: Void = loadAccountPlaylists(force: true)
    _ = await (songs, playlists)
    requestLocalPlaylistSync()
  }
  func refreshAccountLibrary() async {
    guard signedIn else { return }
    let generation = accountGeneration
    while generation == accountGeneration, signedIn, !Task.isCancelled {
      let fetch: (id: UUID, revision: Int, task: Task<MusicLibrary, Error>)
      if let pending = accountLibraryFetch { fetch = pending }
      else {
        accountLibraryRevision += 1
        fetch = (UUID(), accountLibraryRevision, Task { [accountLibraryRequest] in
          try await accountLibraryRequest()
        })
        accountLibraryFetch = fetch
      }
      do {
        let library = try await fetch.task.value
        guard generation == accountGeneration, !Task.isCancelled else { return }
        if accountLibraryFetch?.id == fetch.id { accountLibraryFetch = nil }
        guard fetch.revision == accountLibraryRevision else { continue }
        let projected = reconcileAccountSongs(library)
        if accountLibrary != projected { accountLibrary = projected }
        accountLibraryError = accountSongSyncError
        return
      } catch {
        guard generation == accountGeneration else { return }
        if accountLibraryFetch?.id == fetch.id { accountLibraryFetch = nil }
        if !(error is CancellationError), !Task.isCancelled {
          accountLibraryError = error.localizedDescription
        }
        return
      }
    }
  }
  private func prepareAccountSyncJournal() {
    let owner = accountIdentifier() ?? "unidentified"
    if accountSyncJournal.owner != owner {
      accountSyncJournal = AccountSyncJournal(owner: owner)
    }
  }
  private func reconcileAccountSongs(_ incoming: MusicLibrary) -> MusicLibrary {
    prepareAccountSyncJournal()
    let previous = accountSyncJournal
    let previousLibrary = musicLibrary
    let removals = accountSyncJournal.pendingSongs.filter { !$0.value.saved }.map(\.key)
    let remoteIDs = Set(incoming.songs.map(\.id))
    if automaticallySyncLocalLibrary {
      for id in accountSyncJournal.confirmedLocalSongIDs.subtracting(remoteIDs)
      where accountSyncJournal.pendingSongs[id] == nil {
        musicLibrary.removeSong(id)
        accountSyncJournal.confirmedLocalSongIDs.remove(id)
      }
      for record in musicLibrary.songs where record.song.isAccountSyncEligible {
        if remoteIDs.contains(record.id) {
          accountSyncJournal.confirmedLocalSongIDs.insert(record.id)
        } else if accountSyncJournal.pendingSongs[record.id] == nil {
          accountSyncJournal.pendingSongs[record.id] = AccountPendingSong(song: record.song, saved: true)
        }
      }
    }
    var projected = incoming
    var additions: [Song] = []
    for (id, change) in accountSyncJournal.pendingSongs {
      if change.deliveredAt != nil, remoteIDs.contains(id) == change.saved {
        accountSyncJournal.pendingSongs[id] = nil
        if change.saved { accountSyncJournal.confirmedLocalSongIDs.insert(id) }
        else { accountSyncJournal.confirmedLocalSongIDs.remove(id) }
      } else if change.saved { additions.append(change.song) }
      else { projected.removeSong(id) }
    }
    if !additions.isEmpty { projected.mergeLibrary(MusicLibrary(accountSongs: additions, favorites: [])) }
    if automaticallySyncLocalLibrary {
      var merged = musicLibrary
      merged.mergeLibrary(projected)
      for id in removals { merged.removeSong(id) }
      if merged != musicLibrary { musicLibrary = merged }
      accountSyncJournal.confirmedLocalSongIDs.formUnion(
        remoteIDs.intersection(Set(projected.songs.map(\.id))))
    }
    if previous != accountSyncJournal || previousLibrary != musicLibrary { save() }
    drainAccountSongChanges()
    return projected
  }
  func syncAccountSong(_ song: Song, saved: Bool) {
    guard signedIn, song.isAccountSyncEligible else { return }
    prepareAccountSyncJournal()
    accountLibraryRevision += 1
    accountSyncJournal.pendingSongs[song.id] = AccountPendingSong(song: song, saved: saved)
    if !saved { accountLibrary.removeSong(song.id) }
    save()
    drainAccountSongChanges()
  }
  private func drainAccountSongChanges() {
    guard signedIn, accountSongDrainTask == nil else { return }
    let generation = accountGeneration
    accountSongDrainTask = Task { [weak self] in
      guard let self else { return }
      defer {
        if generation == accountGeneration { accountSongDrainTask = nil }
      }
      var wrote = false
      var attempted = Set<UUID>()
      var queued: [AccountPendingSong] = []
      var committed = 0
      while generation == accountGeneration, !Task.isCancelled {
        if queued.isEmpty {
          queued = accountSyncJournal.pendingSongs.values.filter {
            !attempted.contains($0.id)
              && ($0.lastAttemptAt == nil || Date().timeIntervalSince($0.lastAttemptAt!) >= accountRetryDelay)
              && ($0.deliveredAt == nil || Date().timeIntervalSince($0.deliveredAt!) >= accountRetryDelay)
          }.sorted { $0.createdAt > $1.createdAt }
        }
        guard let change = queued.popLast() else { break }
        guard accountSyncJournal.pendingSongs[change.song.id]?.id == change.id else { continue }
        attempted.insert(change.id)
        accountSyncJournal.pendingSongs[change.song.id]?.lastAttemptAt = .now
        do {
          try await accountSongWrite(change.song, change.saved)
          guard generation == accountGeneration, !Task.isCancelled else { return }
          guard accountSyncJournal.pendingSongs[change.song.id]?.id == change.id else { continue }
          accountSyncJournal.pendingSongs[change.song.id]?.deliveredAt = .now
          accountSyncJournal.pendingSongs[change.song.id]?.lastError = nil
          committed += 1
          if committed % 10 == 0 { save() }
          wrote = true
          try await Task.sleep(for: .milliseconds(150))
        } catch is CancellationError { return } catch {
          if generation == accountGeneration {
            accountSyncJournal.pendingSongs[change.song.id]?.lastError = error.localizedDescription
            accountSongSyncError = error.localizedDescription
            accountLibraryError = error.localizedDescription
            save()
            #if DEBUG
            print("Amber account song sync id=\(change.song.id) error=\(error.localizedDescription)")
            #endif
          }
        }
      }
      accountSongSyncError = accountSyncJournal.pendingSongs.values.compactMap(\.lastError).first
      accountLibraryError = accountSongSyncError
      save()
      if wrote { scheduleAccountLibraryRefresh() }
    }
  }
  private func scheduleAccountLibraryRefresh() {
    accountLibraryRefreshTask?.cancel()
    let generation = accountGeneration
    accountLibraryRefreshTask = Task { [weak self] in
      do {
        try await Task.sleep(for: .milliseconds(350))
        while let self, self.accountSongDrainTask != nil {
          try await Task.sleep(for: .milliseconds(100))
        }
        try Task.checkCancellation()
        guard let self, generation == self.accountGeneration else { return }
        await self.refreshAccountLibrary()
      } catch is CancellationError {} catch {}
    }
  }
  func syncAccountRelease(_ id: String, saved: Bool) async {
    guard signedIn, id.hasPrefix("MPRE") || id.hasPrefix("VL") else { return }
    let generation = accountGeneration
    do {
      try await repo.setAccountRelease(id, saved: saved)
      guard generation == accountGeneration else { return }
      async let library: Void = refreshAccountLibrary()
      async let playlists: Void = loadAccountPlaylists(force: true)
      _ = await (library, playlists)
    } catch is CancellationError {} catch {
      if generation == accountGeneration { accountLibraryError = error.localizedDescription }
    }
  }
  func invalidateAccountSession() {
    accountGeneration += 1
    accountSyncTask?.cancel()
    accountSyncTask = nil
    accountSongDrainTask?.cancel()
    accountSongDrainTask = nil
    accountPlaylistSyncTask?.cancel()
    accountPlaylistSyncTask = nil
    accountPlaylistSyncRequested = false
    accountLibraryFetch?.task.cancel()
    accountLibraryFetch = nil
    accountSessionRefreshTask?.cancel()
    accountSessionRefreshTask = nil
    accountLibraryRefreshTask?.cancel()
    accountLibraryRefreshTask = nil
    library = .idle
    accountLibrary = MusicLibrary()
    accountLibraryError = nil
    accountSongSyncError = nil
    history = []
    ratings = [:]
    accountProfile = nil
    accountProfileLoading = false
    accountProfileError = nil
    accountPlaylists = []
    accountPlaylistsLoading = false
    accountPlaylistsError = nil
    playlistOwnership = [:]
    ownershipInFlight = []
  }
  func loadAccount(force: Bool = false) async {
    guard signedIn else {
      accountProfile = nil
      accountProfileError = nil
      return
    }
    guard !accountProfileLoading, force || accountProfile == nil else { return }
    let generation = accountGeneration
    accountProfileLoading = true
    accountProfileError = nil
    defer { if generation == accountGeneration { accountProfileLoading = false } }
    do {
      let profile = try await accountRequest()
      guard generation == accountGeneration, signedIn, !Task.isCancelled else { return }
      accountProfile = profile
    } catch {
      guard generation == accountGeneration, !Task.isCancelled else { return }
      accountProfileError = error.localizedDescription
    }
  }
  @discardableResult func download(_ song: Song) -> Bool {
    guard !song.isLocal, downloadTasks[song.videoId] == nil || downloadTasks[song.videoId]?.isCancelled == true,
      !pendingDownloads.contains(where: { $0.id == song.id })
    else { return false }
    if let record = downloads.first(where: { $0.id == song.id }),
      FileManager.default.fileExists(atPath: record.fileURL.path), record.offlineLyricsComplete == true
    {
      return false
    }
    guard downloadsAllowedNow else {
      downloadSongs[song.id] = song
      downloadStates[song.id] = .failed(Self.wifiOnlyDownloadRefusal)
      return false
    }
    if let message = audioSources.downloadRefusal(for: song) {
      downloadSongs[song.id] = song
      downloadStates[song.id] = .failed(message)
      return false
    }
    downloadSongs[song.id] = song
    downloadStates[song.videoId] = .queued
    pendingDownloads.append(song)
    startPendingDownloads()
    return true
  }
  func downloadAll(
    _ page: DetailPage,
    continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) async throws {
    if !downloadsAllowedNow, page.songs.contains(where: { !$0.isLocal }) {
      throw NetworkError.unplayable(Self.wifiOnlyDownloadRefusal)
    }
    var seenSongs = Set<String>()
    var seenTokens = Set<String>()
    var rows = page.songs
    var token = page.continuation
    var requested: [Song] = []
    while true {
      try Task.checkCancellation()
      for var song in rows where seenSongs.insert(song.id).inserted {
        if page.kind == .album {
          song.albumName = song.albumName ?? page.title
          song.albumBrowseId = song.albumBrowseId ?? page.browseId
        }
        requested.append(song)
        download(song)
      }
      rememberDownloadCollection(page, songs: requested, complete: token == nil)
      guard let next = token else { return }
      guard seenTokens.insert(next).inserted else {
        throw NSError(
          domain: "Amber.Downloads", code: 1,
          userInfo: [
            NSLocalizedDescriptionKey:
              "The rest of this list could not be loaded. Please try again."
          ])
      }
      let more = try await continuation(next, page)
      rows = more.songs
      token = more.token
    }
  }
  private func rememberDownloadCollection(_ page: DetailPage, songs: [Song], complete: Bool) {
    guard !songs.isEmpty, page.kind == .album || page.kind == .playlist else { return }
    let previous = downloadCollections.first { $0.id == page.browseId }
    var seen = Set<String>()
    let ids = (songs.map(\.id) + (complete ? [] : previous?.videoIDs ?? [])).filter { seen.insert($0).inserted }
    let record = SavedDownloadCollection(
      id: page.browseId, title: page.title, subtitle: page.subtitle,
      thumbnailURL: previous?.thumbnailURL?.isFileURL == true
        ? previous?.thumbnailURL : (page.thumbnailURL ?? previous?.thumbnailURL),
      isPlaylist: page.kind == .playlist, videoIDs: ids, catalogueComplete: complete)
    if let index = downloadCollections.firstIndex(where: { $0.id == record.id }) {
      downloadCollections[index] = record
    } else {
      downloadCollections.append(record)
    }
    save()
    cacheCollectionArtwork(record)
  }
  private func cacheCollectionArtwork(_ record: SavedDownloadCollection) {
    guard collectionArtworkTasks[record.id] == nil, let source = record.thumbnailURL,
      !source.isFileURL
    else { return }
    collectionArtworkTasks[record.id] = Task { [weak self] in
      guard let self else { return }
      defer { collectionArtworkTasks[record.id] = nil }
      guard let cached = await cacheArtwork(source), !Task.isCancelled,
        let index = downloadCollections.firstIndex(where: {
          $0.id == record.id && $0.thumbnailURL == source
        })
      else { return }
      downloadCollections[index].thumbnailURL = cached
      save()
    }
  }
  private func startPendingDownloads() {


    while downloadTasks.count < 4,
      let index = pendingDownloads.firstIndex(where: { downloadTasks[$0.id] == nil }) {
      startDownload(pendingDownloads.remove(at: index))
    }
  }
  private func startDownload(_ song: Song) {
    let generation = UUID()
    downloadGenerations[song.id] = generation
    downloadTasks[song.videoId] = Task { [weak self] in
      guard let self else { return }
      defer {
        if downloadGenerations[song.id] == generation {
          downloadTasks[song.id] = nil
          downloadGenerations[song.id] = nil
          startPendingDownloads()
        }
      }
      do {
        try Task.checkCancellation()
        downloadStates[song.id] = .downloading(0)
        if let record = downloads.first(where: { $0.id == song.id }),
          FileManager.default.fileExists(atPath: record.fileURL.path) {
          let collected = try await collectDownloadLyrics(record.song)
          try Task.checkCancellation()
          if let index = downloads.firstIndex(where: { $0.id == song.id }) {
            downloads[index].offlineLyricsComplete = collected
          }
          downloadStates[song.id] = .complete
          save()
          return
        }
        let temp = try await downloadAudio(song) {
          [weak self] value in
          Task { @MainActor in
            guard let self, self.downloadGenerations[song.id] == generation,
              self.downloadTasks[song.id]?.isCancelled == false else { return }
            switch self.downloadStates[song.id] {
            case .queued, .downloading:
              self.downloadStates[song.id] = .downloading(min(1, max(0, value)))
            default: break
            }
          }
        }
        defer { try? FileManager.default.removeItem(at: temp) }
        try Task.checkCancellation()
        var savedSong = song
        if let artwork = song.thumbnailURL, let cached = await cacheArtwork(artwork) {
          savedSong.thumbnailURL = cached
        }
        try Task.checkCancellation()
        let tagged = try await prepareDownloadAudio(temp, savedSong)
        defer { if tagged != temp { try? FileManager.default.removeItem(at: tagged) } }
        try Task.checkCancellation()
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext =
          ["m4a", "mp3", "flac", "wav", "aac", "aif", "aiff", "caf", "webm", "audio", "opus", "ogg"]
          .contains(tagged.pathExtension.lowercased()) ? tagged.pathExtension.lowercased() : "audio"
        let target = try DownloadAudioMetadata.install(tagged, song: savedSong, extension: ext, directory: folder)
        let name = target.lastPathComponent
        downloads.removeAll { $0.song.videoId == song.videoId }
        downloads.append(.init(song: savedSong, fileName: name, downloadedAt: .now,
          audioMetadataVersion: DownloadAudioMetadata.version))
        save()
        if UserDefaults.standard.bool(forKey: "export_downloads") { Self.exportCopy(of: target, song: savedSong) }
        let collected = try await collectDownloadLyrics(savedSong)
        try Task.checkCancellation()
        if let index = downloads.firstIndex(where: { $0.id == song.id }) {
          downloads[index].offlineLyricsComplete = collected
        }
        downloadStates[song.videoId] = .complete
        save()
      } catch is CancellationError {
        if !pendingDownloads.contains(where: { $0.id == song.id }) { downloadStates[song.videoId] = .cancelled }
      } catch {
        if !pendingDownloads.contains(where: { $0.id == song.id }) {
          downloadStates[song.videoId] =
            Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
        }
      }
    }
  }
  func exportAllDownloads() {
    let items = downloads.map { ($0.fileURL, $0.song) }
    Task.detached(priority: .utility) {
      for (file, song) in items { Self.exportCopy(of: file, song: song) }
    }
  }

  nonisolated static func exportCopy(of file: URL, song: Song) {
    let manager = FileManager.default
    let folder = manager.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Music/Amber", isDirectory: true)
    let name = "\(song.artist) - \(song.title)".components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    let target = folder.appendingPathComponent(String(name.prefix(120)) + " " + String(song.videoId.suffix(12)))
      .appendingPathExtension(file.pathExtension)
    guard !manager.fileExists(atPath: target.path) else { return }
    try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
    try? manager.copyItem(at: file, to: target)
  }

  private func collectDownloadLyrics(_ song: Song) async throws -> Bool {
    do { try await downloadLyrics(song); return true }
    catch is CancellationError { throw CancellationError() }
    catch {
      Logger(subsystem: "app.amber.Amber", category: "Lyrics").error(
        "Offline lyrics could not be saved for \(song.id, privacy: .public): \(error.localizedDescription, privacy: .public)")
      return false
    }
  }
  func cancelDownload(_ id: String) {
    if pendingDownloads.contains(where: { $0.id == id }) {
      pendingDownloads.removeAll { $0.id == id }
      downloadStates[id] = .cancelled
      return
    }
    guard let task = downloadTasks[id] else { return }
    task.cancel()
    downloadStates[id] = .cancelled
  }
  func retryDownload(_ id: String) {
    guard let song = downloadSongs[id] else { return }
    download(song)
  }
  func dismissDownload(_ id: String) {
    guard downloadTasks[id] == nil, !pendingDownloads.contains(where: { $0.id == id }) else {
      return
    }
    downloadSongs[id] = nil
    downloadStates[id] = nil
  }
  func removeDownload(_ record: DownloadRecord) {
    let url = record.fileURL
    try? FileManager.default.removeItem(at: url)
    downloads.removeAll { $0.id == record.id }
    downloadStates[record.id] = nil
    downloadSongs[record.id] = nil
    save()
  }
  func removeDownloadedCollection(_ id: String) {
    guard let collection = downloadCollections.first(where: { $0.id == id }) else { return }
    let ids = Set(collection.videoIDs)
    for record in downloads where ids.contains(record.id) { removeDownload(record) }
    downloadCollections.removeAll { $0.id == id }
    save()
  }
  func removeDownloads(_ ids: Set<String>) async throws {
    let files = downloads.filter { ids.contains($0.id) }.map(\.fileName)
    guard !files.isEmpty else { return }
    let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Downloads", isDirectory: true)
    let (removed, failure) = await Task.detached(priority: .utility) {
      var removed = Set<String>()
      var failure: String?
      for name in files {
        let url = folder.appendingPathComponent(name)
        do {
          if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
          removed.insert(name)
        } catch { if failure == nil { failure = error.localizedDescription } }
      }
      return (removed, failure)
    }.value
    let removedIDs = Set(downloads.filter { removed.contains($0.fileName) }.map(\.id))
    downloads.removeAll { removed.contains($0.fileName) }
    let remaining = downloadedSongIDs
    for id in removedIDs where !remaining.contains(id) && downloadTasks[id] == nil {
      downloadStates[id] = nil
      downloadSongs[id] = nil
    }
    save()
    if let failure {
      throw NSError(domain: "Amber.Downloads", code: 2, userInfo: [NSLocalizedDescriptionKey: failure])
    }
  }
  func loadAccountPlaylists(force: Bool = false) async {
    guard signedIn else {
      accountPlaylists = []
      playlistOwnership = [:]
      return
    }
    guard !accountPlaylistsLoading, force || accountPlaylists.isEmpty else { return }
    let generation = accountGeneration
    accountPlaylistsLoading = true
    accountPlaylistsError = nil
    defer { if generation == accountGeneration { accountPlaylistsLoading = false } }
    do {
      let playlists = try await accountPlaylistOperations.list()
      guard generation == accountGeneration, signedIn, !Task.isCancelled else { return }
      accountPlaylists = playlists
    } catch is CancellationError {} catch {
      if generation == accountGeneration { accountPlaylistsError = error.localizedDescription }
    }
  }
  func addToAccountPlaylist(_ song: Song, id: String) async throws {
    try await addToAccountPlaylist([song], id: id)
  }
  func addToAccountPlaylist(_ songs: [Song], id: String) async throws {
    try requireAccountPlaylistSession()
    guard !songs.isEmpty, songs.allSatisfy(\.isAccountSyncEligible), accountPlaylists.contains(where: { $0.id == id }) else {
      throw NetworkError.unplayable("This song cannot be added to that YouTube Music playlist.")
    }
    try await accountPlaylistOperations.add(songs, id)
  }
  @discardableResult func createAccountPlaylist(named name: String, songs: [Song]) async throws
    -> AccountPlaylist
  {
    try requireAccountPlaylistSession()
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, songs.allSatisfy(\.isAccountSyncEligible) else {
      throw NetworkError.unplayable("Enter a playlist name and choose songs from YouTube Music.")
    }
    let generation = accountGeneration
    let id = try await accountPlaylistOperations.create(title, songs)
    guard generation == accountGeneration, signedIn else { throw CancellationError() }
    let playlist = AccountPlaylist(
      id: PlaylistEditRequest.rawID(id), title: title, subtitle: "",
      thumbnailURL: songs.first?.thumbnailURL)
    accountPlaylists.removeAll { $0.id == playlist.id }
    accountPlaylists.append(playlist)
    playlistOwnership[playlist.browseID] = true
    if case .value(var shelves) = library {
      let item = ShelfItem(
        id: playlist.browseID, title: playlist.title, subtitle: playlist.subtitle,
        thumbnailURL: playlist.thumbnailURL, browseId: playlist.browseID)
      if let index = shelves.firstIndex(where: { $0.title == "Playlists" }) {
        shelves[index].items.removeAll { $0.browseId == playlist.browseID }
        shelves[index].items.append(item)
      } else {
        shelves.append(HomeShelf(title: "Playlists", items: [item]))
      }
      library = .value(shelves)
    }
    return playlist
  }
  func editableAccountPlaylist(_ browseID: String?) -> AccountPlaylist? {
    guard signedIn, let browseID, playlistOwnership[browseID] == true else { return nil }
    return accountPlaylists.first { $0.browseID == browseID }
  }
  func resolvePlaylistOwnership(_ browseID: String?) async {
    guard signedIn, let browseID, playlistOwnership[browseID] == nil,
      accountPlaylists.contains(where: { $0.browseID == browseID }),
      ownershipInFlight.insert(browseID).inserted
    else { return }
    let generation = accountGeneration
    defer { if generation == accountGeneration { ownershipInFlight.remove(browseID) } }
    do {
      let owned = try await accountPlaylistOperations.ownership(browseID)
      guard generation == accountGeneration, signedIn, let owned else { return }
      playlistOwnership[browseID] = owned
    } catch {}
  }
  func renameAccountPlaylist(_ id: String, title: String) async throws {
    try requireAccountPlaylistSession()
    let browseID = "VL" + PlaylistEditRequest.rawID(id)
    await resolvePlaylistOwnership(browseID)
    guard let playlist = editableAccountPlaylist(browseID) else {
      throw NetworkError.unplayable("Only playlists you created can be renamed.")
    }
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { throw NetworkError.unplayable("Enter a playlist name.") }
    guard title != playlist.title else { return }
    let generation = accountGeneration
    try await accountPlaylistOperations.rename(playlist.id, title)
    guard generation == accountGeneration, signedIn else { throw CancellationError() }
    if let index = accountPlaylists.firstIndex(where: { $0.id == playlist.id }) {
      accountPlaylists[index].title = title
    }
    updatePlaylistReferences(browseID, title: title)
  }
  func removeFromAccountPlaylist(_ song: Song, browseID: String) async throws {
    try requireAccountPlaylistSession()
    let generation = accountGeneration
    await resolvePlaylistOwnership(browseID)
    guard let playlist = editableAccountPlaylist(browseID) else {
      throw NetworkError.unplayable("Only playlists you created can be edited.")
    }
    try await repo.remove(song, fromAccountPlaylist: playlist.id)
    guard generation == accountGeneration, !Task.isCancelled else { throw CancellationError() }
  }
  func deleteAccountPlaylist(_ id: String) async throws {
    try requireAccountPlaylistSession()
    let browseID = "VL" + PlaylistEditRequest.rawID(id)
    await resolvePlaylistOwnership(browseID)
    guard let playlist = editableAccountPlaylist(browseID) else {
      throw NetworkError.unplayable("Only playlists you created can be deleted.")
    }
    let generation = accountGeneration
    try await accountPlaylistOperations.delete(playlist.id)
    guard generation == accountGeneration, signedIn else { throw CancellationError() }
    accountPlaylists.removeAll { $0.id == playlist.id }
    playlistOwnership[browseID] = nil
    updatePlaylistReferences(browseID, title: nil)
    if actionBrowseID == browseID { actionBrowseID = nil }
  }
  private func updatePlaylistReferences(_ browseID: String, title: String?) {
    func edited(_ state: FeedState<[HomeShelf]>) -> FeedState<[HomeShelf]> {
      guard case .value(let shelves) = state else { return state }
      return .value(
        shelves.map { shelf in
          var copy = shelf
          copy.items = shelf.items.compactMap { item in
            guard item.browseId == browseID else { return item }
            guard let title else { return nil }
            var renamed = item
            renamed.title = title
            return renamed
          }
          return copy
        })
    }
    library = edited(library)
    home = edited(home)
    explore = edited(explore)
  }
  private func requireAccountPlaylistSession() throws {
    guard signedIn else {
      throw NetworkError.unplayable("Sign in to edit a YouTube Music playlist.")
    }
  }
  func rate(_ song: Song, as status: String) async {
    guard song.isYouTube else { return }
    let generation = accountGeneration
    do {
      try await repo.rate(song.videoId, status: status)
      guard generation == accountGeneration else { return }
      ratings[song.videoId] = status
      accountLibrary.setFavorite(status == "LIKE", song: song)
    } catch is CancellationError {} catch {
      if generation == accountGeneration { accountLibraryError = error.localizedDescription }
    }
  }
  static let maximumPinnedPlaylists = 5
  @discardableResult func togglePinnedPlaylist(_ id: String) -> Bool {
    let previousOrder = libraryPinIDs
    var pins = settings.pinnedPlaylists ?? []
    if pins.contains(id) {
      pins.removeAll { $0 == id }
      settings.pinnedPlaylists = pins
      settings.pinnedPlaylistActions?.removeValue(forKey: id)
      recordLibraryPinChange("playlist:" + id, pinned: false, previousIDs: previousOrder)
      save()
      libraryNotice = LibraryNotice(message: "Item Unpinned", symbol: "pin.slash")
      return false
    }
    guard pins.count < Self.maximumPinnedPlaylists else { return false }
    pins.append(id)
    settings.pinnedPlaylists = pins
    recordLibraryPinChange("playlist:" + id, pinned: true, previousIDs: previousOrder)
    save()
    libraryNotice = LibraryNotice(message: "Item Pinned", symbol: "pin.fill")
    return true
  }
  func createPlaylist(named name: String, adding song: Song) {
    createPlaylist(named: name, songs: [song])
  }
  func createPlaylist(named name: String, songs: [Song], appearance: PlaylistAppearance? = nil,
    id: UUID = UUID()) {
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, !playlists.contains(where: { $0.id == id }) else { return }
    var seen = Set<String>()
    playlists.append(.init(id: id, name: title, songs: songs.filter { seen.insert($0.id).inserted }, addedAt: .now, appearance: appearance))
    save()
    requestLocalPlaylistSync()
  }
  private func markLocalPlaylistEdited(_ id: UUID) {
    guard signedIn, automaticallySyncLocalLibrary else { return }
    prepareAccountSyncJournal()
    guard let playlist = playlists.first(where: { $0.id == id }) else { return }
    accountSyncJournal.pendingPlaylistEdits[id.uuidString] = AccountPlaylistEdit(
      title: playlist.name, songIDs: playlist.accountSyncSongs.map(\.id))
  }
  private func markImportedPlaylistsForSync() {
    guard signedIn, automaticallySyncLocalLibrary else { return }
    prepareAccountSyncJournal()
    for playlist in playlists where !playlist.accountSyncSongs.isEmpty {
      accountSyncJournal.pendingPlaylistEdits[playlist.id.uuidString] = AccountPlaylistEdit(
        title: playlist.name, songIDs: playlist.accountSyncSongs.map(\.id))
    }
    save()
  }
  func add(_ song: Song, to playlistID: UUID) { add([song], to: playlistID) }
  func add(_ songs: [Song], to playlistID: UUID) {
    guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
    var seen = Set(playlists[index].songs.map(\.id))
    let additions = songs.filter { seen.insert($0.id).inserted }
    guard !additions.isEmpty else { return }
    playlists[index].songs.append(contentsOf: additions)
    markLocalPlaylistEdited(playlistID)
    save()
    requestLocalPlaylistSync()
  }
  func renamePlaylist(_ id: UUID, title: String) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, let index = playlists.firstIndex(where: { $0.id == id }) else { return }
    playlists[index].name = title
    markLocalPlaylistEdited(id)
    save()
    requestLocalPlaylistSync()
  }
  func updatePlaylist(_ id: UUID, title: String, songs: [Song], appearance: PlaylistAppearance? = nil) {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, let index = playlists.firstIndex(where: { $0.id == id }) else { return }
    var seen = Set<String>()
    playlists[index].name = title
    playlists[index].songs = songs.filter { seen.insert($0.id).inserted }
    if let appearance { playlists[index].appearance = appearance }
    markLocalPlaylistEdited(id)
    save()
    requestLocalPlaylistSync()
  }
  func remove(_ songID: String, from playlistID: UUID) {
    guard let index = playlists.firstIndex(where: { $0.id == playlistID }) else { return }
    playlists[index].songs.removeAll { $0.id == songID }
    markLocalPlaylistEdited(playlistID)
    save()
    requestLocalPlaylistSync()
  }
  func deletePlaylist(_ id: UUID) {
    if signedIn, automaticallySyncLocalLibrary {
      prepareAccountSyncJournal()
      if let link = accountSyncJournal.playlistLinks[id.uuidString] {
        accountSyncJournal.pendingPlaylistDeletions[id.uuidString] = link.remoteID
      }
    }
    playlists.removeAll { $0.id == id }
    let key = LibraryPlaylistEntry.localID(id)
    musicLibrary.setCollectionFavorite(false, id: key)
    settings.pinnedPlaylists?.removeAll { $0 == key }
    settings.pinnedPlaylistActions?.removeValue(forKey: key)
    settings.libraryPinOrder?.removeAll { $0 == "playlist:" + key }
    save()
    requestLocalPlaylistSync()
  }
  var accountSyncFailedSongs: [Song] {
    guard signedIn else { return [] }
    return accountSyncJournal.pendingSongs.values.filter { $0.lastError != nil }
      .map(\.song).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }
  func retryAccountSongSynchronization() async {
    guard signedIn else { return }
    prepareAccountSyncJournal()
    for (id, change) in accountSyncJournal.pendingSongs where change.lastError != nil {
      accountSyncJournal.pendingSongs[id]?.lastAttemptAt = nil
      accountSyncJournal.pendingSongs[id]?.lastError = nil
    }
    save()
    drainAccountSongChanges()
    await accountSongDrainTask?.value
    await refreshAccountLibrary()
  }
  var accountSyncPendingSongCount: Int {
    accountSyncJournal.pendingSongs.values.filter { $0.deliveredAt == nil }.count
  }
  func synchronizeAccountChanges() async {
    await refreshAccountSnapshot()
    await accountPlaylistSyncTask?.value
    await accountSongDrainTask?.value
    await refreshAccountLibrary()
    await store.flush()
  }
  func synchronizeLocalAccountPlaylists() async {
    requestLocalPlaylistSync()
    await accountPlaylistSyncTask?.value
  }
  private func requestLocalPlaylistSync() {
    guard signedIn, automaticallySyncLocalLibrary else { return }
    accountPlaylistSyncRequested = true
    guard accountPlaylistSyncTask == nil else { return }
    let generation = accountGeneration
    accountPlaylistSyncTask = Task { [weak self] in
      guard let self else { return }
      defer {
        if generation == accountGeneration { accountPlaylistSyncTask = nil }
      }
      while accountPlaylistSyncRequested, generation == accountGeneration, !Task.isCancelled {
        accountPlaylistSyncRequested = false
        do { try await synchronizeLocalPlaylistPass(generation: generation) }
        catch is CancellationError { return }
        catch {
          if generation == accountGeneration { accountPlaylistsError = error.localizedDescription }
          return
        }
      }
    }
  }
  private func checkAccountSync(_ generation: Int) throws {
    try Task.checkCancellation()
    guard signedIn, generation == accountGeneration else { throw CancellationError() }
  }
  private func synchronizeLocalPlaylistPass(generation: Int) async throws {
    prepareAccountSyncJournal()
    let owner = accountSyncJournal.owner
    while accountPlaylistsLoading { try await Task.sleep(for: .milliseconds(100)) }
    await loadAccountPlaylists(force: true)
    try checkAccountSync(generation)
    guard accountPlaylistsError == nil else { return }
    for (key, remoteID) in accountSyncJournal.pendingPlaylistDeletions {
      if accountPlaylists.contains(where: { $0.id == remoteID }) {
        try await accountPlaylistOperations.delete(remoteID)
        try checkAccountSync(generation)
        accountPlaylists.removeAll { $0.id == remoteID }
      }
      accountSyncJournal.pendingPlaylistDeletions[key] = nil
      accountSyncJournal.pendingPlaylistEdits[key] = nil
      accountSyncJournal.playlistLinks[key] = nil
      save()
    }
    for local in playlists {
      try checkAccountSync(generation)
      let accountSongs = local.accountSyncSongs
      let key = local.id.uuidString
      var link = accountSyncJournal.playlistLinks[key]
      if link == nil, local.accountOwner == owner, let id = local.accountPlaylistID,
        let existing = accountPlaylists.first(where: { $0.id == id }) {
        let contents = try await accountPlaylistOperations.contents(id)
        try checkAccountSync(generation)
        link = AccountPlaylistMirror(remoteID: id, title: existing.title, songIDs: contents.map(\.id))
        accountSyncJournal.playlistLinks[key] = link
        save()
      }
      if link == nil {
        guard local.songs.isEmpty || !accountSongs.isEmpty else { continue }
        if let pending = accountSyncJournal.pendingPlaylistCreates[key] {
          let candidates = accountPlaylists.filter {
            $0.title == pending.title && !pending.previousIDs.contains($0.id)
          }
          var matches: [String] = []
          for candidate in candidates {
            let contents = try await accountPlaylistOperations.contents(candidate.id)
            try checkAccountSync(generation)
            if contents.map(\.id) == pending.songIDs { matches.append(candidate.id) }
          }
          guard matches.count == 1, let id = matches.first else {
            throw NetworkError.unplayable("The last playlist creation could not yet be confirmed by YouTube Music.")
          }
          link = AccountPlaylistMirror(remoteID: id, title: pending.title, songIDs: pending.songIDs)
        } else {
          let firstBatch = Array(accountSongs.prefix(100))
          accountSyncJournal.pendingPlaylistCreates[key] = AccountPlaylistCreation(
            title: local.name, songIDs: firstBatch.map(\.id), previousIDs: Set(accountPlaylists.map(\.id)))
          save()
          await store.flush()
          try checkAccountSync(generation)
          let id = try await accountPlaylistOperations.create(local.name, firstBatch)
          try checkAccountSync(generation)
          link = AccountPlaylistMirror(remoteID: PlaylistEditRequest.rawID(id), title: local.name,
            songIDs: firstBatch.map(\.id))
          accountPlaylists.append(AccountPlaylist(id: PlaylistEditRequest.rawID(id), title: local.name,
            subtitle: "", thumbnailURL: local.artworkURL))
        }
        guard let linked = link else { continue }
        accountSyncJournal.playlistLinks[key] = linked
        accountSyncJournal.pendingPlaylistCreates[key] = nil
        if local.name == linked.title, accountSongs.map(\.id) == linked.songIDs {
          accountSyncJournal.pendingPlaylistEdits[key] = nil
        } else {
          accountSyncJournal.pendingPlaylistEdits[key] = AccountPlaylistEdit(title: local.name, songIDs: accountSongs.map(\.id))
        }
        if let index = playlists.firstIndex(where: { $0.id == local.id }) {
          playlists[index].accountPlaylistID = linked.remoteID
          playlists[index].accountOwner = owner
        }
        save()
        await store.flush()
      }
      guard var linked = link else { continue }
      guard let current = playlists.first(where: { $0.id == local.id }) else {
        accountPlaylistSyncRequested = true
        continue
      }
      let currentAccountSongs = current.accountSyncSongs
      let currentAccountIDs = currentAccountSongs.map(\.id)
      let intent = accountSyncJournal.pendingPlaylistEdits[key]
      let changedLocally = intent?.title == current.name && intent?.songIDs == currentAccountIDs
        && (current.name != linked.title || currentAccountIDs != linked.songIDs)
      if let intent, intent.title != current.name || intent.songIDs != currentAccountIDs {
        accountSyncJournal.pendingPlaylistEdits[key] = nil
        save()
      }
      if !changedLocally, Date().timeIntervalSince(linked.writtenAt) < 5 { continue }
      guard accountPlaylists.contains(where: { $0.id == linked.remoteID }) else { continue }
      var remote = try await accountPlaylistOperations.contents(linked.remoteID)
      try checkAccountSync(generation)
      var needsSaving = false
      if changedLocally {
        if current.name != linked.title {
          try await accountPlaylistOperations.rename(linked.remoteID, current.name)
          try checkAccountSync(generation)
        }
        let wanted = Set(currentAccountIDs)
        for song in remote where !wanted.contains(song.id) {
          try await accountPlaylistOperations.remove(song, linked.remoteID)
          try checkAccountSync(generation)
        }
        let existing = Set(remote.map(\.id))
        let additions = currentAccountSongs.filter { !existing.contains($0.id) }
        for offset in stride(from: 0, to: additions.count, by: 100) {
          try await accountPlaylistOperations.add(Array(additions[offset..<min(offset + 100, additions.count)]), linked.remoteID)
          try checkAccountSync(generation)
          try await Task.sleep(for: .milliseconds(150))
        }
        remote = try await accountPlaylistOperations.contents(linked.remoteID)
        try checkAccountSync(generation)
        let byID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = currentAccountSongs.compactMap { byID[$0.id] }
        if ordered.count != currentAccountSongs.count || Set(remote.map(\.id)) != wanted {
          accountPlaylistSyncRequested = false
          continue
        }
        if remote.map(\.id) != ordered.map(\.id) {
          try await accountPlaylistOperations.reorder(ordered, linked.remoteID)
          try checkAccountSync(generation)
        }
        linked.title = current.name
        linked.songIDs = currentAccountIDs
        linked.writtenAt = .now
        needsSaving = true
        accountSyncJournal.playlistLinks[key] = linked
        if let latest = playlists.first(where: { $0.id == local.id }),
          latest.name == current.name, latest.songs.map(\.id) == current.songs.map(\.id) {
          accountSyncJournal.pendingPlaylistEdits[key] = nil
        }
        if let index = accountPlaylists.firstIndex(where: { $0.id == linked.remoteID }) {
          accountPlaylists[index].title = current.name
        }
      } else if let index = playlists.firstIndex(where: { $0.id == local.id }),
        playlists[index].name == current.name, playlists[index].songs.map(\.id) == current.songs.map(\.id) {
        let title = accountPlaylists.first { $0.id == linked.remoteID }?.title ?? current.name
        if playlists[index].name != title { playlists[index].name = title; needsSaving = true }
        let merged = current.replacingAccountSongs(with: remote)
        if playlists[index].songs != merged { playlists[index].songs = merged; needsSaving = true }
        linked.title = title
        linked.songIDs = remote.map(\.id)
        if accountSyncJournal.playlistLinks[key] != linked {
          accountSyncJournal.playlistLinks[key] = linked
          needsSaving = true
        }
        if accountSyncJournal.pendingPlaylistEdits[key] != nil {
          accountSyncJournal.pendingPlaylistEdits[key] = nil
          needsSaving = true
        }
      }
      if needsSaving { save() }
    }
  }
  var lyricsConfigurationKey: String {
    let sources = LyricsSource.ordered(settings.lyricsSourceOrder, enabled: settings.lyricsSources)
    return String(settings.syncedLyrics) + ":" + sources.map(\.rawValue).joined(separator: ",")
      + ":" + String(settings.prioritizeSyllableLyrics ?? false)
  }

  func lyricsBelong(to song: Song?) -> Bool {
    guard let song else { return false }
    return lyricsTrack?.recording == song.lyricsRecordingKey
  }

  #if DEBUG
    private func tabletLyricsForAudit(for song: Song, profile: String) -> [LyricLine] {
      if profile == "duet-words" {
        return [
          LyricLine(time: 1, text: "Through the window", words: [
            .init(start: 1, end: 1.65, text: "Through"),
            .init(start: 1.65, end: 2, text: "the"),
            .init(start: 2, end: 3, text: "window"),
          ], background: .init(time: 2.7, text: "(Stay)", words: [
            .init(start: 2.7, end: 6.4, text: "(Stay)"),
          ])),
          LyricLine(time: 4, text: "Keep the rhythm", words: [
            .init(start: 4, end: 4.65, text: "Keep"),
            .init(start: 4.65, end: 4.9, text: "the"),
            .init(start: 4.9, end: 7.8, text: "rhythm"),
          ]),
          LyricLine(time: 8.5, text: "Into the morning", words: [
            .init(start: 8.5, end: 9.2, text: "Into"),
            .init(start: 9.2, end: 9.6, text: "the"),
            .init(start: 9.6, end: 12, text: "morning"),
          ]),
        ]
      }
      if profile == "held-words" {
        return (0..<11).map { index in
          let start = 1 + Double(index) * 3
          let word = LyricWord(start: start, end: start + 1.65, text: "Hello", syllables: [
            .init(start: start, end: start + 0.21, startCharacter: 0, endCharacter: 3),
            .init(start: start + 0.21, end: start + 1.65, startCharacter: 3, endCharacter: 5),
          ])
          return LyricLine(time: start, text: "Hello again", words: [
            word,
            .init(start: start + 1.90, end: start + 2.26, text: "again"),
          ])
        }
      }
      let wordTimed = profile.hasSuffix("words")
      let rapid = profile.hasPrefix("rapid-")
      let dense = profile.hasPrefix("dense-")
      let intro = profile.hasPrefix("intro-")
      let interval = if intro { 7.0 } else if profile == "opening-words" { 4.0 }
        else if dense { 0.23 } else if rapid { 0.39 } else { 1.15 }
      let firstCue: Double = if intro {
        5
      } else {
        profile.hasPrefix("zero-") ? 0 : 1
      }
      let count = intro ? 1 : Int((song.durationSeconds - firstCue) / interval)
      return (0..<max(0, count)).map { index in
        let start = firstCue + Double(index) * interval
        let first = song.videoId == "transport-audit-two" ? "The second melody"
          : (index.isMultiple(of: 3) ? "Through the window" : "Keep the rhythm")
        let last = dense && index.isMultiple(of: 9)
          ? "as the lights change and the last train carries all the voices into the morning"
          : (index.isMultiple(of: 2) ? "as the lights change" : "into the morning")
        let text = first + " " + last
        let tokens = text.split(separator: " ")
        let step = interval * 0.9 / Double(tokens.count)
        let words = wordsForAudit(tokens, start: start, step: step, enabled: wordTimed)
        let end = start + step * Double(tokens.count)
        var line = LyricLine(time: start, text: text, words: words, sungUntil: end)
        if (rapid || dense) && index.isMultiple(of: 8) {
          let echo = "Go on"
          line.background = LyricVocal(time: start + interval * 0.7, text: echo, words: [
            .init(start: start + interval * 0.7, end: start + interval * 1.25, text: echo),
          ])
        }
        return line
      }.withInstrumentalGaps()
    }

    private func wordsForAudit(_ tokens: [Substring], start: Double, step: Double, enabled: Bool) -> [LyricWord] {
      guard enabled else { return [] }
      return tokens.enumerated().map { index, token in
        let begin = start + Double(index) * step
        let text = String(token)
        let split: Int
        switch text {
        case "window": split = 3
        case "morning": split = 4
        default: split = 0
        }
        let syllables: [LyricSyllable] = split == 0 ? [] : [
          .init(start: begin, end: begin + step * 0.63, startCharacter: 0, endCharacter: split),
          .init(start: begin + step * 0.63, end: begin + step, startCharacter: split, endCharacter: text.utf16.count),
        ]
        return LyricWord(start: begin, end: begin + step, text: text, syllables: syllables)
      }
    }
  #endif

  func loadLyrics(for song: Song?, force: Bool = false) async {
    guard let song else {
      lyricsGeneration += 1
      lyricsTrack = nil
      playerLyrics = []
      lyricsProviderStates = [:]
      lyricsProviderRows = [:]
      currentLyricsSource = nil
      requestedLyricsSource = nil
      lyricsError = nil
      lyricsLoading = false
      return
    }
    let sources =
      settings.syncedLyrics
      ? LyricsSource.ordered(settings.lyricsSourceOrder, enabled: settings.lyricsSources) : []
    let key = LyricsRequestKey(recording: song.lyricsRecordingKey, configuration: lyricsConfigurationKey)
    if lyricsLoading && lyricsTrack == key { return }
    guard force || lyricsTrack != key else { return }
    lyricsGeneration += 1
    let generation = lyricsGeneration
    lyricsTrack = key
    lyricsProviderStates = [:]
    lyricsProviderRows = [:]
    currentLyricsSource = nil
    requestedLyricsSource = nil
    lyricsError = nil
    #if DEBUG
      let fixturePrefix = "--ui-test-tablet-lyrics="
      if let fixture = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(fixturePrefix) }) {
        playerLyrics = tabletLyricsForAudit(for: song, profile: String(fixture.dropFirst(fixturePrefix.count)))
        lyricsLoading = false
        return
      }
    #endif
    playerLyrics = []
    lyricsLoading = true
    do {
      let lines = try await LyricsRepository.shared.lyrics(
        for: song, preferSynced: settings.syncedLyrics, sources: sources,
        prioritizeSyllables: settings.prioritizeSyllableLyrics ?? false,
        onProviderResult: { [weak self] source, rows in
          await self?.recordLyricsProvider(source, rows: rows, key: key, generation: generation)
        })
      try Task.checkCancellation()
      guard lyricsTrack == key, lyricsGeneration == generation else { return }
      if currentLyricsSource == nil {
        playerLyrics = lines
        currentLyricsSource = sources.first { $0.label == lines.first?.source }
      }
      for source in sources where lyricsProviderStates[source] == .fetching {
        lyricsProviderStates[source] = .notFetched
      }
      Logger(subsystem: "app.amber.Amber", category: "Lyrics").info(
        "Selected source: \(lines.first?.source ?? "unknown", privacy: .public); lines: \(lines.count); word-timed lines: \(lines.filter { !$0.words.isEmpty }.count)"
      )
      lyricsLoading = false
      if let requested = requestedLyricsSource, lyricsProviderStates[requested] == .notFetched {
        await selectLyricsProvider(requested, for: song)
      }
    } catch {
      guard lyricsTrack == key, lyricsGeneration == generation else { return }
      lyricsLoading = false
      if Task.isCancelled { lyricsTrack = nil } else { lyricsError = error.localizedDescription }
    }
  }

  private func recordLyricsProvider(
    _ source: LyricsSource, rows: [LyricLine]?, key: LyricsRequestKey, generation: Int
  ) {
    guard lyricsTrack == key, lyricsGeneration == generation else { return }
    guard let rows else {
      lyricsProviderStates[source] = .fetching
      return
    }
    lyricsProviderRows[source] = rows
    lyricsProviderStates[source] = rows.isEmpty ? .notFound : .found
    Logger(subsystem: "app.amber.Amber", category: "Lyrics").info(
      "Provider \(source.rawValue, privacy: .public): lines \(rows.count), word-timed \(rows.filter { !$0.words.isEmpty }.count)"
    )
    if requestedLyricsSource == source {
      requestedLyricsSource = nil
      if !rows.isEmpty {
        playerLyrics = rows
        currentLyricsSource = source
        lyricsLoading = false
      }
    }
  }

  func selectLyricsProvider(_ source: LyricsSource, for song: Song?) async {
    guard let song, let key = lyricsTrack,
      key.recording == song.lyricsRecordingKey, key.configuration == lyricsConfigurationKey,
      currentLyricsSource != source, lyricsProviderStates[source] != .notFound
    else { return }
    if let rows = lyricsProviderRows[source], !rows.isEmpty {
      playerLyrics = rows
      currentLyricsSource = source
      requestedLyricsSource = nil
      return
    }
    requestedLyricsSource = source
    guard lyricsProviderStates[source] != .fetching else { return }
    let generation = lyricsGeneration
    do {
      _ = try await LyricsRepository.shared.lyrics(
        for: song, sources: [source],
        onProviderResult: { [weak self] source, rows in
          await self?.recordLyricsProvider(source, rows: rows, key: key, generation: generation)
        })
    } catch {
      guard lyricsTrack == key, lyricsGeneration == generation else { return }
      lyricsProviderStates[source] = .notFetched
      if requestedLyricsSource == source { requestedLyricsSource = nil }
    }
  }

  private var persistedState: PersistedState {
    .init(localSongs: localSongs, playlists: playlists, downloads: downloads,
      downloadCollections: downloadCollections, settings: settings,
      searchHistory: searchHistory, musicLibrary: musicLibrary, accountSyncJournal: accountSyncJournal)
  }

  func importLibraryInBackground(_ plan: LibraryImportPlan) async throws {
    while true {
      try Task.checkCancellation()
      let revision = persistenceRevision
      let snapshot = persistedState
      let store = store
      let worker = Task.detached(priority: .userInitiated) {
        try Task.checkCancellation()
        var state = snapshot
        let merged = plan.merging(library: state.musicLibrary ?? MusicLibrary(),
          playlists: state.playlists, settings: state.settings)
        state.musicLibrary = merged.library
        state.playlists = merged.playlists
        state.settings = merged.settings
        return (state, try store.prepare(state))
      }
      let (state, prepared) = try await withTaskCancellationHandler {
        try await worker.value
      } onCancel: { worker.cancel() }
      try Task.checkCancellation()
      guard revision == persistenceRevision else { continue }
      try store.commit(prepared)
      musicLibrary = state.musicLibrary ?? MusicLibrary()
      playlists = state.playlists
      settings = state.settings
      markImportedPlaylistsForSync()
      if signedIn { Task { await refreshAccountLibrary() }; requestLocalPlaylistSync() }
      return
    }
  }

  func persistLibraryImport(library: MusicLibrary, playlists: [UserPlaylist], settings: Settings) throws {
    try store.write(.init(localSongs: localSongs, playlists: playlists, downloads: downloads,
      downloadCollections: downloadCollections, settings: settings,
      searchHistory: searchHistory, musicLibrary: library, accountSyncJournal: accountSyncJournal))
    musicLibrary = library
    self.playlists = playlists
    self.settings = settings
    markImportedPlaylistsForSync()
    if signedIn { Task { await refreshAccountLibrary() }; requestLocalPlaylistSync() }
  }

  func save() {
    scrobblePreferences?.set(settings.listenBrainzEnabled, forKey: "listenbrainz_enabled")
    scrobblePreferences?.set(settings.listenBrainzToken, forKey: "listenbrainz_token")
    scrobblePreferences?.set(
      settings.listenBrainzPrimaryArtistOnly ?? false, forKey: "listenbrainz_primary_artist")
    scrobblePreferences?.set(settings.scrobblePercent, forKey: "scrobble_percent")
    scrobblePreferences?.set(settings.scrobbleMaxSeconds, forKey: "scrobble_max")
    scrobblePreferences?.set(settings.scrobbleMinDuration, forKey: "scrobble_min")
    store.save(
      .init(
        localSongs: localSongs, playlists: playlists, downloads: downloads,
        downloadCollections: downloadCollections, settings: settings,
        searchHistory: searchHistory, musicLibrary: musicLibrary, accountSyncJournal: accountSyncJournal))
  }
}

private struct AccountPendingSong: Codable, Equatable, Sendable {
  var id = UUID()
  let song: Song
  let saved: Bool
  var createdAt = Date()
  var deliveredAt: Date? = nil
  var lastAttemptAt: Date? = nil
  var lastError: String? = nil
}
private struct AccountSyncJournal: Codable, Equatable, Sendable {
  var owner: String? = nil
  var confirmedLocalSongIDs: Set<String> = []
  var pendingSongs: [String: AccountPendingSong] = [:]
  var playlistLinks: [String: AccountPlaylistMirror] = [:]
  var pendingPlaylistCreates: [String: AccountPlaylistCreation] = [:]
  var pendingPlaylistEdits: [String: AccountPlaylistEdit] = [:]
  var pendingPlaylistDeletions: [String: String] = [:]
  init(owner: String? = nil) { self.owner = owner }
  private enum CodingKeys: String, CodingKey {
    case owner, confirmedLocalSongIDs, pendingSongs, playlistLinks, pendingPlaylistCreates, pendingPlaylistEdits, pendingPlaylistDeletions
  }
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    owner = try values.decodeIfPresent(String.self, forKey: .owner)
    confirmedLocalSongIDs = try values.decodeIfPresent(Set<String>.self, forKey: .confirmedLocalSongIDs) ?? []
    pendingSongs = try values.decodeIfPresent([String: AccountPendingSong].self, forKey: .pendingSongs) ?? [:]
    playlistLinks = try values.decodeIfPresent([String: AccountPlaylistMirror].self, forKey: .playlistLinks) ?? [:]
    pendingPlaylistCreates = try values.decodeIfPresent([String: AccountPlaylistCreation].self, forKey: .pendingPlaylistCreates) ?? [:]
    pendingPlaylistEdits = (try? values.decodeIfPresent([String: AccountPlaylistEdit].self, forKey: .pendingPlaylistEdits)) ?? [:]
    pendingPlaylistDeletions = try values.decodeIfPresent([String: String].self, forKey: .pendingPlaylistDeletions) ?? [:]
  }
}
private struct AccountPlaylistEdit: Codable, Equatable, Sendable {
  let title: String
  let songIDs: [String]
}
private struct AccountPlaylistMirror: Codable, Equatable, Sendable {
  let remoteID: String
  var title: String
  var songIDs: [String]
  var writtenAt = Date()
}
private struct AccountPlaylistCreation: Codable, Equatable, Sendable {
  let title: String
  let songIDs: [String]
  let previousIDs: Set<String>
}
private struct PersistedState: Codable, Sendable {
  var localSongs: [Song] = []
  var playlists: [UserPlaylist] = []
  var downloads: [DownloadRecord] = []
  var downloadCollections: [SavedDownloadCollection]? = nil
  var settings = Settings()
  var searchHistory: [SearchHistoryItem]? = nil
  var musicLibrary: MusicLibrary? = nil
  var accountSyncJournal: AccountSyncJournal? = nil
}
private final class PersistenceStore: @unchecked Sendable {
  static let defaultURL = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("amber-state.json")
  private static let writer = DispatchQueue(label: "app.amber.Amber.persistence", qos: .utility)
  let url: URL
  private let lock = NSLock()
  private var revision: UInt64 = 0
  private var pending: PersistedState?
  private var writing = false
  init(url: URL) { self.url = url }

  final class Prepared: @unchecked Sendable {
    let temporary: URL
    init(_ temporary: URL) { self.temporary = temporary }
    deinit { try? FileManager.default.removeItem(at: temporary) }
  }

  func load() -> PersistedState {
    Self.writer.sync {
      guard let data = try? Data(contentsOf: url),
        let state = try? JSONDecoder().decode(PersistedState.self, from: data)
      else { return .init() }
      return state
    }
  }

  func save(_ state: PersistedState) {
    lock.lock()
    revision &+= 1
    pending = state
    let schedule = !writing
    writing = true
    lock.unlock()
    if schedule { Self.writer.async { self.drain() } }
  }

  func flush() async {
    await withCheckedContinuation { continuation in
      Self.writer.async { continuation.resume() }
    }
  }
  private func drain() {
    while true {
      lock.lock()
      guard let state = pending else { writing = false; lock.unlock(); return }
      pending = nil
      let version = revision
      lock.unlock()
      guard let prepared = try? prepare(state) else { continue }
      lock.lock()
      if version == revision { try? replace(prepared) }
      lock.unlock()
    }
  }

  func prepare(_ state: PersistedState) throws -> Prepared {
    try Task.checkCancellation()
    let data = try autoreleasepool { try JSONEncoder().encode(state) }
    try Task.checkCancellation()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let prepared = Prepared(url.deletingLastPathComponent()
      .appendingPathComponent(".amber-state-" + UUID().uuidString + ".tmp"))
    try data.write(to: prepared.temporary)
    try Task.checkCancellation()
    return prepared
  }

  func commit(_ prepared: Prepared) throws {
    lock.lock()
    defer { lock.unlock() }
    try replace(prepared)
    revision &+= 1
    pending = nil
  }

  private func replace(_ prepared: Prepared) throws {
    guard Darwin.rename(prepared.temporary.path, url.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  func write(_ state: PersistedState) throws { try commit(prepare(state)) }
}
