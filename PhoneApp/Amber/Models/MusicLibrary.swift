import Foundation

enum LibraryRootSection: String, CaseIterable, Identifiable, Sendable {
  case playlists, artists, albums, songs, downloads, localFiles, webdav
  var id: String { rawValue }
  var title: String {
    switch self {
    case .playlists: "Playlists"
    case .artists: "Artists"
    case .albums: "Albums"
    case .songs: "Songs"
    case .downloads: "Downloads"
    case .localFiles: "Local Files"
    case .webdav: "WebDAV"
    }
  }
  var symbol: String {
    switch self {
    case .playlists: "music.note.list"
    case .artists: "music.mic"
    case .albums: "square.stack"
    case .songs: "music.note"
    case .downloads: "arrow.down.circle"
    case .localFiles: "folder"
    case .webdav: "externaldrive.connected.to.line.below"
    }
  }
}

struct LibraryRootLayout: Codable, Equatable, Sendable {
  var order: [String] = LibraryRootSection.allCases.map(\.rawValue)
  var hidden: Set<String> = []
  var orderedSections: [LibraryRootSection] {
    var seen = Set<LibraryRootSection>()
    return (order.compactMap(LibraryRootSection.init(rawValue:)) + LibraryRootSection.allCases)
      .filter { seen.insert($0).inserted }
  }
  var visibleSections: [LibraryRootSection] {
    orderedSections.filter { !hidden.contains($0.rawValue) }
  }
}

struct LibrarySongRecord: Codable, Equatable, Identifiable, Sendable {
  var id: String { song.id }
  var song: Song
  var addedAt: Date
  var individuallyAdded: Bool
  var collectionIDs: Set<String>
}

struct LibraryCollectionRecord: Codable, Equatable, Identifiable, Sendable {
  let id: String
  var browseID: String?
  var kind: BrowseKind
  var title: String
  var artist: String
  var artworkURL: URL?
  var songIDs: [String]
  var addedAt: Date
  var releaseYear: Int? = nil
  var catalogueSongIDs: [String]? = nil
  var isEntireAlbumRequested: Bool? = nil
  var catalogueURL: URL? = nil
  var pendingRelease: Bool? = nil
  var artistName: String { InnertubeParser.artistFromSubtitle(artist) ?? artist }
}

enum LibraryAlbumTrackOrder {
  static func browseID(for collection: LibraryCollectionRecord, tracks: [Song]) -> String? {
    if let id = collection.browseID { return id }
    guard collection.kind == .album else { return nil }
    let candidates = Set(tracks.compactMap(\.albumBrowseId))
    return candidates.count == 1 ? candidates.first : nil
  }

  static func catalogueIDs(_ catalogue: [Song], saved: [Song]) -> [String] {
    let exact = Set(saved.map(\.id))
    let catalogueSet = Set(catalogue.map(\.id))
    var available = saved.filter { !catalogueSet.contains($0.id) }
    return catalogue.map { track in
      guard !exact.contains(track.id) else { return track.id }
      let matches = available.indices.filter { sameAlbumTrack(track, available[$0]) }
      guard matches.count == 1, let index = matches.first else { return track.id }
      return available.remove(at: index).id
    }
  }

  private static func sameAlbumTrack(_ track: Song, _ saved: Song) -> Bool {
    func reference(_ song: Song) -> LibraryCatalogueTrack {
      LibraryCatalogueTrack(id: song.id, title: song.title, artist: song.artist, album: song.albumName,
        durationSeconds: song.durationSeconds > 0 ? song.durationSeconds : nil, isExplicit: song.isExplicit)
    }
    if saved.isMusicVideo {
      guard let album = track.albumBrowseId, album == saved.albumBrowseId,
        saved.durationSeconds > 0, track.isOfficialAudio else { return false }
      return LibraryImportPlan.match(reference(saved), candidates: [track], durationTolerance: 3) != nil
    }
    return LibraryImportPlan.match(reference(track), candidates: [saved], durationTolerance: 3) != nil
  }

  static func sorted<T>(_ tracks: [T], by catalogue: [String], id: (T) -> String) -> [T] {
    let positions = Dictionary(catalogue.enumerated().map { ($0.element, $0.offset) },
      uniquingKeysWith: { first, _ in first })
    return tracks.enumerated().sorted { left, right in
      let a = positions[id(left.element)] ?? Int.max, b = positions[id(right.element)] ?? Int.max
      return a == b ? left.offset < right.offset : a < b
    }.map(\.element)
  }
}

enum LibraryArtistName {
  private static let groups = [
    "earth, wind & fire", "tyler, the creator", "crosby, stills & nash",
    "crosby, stills, nash & young", "emerson, lake & palmer", "blood, sweat & tears",
  ]

  static func primary(_ text: String, solo: Set<String>) -> String {
    var name = text
    if let featured = name.range(of: #"\s*[\(\[]?\s*\b(feat\.?|ft\.|featuring)\s.*$"#,
      options: [.regularExpression, .caseInsensitive]) {
      name = String(name[..<featured.lowerBound])
    }
    name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return text }
    if groups.contains(name.lowercased()) { return name }
    if let comma = name.range(of: ", ") { return String(name[..<comma.lowerBound]) }
    for separator in [" & ", " x "] {
      guard let range = name.range(of: separator) else { continue }
      let first = String(name[..<range.lowerBound])
      if solo.contains(MusicLibrary.component(first)) { return first }
    }
    return name
  }
}

struct LibraryArtistRecord: Identifiable, Equatable, Sendable {
  let id: String
  let browseID: String?
  let name: String
  let songs: [Song]
}

struct LibraryArtistAlbumPreferences: Codable, Equatable, Sendable {
  var grid = true
  var descending = false
}

enum LibraryPinAction: String, Codable, CaseIterable, Identifiable, Sendable {
  case view, play, shuffle
  var id: Self { self }
  var title: String {
    switch self { case .view: "View album"; case .play: "Play"; case .shuffle: "Shuffle" }
  }
}

struct LibraryAlbumPin: Codable, Equatable, Identifiable, Sendable {
  let id: String
  var action: LibraryPinAction = .view
}

struct PinnedLibraryAlbum: Identifiable, Equatable, Sendable {
  let pin: LibraryAlbumPin
  let collection: LibraryCollectionRecord
  var id: String { pin.id }
}

enum PinnedLibraryItem: Identifiable, Sendable {
  case album(PinnedLibraryAlbum)
  case playlist(LibraryPlaylistEntry, LibraryPinAction)

