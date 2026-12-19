import Foundation


enum TidalCanvasSource {
  static func canvas(for song: Song) async -> CanvasArtwork? {
    let title = AppleCanvasSource.cleaned(song.title)
    let artist = AppleCanvasSource.cleaned(song.artist)
    let query = [song.albumName, artist, title].compactMap { $0 }.filter { !$0.isEmpty }.joined(
      separator: " ")
    var url = URLComponents(string: "https://api.tidal.com/v1/search")!
    let region = Locale.current.region?.identifier.uppercased() ?? "US"
    url.queryItems = [
      .init(name: "query", value: query), .init(name: "limit", value: "10"),
      .init(name: "types", value: "TRACKS"),
      .init(name: "countryCode", value: region.count == 2 ? region : "US"),
    ]
    var request = URLRequest(url: url.url!, timeoutInterval: 10)
    request.setValue("vNVdglQOjFJJGG2U", forHTTPHeaderField: "X-Tidal-Token")
    request.setValue(
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36",
      forHTTPHeaderField: "User-Agent")
    guard let (data, response) = try? await URLSession.shared.data(for: request), !Task.isCancelled,
      let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return parse(root, title: title, artist: artist)
  }

  static func parse(_ root: [String: Any], title: String, artist: String) -> CanvasArtwork? {
    guard let tracks = root["tracks"] as? [String: Any],
      let items = tracks["items"] as? [[String: Any]]
    else { return nil }
    for item in items {
      guard let name = item["title"] as? String else { continue }
      let credits = (item["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
      let wanted = AppleCanvasSource.artists(artist)
      let credited = credits.map(AppleCanvasSource.normalize).filter { !$0.isEmpty }
      guard AppleCanvasSource.normalize(name) == AppleCanvasSource.normalize(title),
        !wanted.isEmpty, !credited.isEmpty, wanted.allSatisfy(credited.contains),
        let album = item["album"] as? [String: Any], let cover = album["videoCover"] as? String,
        let url = coverURL(cover)
      else { continue }
      return CanvasArtwork(
        url: url, title: name, artist: credits.joined(separator: ", "),
        album: album["title"] as? String)
    }
    return nil
  }

  static func coverURL(_ id: String) -> URL? {
    let parts = id.components(separatedBy: "-")
    guard parts.count == 5 else { return nil }
    return URL(
      string: "https://resources.tidal.com/videos/" + parts.joined(separator: "/")
        + "/1280x1280.mp4")
  }
}
