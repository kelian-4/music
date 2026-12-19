import SwiftUI

struct MusicHapticsButton: View {
  @Environment(PlayerModel.self) private var player
  var body: some View {
    let haptics = player.musicHaptics
    Button { haptics.setEnabled(!haptics.enabled) } label: {
      HStack(spacing: 4) {
        if #available(iOS 18.0, *) {
          Image(systemName: haptics.enabled ? "apple.haptics.and.music.note" : "apple.haptics.and.music.note.slash")
            .font(.system(size: 12, weight: .semibold))
        } else {
          Image(systemName: haptics.enabled ? "waveform" : "waveform.slash")
            .font(.system(size: 12, weight: .semibold))
        }
        Text(LocalizedStringKey(!haptics.supported || haptics.enabled ? "Music Haptics" : "Music Haptics Paused"))
          .font(.system(size: 12, weight: .semibold)).contentTransition(.opacity)
      }.padding(.horizontal, 5).padding(.vertical, 2)
        .foregroundStyle(.white.opacity(0.55))
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
    }.buttonStyle(.plain).disabled(!haptics.supported)
      .tint(.white).accessibilityLabel("Music Haptics")
      .accessibilityValue(Text(LocalizedStringKey(haptics.supported ? (haptics.enabled ? "On" : "Paused") : haptics.status.label)))
      .accessibilityIdentifier("playerMusicHaptics")
  }
}

struct MusicHapticsSettingsView: View {
  @Environment(PlayerModel.self) private var player
  var body: some View {
    let haptics = player.musicHaptics
    Form {
      Section {
        Toggle("Music Haptics", isOn: Binding(get: { haptics.enabled }, set: haptics.setEnabled))
          .disabled(!haptics.supported).accessibilityIdentifier("musicHapticsEnabled")
        LabeledContent("Status") { Text(LocalizedStringKey(haptics.status.label)) }
      } footer: {
        Text("Generates tactile feedback from the music in Amber. Available on supported iPhones while the app is open.")
      }
      if !haptics.supported {
        Section { Text("Music Haptics requires an iPhone with haptic feedback support.") }
      } else if haptics.status == .unavailable {
        Section { Text("Tactile playback isn’t available for this track yet.") }
      } else if haptics.failure != nil {
        Section {
          Text("Couldn’t prepare tactile playback.")
          Button("Retry") { haptics.setEnabled(true) }
        }
      }
    }.navigationTitle("Music Haptics").navigationBarTitleDisplayMode(.inline)
  }
}

private extension MusicHapticsController.Status {
  var label: String {
    switch self {
    case .unsupported: "Unavailable on this device"
    case .off: "Off"
    case .preparing: "Preparing…"
    case .paused: "Paused"
    case .playing: "On"
    case .unavailable: "Unavailable for this track"
    case .failed: "Couldn’t prepare tactile playback."
    }
  }
}
