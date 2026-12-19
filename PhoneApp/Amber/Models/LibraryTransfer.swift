import Foundation

struct LibraryCatalogueTrack: Codable, Equatable, Identifiable, Sendable {
  let id: String
  var title: String
  var artist: String
  var album: String?
  var durationSeconds: Double?
  var isExplicit: Bool?
  var catalogueURL: URL?
  var isrc: String?
  var favorite: Bool?
  var artworkURL: URL?
  var inLibrary: Bool?
}

struct LibraryCataloguePlaylist: Codable, Equatable, Identifiable, Sendable {
  let id: UUID
  var name: String
  var trackIDs: [String]
  var description: String?
  var catalogueURL: URL?
}

struct LibraryCatalogueAlbum: Codable, Equatable, Identifiable, Sendable {
  let id: String
  var title: String
  var artist: String
  var trackIDs: [String]
  var catalogueURL: URL?
  var artworkURL: URL?
  var pendingRelease: Bool?
}

struct LibraryTransferPins: Codable, Sendable {
  var playlists: [String]?
  var playlistActions: [String: LibraryPinAction]?
  var order: [String]?
}

struct LibraryTransferArchive: Codable, Sendable {
  static let formatName = "bitchplay-library"
  static let maximumBytes = 32 * 1024 * 1024
  var format = formatName
  var version = 1
  var exportedAt = Date()
  var source = "bitchplay"
  var library: MusicLibrary?
  var playlists: [UserPlaylist]?
  var pins: LibraryTransferPins?
  var catalogueTracks: [LibraryCatalogueTrack]?
  var catalogueAlbums: [LibraryCatalogueAlbum]?
  var cataloguePlaylists: [LibraryCataloguePlaylist]?
  var favoritePassages: [String: FavoritePassage]? = nil
  var omittedLocalTracks: Int?

  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .secondsSince1970
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(self)
    guard data.count <= Self.maximumBytes else { throw LibraryTransferError.tooLarge }
    return data
  }

  static func decode(_ data: Data) throws -> Self {
    guard data.count <= maximumBytes else { throw LibraryTransferError.tooLarge }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      if let seconds = try? container.decode(Double.self), seconds.isFinite {
        return Date(timeIntervalSince1970: seconds)
      }
      let text = try container.decode(String.self)
      let formatter = ISO8601DateFormatter()
      if let date = formatter.date(from: text) { return date }
      formatter.formatOptions.insert(.withFractionalSeconds)
      if let date = formatter.date(from: text) { return date }
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid date")
    }
    let archive: Self
    do { archive = try decoder.decode(Self.self, from: data) }
    catch { throw LibraryTransferError.invalidFile }
    guard archive.format == formatName else { throw LibraryTransferError.invalidFile }
    guard archive.version == 1 else { throw LibraryTransferError.unsupportedVersion }
    guard ["bitchplay", "appleMusic"].contains(archive.source),
      archive.library != nil || archive.catalogueTracks != nil || archive.catalogueAlbums != nil,
      (archive.catalogueTracks?.count ?? 0) <= 100_000,
      (archive.playlists?.count ?? 0) <= 10_000 else { throw LibraryTransferError.invalidFile }
    let songs = archive.library?.songs ?? []
    let collections = archive.library?.collections ?? []
    let playlists = archive.playlists ?? []
    guard songs.count <= 100_000, collections.count <= 100_000,
      Set(songs.map(\.id)).count == songs.count,
      Set(collections.map(\.id)).count == collections.count,
      Set(playlists.map(\.id)).count == playlists.count,
      playlists.reduce(0, { $0 + $1.songs.count }) <= 200_000,
      (songs.map(\.song) + playlists.flatMap(\.songs)).allSatisfy({
        !$0.id.isEmpty && $0.id.count <= 512 && !$0.title.isEmpty
          && $0.title.count <= 2048 && $0.artist.count <= 2048
      }) else { throw LibraryTransferError.invalidFile }
    let ids = Set(songs.map(\.id))
    guard collections.allSatisfy({
      ($0.kind == .album || $0.kind == .playlist) && !$0.id.isEmpty
        && $0.songIDs.count <= 100_000 && Set($0.songIDs).count == $0.songIDs.count
        && Set($0.songIDs).isSubset(of: ids)
    }), playlists.allSatisfy({
      !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }) else { throw LibraryTransferError.invalidFile }
    let external = archive.catalogueTracks ?? []
    guard Set(external.map(\.id)).count == external.count,
      external.allSatisfy({
        !$0.id.isEmpty && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && !$0.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && $0.title.count <= 2048 && $0.artist.count <= 2048
          && ($0.durationSeconds == nil || ($0.durationSeconds!.isFinite && $0.durationSeconds! > 0))
      }) else { throw LibraryTransferError.invalidFile }
    let albums = archive.catalogueAlbums ?? []
    let externalPlaylists = archive.cataloguePlaylists ?? []
    let externalIDs = Set(external.map(\.id))
    guard albums.count <= 100_000, Set(albums.map(\.id)).count == albums.count,
      albums.allSatisfy({ !$0.id.isEmpty && !$0.title.isEmpty
        && $0.title.count <= 2048 && $0.artist.count <= 2048
        && Set($0.trackIDs).isSubset(of: externalIDs) }) else { throw LibraryTransferError.invalidFile }
    guard externalPlaylists.count <= 10_000,
      Set(externalPlaylists.map(\.id)).count == externalPlaylists.count,
      externalPlaylists.allSatisfy({ !$0.name.isEmpty && $0.name.count <= 2048
        && $0.trackIDs.count <= 100_000 && Set($0.trackIDs).isSubset(of: externalIDs) })
      else { throw LibraryTransferError.invalidFile }
    return archive
  }

  static func portableSong(_ song: Song) -> Song? {

    guard !song.id.hasPrefix("local:"), !song.isLocal || song.localFile?.hasPrefix("Downloads/") == true else { return nil }
    var copy = song
    copy.localFile = nil
    copy.localDateAddedSeconds = nil
    copy.localDateModifiedSeconds = nil
    copy.queueEntryID = nil
    copy.queueTier = nil
    copy.thumbnailURL = remoteURL(song.thumbnailURL)
    return copy
  }

  static func remoteURL(_ url: URL?) -> URL? {
    guard let url, ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
    if url.host?.hasSuffix("mzstatic.com") == true,
      let upgraded = URL(string: url.absoluteString.replacingOccurrences(
        of: #"/\d+x\d+bb(?:-\d+)?\.(?:webp|jpg|png)$"#, with: "/1200x1200bb.jpg", options: .regularExpression)) {
      return upgraded
    }
    return url
  }
}

