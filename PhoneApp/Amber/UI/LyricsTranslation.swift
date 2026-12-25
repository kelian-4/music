import SwiftUI
import Translation

@MainActor @Observable
final class LyricsTranslationStore {
  var lines: [UUID: String] = [:]

  func fill(_ values: [(String, String)]) {
    lines = Dictionary(values.compactMap { key, text in UUID(uuidString: key).map { ($0, text) } },
      uniquingKeysWith: { first, _ in first })
  }

  static let languages: [(code: String, name: String)] = [
    ("fr", "Français"), ("en", "English"), ("es", "Español"), ("de", "Deutsch"),
    ("it", "Italiano"), ("pt", "Português"), ("nl", "Nederlands"), ("ru", "Русский"),
    ("tr", "Türkçe"), ("ar", "العربية"), ("ja", "日本語"), ("ko", "한국어"), ("zh", "中文"),
  ]
}

private struct LyricsTranslationTask: ViewModifier {
  let lines: [LyricLine]
  let store: LyricsTranslationStore
  @AppStorage("translation_language") private var language = ""
  @State private var configuration: TranslationSession.Configuration?

  func body(content: Content) -> some View {
    let pending = lines.filter { !$0.isGap }.map { ($0.id.uuidString, $0.text) }
    let store = store
    content
      .task(id: "\(language):\(lines.first?.id.uuidString ?? ""):\(lines.count)") {
        store.lines = [:]
        guard !language.isEmpty, !lines.isEmpty else {
          configuration = nil
          return
        }
        let target = Locale.Language(identifier: language)
        if configuration?.target == target {
          configuration?.invalidate()
        } else {
          configuration = TranslationSession.Configuration(source: nil, target: target)
        }
      }
      .translationTask(configuration) { @Sendable session in
        let requests = pending.map { TranslationSession.Request(sourceText: $0.1, clientIdentifier: $0.0) }
        guard !requests.isEmpty, let responses = try? await session.translations(from: requests) else { return }
        let values = responses.compactMap { response -> (String, String)? in
          guard let key = response.clientIdentifier, response.targetText != response.sourceText else { return nil }
          return (key, response.targetText)
        }
        await store.fill(values)
      }
  }
}

struct LyricTranslationLine: ViewModifier {
  let text: String?
  let trailing: Bool
  var size: CGFloat = 19

  func body(content: Content) -> some View {
    VStack(alignment: trailing ? .trailing : .leading, spacing: 6) {
      content
      if let text {
        Text(verbatim: text)
          .font(.system(size: size, weight: .semibold))
          .opacity(0.65)
          .multilineTextAlignment(trailing ? .trailing : .leading)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

extension View {
  func translatesLyrics(_ lines: [LyricLine], into store: LyricsTranslationStore) -> some View {
    modifier(LyricsTranslationTask(lines: lines, store: store))
  }
}

struct PlayerLyricLine: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app

  var body: some View {
    let position = app.settings.adjustedLyricsPosition(player.position)
    if app.lyricsBelong(to: player.current),
      let line = app.playerLyrics.last(where: { $0.time <= position }),
      !line.isGap, app.playerLyrics.contains(where: { $0.time > 0 })
    {
      Text(verbatim: line.text)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.white.opacity(0.85))
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("playerLyricLine")
    }
  }
}