  var id: String {
    switch self { case .album(let item): item.id; case .playlist(let item, _): "playlist:" + item.id }
  }
  var title: String {
    switch self {
    case .album(let item): item.collection.title
    case .playlist(let item, _): item.isFavorites ? String(localized: "Favorite Songs") : item.title
    }
  }
  var subtitle: String {
    switch self {
    case .album(let item): item.collection.artistName
    case .playlist(let item, _):
      switch item {
      case .account(let row): row.subtitle
      case .saved(let row): row.artistName
      case .local, .favorites: String(localized: "Playlist")
      }
    }
  }
  var action: LibraryPinAction {
    switch self { case .album(let item): item.pin.action; case .playlist(_, let action): action }
  }
  func title(for action: LibraryPinAction) -> String {
    if case .playlist = self, action == .view { return "View playlist" }
    return action.title
  }
}

struct MusicLibrary: Codable, Equatable, Sendable {
  private(set) var songs: [LibrarySongRecord] = []
  private(set) var collections: [LibraryCollectionRecord] = []
  private(set) var favoriteOverrides: [String: Bool]? = nil
  private(set) var favoriteArtistIDs: Set<String>? = nil
  private(set) var favoriteArtistProfiles: [String: BrowseItem]? = nil
  private(set) var favoriteCollectionIDs: Set<String>? = nil
  private(set) var albumPins: [LibraryAlbumPin]? = nil
  private(set) var catalogueAlbumOrders: [String: [String]]? = nil

  init(songs: [LibrarySongRecord] = []) { self.songs = songs }

  init(accountSongs: [Song], favorites: [Song]) {
    var seen = Set<String>()
    songs = (accountSongs + favorites).filter { seen.insert($0.id).inserted }.map {
      LibrarySongRecord(song: $0, addedAt: .distantPast, individuallyAdded: true, collectionIDs: [])
    }
    favoriteOverrides = Dictionary(favorites.map { ($0.id, true) }, uniquingKeysWith: { first, _ in first })
  }

  mutating func setAccountAlbums(_ items: [ShelfItem]) {
    collections = items.compactMap { item in
      guard let browseID = item.browseId, browseID.hasPrefix("MPRE") else { return nil }
      return LibraryCollectionRecord(id: Self.collectionID(browseID), browseID: browseID, kind: .album,
        title: item.title, artist: item.subtitle, artworkURL: item.thumbnailURL, songIDs: [],
        addedAt: .distantPast, isEntireAlbumRequested: true)
    }
  }

  mutating func rememberAlbumOrder(_ ids: [String], for albumID: String) {
    guard !ids.isEmpty, catalogueAlbumOrders?[albumID] != ids else { return }
    if catalogueAlbumOrders == nil { catalogueAlbumOrders = [:] }
    catalogueAlbumOrders?[albumID] = ids
  }