enum LibraryTransferError: LocalizedError {
  case invalidFile, unsupportedVersion, tooLarge, alreadyRunning
  var errorDescription: String? {
    switch self {
    case .invalidFile: String(localized: "This is not a valid Amber library file.")
    case .unsupportedVersion: String(localized: "This library file needs a newer version of Amber.")
    case .tooLarge: String(localized: "The library file must be smaller than 32 MB.")
    case .alreadyRunning: String(localized: "A library import is already in progress.")
    }
  }
}

struct LibraryImportMatch: Identifiable, Codable, Sendable {
  var track: LibraryCatalogueTrack
  var song: Song?
  var requestFailed = false
  var id: String { track.id }
}

struct LibraryImportPlan: Identifiable, Sendable {
  let id = UUID()
  var archive: LibraryTransferArchive
  var matches: [LibraryImportMatch]
  var songs: [Song] {
    var seen = Set<String>()
    return ((archive.library?.songs.map(\.song) ?? [])
      + matches.filter { $0.track.inLibrary != false }.compactMap(\.song))
      .filter { seen.insert($0.id).inserted }
  }
  var unmatched: [LibraryImportMatch] { matches.filter { $0.song == nil } }

  static func prepare(_ data: Data,
    search: @escaping @Sendable (String) async throws -> [Song] = {
      try await MusicRepository.shared.search($0, filter: .songs).compactMap(\.track)
    },
    fallbackSearch: (@Sendable (String) async throws -> [Song])? = nil,
    progress: @MainActor @Sendable (Int, Int) -> Void = { _, _ in }
  ) async throws -> Self {
    var archive = try LibraryTransferArchive.decode(data)
    archive.library = archive.library?.portableSnapshot()
    archive.playlists = archive.playlists?.map { playlist in
      var copy = playlist
      copy.songs = playlist.songs.compactMap(LibraryTransferArchive.portableSong)
      copy.appearance?.artworkFile = nil
      return copy
    }
    let tracks = archive.catalogueTracks ?? []
    var matches = [LibraryImportMatch?](repeating: nil, count: tracks.count)
    await progress(0, tracks.count)
    try await withThrowingTaskGroup(of: (Int, LibraryImportMatch).self) { group in
      var next = 0
      for index in 0..<min(4, tracks.count) {
        let track = tracks[index]
        group.addTask { (index, try await resolve(track, search: search, fallbackSearch: fallbackSearch)) }
        next += 1
      }
      var done = 0
      while let (index, match) = try await group.next() {
        try Task.checkCancellation()
        matches[index] = match
        done += 1
        await progress(done, tracks.count)
        if next < tracks.count {
          let index = next, track = tracks[next]
          group.addTask { (index, try await resolve(track, search: search, fallbackSearch: fallbackSearch)) }
          next += 1
        }
      }
    }
    try Task.checkCancellation()
    await progress(tracks.count, tracks.count)
    return Self(archive: archive, matches: matches.compactMap { $0 })
  }

