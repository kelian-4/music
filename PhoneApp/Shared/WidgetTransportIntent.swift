import AppIntents
import Foundation

struct WidgetTransportIntent: AudioPlaybackIntent {
  static let title: LocalizedStringResource = "Amber Transport"
  static let isDiscoverable = false
  static let notification = Notification.Name("amber.widget.command")

  @Parameter(title: "Command")
  var command: String

  init() { command = "toggle" }
  init(command: String) { self.command = command }

  func perform() async throws -> some IntentResult {
    UserDefaults(suiteName: AppGroup.id)?.set(command, forKey: "widget.command")
    await MainActor.run { NotificationCenter.default.post(name: Self.notification, object: nil) }
    return .result()
  }
}
