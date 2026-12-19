import Foundation

enum QueueTier: String, Codable, Sendable { case user, context, autoplay }

struct Song: Identifiable, Codable, Hashable, Sendable {
  var id: String { videoId }
  let videoId: String
  var title: String
  var artist: String
  var thumbnailURL: URL?
  var durationText: String?
  var albumName: String?
  var albumBrowseId: String?
  var artistBrowseId: String?
  var localFile: String?
  var videoThumbnail: Bool? = nil
  var isExplicit: Bool? = nil
  var queueEntryID: UUID? = nil
  var queueTier: QueueTier? = nil
  var localDateAddedSeconds: Double? = nil
  var localDateModifiedSeconds: Double? = nil
  var musicVideoType: String? = nil
  var allowsOriginalVideoPlayback: Bool? = nil
  var playlistEntryID: String? = nil
  var isLocal: Bool { localFile != nil }
  var isAddon: Bool { videoId.hasPrefix("src:") }
  var isYouTube: Bool { !isLocal && !isAddon }
  var isAccountSyncEligible: Bool {
    !isAddon && !videoId.hasPrefix("local:")
      && (localFile == nil || localFile?.hasPrefix("Downloads/") == true)
  }
  var isOfficialAudio: Bool { musicVideoType == "MUSIC_VIDEO_TYPE_ATV" }
  var isMusicVideo: Bool {
    if isOfficialAudio { return false }
    return musicVideoType == "MUSIC_VIDEO_TYPE_OMV" || videoThumbnail == true
  }
  var artworkRecordingKey: String {
    [videoId, title, artist, albumName ?? ""].map {
      "\($0.utf8.count):" + $0
    }.joined()
  }
  var lyricsRecordingKey: String {
    let duration = durationText ?? ""
    return artworkRecordingKey + "\(duration.utf8.count):" + duration
  }
  var durationSeconds: Double {
    let parts = durationText?.split(separator: ":").compactMap { Double($0) } ?? []
    return parts.reduce(0) { $0 * 60 + $1 }
  }
}

enum AudioEditionPolicy {
  static func needsAudioReplacement(_ song: Song) -> Bool {
    song.isMusicVideo || song.albumName?.localizedCaseInsensitiveContains("video album") == true
  }

  static func preferred(_ target: Song, among candidates: [Song]) -> Song? {
    let video = needsAudioReplacement(target)
    let title = target.title.replacingOccurrences(
      of: #"\s*[\[(](?:official\s*)?(?:music video|video|clip|audio|lyric video|lyrics)[^\])]*[\])]"#,
      with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespacesAndNewlines)
    let artist = target.artist.replacingOccurrences(of: #"(?:\s*-\s*Topic|VEVO)$"#,
      with: "", options: [.regularExpression, .caseInsensitive])
    let album = target.albumName?.replacingOccurrences(of: #"\s*[\[(]Video Album[\])]"#,
      with: "", options: [.regularExpression, .caseInsensitive])
    let reference = LibraryCatalogueTrack(id: target.id, title: title, artist: artist,
      album: album, durationSeconds: !video && target.durationSeconds > 0 ? target.durationSeconds : nil,
      isExplicit: target.isExplicit)
    let matches = candidates.filter { candidate in
      candidate.isYouTube && !candidate.isMusicVideo
        && (candidate.isOfficialAudio || candidate.albumBrowseId?.hasPrefix("MPRE") == true)
        && LibraryImportPlan.match(reference, candidates: [candidate], durationTolerance: 3) != nil
    }
    guard var result = matches.sorted(by: { first, second in
      if (first.isExplicit == true) != (second.isExplicit == true) { return first.isExplicit == true }
      let firstAlbum = first.albumName?.localizedCaseInsensitiveCompare(album ?? "") == .orderedSame
      let secondAlbum = second.albumName?.localizedCaseInsensitiveCompare(album ?? "") == .orderedSame
      if firstAlbum != secondAlbum { return firstAlbum }
      if first.isOfficialAudio != second.isOfficialAudio { return first.isOfficialAudio }
      if (first.id == target.id) != (second.id == target.id) { return first.id == target.id }
      return false
    }).first else { return nil }
    if let cover = target.thumbnailURL, cover.host?.hasSuffix(".mzstatic.com") == true { result.thumbnailURL = cover }
    return result
  }
}