  private static func resolve(_ track: LibraryCatalogueTrack,
    search: @Sendable (String) async throws -> [Song],
    fallbackSearch: (@Sendable (String) async throws -> [Song])?) async throws -> LibraryImportMatch {
    do {
      let candidates = try await search(track.title + " " + track.artist)
      try Task.checkCancellation()
      var song = match(track, candidates: candidates)
      if song == nil {
        let query = searchTitle(track.title) + " " + (artistParts(track.artist).first ?? track.artist)
        if query != track.title + " " + track.artist {
          song = match(track, candidates: try await search(query))
        }
      }
      if song == nil, let album = track.album, !album.isEmpty {
        song = match(track, candidates: try await search(searchTitle(track.title) + " " + track.artist + " " + album))
      }
      if song == nil, let fallbackSearch {
        var videos = try await fallbackSearch(track.title + " " + track.artist + " audio")
        let base = track.title.replacingOccurrences(of: #"\s*[\[(][^\])]*[\])]"#, with: "", options: .regularExpression)
        let version: String
        if track.title.localizedCaseInsensitiveContains("Restrained Remix") { version = "Restrained Remix" }
        else if track.title.localizedCaseInsensitiveContains("Hardwell Edit") { version = "Hardwell Edit" }
        else if track.title.localizedCaseInsensitiveContains("extended") || (base == searchTitle(track.title) && (track.durationSeconds ?? 0) > 210) { version = "extended" }
        else { version = "" }
        if !version.isEmpty {
          videos += try await fallbackSearch(base + " " + (artistParts(track.artist).first ?? track.artist) + " " + version + " audio")
        }
        let candidates = videos.compactMap { video -> Song? in
          var copy = video
          copy.artist = copy.artist.replacingOccurrences(of: #"(?:\s*-\s*Topic|VEVO|Official|Channel)$"#, with: "", options: [.regularExpression, .caseInsensitive])
          let primary = (artistParts(track.artist).first ?? track.artist)
            .replacingOccurrences(of: #"^(?:the|dj)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
          let pattern = #"^(?:(?:the|dj)\s+)?"# + NSRegularExpression.escapedPattern(for: primary)
            + #"(?:\s*(?:&|,|feat\.?|ft\.?)\s*.+?)?\s*[\p{Pd}:]\s+"#
          let stripped = copy.title.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
          if stripped != copy.title { copy.title = stripped; copy.artist = track.artist }
          else {
            let suffix = #"\s+by\s+"# + NSRegularExpression.escapedPattern(for: primary) + "$"
            let byArtist = copy.title.replacingOccurrences(of: suffix, with: "", options: [.regularExpression, .caseInsensitive])
            if byArtist != copy.title {
              copy.title = byArtist.replacingOccurrences(of: #"^\[(?:Dubstep|Hardcore|Hardstyle|Trap|Electronic)\]\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
              copy.artist = track.artist
            } else if !sameArtists(track.artist, copy.artist) { return nil }
          }
          copy.title = copy.title.replacingOccurrences(of: #"\s*[\[(](?:official\s*)?(?:audio|music video|video|clip|lyric video|lyrics|paroles|letra|visualizer|out now|HD|HQ)[^\])]*[\])]"#,
            with: "", options: [.regularExpression, .caseInsensitive])
          copy.videoThumbnail = false
          return copy
        }
        song = match(track, candidates: candidates, durationTolerance: 6)
      }
      if var resolved = song {
        resolved.title = track.title
        resolved.artist = track.artist
        resolved.albumName = track.album ?? resolved.albumName
        if let cover = LibraryTransferArchive.remoteURL(track.artworkURL) {
          resolved.thumbnailURL = cover
          resolved.videoThumbnail = false
        }
        resolved.isExplicit = resolved.isExplicit ?? track.isExplicit
        song = resolved
      }
      return LibraryImportMatch(track: track, song: song)
    } catch is CancellationError { throw CancellationError() }
    catch {
      try Task.checkCancellation()
      return LibraryImportMatch(track: track, requestFailed: true)
    }
  }

  static func match(_ track: LibraryCatalogueTrack, candidates: [Song], durationTolerance: Double = 4) -> Song? {
    let exact = candidates.filter { song in
      guard song.isYouTube, !song.isMusicVideo,
        titleKeys(song.title).intersection(titleKeys(track.title)).isEmpty == false,
        sameArtists(track.artist, song.artist) else { return false }
      if track.isExplicit == true && song.isExplicit == false { return false }
      if track.isExplicit == true, song.title.range(of: #"[\[(](?:clean|censored|edited)(?:\s+version)?[\])]"#,
        options: [.regularExpression, .caseInsensitive]) != nil { return false }
      if let duration = track.durationSeconds {
        guard song.durationSeconds > 0, abs(song.durationSeconds - duration) <= durationTolerance else { return false }
      }
      return true
    }
    let albumMatches = exact.filter { key($0.albumName ?? "") == key(track.album ?? "") }
    let choices = albumMatches.isEmpty ? exact : albumMatches

    guard choices.count == 1 || track.durationSeconds != nil else { return nil }
    return choices.sorted { a, b in
      if a.isExplicit != b.isExplicit {
        if a.isExplicit == true { return true }
        if b.isExplicit == true { return false }
      }
      if let duration = track.durationSeconds {
        return abs(a.durationSeconds - duration) < abs(b.durationSeconds - duration)
      }
      return false
    }.first
  }

  private static func key(_ text: String) -> String {
    (text.applyingTransform(.toLatin, reverse: false) ?? text)
      .replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
      .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
      .unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(String.init).joined()
  }
  private static func searchTitle(_ title: String) -> String {
    title.replacingOccurrences(of: #"\s+\+[^\[(]+(?=\s*[\[(]feat\.)"#, with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"\s+featuring\s+.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"[\[(](?:feat\.?|ft\.?|featuring|with|performed by)\s+[^\])]+[\])]"#,
      with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"[\[(](?:from\s+(?:the\s+)?(?:HBO|GTAVI|Netflix)|radio\s+(?:cut\s+)?(?:edit|version)|original edit|new album version|cover of|remixed by|bonus)[^\])]*[\])]"#,
        with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"\bsped up remix\b"#, with: "Sped Up", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"\bpt\.?(?=\s*\d)"#, with: "Part", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"\bet\b"#, with: "", options: [.regularExpression, .caseInsensitive])
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  private static func titleKeys(_ title: String) -> Set<String> {
    var result: Set<String> = [key(searchTitle(title))]
    let withoutFeatures = searchTitle(title)
    let base = withoutFeatures.replacingOccurrences(of: #"\s*[\[(][^\])]*[\])]\s*$"#, with: "", options: .regularExpression)
    if base != withoutFeatures,
      withoutFeatures.range(of: #"\b(?:remix|live|ao vivo|slowed|sped|acoustic|instrumental|hardwell)\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
      result.insert(key(base))
    }
    if title.localizedCaseInsensitiveContains("reference"), title.hasSuffix(".001") {
      result.insert(key(searchTitle(String(title.dropLast(4)))))
    }
    if let expression = try? NSRegularExpression(pattern: #"^[^A-Za-z0-9]+\(([A-Za-z0-9 -]+)\)$"#),
      let match = expression.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
      let range = Range(match.range(at: 1), in: title) { result.insert(key(String(title[range]))) }
    return result
  }
  private static func artistParts(_ artist: String) -> [String] {
    artist.replacingOccurrences(of: #"\s+(?:&|and)\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
      .components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }
  private static func sameArtists(_ a: String, _ b: String) -> Bool {
    func artistKey(_ value: String) -> String {
      let value = value.replacingOccurrences(of: #"^(?:the|dj)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
        .replacingOccurrences(of: #"\s*-\s*Topic$"#, with: "", options: [.regularExpression, .caseInsensitive])
        .replacingOccurrences(of: #"\bcasts?\b"#, with: "", options: [.regularExpression, .caseInsensitive])
      return key(value).replacingOccurrences(of: "zh", with: "z")
    }
    let target = artistParts(a).map(artistKey), candidate = artistParts(b).map(artistKey)
    return target.first != nil && (target.first == candidate.first || Set(target).isSubset(of: Set(candidate)))
  }
}

extension AppModel {
  func exportLibrary() -> LibraryTransferArchive {
    let allSongs = musicLibrary.songs.map(\.song) + playlists.flatMap(\.songs) + localSongs
    let excluded = Set(allSongs.filter { LibraryTransferArchive.portableSong($0) == nil }.map(\.id))
    let portablePlaylists = playlists.map { playlist in
      var copy = playlist
      copy.songs = playlist.songs.compactMap(LibraryTransferArchive.portableSong)
      copy.appearance?.artworkFile = nil
      return copy
    }
    return LibraryTransferArchive(library: musicLibrary.portableSnapshot(), playlists: portablePlaylists,
      pins: LibraryTransferPins(playlists: settings.pinnedPlaylists,
        playlistActions: settings.pinnedPlaylistActions, order: settings.libraryPinOrder),
      favoritePassages: settings.favoritePassages, omittedLocalTracks: excluded.count)
  }

  func importLibrary(_ plan: LibraryImportPlan) throws {
    let merged = plan.merging(library: musicLibrary, playlists: playlists, settings: settings)
    try persistLibraryImport(library: merged.library, playlists: merged.playlists, settings: merged.settings)
  }
}

extension LibraryImportPlan {
  func merging(library currentLibrary: MusicLibrary, playlists currentPlaylists: [UserPlaylist],
    settings currentSettings: Settings) -> (library: MusicLibrary, playlists: [UserPlaylist], settings: Settings) {
    var library = currentLibrary
    if let incoming = archive.library { library.mergeLibrary(incoming) }
    for match in matches {
      guard match.track.inLibrary != false, let song = match.song else { continue }
      library.add(song)
      if match.track.favorite == true && library.favoriteOverrides?[song.id] == nil {
        library.setFavorite(true, song: song)
      }
    }
    let resolved = Dictionary(matches.compactMap { match in
      match.song.map { (match.track.id, $0) }
    }, uniquingKeysWith: { first, _ in first })
    for album in archive.catalogueAlbums ?? [] {
      library.addEntireCatalogueAlbum(album, songs: album.trackIDs.compactMap { resolved[$0] })
    }
    var mergedPlaylists = currentPlaylists
    let cataloguePlaylists = (archive.cataloguePlaylists ?? []).map { playlist in
      UserPlaylist(id: playlist.id, name: playlist.name,
        songs: playlist.trackIDs.compactMap { resolved[$0] },
        appearance: PlaylistAppearance(description: playlist.description ?? ""))
    }
    for playlist in (archive.playlists ?? []) + cataloguePlaylists {
      if let index = mergedPlaylists.firstIndex(where: { $0.id == playlist.id }) {
        var seen = Set(mergedPlaylists[index].songs.map(\.id))
        mergedPlaylists[index].songs.append(contentsOf: playlist.songs.filter { seen.insert($0.id).inserted })
      } else { mergedPlaylists.append(playlist) }
    }
    var preferences = currentSettings
    preferences.favoritePassages = (preferences.favoritePassages ?? [:]).merging(
      (archive.favoritePassages ?? [:]).filter { $0.value.isValid },
      uniquingKeysWith: { _, incoming in incoming })
    if let pins = archive.pins {
      var seen = Set(preferences.pinnedPlaylists ?? [])
      preferences.pinnedPlaylists = (preferences.pinnedPlaylists ?? [])
        + (pins.playlists ?? []).filter { seen.insert($0).inserted }
      preferences.pinnedPlaylistActions = (preferences.pinnedPlaylistActions ?? [:])
        .merging(pins.playlistActions ?? [:], uniquingKeysWith: { current, _ in current })
      seen = Set(preferences.libraryPinOrder ?? [])
      preferences.libraryPinOrder = (preferences.libraryPinOrder ?? [])
        + (pins.order ?? []).filter { seen.insert($0).inserted }
    }
    return (library, mergedPlaylists, preferences)
  }
}