  func pinnedAlbums(in albums: [LibraryCollectionRecord]? = nil,
    indexed: [String: LibraryCollectionRecord]? = nil) -> [PinnedLibraryAlbum] {
    let available = indexed ?? Dictionary((albums ?? self.albums).map { ($0.id, $0) },
      uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    return (albumPins ?? []).compactMap { pin in
      guard seen.insert(pin.id).inserted, let album = available[pin.id], album.kind == .album else { return nil }
      return PinnedLibraryAlbum(pin: pin, collection: album)
    }
  }
  mutating func setAlbumPinned(_ pinned: Bool, id: String) {
    if pinned {
      guard albumPins?.contains(where: { $0.id == id }) != true else { return }
      if albumPins == nil { albumPins = [] }
      albumPins?.append(LibraryAlbumPin(id: id))
    } else { albumPins?.removeAll { $0.id == id } }
  }
  mutating func setAlbumPinAction(_ action: LibraryPinAction, id: String) {
    guard let index = albumPins?.firstIndex(where: { $0.id == id }) else { return }
    albumPins?[index].action = action
  }
  private mutating func removeUnavailableAlbumPins(previousIDs: Set<String>) {
    let removed = previousIDs.subtracting(albums.map(\.id))
    albumPins?.removeAll { removed.contains($0.id) }
  }

  mutating func setCollectionFavorite(_ favorite: Bool, id: String) {
    if favoriteCollectionIDs == nil { favoriteCollectionIDs = [] }
    if favorite { favoriteCollectionIDs?.insert(id) }
    else { favoriteCollectionIDs?.remove(id) }
  }

  mutating func setArtistFavorite(_ favorite: Bool, id: String, profile: BrowseItem? = nil) {
    if favoriteArtistIDs == nil { favoriteArtistIDs = [] }
    if favorite {
      favoriteArtistIDs?.insert(id)
      if let profile, profile.kind == .artist, id == Self.collectionID(profile.browseId) {
        if favoriteArtistProfiles == nil { favoriteArtistProfiles = [:] }
        favoriteArtistProfiles?[id] = profile
      }
    } else {
      favoriteArtistIDs?.remove(id)
      favoriteArtistProfiles?.removeValue(forKey: id)
    }
  }

  mutating func refreshFavoriteArtist(_ profile: BrowseItem) {
    let id = Self.collectionID(profile.browseId)
    guard profile.kind == .artist, favoriteArtistIDs?.contains(id) == true else { return }
    if favoriteArtistProfiles == nil { favoriteArtistProfiles = [:] }
    favoriteArtistProfiles?[id] = profile
  }

  func isFavorite(_ id: String, accountLiked: Bool = false) -> Bool {
    favoriteOverrides?[id] ?? accountLiked
  }
  mutating func setFavorite(_ favorite: Bool, song: Song) {
    if favorite { add(song) }
    if favoriteOverrides == nil { favoriteOverrides = [:] }
    favoriteOverrides?[song.id] = favorite
  }

  func contains(_ songID: String) -> Bool { songs.contains { $0.id == songID } }
  func containsCollection(_ id: String) -> Bool { collections.contains { $0.id == id } }
  func containsCompleteCollection(_ id: String, catalogue: DetailPage? = nil) -> Bool {
    let saved = collections.first { $0.id == id }
    if saved?.isEntireAlbumRequested == true { return true }
    if let catalogue, Self.collectionID(catalogue.browseId) == id,
      catalogue.kind == .album, catalogue.continuation == nil, !catalogue.songs.isEmpty {
      let trackIDs = Set(catalogue.songs.map(\.id))
      let savedTracks = songs.map(\.song).filter { trackIDs.contains($0.id) || Self.albumID($0) == id }
      guard savedTracks.count >= catalogue.songs.count else { return false }
      let savedIDs = Set(savedTracks.map(\.id))
      if let order = catalogueAlbumOrders?[id], order.count == catalogue.songs.count,
        order.allSatisfy(savedIDs.contains) { return true }
      return LibraryAlbumTrackOrder.catalogueIDs(catalogue.songs, saved: savedTracks)
        .allSatisfy(savedIDs.contains)
    }
    if let expected = saved?.catalogueSongIDs {
      return !expected.isEmpty && expected.allSatisfy { contains($0) }
    }
    return saved != nil
  }
  func tracks(in collection: LibraryCollectionRecord) -> [Song] {
    let map = Dictionary(songs.map { ($0.id, $0.song) }, uniquingKeysWith: { first, _ in first })
    return collection.songIDs.compactMap { map[$0] }
  }
  mutating func add(_ song: Song, at date: Date = .now) {
    insert(song, individual: true, collection: nil, date: date)
    guard let trackIndex = songs.firstIndex(where: { $0.id == song.id }),
      let albumIndex = collections.firstIndex(where: {
        $0.kind == .album && $0.id == Self.albumID(songs[trackIndex].song)
      }) else { return }
    let albumID = collections[albumIndex].id
    songs[trackIndex].collectionIDs.insert(albumID)
    if !collections[albumIndex].songIDs.contains(song.id) {
      collections[albumIndex].songIDs.append(song.id)
      if let expected = collections[albumIndex].catalogueSongIDs {
        let positions = Dictionary(expected.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        collections[albumIndex].songIDs.sort { (positions[$0] ?? Int.max) < (positions[$1] ?? Int.max) }
      }
    }
  }
  mutating func add(_ page: DetailPage, songs input: [Song], at date: Date = .now) {
    guard page.kind == .album || page.kind == .playlist else { return }
    let id = Self.collectionID(page.browseId)
    var seen = Set<String>()
    let tracks = input.filter { seen.insert($0.id).inserted }.map { song in
      var track = song
      if page.kind == .album {
        track.albumName = track.albumName ?? page.title
        track.albumBrowseId = track.albumBrowseId ?? page.browseId
        track.thumbnailURL = track.thumbnailURL ?? page.thumbnailURL
      }
      return track
    }
    let addedAt = collections.first { $0.id == id }?.addedAt ?? date

    for index in songs.indices { songs[index].collectionIDs.remove(id) }
    for track in tracks { insert(track, individual: false, collection: id, date: date) }
    songs.removeAll { !$0.individuallyAdded && $0.collectionIDs.isEmpty }
    collections.removeAll { $0.id == id }
    collections.append(LibraryCollectionRecord(
      id: id, browseID: page.browseId, kind: page.kind, title: page.title,
      artist: page.subtitle, artworkURL: page.thumbnailURL,
      songIDs: tracks.map(\.id), addedAt: addedAt, releaseYear: page.kind == .album
        ? page.subtitle.components(separatedBy: " • ").compactMap {
          $0.count == 4 ? Int($0) : nil
        }.first(where: { (1900...2100).contains($0) }) : nil,
      catalogueSongIDs: page.kind == .album ? tracks.map(\.id) : nil))
  }
  mutating func removeSong(_ id: String) {
    let previousIDs = Set(albums.map(\.id))
    songs.removeAll { $0.id == id }
    favoriteOverrides?.removeValue(forKey: id)
    for index in collections.indices {
      if collections[index].songIDs.contains(id) { collections[index].isEntireAlbumRequested = nil }
      if collections[index].kind == .album && collections[index].catalogueSongIDs == nil {
        collections[index].catalogueSongIDs = collections[index].songIDs
      }
      collections[index].songIDs.removeAll { $0 == id }
    }
    collections.removeAll { $0.songIDs.isEmpty && $0.isEntireAlbumRequested != true }
    removeUnavailableAlbumPins(previousIDs: previousIDs)
  }
  mutating func removeCollection(_ id: String) {
    let previousIDs = Set(albums.map(\.id))
    favoriteCollectionIDs?.remove(id)
    let explicit = collections.contains { $0.id == id }
    collections.removeAll { $0.id == id }
    if explicit {
      for index in songs.indices { songs[index].collectionIDs.remove(id) }
      songs.removeAll { !$0.individuallyAdded && $0.collectionIDs.isEmpty }
    } else {
      let ids = songs.filter { Self.albumID($0.song) == id }.map(\.id)
      for id in ids { removeSong(id) }
    }
    removeUnavailableAlbumPins(previousIDs: previousIDs)
  }
  mutating func removeAlbum(_ collection: LibraryCollectionRecord) {
    let previousIDs = Set(albums.map(\.id))
    let ids = Set(collection.songIDs + songs.filter { Self.albumID($0.song) == collection.id }.map(\.id))
    for id in ids { removeSong(id) }
    collections.removeAll { $0.id == collection.id }
    favoriteCollectionIDs?.remove(collection.id)
    removeUnavailableAlbumPins(previousIDs: previousIDs)
  }
  private mutating func insert(_ song: Song, individual: Bool, collection: String?, date: Date) {
    if let index = songs.firstIndex(where: { $0.id == song.id }) {
      var merged = song
      let previous = songs[index].song
      merged.albumName = merged.albumName ?? previous.albumName
      merged.albumBrowseId = merged.albumBrowseId ?? previous.albumBrowseId
      merged.artistBrowseId = merged.artistBrowseId ?? previous.artistBrowseId
      merged.thumbnailURL = merged.thumbnailURL ?? previous.thumbnailURL
      merged.durationText = merged.durationText ?? previous.durationText
      merged.isExplicit = merged.isExplicit ?? previous.isExplicit
      merged.videoThumbnail = merged.videoThumbnail ?? previous.videoThumbnail
      merged.localFile = merged.localFile ?? previous.localFile
      songs[index].song = merged
      songs[index].individuallyAdded = songs[index].individuallyAdded || individual
      if let collection { songs[index].collectionIDs.insert(collection) }
    } else {
      songs.append(LibrarySongRecord(song: song, addedAt: date, individuallyAdded: individual,
        collectionIDs: collection.map { [$0] } ?? []))
    }
  }
  var albums: [LibraryCollectionRecord] {
    var result = collections.filter { $0.kind == .album }
    let explicitIDs = Set(result.map(\.id))
    let wholeAlbumTracks = Set(result.filter { $0.isEntireAlbumRequested == true }.flatMap(\.songIDs))
    let groups = Dictionary(grouping: songs.filter { !wholeAlbumTracks.contains($0.id) }) { Self.albumID($0.song) }
    for (id, tracks) in groups where !explicitIDs.contains(id) {
      guard let first = tracks.first else { continue }
      result.append(LibraryCollectionRecord(
        id: id, browseID: first.song.albumBrowseId, kind: .album,
        title: first.song.albumName ?? first.song.title, artist: first.song.artist,
        artworkURL: first.song.thumbnailURL, songIDs: tracks.map(\.id),
        addedAt: tracks.map(\.addedAt).max() ?? first.addedAt))
    }
    return result.map { album in
      var ordered = album
      if let ids = catalogueAlbumOrders?[album.id] ?? album.catalogueSongIDs {
        ordered.catalogueSongIDs = ids
        ordered.songIDs = LibraryAlbumTrackOrder.sorted(album.songIDs, by: ids, id: { $0 })
      }
      return ordered
    }.sorted { $0.addedAt > $1.addedAt }
  }
  var recentCollections: [LibraryCollectionRecord] {
    (albums + collections.filter { $0.kind == .playlist }).sorted { $0.addedAt > $1.addedAt }
  }
  var artists: [LibraryArtistRecord] {
    var albumOwners: [String: String] = [:]
    for album in collections where album.kind == .album && !album.artist.isEmpty {
      for id in album.songIDs { albumOwners[id] = album.artistName }
    }
    let solo = Set(songs.map { Self.component(LibraryArtistName.primary($0.song.artist, solo: [])) })
    let owner = { (record: LibrarySongRecord) in
      LibraryArtistName.primary(albumOwners[record.song.id] ?? record.song.artist, solo: solo)
    }
    let groups = Dictionary(grouping: songs) { Self.component(owner($0)) }
    var result: [LibraryArtistRecord] = groups.compactMap { key, records in
      let ordered = records.sorted { $0.addedAt == $1.addedAt ? $0.id < $1.id : $0.addedAt < $1.addedAt }
      guard let first = ordered.first else { return nil }
      let browseID = ordered.lazy.filter {
        Self.component(LibraryArtistName.primary($0.song.artist, solo: solo)) == key
      }.compactMap(\.song.artistBrowseId).first { !$0.isEmpty }
      return LibraryArtistRecord(id: browseID.map { "browse:" + $0 } ?? "name:" + key, browseID: browseID,
        name: owner(first), songs: records.sorted { $0.id < $1.id }.map(\.song))
    }
    let represented = Set(result.map(\.id))
    for (id, profile) in favoriteArtistProfiles ?? [:]
      where !represented.contains(id) && favoriteArtistIDs?.contains(id) == true
        && profile.kind == .artist && id == Self.collectionID(profile.browseId) {
      result.append(LibraryArtistRecord(id: id, browseID: profile.browseId, name: profile.title, songs: []))
    }
    return result.sorted {
      let comparison = LibraryCollation.key($0.name).localizedStandardCompare(LibraryCollation.key($1.name))
      return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
    }
  }
  func includingLocalMusic(_ input: [Song]) -> MusicLibrary {
    var result = self
    var ids = Set(songs.map(\.id))
    for song in input where ids.insert(song.id).inserted {
      result.songs.append(LibrarySongRecord(song: song,
        addedAt: Date(timeIntervalSince1970: song.localDateAddedSeconds ?? 0),
        individuallyAdded: true, collectionIDs: []))
    }
    return result
  }
  func hasSameProjectionContent(as other: MusicLibrary) -> Bool {
    songs == other.songs && collections == other.collections
      && favoriteArtistIDs == other.favoriteArtistIDs
      && favoriteArtistProfiles == other.favoriteArtistProfiles
      && catalogueAlbumOrders == other.catalogueAlbumOrders
  }
  fileprivate func retainingProjectedSongs(_ records: [LibrarySongRecord]) -> MusicLibrary {
    var result = self
    result.songs = records
    return result
  }
  func portableSnapshot() -> MusicLibrary {
    var copy = self
    copy.songs = songs.compactMap { record in
      guard let song = LibraryTransferArchive.portableSong(record.song) else { return nil }
      var value = record
      value.song = song
      return value
    }
    let available = Set(copy.songs.map(\.id))
    copy.collections = collections.compactMap { collection in
      var value = collection
      value.songIDs = collection.songIDs.filter { available.contains($0) }
      guard !value.songIDs.isEmpty || value.isEntireAlbumRequested == true else { return nil }
      value.artworkURL = LibraryTransferArchive.remoteURL(collection.artworkURL)
      value.catalogueURL = LibraryTransferArchive.remoteURL(collection.catalogueURL)
      return value
    }
    let collections = Set(copy.collections.map(\.id))
    for index in copy.songs.indices { copy.songs[index].collectionIDs.formIntersection(collections) }
    copy.favoriteOverrides = favoriteOverrides?.filter { available.contains($0.key) }
    copy.favoriteArtistProfiles = favoriteArtistProfiles?.mapValues { profile in
      var value = profile
      value.thumbnailURL = LibraryTransferArchive.remoteURL(profile.thumbnailURL)
      return value
    }
    let albums = Set(copy.albums.map(\.id))
    copy.albumPins = albumPins?.filter { albums.contains($0.id) }
    return copy
  }

  mutating func mergeLibrary(_ incoming: MusicLibrary) {
    if let incomingOrder = incoming.catalogueAlbumOrders {
      catalogueAlbumOrders = (catalogueAlbumOrders ?? [:]).merging(incomingOrder) { current, _ in current }
    }
    var songIndices = Dictionary(songs.enumerated().map { ($0.element.id, $0.offset) },
      uniquingKeysWith: { first, _ in first })
    for record in incoming.songs {
      if let index = songIndices[record.id] {
        songs[index].individuallyAdded = songs[index].individuallyAdded || record.individuallyAdded
        songs[index].collectionIDs.formUnion(record.collectionIDs)
        songs[index].song.thumbnailURL = songs[index].song.thumbnailURL ?? record.song.thumbnailURL
        songs[index].song.albumName = songs[index].song.albumName ?? record.song.albumName
        songs[index].song.albumBrowseId = songs[index].song.albumBrowseId ?? record.song.albumBrowseId
        songs[index].song.artistBrowseId = songs[index].song.artistBrowseId ?? record.song.artistBrowseId
        songs[index].song.durationText = songs[index].song.durationText ?? record.song.durationText
        songs[index].song.isExplicit = songs[index].song.isExplicit ?? record.song.isExplicit
      } else {
        songIndices[record.id] = songs.count
        songs.append(record)
      }
    }
    var collectionIndices = Dictionary(collections.enumerated().map { ($0.element.id, $0.offset) },
      uniquingKeysWith: { first, _ in first })
    for collection in incoming.collections {
      if let index = collectionIndices[collection.id] {
        var seen = Set(collections[index].songIDs)
        collections[index].songIDs.append(contentsOf: collection.songIDs.filter { seen.insert($0).inserted })
        if let expected = collection.catalogueSongIDs {
          seen = Set(collections[index].catalogueSongIDs ?? [])
          collections[index].catalogueSongIDs = (collections[index].catalogueSongIDs ?? [])
            + expected.filter { seen.insert($0).inserted }
        }
        collections[index].artworkURL = collections[index].artworkURL ?? collection.artworkURL
        collections[index].releaseYear = collections[index].releaseYear ?? collection.releaseYear
        if collection.isEntireAlbumRequested == true { collections[index].isEntireAlbumRequested = true }
        collections[index].catalogueURL = collections[index].catalogueURL ?? collection.catalogueURL
        collections[index].pendingRelease = collections[index].pendingRelease ?? collection.pendingRelease
      } else {
        collectionIndices[collection.id] = collections.count
        collections.append(collection)
      }
    }
    favoriteOverrides = (favoriteOverrides ?? [:]).merging(incoming.favoriteOverrides ?? [:],
      uniquingKeysWith: { current, _ in current })
    favoriteArtistIDs = (favoriteArtistIDs ?? []).union(incoming.favoriteArtistIDs ?? [])
    favoriteArtistProfiles = (favoriteArtistProfiles ?? [:]).merging(incoming.favoriteArtistProfiles ?? [:],
      uniquingKeysWith: { current, _ in current })
    favoriteCollectionIDs = (favoriteCollectionIDs ?? []).union(incoming.favoriteCollectionIDs ?? [])
    var pinned = Set((albumPins ?? []).map(\.id))
    albumPins = (albumPins ?? []) + (incoming.albumPins ?? []).filter { pinned.insert($0.id).inserted }
  }
  mutating func addEntireCatalogueAlbum(_ album: LibraryCatalogueAlbum, songs tracks: [Song]) {
    let id = "external-album:" + album.id
    for track in tracks {
      insert(track, individual: false, collection: id, date: .now)
    }
    if let index = collections.firstIndex(where: { $0.id == id }) {
      var seen = Set(collections[index].songIDs)
      collections[index].songIDs.append(contentsOf: tracks.map(\.id).filter { seen.insert($0).inserted })
      collections[index].isEntireAlbumRequested = true
    } else {
      collections.append(LibraryCollectionRecord(id: id, kind: .album, title: album.title,
        artist: album.artist, artworkURL: LibraryTransferArchive.remoteURL(album.artworkURL),
        songIDs: tracks.map(\.id), addedAt: .now, isEntireAlbumRequested: true,
        catalogueURL: LibraryTransferArchive.remoteURL(album.catalogueURL), pendingRelease: album.pendingRelease))
    }
  }
  static func collectionID(_ browseID: String) -> String { "browse:" + browseID }
  static func albumID(_ song: Song) -> String {
    if let id = song.albumBrowseId, !id.isEmpty { return collectionID(id) }
    guard let name = song.albumName, !name.isEmpty else { return "track:" + song.id }
    return "release:" + component(song.artist) + component(name)
  }
  static func component(_ text: String) -> String {
    let value = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return "\(value.utf8.count):" + value
  }
}

struct MusicLibrarySnapshot: Sendable {
  let library: MusicLibrary
  let albums: [LibraryCollectionRecord]
  let artists: [LibraryArtistRecord]
  let recentCollections: [LibraryCollectionRecord]
  let collectionsByID: [String: LibraryCollectionRecord]
  let songsByID: [String: Song]
  init(_ library: MusicLibrary) {
    self.library = library
    albums = library.albums
    artists = library.artists
    recentCollections = (albums + library.collections.filter { $0.kind == .playlist })
      .sorted { $0.addedAt > $1.addedAt }
    collectionsByID = Dictionary(recentCollections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    songsByID = Dictionary(library.songs.map { ($0.id, $0.song) }, uniquingKeysWith: { first, _ in first })
  }
  private init(library: MusicLibrary, preserving source: MusicLibrarySnapshot) {
    self.library = library
    albums = source.albums
    artists = source.artists
    recentCollections = source.recentCollections
    collectionsByID = source.collectionsByID
    songsByID = source.songsByID
  }
  func replacingMetadata(from latest: MusicLibrary) -> MusicLibrarySnapshot {
    Self(library: latest.retainingProjectedSongs(library.songs), preserving: self)
  }
  func tracks(in collection: LibraryCollectionRecord) -> [Song] {
    collection.songIDs.compactMap { songsByID[$0] }
  }
}

extension AppModel {
  func containsMusicLibrarySong(_ id: String) -> Bool {
    musicLibrary.contains(id) || browsingLibrarySnapshot.songsByID[id] != nil
  }
  func libraryAlbumCatalogue(_ collection: LibraryCollectionRecord, tracks: [Song]) async -> DetailPage? {
    guard collection.kind == .album,
      let browseID = LibraryAlbumTrackOrder.browseID(for: collection, tracks: tracks),
      let result = try? await fetchDetail(browseID), !Task.isCancelled,
      result.browseId == browseID, result.kind == .album else { return nil }
    if result.continuation == nil, !result.songs.isEmpty {
      let order = LibraryAlbumTrackOrder.catalogueIDs(result.songs, saved: tracks)
      if musicLibrary.catalogueAlbumOrders?[collection.id] != order {
        musicLibrary.rememberAlbumOrder(order, for: collection.id)
        save()
      }
    }
    return result
  }

  func libraryTracksInAlbumOrder(_ collection: LibraryCollectionRecord, tracks: [Song]) async -> [Song] {
    guard collection.kind == .album else { return tracks }
    if musicLibrary.catalogueAlbumOrders?[collection.id] == nil {
      _ = await libraryAlbumCatalogue(collection, tracks: tracks)
    }
    guard let order = musicLibrary.catalogueAlbumOrders?[collection.id] ?? collection.catalogueSongIDs
    else { return tracks }
    return LibraryAlbumTrackOrder.sorted(tracks, by: order, id: \.id)
  }

  var browsingMusicLibrary: MusicLibrary { browsingLibrarySnapshot.library }
  var pinnedLibraryAlbums: [PinnedLibraryAlbum] {
    guard musicLibrary.albumPins?.isEmpty == false else { return [] }
    return musicLibrary.pinnedAlbums(indexed: browsingLibrarySnapshot.collectionsByID)
  }
  var pinnedLibraryItems: [PinnedLibraryItem] {
    let playlistIDs = settings.pinnedPlaylists ?? []
    guard musicLibrary.albumPins?.isEmpty == false || !playlistIDs.isEmpty else { return [] }
    var playlistPins: [PinnedLibraryItem] = []
    if !playlistIDs.isEmpty {
      let favorites = browsingMusicLibrary.songs.map(\.song).filter { isMusicLibraryFavorite($0) }
      let available = Dictionary(LibraryPlaylistEntry.merged(library: musicLibrary,
        local: playlists, account: accountPlaylists, favorites: favorites).map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first })
      var seen = Set<String>()
      playlistPins = playlistIDs.compactMap { id in
        guard seen.insert(id).inserted, let playlist = available[id] else { return nil }
        return .playlist(playlist, settings.pinnedPlaylistActions?[id] ?? .view)
      }
    }
    let items = pinnedLibraryAlbums.map(PinnedLibraryItem.album) + playlistPins
    guard let order = settings.libraryPinOrder else { return items }
    let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset) },
      uniquingKeysWith: { first, _ in first })
    return items.enumerated().sorted {
      (rank[$0.element.id] ?? order.count + $0.offset)
        < (rank[$1.element.id] ?? order.count + $1.offset)
    }.map(\.element)
  }
  var libraryPinIDs: [String] {
    var seen = Set<String>()
    return ((musicLibrary.albumPins ?? []).map(\.id)
      + (settings.pinnedPlaylists ?? []).map { "playlist:" + $0 })
      .filter { seen.insert($0).inserted }
  }
  func recordLibraryPinChange(_ id: String, pinned: Bool, previousIDs: [String]) {
    let available = Set(libraryPinIDs)
    var order = (settings.libraryPinOrder ?? previousIDs).filter { available.contains($0) && $0 != id }
    for previous in previousIDs where previous != id && available.contains(previous) && !order.contains(previous) {
      order.append(previous)
    }
    if pinned && available.contains(id) { order.append(id) }
    settings.libraryPinOrder = order
  }
  func setPinnedPlaylistAction(_ action: LibraryPinAction, id: String) {
    guard settings.pinnedPlaylists?.contains(id) == true else { return }
    if settings.pinnedPlaylistActions == nil { settings.pinnedPlaylistActions = [:] }
    settings.pinnedPlaylistActions?[id] = action
    save()
  }
  func songsForPinnedPlaylist(_ playlist: LibraryPlaylistEntry,
    continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }) async throws -> [Song] {
    switch playlist {
    case .favorites:
      return browsingMusicLibrary.songs.map(\.song).filter { isMusicLibraryFavorite($0) }
    case .local(let row):
      return playlists.first { $0.id == row.id }?.songs ?? []
    case .saved(let row):
      guard let current = musicLibrary.collections.first(where: { $0.id == row.id }) else { return [] }
      return browsingMusicLibrary.tracks(in: current)
    case .account(let row):
      guard accountPlaylists.contains(where: { $0.id == row.id }) else { return [] }
      let page = try await fetchDetail(row.browseID)
      return try await songsForCollection(page, continuation: continuation)
    }
  }
  func isLibraryAlbumPinned(_ id: String) -> Bool {
    musicLibrary.albumPins?.contains { $0.id == id } == true
  }
  @discardableResult func toggleLibraryAlbumPin(_ id: String) -> Bool {
    let pinned = isLibraryAlbumPinned(id)
    guard pinned || browsingMusicLibrary.albums.contains(where: { $0.id == id }) else { return false }
    let previousOrder = libraryPinIDs
    musicLibrary.setAlbumPinned(!pinned, id: id)
    recordLibraryPinChange(id, pinned: !pinned, previousIDs: previousOrder)
    save()
    libraryNotice = LibraryNotice(message: pinned ? "Item Unpinned" : "Item Pinned",
      symbol: pinned ? "pin.slash" : "pin.fill")
    return !pinned
  }
  func setLibraryAlbumPinAction(_ action: LibraryPinAction, id: String) {
    musicLibrary.setAlbumPinAction(action, id: id)
    save()
  }
  func toggleMusicLibraryCollectionFavorite(_ collection: LibraryCollectionRecord) {
    toggleMusicLibraryCollectionFavorite(id: collection.id)
  }
  func toggleMusicLibraryCollectionFavorite(id: String) {
    let favorite = musicLibrary.favoriteCollectionIDs?.contains(id) != true
    musicLibrary.setCollectionFavorite(favorite, id: id)
    save()
    libraryNotice = LibraryNotice(message: favorite ? "Added to Favorites" : "Removed from Favorites")
  }
  func toggleMusicLibraryArtistFavorite(_ artist: LibraryArtistRecord) {
    let favorite = musicLibrary.favoriteArtistIDs?.contains(artist.id) != true
    let profile = artist.browseID.map { id in
      libraryArtistProfiles[id] ?? musicLibrary.favoriteArtistProfiles?[artist.id]
        ?? BrowseItem(browseId: id, title: artist.name, subtitle: "", kind: .artist)
    }
    musicLibrary.setArtistFavorite(favorite, id: artist.id, profile: profile)
    save()
    libraryNotice = LibraryNotice(message: favorite ? "Added to Favorites" : "Removed from Favorites")
  }
  func toggleCatalogueArtistFavorite(_ page: DetailPage) {
    guard page.kind == .artist else { return }
    let id = MusicLibrary.collectionID(page.browseId)
    let profile = BrowseItem(browseId: page.browseId, title: page.title,
      subtitle: page.subtitle, thumbnailURL: page.thumbnailURL, kind: .artist)
    libraryArtistProfiles[page.browseId] = profile
    let favorite = musicLibrary.favoriteArtistIDs?.contains(id) != true
    musicLibrary.setArtistFavorite(favorite, id: id, profile: profile)
    save()
    libraryNotice = LibraryNotice(message: favorite ? "Added to Favorites" : "Removed from Favorites")
  }
  func loadLibraryArtistProfile(
    _ artist: LibraryArtistRecord,
    request: @Sendable (String) async throws -> DetailPage = { try await MusicRepository.shared.detail($0) }
  ) async {
    guard let id = artist.browseID, !id.isEmpty,
      libraryArtistProfiles[id] == nil, libraryArtistRequests.insert(id).inserted else { return }
    defer { libraryArtistRequests.remove(id) }
    do {
      let page = try await request(id)
      try Task.checkCancellation()
      guard page.kind == .artist, page.browseId == id else { return }
      libraryArtistProfiles[id] = BrowseItem(browseId: id, title: page.title,
        subtitle: page.subtitle, thumbnailURL: page.thumbnailURL, kind: .artist)
      if let profile = libraryArtistProfiles[id], musicLibrary.favoriteArtistIDs?.contains(artist.id) == true {
        musicLibrary.refreshFavoriteArtist(profile)
        save()
      }
    } catch {

    }
  }
  func addToMusicLibrary(_ song: Song) {
    musicLibrary.add(song)
    save()
    libraryNotice = LibraryNotice(message: "Added to Library")
    syncAccountSong(song, saved: true)
  }
  func removeFromMusicLibrary(_ song: Song) {
    musicLibrary.removeSong(song.id)
    save()
    syncAccountSong(song, saved: false)
  }
  func isMusicLibraryFavorite(_ song: Song) -> Bool {
    musicLibrary.isFavorite(song.id, accountLiked: ratings[song.id] == "LIKE"
      || (ratings[song.id] == nil && accountLibrary.favoriteOverrides?[song.id] == true))
  }
  func toggleMusicLibraryFavorite(_ song: Song) {
    let favorite = !isMusicLibraryFavorite(song)
    musicLibrary.setFavorite(favorite, song: song)
    save()
    libraryNotice = LibraryNotice(message: favorite ? "Added to Favorites" : "Removed from Favorites")
    if signedIn && song.isYouTube {
      Task { await rate(song, as: favorite ? "LIKE" : "INDIFFERENT") }
    }
  }
  func addToMusicLibrary(
    _ page: DetailPage,
    continuation: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) async throws {
    let songs = try await songsForCollection(page, continuation: continuation)
    try Task.checkCancellation()
    musicLibrary.add(page, songs: songs)
    save()
    libraryNotice = LibraryNotice(message: "Added to Library")
    if signedIn { await syncAccountRelease(page.browseId, saved: true) }
  }
  func removeFromMusicLibrary(_ collection: LibraryCollectionRecord) {
    if collection.kind == .album { musicLibrary.removeAlbum(collection) }
    else { musicLibrary.removeCollection(collection.id) }
    save()
    if signedIn, let id = collection.browseID, collection.kind != .album || collection.isEntireAlbumRequested == true
      || collection.catalogueSongIDs?.count == collection.songIDs.count {
      Task { await syncAccountRelease(id, saved: false) }
    }
  }
}

