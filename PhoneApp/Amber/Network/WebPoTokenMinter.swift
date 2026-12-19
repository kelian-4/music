import AmberAudioCore
import Foundation
import WebKit


private final class PoTokenReply<Value>: @unchecked Sendable {
  let call: (Value, String?) -> KotlinUnit
  init(_ call: @escaping (Value, String?) -> KotlinUnit) { self.call = call }
}

enum WebPoTokenHost {
  #if DEBUG
    @MainActor static func createForAudit() async throws -> NativePoTokenMinter {
      try await WebPoTokenPage().prepare()
    }
  #endif
  static func install(on resolver: AndroidAudioResolver) {
    resolver.setPoTokenMinterFactory { completion in
      let reply = PoTokenReply(completion)
      let work = Task { @MainActor in
        let page = WebPoTokenPage()
        do { _ = reply.call(try await page.prepare(), nil) }
        catch { page.close(); _ = reply.call(nil, "Native PoToken page initialization failed") }
      }
      return NativePoTokenCreation { work.cancel() }
    }
  }
  fileprivate nonisolated static func minter(page: WebPoTokenPage, expires: Int64) -> NativePoTokenMinter {
    NativePoTokenMinter(expiresAtMs: expires, generate: { identifier, completion in
      let reply = PoTokenReply(completion)
      Task { @MainActor in
        do { _ = reply.call(try await page.mint(identifier), nil) }
        catch { _ = reply.call(nil, "Native PoToken mint failed") }
      }
    }, dispose: { Task { @MainActor in page.close() } })
  }

}

private enum PoTokenScriptResult: Sendable {
  case text(String)
  case bytes([UInt8])
  case completed
}



@MainActor
fileprivate final class WebPoTokenPage: NSObject, WKNavigationDelegate {
  private static let userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
    + "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.3"
  private static let requestKey = ""
  private static let apiKey = ""
  private let wire = NativePoTokenWire()
  private var view: WKWebView?
  private var loading: CheckedContinuation<Void, Error>?
  private var scripts: [UUID: CheckedContinuation<PoTokenScriptResult, Error>] = [:]
  private var closed = false

  func prepare() async throws -> NativePoTokenMinter {
    guard !Self.requestKey.isEmpty, !Self.apiKey.isEmpty else { throw NetworkError.noAudio }
    return try await withTaskCancellationHandler {
      let timeout = Task { @MainActor [weak self] in
        do { try await Task.sleep(for: .seconds(45)); self?.close() } catch {}
      }
      defer { timeout.cancel() }
      let configuration = WKWebViewConfiguration()
      configuration.websiteDataStore = .nonPersistent()
      let rules = #"[{"trigger":{"url-filter":"^https?://","resource-type":["image","style-sheet","script","font","media","raw"]},"action":{"type":"block"}}]"#
      let list = try await WKContentRuleListStore.default().compileContentRuleList(
        forIdentifier: "AmberPoTokenOffline", encodedContentRuleList: rules)
      if let list { configuration.userContentController.add(list) }
      try Task.checkCancellation()
      let page = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 480), configuration: configuration)
      page.customUserAgent = Self.userAgent
      page.navigationDelegate = self
      view = page
      try await withCheckedThrowingContinuation { continuation in
        loading = continuation
        page.loadHTMLString(wire.page(), baseURL: URL(string: "https://www.youtube.com"))
      }
      try Task.checkCancellation()
      let challengeRaw = try await service("Create", values: [Self.requestKey])
      guard let challengeJSON = wire.challenge(raw: challengeRaw),
        let challenge = try JSONSerialization.jsonObject(with: Data(challengeJSON.utf8)) as? [String: Any]
      else { throw NetworkError.noAudio }
      let result = try await script(
        "const result = await runBotGuard(data); window.webPoSignalOutput = result.webPoSignalOutput; return result.botguardResponse;",
        arguments: ["data": challenge])
      guard case .text(let response) = result else { throw NetworkError.noAudio }
      let integrityRaw = try await service("GenerateIT", values: [Self.requestKey, response])
      guard let integrity = wire.integrity(raw: integrityRaw) else { throw NetworkError.noAudio }


      _ = try await script("await createPoTokenMinter(window.webPoSignalOutput, " + integrity.script + "); return true;")
      try Task.checkCancellation()
      let expires = Int64((Date().timeIntervalSince1970 + Double(integrity.lifetimeSeconds) - 600) * 1000)
      return WebPoTokenHost.minter(page: self, expires: expires)
    } onCancel: {
      Task { @MainActor [weak self] in self?.close() }
    }
  }

  func mint(_ identifier: String) async throws -> String {
    try Task.checkCancellation()
    let result = try await script("return Array.from(await obtainPoToken(" + wire.identifier(value: identifier) + "));")
    guard case .bytes(let values) = result else { throw NetworkError.noAudio }
    return Data(values).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
  }

  private func service(_ method: String, values: [String]) async throws -> String {
    var request = URLRequest(url: URL(string: "https://www.youtube.com/api/jnn/v1/" + method)!, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.httpShouldHandleCookies = false
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("application/json+protobuf", forHTTPHeaderField: "Content-Type")
    request.setValue(Self.apiKey, forHTTPHeaderField: "x-goog-api-key")
    request.setValue("grpc-web-javascript/0.1", forHTTPHeaderField: "x-user-agent")
    request.httpBody = try JSONSerialization.data(withJSONObject: values)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let text = String(data: data, encoding: .utf8), !text.isEmpty else { throw NetworkError.noAudio }
    try Task.checkCancellation()
    return text
  }

  private func script(_ program: String, arguments: [String: Any] = [:]) async throws -> PoTokenScriptResult {
    guard !closed, let view, scripts.count < 32 else { throw CancellationError() }
    let id = UUID()
    return try await withCheckedThrowingContinuation { continuation in
      scripts[id] = continuation
      view.callAsyncJavaScript(program, arguments: arguments, in: nil, in: .page, completionHandler: { [weak self] result in
        guard let continuation = self?.scripts.removeValue(forKey: id) else { return }
        switch result {
        case .success(let value):
          if let text = value as? String {
            continuation.resume(returning: .text(text))
          } else if let values = value as? [NSNumber], !values.isEmpty, values.count <= 65_536,
            values.allSatisfy({ (0...255).contains($0.intValue) && $0.doubleValue == Double($0.intValue) }) {
            continuation.resume(returning: .bytes(values.map(\.uint8Value)))
          } else if let completed = value as? Bool, completed {
            continuation.resume(returning: .completed)
          } else { continuation.resume(throwing: NetworkError.noAudio) }
        case .failure(let error): continuation.resume(throwing: error)
        }
      })
    }
  }

  func close() {
    guard !closed else { return }
    closed = true
    view?.navigationDelegate = nil
    view?.stopLoading()
    view = nil
    loading?.resume(throwing: CancellationError()); loading = nil
    let pending = Array(scripts.values); scripts.removeAll()
    for continuation in pending { continuation.resume(throwing: CancellationError()) }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loading?.resume(); loading = nil
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { close() }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { close() }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { close() }
  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
    let url = navigationAction.request.url
    let initialPage = url?.absoluteString == "about:blank"
      || (url?.scheme == "https" && url?.host == "www.youtube.com" && ["", "/"].contains(url?.path ?? ""))
    guard loading != nil, navigationAction.navigationType == .other, initialPage else { return .cancel }
    return .allow
  }
}
