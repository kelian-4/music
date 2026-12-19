import SwiftUI

struct EffectsSheet: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  var onDismiss: () -> Void = {}
  private var customized: Bool { player.speed != 1 || player.pitch != 0 || !player.effects.isEmpty }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: 12) {
            Artwork(url: player.current?.thumbnailURL, radius: 6).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
              Text(player.current?.title ?? "Amber").font(.headline).lineLimit(1)
              Text(player.current?.artist ?? "").font(.subheadline).foregroundStyle(.secondary)
                .lineLimit(1)
            }
          }.padding(.vertical, 3)
        }
        Section {
          VStack(spacing: 12) {
            HStack {
              Label("Speed", systemImage: "speedometer")
              Spacer()
              Text(String(format: "%.2g×", player.speed)).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(player.speed) }, set: { player.speed = Float($0) }),
              in: 0.5...2, step: 0.25)
              .accessibilityLabel("Speed").accessibilityIdentifier("audioSpeed")
          }.padding(.vertical, 6)
          VStack(spacing: 12) {
            HStack {
              Label("Pitch", systemImage: "waveform")
              Spacer()
              Text(player.pitch > 0 ? "+\(player.pitch)" : "\(player.pitch)")
                .monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { Double(player.pitch) }, set: { player.pitch = Int($0.rounded()) }),
              in: -12...12, step: 1)
              .accessibilityLabel("Pitch").accessibilityIdentifier("audioPitch")
          }.padding(.vertical, 6)
        }
        Section("Effects") {
          ForEach(EffectGroup.allCases) { group in
            NavigationLink {
              effects(in: group)
            } label: {
              HStack {
                Label(LocalizedStringKey(group.rawValue), systemImage: group.nativeSymbol)
                Spacer()
                let count = AudioEffectOption.all.filter {
                  $0.group == group && player.effects.contains($0.id)
                }.count
                if count > 0 { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
              }
            }.accessibilityIdentifier("audioGroup-" + group.rawValue)
          }
        }
        if customized {
          Section {
            Button("Reset sound") { player.resetSound() }.accessibilityIdentifier("audioReset")
          }
        }
      }.navigationTitle("Audio").navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(action: onDismiss) { Image(systemName: "xmark") }
              .accessibilityLabel("Close").accessibilityIdentifier("audioClose")
          }
        }
    }.tint(app.accentColor).presentationDetents([.large]).presentationDragIndicator(.visible)
      .accessibilityIdentifier("playerEffectsDrawer")
  }

  private func effects(in group: EffectGroup) -> some View {
    Form {
      Section {
        ForEach(AudioEffectOption.all.filter { $0.group == group }) { effect in
          Toggle(isOn: Binding(
            get: { player.effects.contains(effect.id) },
            set: { enabled in
              if enabled != player.effects.contains(effect.id) { player.toggleEffect(effect.id) }
            })) {
              Label(LocalizedStringKey(effect.label), systemImage: effect.symbol)
            }.accessibilityIdentifier("audioEffect-" + effect.id)
        }
      } footer: { Text("Changes apply immediately") }
    }.navigationTitle(LocalizedStringKey(group.rawValue)).navigationBarTitleDisplayMode(.inline)
  }
}

extension EffectGroup {
  fileprivate var nativeSymbol: String {
    switch self {
    case .vibe: "headphones"
    case .energy: "bolt"
    case .tools: "slider.horizontal.3"
    }
  }
}

extension Color {
  init(argb: Int32) {
    let bits = UInt32(bitPattern: argb)
    self.init(
      .sRGB, red: Double((bits >> 16) & 255) / 255,
      green: Double((bits >> 8) & 255) / 255, blue: Double(bits & 255) / 255, opacity: 1)
  }
}