enum BrowseKind: String, Codable, Sendable { case album, artist, playlist, other }

struct YouTubeAccount: Equatable, Sendable {
  let name: String
  let email: String
  let thumbnailURL: URL?
}

enum ExplicitEditionPolicy {

  static func preferred(_ target: Song, among candidates: [Song]) -> Song {
    guard target.isExplicit != true, target.isYouTube, target.videoThumbnail != true else {
      return target
    }
    return candidates.first { candidate in
      guard candidate.isExplicit == true, candidate.isYouTube, candidate.videoThumbnail != true,
        key(candidate.title) == key(target.title), key(candidate.artist) == key(target.artist),
        !key(target.artist).isEmpty
      else { return false }
      if candidate.videoId == target.videoId { return true }
      guard target.durationSeconds > 0, candidate.durationSeconds > 0,
        abs(target.durationSeconds - candidate.durationSeconds) <= 3
      else { return false }
      if let album = target.albumName, !album.isEmpty,
        let other = candidate.albumName, !other.isEmpty, key(album) != key(other)
      {
        return false
      }
      return true
    } ?? target
  }

  static func order(_ input: [SearchResult]) -> [SearchResult] {
    var output = input
    for index in output.indices {
      guard let target = output[index].track, target.isExplicit != true else { continue }
      let preferred = preferred(target, among: output.dropFirst(index + 1).compactMap(\.track))
      guard preferred.videoId != target.videoId,
        let replacement = output.indices.dropFirst(index + 1).first(where: {
          output[$0].track?.videoId == preferred.videoId
        })
      else { continue }

      output[index] = replacingTrack(in: output[index], with: preferred)
      output[replacement] = replacingTrack(in: output[replacement], with: target)
    }
    return output
  }
  private static func replacingTrack(in row: SearchResult, with song: Song) -> SearchResult {
    switch row {
    case .song: return .song(song)
    case .topSong: return .topSong(song)
    case .browse: return row
    }
  }
  private static func key(_ text: String) -> String {
    let edition = text.replacingOccurrences(
      of: #"\s*[\[(](?:clean|explicit|edited|censored|uncensored)(?:\s+version)?[\])]\s*$"#,
      with: "", options: [.regularExpression, .caseInsensitive])
    return edition.folding(
      options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")
    )
    .unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(String.init).joined()
  }
}

struct BrowseItem: Identifiable, Codable, Hashable, Sendable {
  var id: String { browseId }
  let browseId: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var kind: BrowseKind
}

struct ShelfItem: Identifiable, Codable, Hashable, Sendable {
  let id: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var videoId: String?
  var browseId: String?
  var isExplicit: Bool? = nil
}

struct HomeShelf: Identifiable, Codable, Hashable, Sendable {
  var id: String { title + items.map(\.id).joined() }
  var title: String
  var subtitle: String = ""
  var items: [ShelfItem]
  var moreEndpoint: BrowseEndpoint? = nil
}

struct HomeFeedPage: Sendable {
  var shelves: [HomeShelf]
  var continuation: String?
}

struct BrowseEndpoint: Codable, Hashable, Sendable {
  var id: String
  var params: String? = nil
}

struct CatalogueShelfPage: Sendable {
  var items: [ShelfItem]
  var continuation: String? = nil
}

struct DetailPage: Sendable {
  var browseId: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var kind: BrowseKind
  var songs: [Song]
  var sections: [HomeShelf]
  var description: String?
  var continuation: String? = nil
  var playlistOwned: Bool? = nil
  var artistSongsEndpoint: BrowseEndpoint? = nil
}