struct LibraryNotice: Identifiable, Equatable {
  let id = UUID()
  let message: String
  var symbol: String = "checkmark.circle.fill"
}

enum LibraryPlaylistEntry: Identifiable, Sendable {
  case favorites([Song]), saved(LibraryCollectionRecord), local(UserPlaylist), account(AccountPlaylist)

  static let favoritesID = "favorite-songs"
  static func localID(_ id: UUID) -> String { "local:" + id.uuidString }
  var id: String {
    switch self {
    case .favorites: Self.favoritesID
    case .saved(let row): row.browseID ?? row.id
    case .local(let row): Self.localID(row.id)
    case .account(let row): row.browseID
    }
  }
  var title: String {
    switch self {
    case .favorites: "Favorite Songs"
    case .saved(let row): row.title
    case .local(let row): row.name
    case .account(let row): row.title
    }
  }
  var artwork: URL? {
    switch self {
    case .favorites: nil
    case .saved(let row): row.artworkURL
    case .local(let row): row.artworkURL
    case .account(let row): row.thumbnailURL
    }
  }
  var favoriteID: String {
    switch self {
    case .saved(let row): row.id
    case .account(let row): MusicLibrary.collectionID(row.browseID)
    default: id
    }
  }
  var isFavorites: Bool {
    switch self {
    case .favorites: true
    case .account(let row): row.id == "LL"
    case .saved(let row): row.browseID == "VLLL"
    case .local: false
    }
  }
  var addedAt: Date? {
    switch self {
    case .saved(let row): row.addedAt
    case .local(let row): row.addedAt
    default: nil
    }
  }
  static func merged(library: MusicLibrary, local: [UserPlaylist], account: [AccountPlaylist],
    favorites: [Song]) -> [Self] {
    let linked = Set(local.compactMap(\.accountPlaylistID))
    let entries = library.collections.filter { $0.kind == .playlist }
      .sorted { $0.addedAt > $1.addedAt }.map(Self.saved)
      + local.reversed().map(Self.local)
      + account.filter { !linked.contains($0.id) }.map(Self.account)
    var seen = Set<String>()
    let rows = entries.filter { seen.insert($0.id).inserted }
    return rows.contains(where: \.isFavorites) ? rows : [.favorites(favorites)] + rows
  }
}

