import SwiftUI

struct LyricsProviderSheet: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  var onDismiss: () -> Void
  @State private var requested: LyricsSource?
  @State private var requestedRecording: String?
  private var sources: [LyricsSource] {
    LyricsSource.ordered(app.settings.lyricsSourceOrder, enabled: nil)
  }

  var body: some View {
    NavigationStack {
      List(sources) { source in
        let current = app.currentLyricsSource == source
        let state = app.lyricsProviderStates[source] ?? .notFetched
        Button {
          let recording = player.current?.lyricsRecordingKey
          requested = source
          requestedRecording = recording
          UISelectionFeedbackGenerator().selectionChanged()
          Task {
            await app.selectLyricsProvider(source, for: player.current)
            if requested == source, requestedRecording == recording,
              player.current?.lyricsRecordingKey == recording, app.currentLyricsSource == source {
              onDismiss()
            }
          }
        } label: {
          HStack(spacing: 14) {
            Group {
              if state == .fetching {
                ProgressView().controlSize(.small)
              } else {
                Image(systemName: current ? "checkmark.circle.fill"
                  : state == .found ? "checkmark.circle"
                  : state == .notFound ? "xmark.circle" : "magnifyingglass.circle")
                  .font(.title3)
              }
            }.frame(width: 25, height: 25)
              .foregroundStyle(current ? app.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 3) {
              Text(source.label).fontWeight(current ? .semibold : .regular)
                .foregroundStyle(.primary)
              Text(LocalizedStringKey(status(state, current: current)))
                .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
          }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(current || state == .notFound)
          .accessibilityIdentifier("lyricsProvider-" + source.rawValue)
          .accessibilityValue(Text(LocalizedStringKey(status(state, current: current))))
      }.navigationTitle("Choose lyrics provider").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(action: onDismiss) { Image(systemName: "xmark") }
              .accessibilityLabel("Close").accessibilityIdentifier("lyricsProviderClose")
          }
        }
    }.tint(app.accentColor).presentationDetents([.large]).presentationDragIndicator(.visible)
      .accessibilityIdentifier("lyricsProviderSheet")
      .onChange(of: app.currentLyricsSource) { _, source in
        if let source, source == requested,
          player.current?.lyricsRecordingKey == requestedRecording { onDismiss() }
      }
      .onChange(of: player.current?.lyricsRecordingKey) { _, _ in
        requested = nil
        requestedRecording = nil
      }
  }

  private func status(_ state: LyricsProviderState, current: Bool) -> String {
    if current { return "Current provider" }
    switch state {
    case .found: return "Lyrics found · Tap to use"
    case .notFound: return "Lyrics not found"
    case .fetching: return "Fetching lyrics…"
    case .notFetched: return "Tap to fetch"
    }
  }
}
