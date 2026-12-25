import SwiftUI

@MainActor
enum CachedSongIndex {
  private static let key = "cached_song_index"
  private static let limit = 500

  private static func load() -> [Song] {
    guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
    return (try? JSONDecoder().decode([Song].self, from: data)) ?? []
  }

  static func remember(_ song: Song?) {
    guard let song, song.localFile == nil else { return }
    var songs = load()
    if songs.first?.videoId == song.videoId { return }
    songs.removeAll { $0.videoId == song.videoId }
    songs.insert(song, at: 0)
    if let data = try? JSONEncoder().encode(Array(songs.prefix(limit))) {
      UserDefaults.standard.set(data, forKey: key)
    }
  }

  static func cached() -> [Song] {
    let store = AudioCacheStore()
    return load().filter { store.file(for: $0.id) != nil }
  }
}

struct CachedSongsView: View {
  @Environment(PlayerModel.self) private var player
  @State private var songs: [Song] = []

  var body: some View {
    List {
      ForEach(songs) { song in
        Button { player.play(song, context: songs, source: "Cached Songs") } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: song.title).lineLimit(1)
            Text(verbatim: song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
        }
        .foregroundStyle(.primary)
      }
    }
    .overlay {
      if songs.isEmpty { ContentUnavailableView("No cached songs", systemImage: "internaldrive") }
    }
    .navigationTitle("Cached Songs")
    .onAppear { songs = CachedSongIndex.cached() }
  }
}

actor ArtistGenres {
  static let shared = ArtistGenres()
  private let storeKey = "replay_artist_genres"

  func top(artists: [(String, Int)], apiKey: String) async -> [(String, Int)] {
    var known = UserDefaults.standard.dictionary(forKey: storeKey) as? [String: [String]] ?? [:]
    for (name, _) in artists.prefix(20) where known[name] == nil {
      guard !Task.isCancelled else { break }
      if let tags = await fetch(name, apiKey: apiKey) { known[name] = tags }
    }
    UserDefaults.standard.set(known, forKey: storeKey)
    var totals: [String: Int] = [:]
    for (name, plays) in artists.prefix(20) {
      for tag in known[name] ?? [] { totals[tag, default: 0] += plays }
    }
    return totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
      .prefix(5).map { ($0.key, $0.value) }
  }

  private func fetch(_ artist: String, apiKey: String) async -> [String]? {
    var parts = URLComponents(string: "https://ws.audioscrobbler.com/2.0/")
    parts?.queryItems = [
      URLQueryItem(name: "method", value: "artist.gettoptags"),
      URLQueryItem(name: "artist", value: artist),
      URLQueryItem(name: "api_key", value: apiKey),
      URLQueryItem(name: "autocorrect", value: "1"),
      URLQueryItem(name: "format", value: "json"),
    ]
    guard let url = parts?.url, let (data, _) = try? await URLSession.shared.data(from: url),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let container = root["toptags"] as? [String: Any],
      let tags = container["tag"] as? [[String: Any]]
    else { return nil }
    return tags.compactMap { ($0["name"] as? String)?.capitalized }.prefix(2).map { $0 }
  }
}