enum LibraryPlaylistFilter: String, Codable, CaseIterable, Identifiable {
  case all = "All Playlists", favorites = "Favorites", downloaded = "Downloads"
  var id: Self { self }
  var symbol: String {
    switch self { case .all: "music.note.list"; case .favorites: "star"; case .downloaded: "arrow.down.circle" }
  }
}
enum LibraryPlaylistSort: String, Codable, CaseIterable, Identifiable {
  case title = "Title", dateAdded = "Date Added"
  var id: Self { self }
}
struct LibraryPlaylistPreferences: Codable, Equatable, Sendable {
  var grid: Bool? = nil
  var filter: LibraryPlaylistFilter = .all
  var sort: LibraryPlaylistSort = .title
  var descending = false
  mutating func select(_ value: LibraryPlaylistSort) {
    if sort == value { descending.toggle() }
    else { sort = value; descending = value == .dateAdded }
  }
  func selectPlaylists(_ entries: [LibraryPlaylistEntry], query: String,
    favorites: Set<String>, downloadedSongIDs: Set<String>, downloadedCollectionIDs: Set<String>,
    library: MusicLibrary
  ) -> [LibraryPlaylistEntry] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return entries.enumerated().filter { _, entry in
      guard query.isEmpty || entry.title.localizedCaseInsensitiveContains(query) else { return false }
      switch filter {
      case .all: return true
      case .favorites: return entry.isFavorites || favorites.contains(entry.favoriteID)
      case .downloaded:
        if downloadedCollectionIDs.contains(entry.id) { return true }
        switch entry {
        case .favorites(let songs): return songs.contains { $0.isLocal || downloadedSongIDs.contains($0.id) }
        case .local(let row): return row.songs.contains { $0.isLocal || downloadedSongIDs.contains($0.id) }
        case .saved(let row): return library.tracks(in: row).contains { $0.isLocal || downloadedSongIDs.contains($0.id) }
        case .account: return false
        }
      }
    }.sorted { lhs, rhs in
      if lhs.element.isFavorites != rhs.element.isFavorites { return lhs.element.isFavorites }
      var comparison: ComparisonResult
      switch sort {
      case .title:
        comparison = lhs.element.title.localizedStandardCompare(rhs.element.title)
      case .dateAdded:
        if lhs.element.addedAt == nil && rhs.element.addedAt != nil { return false }
        if lhs.element.addedAt != nil && rhs.element.addedAt == nil { return true }
        if let a = lhs.element.addedAt, let b = rhs.element.addedAt, a != b {
          comparison = a < b ? .orderedAscending : .orderedDescending
        } else { return lhs.offset < rhs.offset }
      }
      if comparison == .orderedSame { return lhs.element.id < rhs.element.id }
      return comparison == (descending ? .orderedDescending : .orderedAscending)
    }.map(\.element)
  }
}

