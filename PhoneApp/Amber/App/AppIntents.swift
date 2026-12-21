import AppIntents
import Foundation

@MainActor
final class PlayerBridge {
  static let shared = PlayerBridge()
  private(set) var player: PlayerModel?

  func attach(player: PlayerModel) { self.player = player }

  func ready() async -> PlayerModel? {
    for _ in 0..<40 {
      if let player { return player }
      try? await Task.sleep(for: .milliseconds(200))
    }
    return player
  }
}

struct PlayPauseIntent: AppIntent {
  static let title: LocalizedStringResource = "Play or Pause"
  static let openAppWhenRun = false

  @MainActor func perform() async throws -> some IntentResult {
    await PlayerBridge.shared.ready()?.toggle()
    return .result()
  }
}

struct NextTrackIntent: AppIntent {
  static let title: LocalizedStringResource = "Next Song"
  static let openAppWhenRun = false

  @MainActor func perform() async throws -> some IntentResult {
    await PlayerBridge.shared.ready()?.next()
    return .result()
  }
}

struct PreviousTrackIntent: AppIntent {
  static let title: LocalizedStringResource = "Previous Song"
  static let openAppWhenRun = false

  @MainActor func perform() async throws -> some IntentResult {
    await PlayerBridge.shared.ready()?.previous()
    return .result()
  }
}

struct PlaySongIntent: AppIntent {
  static let title: LocalizedStringResource = "Play a Song"
  static let openAppWhenRun = true

  @Parameter(title: "Song", requestValueDialog: "Which song do you want to play?") var query: String

  static var parameterSummary: some ParameterSummary { Summary("Play \(\.$query)") }

  @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
    guard let player = await PlayerBridge.shared.ready() else {
      return .result(dialog: "Amber is not ready yet.")
    }
    let results = (try? await MusicRepository.shared.search(query, filter: .songs)) ?? []
    guard let song = results.compactMap(\.track).first else {
      return .result(dialog: "No song found.")
    }
    player.play(song, context: [song])
    return .result(dialog: "Playing \(song.title).")
  }
}

struct AmberShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: PlayPauseIntent(),
      phrases: [
        "Play or pause in \(.applicationName)", "Pause \(.applicationName)", "Resume \(.applicationName)",
        "Pause the music in \(.applicationName)", "Resume the music in \(.applicationName)",
      ],
      shortTitle: "Play or Pause", systemImageName: "playpause.fill")
    AppShortcut(
      intent: NextTrackIntent(),
      phrases: ["Next song in \(.applicationName)", "Skip in \(.applicationName)", "Skip the song in \(.applicationName)"],
      shortTitle: "Next Song", systemImageName: "forward.fill")
    AppShortcut(
      intent: PreviousTrackIntent(),
      phrases: ["Previous song in \(.applicationName)", "Go back in \(.applicationName)"],
      shortTitle: "Previous Song", systemImageName: "backward.fill")
    AppShortcut(
      intent: PlaySongIntent(),
      phrases: ["Play a song in \(.applicationName)", "Play music in \(.applicationName)", "Search a song in \(.applicationName)"],
      shortTitle: "Play a Song", systemImageName: "music.note")
  }
}
