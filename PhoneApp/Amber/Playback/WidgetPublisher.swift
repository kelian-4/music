import Foundation
import WidgetKit

@MainActor
final class WidgetPublisher {
  static let shared = WidgetPublisher()
  private var signature = ""
  private var artworkFor = ""

  func run(player: PlayerModel) async {
    let commands = NotificationCenter.default.addObserver(
      forName: WidgetTransportIntent.notification, object: nil, queue: .main
    ) { [weak self, weak player] _ in
      MainActor.assumeIsolated {
        guard let self, let player else { return }
        self.consume(player)
        self.publish(player)
      }
    }
    defer { NotificationCenter.default.removeObserver(commands) }
    while !Task.isCancelled {
      publish(player)
      consume(player)
      try? await Task.sleep(for: .seconds(1))
    }
  }

  func publish(_ player: PlayerModel) {
    guard AppGroup.available, let song = player.current, let defaults = UserDefaults(suiteName: AppGroup.id) else { return }
    let canNext = player.index + 1 < player.queue.count
    let canPrevious = player.index > 0
    let playing = player.playWhenReady
    let current = "\(song.videoId)|\(playing)|\(canNext)|\(canPrevious)"
    guard current != signature else { return }
    signature = current
    defaults.set(song.title, forKey: "widget.title")
    defaults.set(song.artist, forKey: "widget.artist")
    defaults.set(playing, forKey: "widget.playing")
    defaults.set(canNext, forKey: "widget.canNext")
    defaults.set(canPrevious, forKey: "widget.canPrevious")
    if artworkFor != song.videoId {
      artworkFor = song.videoId
      defaults.removeObject(forKey: "widget.artworkPath")
      if let url = song.thumbnailURL { fetchArtwork(url, for: song.videoId) }
    }
    WidgetCenter.shared.reloadTimelines(ofKind: "AmberMediaWidget")
  }

  private func fetchArtwork(_ url: URL, for id: String) {
    Task {
      guard let (data, _) = try? await URLSession.shared.data(from: url),
        let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id)
      else { return }
      let file = container.appendingPathComponent("widget-art.jpg")
      guard (try? data.write(to: file, options: .atomic)) != nil, artworkFor == id else { return }
      UserDefaults(suiteName: AppGroup.id)?.set(file.path, forKey: "widget.artworkPath")
      WidgetCenter.shared.reloadTimelines(ofKind: "AmberMediaWidget")
    }
  }

  private func consume(_ player: PlayerModel) {
    guard let defaults = UserDefaults(suiteName: AppGroup.id), let command = defaults.string(forKey: "widget.command") else {
      return
    }
    defaults.removeObject(forKey: "widget.command")
    switch command {
    case "toggle": player.toggle()
    case "next": player.next()
    case "previous": player.previous()
    default: break
    }
  }
}