enum LibrarySongFilter: String, Codable, CaseIterable, Identifiable {
  case all = "All Songs", favorites = "Favorites", downloaded = "Downloads"
  var id: Self { self }
  var symbol: String {
    switch self { case .all: "music.note"; case .favorites: "star"; case .downloaded: "arrow.down.circle" }
  }
}
enum LibrarySongSort: String, Codable, CaseIterable, Identifiable {
  case title = "Title", dateAdded = "Date Added", artist = "Artist"
  var id: Self { self }
}
struct LibrarySongPreferences: Codable, Equatable, Sendable {
  var filter: LibrarySongFilter = .all
  var sort: LibrarySongSort = .title
  var descending = false
  mutating func select(_ value: LibrarySongSort) {
    if sort == value { descending.toggle() }
    else { sort = value; descending = value == .dateAdded }
  }
  func selectSongs(_ records: [LibrarySongRecord], query: String,
    favorites: Set<String>, downloads: Set<String>) -> [Song] {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let rows = records.filter { row in
      let matches = query.isEmpty || (row.song.title + " " + row.song.artist + " " + (row.song.albumName ?? ""))
        .localizedCaseInsensitiveContains(query)
      guard matches else { return false }
      switch filter {
      case .all: return true
      case .favorites: return favorites.contains(row.id)
      case .downloaded: return row.song.isLocal || downloads.contains(row.id)
      }
    }
    let keyed = rows.map { (row: $0, title: LibraryCollation.key($0.song.title), artist: sort == .artist ? LibraryCollation.key($0.song.artist) : "") }
    return keyed.sorted { left, right in
      let lhs = left.row, rhs = right.row
      var comparison: ComparisonResult
      switch sort {
      case .dateAdded:
        comparison = lhs.addedAt == rhs.addedAt ? .orderedSame
          : lhs.addedAt < rhs.addedAt ? .orderedAscending : .orderedDescending
      case .title:
        comparison = left.title.localizedStandardCompare(right.title)
      case .artist:
        comparison = left.artist.localizedStandardCompare(right.artist)
      }
      if comparison == .orderedSame {
        comparison = left.title.localizedStandardCompare(right.title)
      }
      if comparison == .orderedSame { return lhs.id < rhs.id }
      return comparison == (descending ? .orderedDescending : .orderedAscending)
    }.map(\.row.song)
  }
}

