import SwiftUI

private struct EQPreset: Identifiable {
  let name: String
  let gains: [Double]
  var id: String { name }
}

private let eqPresets: [EQPreset] = [
  EQPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0]),
  EQPreset(name: "Acoustic", gains: [3, 1.5, 0, 1.5, 2.5, 2, 1]),
  EQPreset(name: "Bass Boost", gains: [6, 4, 1.5, 0, 0, 0, 0]),
  EQPreset(name: "Bass Cut", gains: [-6, -4, -1.5, 0, 0, 0, 0]),
  EQPreset(name: "Vocal", gains: [-3, -1.5, 1, 3.5, 3, 1, -1]),
  EQPreset(name: "Treble Boost", gains: [0, 0, 0, 0, 1.5, 3.5, 5]),
  EQPreset(name: "Treble Cut", gains: [0, 0, 0, 0, -1.5, -3.5, -5]),
  EQPreset(name: "Loudness", gains: [6, 3.5, 0, -1.5, -1, 2, 5]),
  EQPreset(name: "Spoken Word", gains: [-5, -2.5, 1.5, 4, 3.5, 1.5, -2]),
  EQPreset(name: "Electronic", gains: [5, 3, -1, 0, 1, 3, 4]),
  EQPreset(name: "Rock", gains: [4, 2.5, -1, -1.5, 1, 3, 3.5]),
  EQPreset(name: "Hip Hop", gains: [6, 4, 0.5, -1, 0.5, 2, 2.5]),
  EQPreset(name: "Jazz", gains: [3, 1.5, 0, 1, 1.5, 2, 2.5]),
  EQPreset(name: "Classical", gains: [3, 2, 0, 0, 1, 2.5, 3]),
  EQPreset(name: "Small Speakers", gains: [5, 4, 2, 0.5, 0, -1, -2]),
  EQPreset(name: "Late Night", gains: [3, 1, 0, 1.5, 1, -1, -3]),
]

struct EqualizerView: View {
  @Environment(PlayerModel.self) private var player

  private static let labels = ["60 Hz", "150 Hz", "400 Hz", "1 kHz", "2.5 kHz", "6 kHz", "14 kHz"]

  private var current: String {
    eqPresets.first { preset in
      preset.gains.indices.allSatisfy { abs(preset.gains[$0] - player.equalizerBands[$0]) < 0.05 }
    }?.name ?? "Custom"
  }

  var body: some View {
    @Bindable var player = player
    Form {
      Section {
        Toggle("Equalizer", isOn: $player.equalizerEnabled)
      }
      Section {
        Picker("Preset", selection: Binding(
          get: { current },
          set: { name in
            if let preset = eqPresets.first(where: { $0.name == name }) { player.equalizerBands = preset.gains }
          }
        )) {
          if current == "Custom" { Text("Custom").tag("Custom") }
          ForEach(eqPresets) { preset in Text(LocalizedStringKey(preset.name)).tag(preset.name) }
        }
      }
      Section {
        ForEach(Self.labels.indices, id: \.self) { index in
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text(verbatim: Self.labels[index])
              Spacer()
              Text(verbatim: String(format: "%+.1f dB", player.equalizerBands[index]))
                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(
              value: Binding(
                get: { player.equalizerBands[index] },
                set: { value in
                  var bands = player.equalizerBands
                  bands[index] = value
                  player.equalizerBands = bands
                }),
              in: -PlayerModel.equalizerRange...PlayerModel.equalizerRange, step: 0.5)
          }
        }
      }
      .disabled(!player.equalizerEnabled)
    }
    .navigationTitle(Text("Equalizer"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct CrossfadeSection: View {
  @Environment(PlayerModel.self) private var player

  var body: some View {
    @Bindable var player = player
    Section {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text("Crossfade")
          Spacer()
          Text(player.crossfadeSeconds == 0 ? String(localized: "Off") : String(format: "%.0f s", player.crossfadeSeconds))
            .foregroundStyle(.secondary).monospacedDigit()
        }
        Slider(value: $player.crossfadeSeconds, in: 0...12, step: 1)
      }
    } footer: {
      Text("Overlaps the end of a song with the start of the next one. Beat matching is not available.")
    }
  }
}