enum SearchFilter: String, CaseIterable, Identifiable, Sendable {
  case all = "All"
  case songs = "Songs"
  case videos = "Videos"
  case albums = "Albums"
  case artists = "Artists"
  case playlists = "Playlists"
  var id: Self { self }
  var params: String? {
    switch self {
    case .all: nil
    case .videos: "EgWKAQIQAWoKEAkQChAFEAMQBA=="
    case .songs: "EgWKAQIIAWoKEAkQChAFEAMQBA=="
    case .albums: "EgWKAQIYAWoKEAkQChAFEAMQBA=="
    case .artists: "EgWKAQIgAWoKEAkQChAFEAMQBA=="
    case .playlists: "EgWKAQIoAWoKEAkQChAFEAMQBA=="
    }
  }
}

enum SearchResult: Identifiable, Hashable, Sendable {
  case song(Song)
  case topSong(Song)
  case browse(BrowseItem)
  var id: String {
    switch self {
    case .song(let s), .topSong(let s): "song:" + s.id
    case .browse(let b): "browse:" + b.id
    }
  }
  var track: Song? {
    switch self {
    case .song(let song), .topSong(let song): song
    case .browse: nil
    }
  }
}

struct SearchPage: Sendable, ExpressibleByArrayLiteral {
  var rows: [SearchResult]
  var continuation: String?
  init(rows: [SearchResult], continuation: String? = nil) {
    self.rows = rows
    self.continuation = continuation
  }
  init(arrayLiteral elements: SearchResult...) {
    rows = elements
    continuation = nil
  }
}

struct SearchHistoryItem: Identifiable, Codable, Hashable, Sendable {
  let id: String
  var query: String
  var song: Song?
  var browse: BrowseItem?
  var title: String { song?.title ?? browse?.title ?? query }
  var subtitle: String { song?.artist ?? browse?.subtitle ?? "" }
  var thumbnailURL: URL? { song?.thumbnailURL ?? browse?.thumbnailURL }
}

struct AccountPlaylist: Identifiable, Hashable, Sendable {
  let id: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var browseID: String { "VL" + id }
}

struct UserPlaylist: Identifiable, Codable, Hashable, Sendable {
  let id: UUID
  var name: String
  var songs: [Song]
  var addedAt: Date? = nil
  var appearance: PlaylistAppearance? = nil
  var accountPlaylistID: String? = nil
  var accountOwner: String? = nil
  var accountSyncSongs: [Song] { songs.filter(\.isAccountSyncEligible) }

  func replacingAccountSongs(with remote: [Song]) -> [Song] {
    var remaining = remote.makeIterator()
    var merged = songs.compactMap { song in
      song.isAccountSyncEligible ? remaining.next() : song
    }
    while let song = remaining.next() { merged.append(song) }
    return merged
  }

  var artworkURL: URL? {
    if let file = appearance?.artworkFile {
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalArtwork", isDirectory: true).appendingPathComponent(file)
    }
    return songs.first?.thumbnailURL
  }
}

struct PlaylistAppearance: Codable, Hashable, Sendable {
  var description: String = ""
  var artworkFile: String? = nil
  var style: Int? = nil
}

struct CollectionActionTarget: Identifiable, Sendable {
  let id: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var songs: [Song]
  var page: DetailPage? = nil
  var fromCard = true
  var browseID: String? = nil
  var kind: BrowseKind? = nil
  var onOpen: (@MainActor @Sendable () -> Void)? = nil
}

struct DownloadRecord: Identifiable, Codable, Hashable, Sendable {
  var id: String { song.videoId }
  var song: Song
  var fileName: String
  var downloadedAt: Date
  var offlineLyricsComplete: Bool? = nil
  var audioMetadataVersion: Int? = nil
  var fileURL: URL {
    FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("Downloads").appendingPathComponent(fileName)
  }
  var offlineSong: Song {
    var copy = song
    copy.localFile = "Downloads/" + fileName
    copy.localDateAddedSeconds = downloadedAt.timeIntervalSince1970
    copy.localDateModifiedSeconds = downloadedAt.timeIntervalSince1970
    return copy
  }
}
struct SavedDownloadCollection: Identifiable, Codable, Hashable, Sendable {
  var id: String
  var title: String
  var subtitle: String
  var thumbnailURL: URL?
  var isPlaylist: Bool
  var videoIDs: [String]
  var catalogueComplete: Bool? = nil

