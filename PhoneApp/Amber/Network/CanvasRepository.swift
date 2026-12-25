import Foundation

struct CanvasArtwork: Equatable, Sendable {
  let url: URL
  var fallbackURL: URL? = nil
  var portraitURL: URL? = nil
  var title: String? = nil
  var artist: String? = nil
  var album: String? = nil
  var isAlbumArtwork = false

  func canCarry(from previous: Song?, to next: Song?) -> Bool {
    guard isAlbumArtwork, let previous, let next,
      !next.videoId.hasPrefix("local:"), let albumID = previous.albumBrowseId,
      !albumID.isEmpty, albumID == next.albumBrowseId
    else { return false }
    return true
  }

  func matches(_ song: Song) -> Bool {
    Self.recordingMatches(title: title, artist: artist, album: album, song: song)
  }

  static func recordingMatches(title: String?, artist: String?, album: String?, song: Song) -> Bool {
    let wantedTitle = AppleCanvasSource.cleaned(song.title)
    let wantedArtist = AppleCanvasSource.cleaned(song.artist)
    let titleOK =
      title == nil || wantedTitle.isEmpty
      || AppleCanvasSource.normalize(title!) == AppleCanvasSource.normalize(wantedTitle)
    let wanted = AppleCanvasSource.artists(wantedArtist)
    let credited = AppleCanvasSource.artists(artist ?? "")
    let artistOK =
      artist == nil || wantedArtist.isEmpty
      || (!wanted.isEmpty && !credited.isEmpty && wanted.allSatisfy(credited.contains))
    if let album, !album.isEmpty, let wantedAlbum = song.albumName, !wantedAlbum.isEmpty {
      return titleOK && artistOK && AppleCanvasSource.sameReleaseName(album, wantedAlbum)
    }
    return titleOK && artistOK
  }
}

actor CanvasRepository {
  static let shared = CanvasRepository()
  private let manifestURL = URL(
    string: "https://vivimusicanvas.mkmdevilmi.workers.dev/canvas.json")!
  private struct Entry: Decodable {
    let song: String
    let artist: String
    let album: String?
    let url: URL
  }
  private struct Manifest: Decodable { let items: [Entry] }
  private var entries: [Entry] = []
  private var fetchedAt = Date.distantPast

  private struct CachedCanvas {
    let result: CanvasArtwork?
    let recordingKey: String
    let reconnectionCount: Int
    let checkedAt: Date
  }
  private var cache: [String: CachedCanvas] = [:]
  private var cacheOrder: [String] = []
  private var lookupBusy = false
  private var lookupWaiters: [CheckedContinuation<Void, Never>] = []
  func canvas(for song: Song) async -> CanvasArtwork? {
    guard !song.videoId.hasPrefix("local:"),
      !song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !song.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { return nil }
    let reconnectionCount = await ConnectionCost.shared.reconnectionCount
    await acquireLookup()
    defer { releaseLookup() }
    guard !Task.isCancelled else { return nil }
    if let cached = cache[song.videoId],
      cached.recordingKey == song.artworkRecordingKey,
      cached.result != nil || (cached.reconnectionCount == reconnectionCount
        && Date().timeIntervalSince(cached.checkedAt) < 30)
    {
      cacheOrder.removeAll { $0 == song.videoId }
      cacheOrder.append(song.videoId)
      return cached.result
    }
    let result: CanvasArtwork?
    let preferSpotify = UserDefaults.standard.bool(forKey: "prioritize_spotify_canvas")
    if preferSpotify, let spotify = await spotifyResult(for: song) {
      result = spotify
    } else if let apple = await AppleCanvasSource.shared.canvas(for: song), apple.matches(song) {
      result = apple
    } else if !Task.isCancelled, let tidal = await TidalCanvasSource.canvas(for: song),
      tidal.matches(song)
    {
      result = tidal
    } else if !preferSpotify, !Task.isCancelled, let spotify = await spotifyResult(for: song) {
      result = spotify
    } else if !Task.isCancelled, let community = await communityResult(for: song),
      community.matches(song)
    {
      result = community
    } else {
      result = nil
    }
    guard !Task.isCancelled else { return nil }
    cache[song.videoId] = CachedCanvas(result: result, recordingKey: song.artworkRecordingKey,
      reconnectionCount: reconnectionCount, checkedAt: .now)
    cacheOrder.removeAll { $0 == song.videoId }
    cacheOrder.append(song.videoId)
    if cacheOrder.count > 64 { cache.removeValue(forKey: cacheOrder.removeFirst()) }
    return result
  }
  private func acquireLookup() async {
    if !lookupBusy {
      lookupBusy = true
      return
    }
    await withCheckedContinuation { lookupWaiters.append($0) }
  }
  private func releaseLookup() {
    if lookupWaiters.isEmpty { lookupBusy = false } else { lookupWaiters.removeFirst().resume() }
  }
  private func spotifyResult(for song: Song) async -> CanvasArtwork? {
    guard let url = await SpotifyAccount.canvas(title: song.title, artist: song.artist) else { return nil }
    return CanvasArtwork(url: url)
  }
  private func communityResult(for song: Song) async -> CanvasArtwork? {
    if Date().timeIntervalSince(fetchedAt) > 1800 || entries.isEmpty { await refresh() }
    let title = normalize(song.title)
    let artist = normalize(song.artist)
    let album = song.albumName.map(normalize)
    guard
      let hit = entries.first(where: {
        let candidate = normalize($0.song)
        let credit = normalize($0.artist)
        let titleOK = !candidate.isEmpty && (title.contains(candidate) || candidate.contains(title))
        let artistOK = !credit.isEmpty && (artist.contains(credit) || credit.contains(artist))
        let listed = normalize($0.album ?? "")
        let albumOK = listed.isEmpty || album == nil || listed == album
        return titleOK && artistOK && albumOK
      })
    else { return nil }
    return CanvasArtwork(url: hit.url, title: hit.song, artist: hit.artist, album: hit.album)
  }
  private func refresh() async {
    fetchedAt = .now
    var request = URLRequest(url: manifestURL)
    request.setValue("Amber/1.0", forHTTPHeaderField: "User-Agent")
    guard let (data, response) = try? await URLSession.shared.data(for: request),
      (response as? HTTPURLResponse).map({ 200..<300 ~= $0.statusCode }) == true,
      let manifest = try? JSONDecoder().decode(Manifest.self, from: data), !manifest.items.isEmpty
    else { return }
    entries = manifest.items
  }
  private func normalize(_ value: String) -> String {
    value.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
      .lowercased().replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
      .replacingOccurrences(of: " +", with: " ", options: .regularExpression).trimmingCharacters(
        in: .whitespaces)
  }
}