enum LibraryCollation {
  static func key(_ title: String) -> String {
    let normalized = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return normalized.hasPrefix("the ") ? String(normalized.dropFirst(4)) : normalized
  }
  static func letter(_ title: String) -> String {
    guard let first = key(title).first, first.isASCII, first.isLetter else { return "#" }
    return String(first).uppercased()
  }
}

enum LibraryAlbumSort: String, Codable, CaseIterable, Identifiable {
  case title = "Title", dateAdded = "Date Added", artist = "Artist", year = "Year"
  var id: Self { self }
}

struct LibraryAlbumPreferences: Codable, Equatable, Sendable {
  var grid = true
  var filter: LibrarySongFilter = .all
  var sort: LibraryAlbumSort = .artist
  var descending = false

  mutating func select(_ value: LibraryAlbumSort) {
    if sort == value { descending.toggle() }
    else { sort = value; descending = value == .dateAdded || value == .year }
  }
  func selectAlbums(_ albums: [LibraryCollectionRecord], query: String = "",
    favorites: Set<String> = [], downloads: Set<String> = []
  ) -> [LibraryCollectionRecord] {
    albums.filter { album in
      guard query.isEmpty || (album.title + " " + album.artistName).localizedCaseInsensitiveContains(query) else { return false }
      switch filter {
      case .all: return true
      case .favorites: return favorites.contains(album.id)
      case .downloaded: return album.songIDs.contains(where: downloads.contains)
      }
    }.sorted { lhs, rhs in
      var result: ComparisonResult
      switch sort {
      case .title: result = LibraryCollation.key(lhs.title).localizedStandardCompare(LibraryCollation.key(rhs.title))
      case .artist: result = LibraryCollation.key(lhs.artistName).localizedStandardCompare(LibraryCollation.key(rhs.artistName))
      case .dateAdded: result = lhs.addedAt == rhs.addedAt ? .orderedSame : lhs.addedAt < rhs.addedAt ? .orderedAscending : .orderedDescending
      case .year:
        if lhs.releaseYear == nil && rhs.releaseYear != nil { return false }
        if lhs.releaseYear != nil && rhs.releaseYear == nil { return true }
        result = lhs.releaseYear == rhs.releaseYear ? .orderedSame
          : (lhs.releaseYear ?? 0) < (rhs.releaseYear ?? 0) ? .orderedAscending : .orderedDescending
      }
      if result == .orderedSame { result = LibraryCollation.key(lhs.title).localizedStandardCompare(LibraryCollation.key(rhs.title)) }
      if result == .orderedSame { return lhs.id < rhs.id }
      return result == (descending ? .orderedDescending : .orderedAscending)
    }
  }
}

