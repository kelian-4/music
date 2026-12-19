import SwiftUI

struct LyricsOffsetSheet: View {
  @Environment(AppModel.self) private var app
  var onDismiss: () -> Void
  private var offset: Int { app.settings.lyricsOffsetMs ?? 0 }
  private func set(_ value: Int) {
    guard value != offset else { return }
    app.settings.setLyricsOffset(value)
    app.save()
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          VStack(spacing: 18) {
            Text(String(format: "%+.1f s", locale: Locale.current, Double(offset) / 1000))
              .font(.largeTitle.weight(.semibold)).monospacedDigit()
              .accessibilityIdentifier("lyricsOffsetValue")
            HStack(spacing: 12) {
              Button {
                set(offset - 100)
                UISelectionFeedbackGenerator().selectionChanged()
              } label: { Image(systemName: "minus").frame(width: 24, height: 24) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .disabled(offset <= -5000).accessibilityLabel("Decrease lyrics offset")
              Slider(value: Binding(get: { Double(offset) },
                set: { set(Int(floor($0 / 100 + 0.5)) * 100) }), in: -5000...5000, step: 100)
                .accessibilityLabel("Lyrics offset").accessibilityIdentifier("lyricsOffsetSlider")
              Button {
                set(offset + 100)
                UISelectionFeedbackGenerator().selectionChanged()
              } label: { Image(systemName: "plus").frame(width: 24, height: 24) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .disabled(offset >= 5000).accessibilityLabel("Increase lyrics offset")
            }
          }.padding(.vertical, 8).frame(maxWidth: .infinity)
        } footer: { Text("Positive values show lyrics later") }
        Section {
          Button("Reset") { set(0) }.disabled(offset == 0)
        }
      }.navigationTitle("Lyrics offset").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(action: onDismiss) { Image(systemName: "xmark") }
              .accessibilityLabel("Close").accessibilityIdentifier("lyricsOffsetClose")
          }
        }
    }.tint(app.accentColor).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
      .accessibilityIdentifier("lyricsOffsetSheet")
  }
}