  func restoringAlbumIdentity(_ song: Song) -> Song {
    guard !isPlaylist, !id.isEmpty else { return song }
    var track = song
    track.albumBrowseId = track.albumBrowseId ?? id
    track.albumName = track.albumName ?? title
    return track
  }

  func availableSongs(in records: [DownloadRecord]) -> [Song] {
    let byID = Dictionary(
      records.map { ($0.id, $0.offlineSong) }, uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    return videoIDs.compactMap { id in seen.insert(id).inserted ? byID[id].map(restoringAlbumIdentity) : nil }
  }
}
enum DownloadStatus: Equatable, Sendable {
  case queued
  case downloading(Double)
  case complete
  case failed(String)
  case cancelled
}

struct CollectionDownloadProgress: Equatable, Sendable {
  let total: Int
  let completed: Int
  let activeIDs: [String]
  let fraction: Double
  var isActive: Bool { !activeIDs.isEmpty }
  var isComplete: Bool { total > 0 && completed == total }

  init(songIDs: [String], downloadedIDs: Set<String>, statuses: [String: DownloadStatus]) {
    var seen = Set<String>()
    var count = 0, complete = 0
    var active: [String] = []
    var progress = 0.0
    for id in songIDs where seen.insert(id).inserted {
      count += 1
      if downloadedIDs.contains(id) { complete += 1; progress += 1; continue }
      switch statuses[id] {
      case .queued: active.append(id)
      case .downloading(let value):
        active.append(id)
        progress += value.isFinite ? min(1, max(0, value)) : 0
      default: break
      }
    }
    total = count; completed = complete; activeIDs = active
    fraction = count == 0 ? 0 : progress / Double(count)
  }
}

enum ThemeChoice: String, Codable, CaseIterable { case system, dark, light }

struct AppAccentColor: Codable, Equatable, Sendable {
  let red: Double
  let green: Double
  let blue: Double
}

enum LocalMusicSort: String, Codable, CaseIterable {
  case titleAscending = "TITLE_ASC"
  case titleDescending = "TITLE_DESC"
  case dateAdded = "DATE_ADDED"
  case dateModified = "DATE_MODIFIED"
  var label: String {
    switch self {
    case .titleAscending: "Title (A–Z)"
    case .titleDescending: "Title (Z–A)"
    case .dateAdded: "Date added"
    case .dateModified: "Date modified"
    }
  }
  func ordered(_ songs: [Song]) -> [Song] {
    songs.sorted { lhs, rhs in
      let title = lhs.title.caseInsensitiveCompare(rhs.title)
      switch self {
      case .titleAscending: return title == .orderedAscending
      case .titleDescending: return title == .orderedDescending
      case .dateAdded, .dateModified:
        let a =
          (self == .dateAdded ? lhs.localDateAddedSeconds : lhs.localDateModifiedSeconds) ?? -Double
          .greatestFiniteMagnitude
        let b =
          (self == .dateAdded ? rhs.localDateAddedSeconds : rhs.localDateModifiedSeconds) ?? -Double
          .greatestFiniteMagnitude
        return a == b ? title == .orderedAscending : a > b
      }
    }
  }
}
struct FavoritePassage: Codable, Equatable, Sendable {
  var start: Double
  var end: Double
  var enabled = true
  var isValid: Bool { start.isFinite && end.isFinite && start >= 0 && end - start >= 0.25 }
  func bounds(duration: Double) -> ClosedRange<Double>? {
    guard enabled, isValid, duration.isFinite, duration > start else { return nil }
    return start...min(end, duration)
  }
}

struct Settings: Codable, Sendable {
  var favoritePassages: [String: FavoritePassage]? = nil
  var theme: ThemeChoice = .system
  var accentColor: AppAccentColor? = nil
  var autoplay = true
  var animatedCanvas = true
  var canvasOverCellular = false
  var fullBleedArtwork = true
  var lyricsSources: [String]? = nil
  var lyricsSourceOrder: [String]? = nil
  var prioritizeSyllableLyrics: Bool? = nil
  var lyricsBlur: Bool? = nil
  var lyricsOffsetMs: Int? = nil
  var syncedLyrics = true
  var hideVolumeBar = false
  var playerEffectsButton: Bool? = nil
  var reduceAnimation = false
  var reduceBlur = false
  var swipeToNext = false
  var listenBrainzEnabled = false
  var listenBrainzToken = ""