struct DownloadedMusicCollection: Identifiable {
  let id: String
  let title: String
  let subtitle: String
  let artworkURL: URL?
  let kind: BrowseKind
  let songs: [Song]
}

struct DownloadedMusicSnapshot {
  let records: [DownloadRecord]
  let saved: [SavedDownloadCollection]
  let songs: [Song]
  let originalsByID: [String: Song]
  private let offlineByID: [String: Song]
  let librarySnapshot: MusicLibrarySnapshot
  init(records: [DownloadRecord], saved: [SavedDownloadCollection]) {
    var seen = Set<String>()
    let unique = records.filter { seen.insert($0.id).inserted }
    self.records = unique
    self.saved = saved
    songs = unique.map(\.offlineSong)
    originalsByID = Dictionary(unique.map { ($0.id, $0.song) }, uniquingKeysWith: { first, _ in first })
    offlineByID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    librarySnapshot = MusicLibrarySnapshot(MusicLibrary().includingLocalMusic(songs))
  }
  var albums: [DownloadedMusicCollection] {
    let explicit = saved.filter { !$0.isPlaylist }.compactMap(collection)
    let represented = Set(explicit.map(\.id))
    return explicit + librarySnapshot.albums.filter { !represented.contains($0.browseID ?? $0.id) }.map {
      DownloadedMusicCollection(id: $0.browseID ?? $0.id, title: $0.title, subtitle: $0.artistName,
        artworkURL: $0.artworkURL, kind: .album, songs: librarySnapshot.tracks(in: $0))
    }
  }
  var playlists: [DownloadedMusicCollection] { saved.filter(\.isPlaylist).compactMap(collection) }
  var artists: [DownloadedMusicCollection] {
    librarySnapshot.artists.map { artist in
      DownloadedMusicCollection(id: artist.id, title: artist.name, subtitle: "",
        artworkURL: nil, kind: .artist, songs: artist.songs)
    }
  }
  func collection(_ saved: SavedDownloadCollection) -> DownloadedMusicCollection? {
    var seen = Set<String>()
    let tracks = saved.videoIDs.compactMap {
      seen.insert($0).inserted ? offlineByID[$0].map(saved.restoringAlbumIdentity) : nil
    }
    guard !tracks.isEmpty else { return nil }
    return DownloadedMusicCollection(id: saved.id, title: saved.title, subtitle: saved.subtitle,
      artworkURL: saved.thumbnailURL ?? tracks.first(where: { $0.thumbnailURL != nil })?.thumbnailURL,
      kind: saved.isPlaylist ? .playlist : .album, songs: tracks)
  }
}
