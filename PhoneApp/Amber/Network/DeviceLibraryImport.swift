import Foundation
import MediaPlayer

enum DeviceMusicLibrary {
  struct Denied: LocalizedError {
    var errorDescription: String? {
      String(localized: "Access to the music library is off. Turn it on for Amber in the iOS Settings.")
    }
  }

  static func authorize() async -> Bool {
    if MPMediaLibrary.authorizationStatus() == .authorized { return true }
    return await withCheckedContinuation { continuation in
      MPMediaLibrary.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
    }
  }

  private static func tracks(_ items: [MPMediaItem]) -> [SpotifyTrack] {
    items.compactMap { item in
      guard let title = item.title, !title.isEmpty else { return nil }
      return SpotifyTrack(
        title: title,
        artists: item.artist ?? item.albumArtist ?? "",
        durationMs: Int64(item.playbackDuration * 1000),
        album: item.albumTitle)
    }
  }

  static func entries() async throws -> [ImportEntry] {
    guard await authorize() else { throw Denied() }
    let songCount = MPMediaQuery.songs().items?.count ?? 0
    var result: [ImportEntry] = []
    if songCount > 0 {
      result.append(
        ImportEntry(id: "device-songs", name: String(localized: "Songs"), count: songCount) {
          SpotifyPlaylist(
            id: "device-songs", name: String(localized: "Songs"),
            tracks: tracks(MPMediaQuery.songs().items ?? []), error: nil)
        })
    }
    let playlists = (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }
    for playlist in playlists {
      let id = playlist.persistentID
      let name = playlist.name ?? String(localized: "Playlist")
      result.append(
        ImportEntry(id: "device-\(id)", name: name, count: playlist.count) {
          let query = MPMediaQuery.playlists()
          query.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: id), forProperty: MPMediaPlaylistPropertyPersistentID))
          let items = (query.collections?.first as? MPMediaPlaylist)?.items ?? []
          return SpotifyPlaylist(id: "device-\(id)", name: name, tracks: tracks(items), error: nil)
        })
    }
    return result
  }
}