  var listenBrainzPrimaryArtistOnly: Bool? = nil
  var scrobblePercent = 0.5
  var scrobbleMaxSeconds = 180
  var scrobbleMinDuration = 30
  var stopOnTaskRemoved = false
  var showNerdStats = false
  var wifiOnlyDownloads: Bool? = nil
  var localMusicSort: LocalMusicSort? = nil
  var localMusicGrid: Bool? = nil
  var downloadedMusicSort: LocalMusicSort? = nil
  var downloadedMusicGrid: Bool? = nil
  var pinnedPlaylists: [String]? = nil
  var pinnedPlaylistActions: [String: LibraryPinAction]? = nil
  var libraryPinOrder: [String]? = nil
  var libraryRootLayout: LibraryRootLayout? = nil
  var librarySongPreferences: LibrarySongPreferences? = nil
  var libraryArtistFilter: LibrarySongFilter? = nil
  var libraryArtistAlbums: LibraryArtistAlbumPreferences? = nil
  var libraryAlbumPreferences: LibraryAlbumPreferences? = nil
  var libraryPlaylistPreferences: LibraryPlaylistPreferences? = nil

  var showsPlayerEffects: Bool { playerEffectsButton ?? true }

  mutating func resetLyricsSources() {
    lyricsSources = nil
    lyricsSourceOrder = nil
    prioritizeSyllableLyrics = nil
  }
  mutating func setLyricsOffset(_ value: Int) {
    lyricsOffsetMs = min(5000, max(-5000, value))
  }
  func adjustedLyricsPosition(_ position: Double) -> Double {
    max(0, position - Double(lyricsOffsetMs ?? 0) / 1000)
  }
  func lyricsSeekTarget(_ lineTime: Double) -> Double {
    max(0, lineTime + Double(lyricsOffsetMs ?? 0) / 1000)
  }
}

enum EffectGroup: String, CaseIterable, Identifiable {
  case vibe = "Vibe"
  case energy = "Energy"
  case tools = "Tools"
  var id: Self { self }
}
struct AudioEffectOption: Identifiable, Hashable {
  let id: String
  let label: String
  let symbol: String
  let group: EffectGroup
  static let all = [
    AudioEffectOption(id: "reverb", label: "Space", symbol: "building.2.fill", group: .vibe),
    .init(id: "echo", label: "Echo", symbol: "megaphone.fill", group: .vibe),
    .init(id: "chorus", label: "Dreamy", symbol: "cloud.fill", group: .vibe),
    .init(id: "eightd", label: "8D Audio", symbol: "cube.transparent", group: .vibe),
    .init(id: "surround", label: "Surround", symbol: "headphones", group: .vibe),
    .init(id: "underwater", label: "Underwater", symbol: "water.waves", group: .vibe),
    .init(id: "vinyl", label: "Vinyl", symbol: "record.circle", group: .vibe),
    .init(id: "lofi", label: "Lo-Fi", symbol: "cup.and.saucer.fill", group: .vibe),
    .init(id: "crystal", label: "Crystal", symbol: "diamond.fill", group: .vibe),
    .init(id: "nightcore", label: "Nightcore", symbol: "bolt.fill", group: .energy),
    .init(id: "monster", label: "Monster", symbol: "pawprint.fill", group: .energy),
    .init(id: "radio", label: "Old Radio", symbol: "radio.fill", group: .energy),
    .init(id: "bitcrusher", label: "8-Bit", symbol: "gamecontroller.fill", group: .energy),
    .init(id: "robot", label: "Robot", symbol: "cpu.fill", group: .energy),
    .init(id: "telephone", label: "Telephone", symbol: "phone.fill", group: .energy),
    .init(id: "phaser", label: "Phaser", symbol: "airplane", group: .energy),
    .init(id: "teleport", label: "Teleport", symbol: "wave.3.right", group: .energy),
    .init(id: "wahwah", label: "Wah-Wah", symbol: "music.note", group: .energy),
    .init(id: "stutter", label: "Stutter", symbol: "rectangle.split.3x1", group: .energy),
    .init(id: "scream", label: "Scream", symbol: "waveform", group: .energy),
    .init(id: "bass", label: "Bass Boost", symbol: "waveform.path.ecg", group: .tools),
    .init(id: "treble", label: "Treble Boost", symbol: "chart.line.uptrend.xyaxis", group: .tools),
    .init(
      id: "punch", label: "Punch", symbol: "figure.strengthtraining.traditional", group: .tools),
    .init(id: "karaoke", label: "Karaoke", symbol: "mic.slash.fill", group: .tools),
    .init(id: "vibrato", label: "Vibrato", symbol: "waveform.path", group: .tools),
    .init(id: "wobble", label: "Wobble", symbol: "waveform", group: .tools),
  ]
}

struct MoodGenre: Identifiable, Hashable, Sendable {
  var id: String { browseId + "|" + (params ?? "") }
  let title: String
  let browseId: String
  let params: String?
  let stripeColor: UInt32?
}
struct MoodGenreSection: Identifiable, Sendable {
  var id: String { title }
  let title: String
  let items: [MoodGenre]
}



extension URL {
  func artworkAt(_ pixels: Int) -> URL {

    if isFileURL, deletingLastPathComponent().lastPathComponent == "LocalArtwork" {
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalArtwork", isDirectory: true).appendingPathComponent(
          lastPathComponent)
    }
    if pixels > 0, scheme == "https", host?.hasSuffix(".mzstatic.com") == true,
      let hint = absoluteString.range(of: #"/\d+x\d+bb(?=[.-])"#, options: .regularExpression) {
      var resized = absoluteString
      resized.replaceSubrange(hint, with: "/\(pixels)x\(pixels)bb")
      return URL(string: resized) ?? self
    }
    guard pixels > 0, scheme == "https", let host = host?.lowercased(),
      host == "googleusercontent.com" || host.hasSuffix(".googleusercontent.com")
        || host == "ggpht.com" || host.hasSuffix(".ggpht.com"),
      let hint = absoluteString.range(of: #"w\d+-h\d+"#, options: .regularExpression)
    else { return self }
    var resized = absoluteString
    resized.replaceSubrange(hint, with: "w\(pixels)-h\(pixels)")
    return URL(string: resized) ?? self
  }
}

extension CollectionActionTarget {
  var actionKind: BrowseKind {
    if let page { return page.kind }
    if let kind { return kind }
    guard let browseID else { return .other }
    if browseID.hasPrefix("MPRE") { return .album }
    if browseID.hasPrefix("UC") { return .artist }
    if browseID.hasPrefix("VL") { return .playlist }
    return .other
  }
  var openActionTitle: String {
    switch actionKind {
    case .album: "Open album"
    case .artist: "Open artist"
    case .playlist: "Open playlist"
    case .other: "Open page"
    }
  }
  var actionShareURL: URL? {
    guard actionKind == .album || actionKind == .playlist, let id = page?.browseId ?? browseID
    else { return nil }
    return id.hasPrefix("VL")
      ? URL(string: "https://music.youtube.com/playlist?list=\(id.dropFirst(2))")
      : URL(string: "https://music.youtube.com/browse/\(id)")
  }
}

extension HomeShelf {
  func pinnedFirst(_ ids: [String]) -> HomeShelf {
    let byID = Dictionary(
      items.compactMap { item in item.browseId.map { ($0, item) } },
      uniquingKeysWith: { _, last in last })
    let pins = ids.compactMap { byID[$0] }
    guard !pins.isEmpty else { return self }
    let pinned = Set(pins)
    var copy = self
    copy.items = pins + items.filter { !pinned.contains($0) }
    return copy
  }
}

extension CollectionActionTarget {
  var pinnableID: String? { actionKind == .playlist ? (page?.browseId ?? browseID) : nil }
  var remoteActionID: String? {
    guard let id = page?.browseId ?? browseID, !id.hasPrefix("local:") else { return nil }
    return id
  }
}
