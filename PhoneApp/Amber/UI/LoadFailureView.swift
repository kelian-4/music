import SwiftUI

struct LoadFailureView: View {
  let message: String
  var title: LocalizedStringKey = "Couldn’t load music"
  var youTube = true
  var retry: (() async -> Void)?
  @State private var blocked = false

  private enum Kind { case timeout, offline, plain }

  private var kind: Kind {
    let text = message.lowercased()
    if text.contains("timed out") || text.contains("took too long") { return .timeout }
    if text.contains("offline") || text.contains("not connected to the internet") { return .offline }
    return .plain
  }

  var body: some View {
    ContentUnavailableView {
      Label(title, systemImage: "wifi.exclamationmark")
    } description: {
      detail
    } actions: {
      if let retry {
        Button("Try Again") { Task { await retry() } }.buttonStyle(.borderedProminent)
      }
    }
    .task(id: message) {
      guard youTube, kind != .offline else {
        blocked = false
        return
      }
      blocked = await YouTubeReachability.isBlocked()
    }
  }

  @ViewBuilder private var detail: some View {
    if blocked {
      Text("Turn on a VPN, then try again.")
    } else {
      switch kind {
      case .timeout: Text("Loading took too long. Check your connection and try again.")
      case .offline: Text("You appear to be offline. Check your connection and try again.")
      case .plain: Text(verbatim: message)
      }
    }
  }
}
