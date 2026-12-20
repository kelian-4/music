import SwiftUI
import WebKit

struct AccountLoginView: View {
  let platform: ImportPlatform
  var onDone: () -> Void
  @Environment(\.dismiss) private var dismiss

  private var title: LocalizedStringKey { platform == .spotify ? "Spotify" : "Apple Music" }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Text("Sign in. Amber keeps the session the site stores, never your password.")
          .font(.caption).foregroundStyle(.secondary).padding(8)
        CookieWebView(platform: platform) { value in
          switch platform {
          case .spotify: SpotifyAccount.store(value)
          case .appleMusic: AppleMusicAccount.store(value)
          }
          onDone()
          dismiss()
        }
      }
      .navigationTitle(Text(title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }
  }
}

private struct CookieWebView: UIViewRepresentable {
  let platform: ImportPlatform
  var onCookie: @MainActor (String) -> Void

  func makeCoordinator() -> CookieWatcher { CookieWatcher(platform: platform, onCookie: onCookie) }

  func makeUIView(context: Context) -> WKWebView {
    let view = WKWebView()
    view.customUserAgent =
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
    context.coordinator.start(view)
    return view
  }

  func updateUIView(_ view: WKWebView, context: Context) {}
}

@MainActor
private final class CookieWatcher {
  private let platform: ImportPlatform
  private let onCookie: @MainActor (String) -> Void
  private var poll: Task<Void, Never>?
  private var finished = false

  init(platform: ImportPlatform, onCookie: @escaping @MainActor (String) -> Void) {
    self.platform = platform
    self.onCookie = onCookie
  }

  func start(_ view: WKWebView) {
    let address =
      platform == .spotify
      ? "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F"
      : "https://music.apple.com/"
    if let url = URL(string: address) { view.load(URLRequest(url: url)) }
    let name = platform == .spotify ? "sp_dc" : "media-user-token"
    let suffix = platform == .spotify ? "spotify.com" : "music.apple.com"
    poll = Task { [weak self, weak view] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard let view, let self, !self.finished else { return }
        let cookies = await view.configuration.websiteDataStore.httpCookieStore.allCookies()
        if let match = cookies.first(where: { $0.name == name && $0.domain.hasSuffix(suffix) && !$0.value.isEmpty }) {
          self.finished = true
          self.onCookie(match.value)
          return
        }
      }
    }
  }
}
