import SwiftUI
import WebKit

struct DiscordLoginView: View {
  @Environment(\.dismiss) private var dismiss
  @State private var status = String(localized: "Sign in to Discord. Amber reads the token Discord stores locally, never your password.")
  @State private var done = false

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        Text(status).font(.caption).foregroundStyle(.secondary).padding(8)
        DiscordWebView { token in
          Task {
            if await DiscordSession.shared.signIn(token: token) {
              status = String(format: String(localized: "Signed in as %@"), DiscordSession.shared.username ?? "Discord")
              done = true
            } else {
              status = String(localized: "Token rejected.")
            }
          }
        }
      }
      .navigationTitle(Text("Discord"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        if done { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
      }
    }
  }
}

private struct DiscordWebView: UIViewRepresentable {
  var onToken: @MainActor (String) -> Void
  func makeUIView(context: Context) -> WKWebView { context.coordinator.attach(WKWebView()) }
  func updateUIView(_ view: WKWebView, context: Context) {}
  func makeCoordinator() -> DiscordTokenHarvester { DiscordTokenHarvester(onToken: onToken) }
}

@MainActor
private final class DiscordTokenHarvester: NSObject, WKNavigationDelegate {
  private static let tokenSnippet = """
    (function () {
      try {
        var frame = document.createElement('iframe');
        document.body.appendChild(frame);
        var token = frame.contentWindow.localStorage.token;
        document.body.removeChild(frame);
        return token ? JSON.parse(token) : '';
      } catch (e) {
        return '';
      }
    })()
    """
  private static let maxAttempts = 12

  private let onToken: @MainActor (String) -> Void
  private weak var webView: WKWebView?
  private var urlObservation: NSKeyValueObservation?
  private var retry: Task<Void, Never>?
  private var attempts = 0
  private var captured = false

  init(onToken: @escaping @MainActor (String) -> Void) { self.onToken = onToken }

  func attach(_ view: WKWebView) -> WKWebView {
    webView = view
    view.navigationDelegate = self
    urlObservation = view.observe(\.url, options: [.new]) { [weak self] view, _ in
      let url = view.url
      Task { @MainActor in self?.pageMoved(to: url) }
    }
    if let url = URL(string: "https://discord.com/login") { view.load(URLRequest(url: url)) }
    return view
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    pageMoved(to: webView.url)
  }

  private static func isSignedIn(_ url: URL?) -> Bool {
    guard let url, url.host == "discord.com" else { return false }
    return !url.path.hasPrefix("/login") && !url.path.hasPrefix("/register")
  }

  private func pageMoved(to url: URL?) {
    guard !captured, Self.isSignedIn(url) else { return }
    attempts = 0
    harvest()
  }

  private func harvest() {
    retry?.cancel()
    retry = nil
    guard !captured, attempts < Self.maxAttempts, let webView else { return }
    attempts += 1
    Task {
      let result = try? await webView.evaluateJavaScript(Self.tokenSnippet)
      guard !captured else { return }
      if let token = result as? String, token.count > 20 {
        captured = true
        onToken(token)
      } else {
        retry = Task { [weak self] in
          try? await Task.sleep(for: .milliseconds(500))
          guard !Task.isCancelled else { return }
          self?.harvest()
        }
      }
    }
  }
}
