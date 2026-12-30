import SwiftUI

struct OnboardingView: View {
  static let doneKey = "onboarding_v2_done"

  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @AppStorage(OnboardingView.doneKey) private var done = false
  @State private var step = 0
  @State private var notifications = NewReleaseNotifier.shared.enabled
  @State private var vocals = ModelStore.vocals
  @State private var beat = ModelStore.beat
  @Bindable private var party = ListenTogether.shared
  private static let pages = 5
  let onSignIn: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      Group {
        switch step {
        case 0: welcome
        case 1: namePage
        case 2: newsPage
        case 3: modelsPage
        default: connect
        }
      }
      .frame(maxWidth: 520)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .padding(.horizontal, 28)
      HStack(spacing: 8) {
        ForEach(0..<Self.pages, id: \.self) { index in
          Capsule()
            .fill(index == step ? Color.primary : Color.secondary.opacity(0.35))
            .frame(width: index == step ? 18 : 7, height: 7)
        }
      }
      .padding(.bottom, 20)
    }
    .background(
      ZStack {
        Color.clear.background(.background)
        RadialGradient(colors: [Color.red.opacity(0.18), .clear], center: .top, startRadius: 10, endRadius: 520)
      }.ignoresSafeArea()
    )
    .animation(.smooth(duration: 0.35), value: step)
    .interactiveDismissDisabled()
  }

  private var welcome: some View {
    VStack(spacing: 22) {
      Spacer(minLength: 20)
      Image(systemName: "music.note")
        .font(.system(size: 54, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 120, height: 120)
        .background(
          LinearGradient(
            colors: [Color(red: 0.98, green: 0.36, blue: 0.45), Color(red: 0.98, green: 0.14, blue: 0.23)],
            startPoint: .top, endPoint: .bottom),
          in: .rect(cornerRadius: 34, style: .continuous)
        )
        .shadow(color: .red.opacity(0.35), radius: 24, y: 10)
        .accessibilityHidden(true)
      Text("Millions of songs, played properly")
        .font(.largeTitle.weight(.bold))
        .multilineTextAlignment(.center)
      VStack(alignment: .leading, spacing: 16) {
        feature("quote.bubble", "Lyrics in time", "Synced lyrics in the player and on the Lock Screen.")
        feature("arrow.down.circle", "Downloads", "Keep your music offline, with live progress.")
        feature("externaldrive.connected.to.line.below", "Your own music", "Play files from a WebDAV share or import a Spotify playlist.")
        feature("bell.badge", "New releases", "Hear about new music from the artists you follow.")
      }
      .padding(.top, 6)
      Spacer(minLength: 12)
      primary("Get Started") { step = 1 }
    }
  }

  private var namePage: some View {
    page("person.crop.circle", "What should we call you?",
      "Friends see this when you Listen Together. You can change it later in Settings.") {
      TextField("Your name", text: $party.displayName)
        .multilineTextAlignment(.center)
        .font(.title3)
        .padding(.vertical, 14)
        .padding(.horizontal, 18)
        .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14, style: .continuous))
        .submitLabel(.next)
        .onSubmit { step = 2 }
    }
  }

  private var newsPage: some View {
    page("bell.badge", "New releases",
      "Hear about new music from the artists you follow.") {
      Button(notifications ? "Notifications Enabled" : "Turn On Notifications") {
        Task { notifications = await NewReleaseNotifier.shared.setEnabled(true) }
      }
      .buttonStyle(.bordered)
      .buttonBorderShape(.capsule)
      .disabled(notifications)
    }
  }

  private var modelsPage: some View {
    page("waveform.badge.magnifyingglass", "AI models",
      "They run on your iPhone. Download them now or later from Settings.") {
      modelRow(vocals, "Vocal Removal Model", "Karaoke without the voice · 23 MB")
      modelRow(beat, "Beat Analysis Model", "Better Automix transitions · 23 MB")
    }
  }

  private func modelRow(_ model: ModelStore, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
        if model.state == .failed {
          Text("The download failed. Try again.").font(.footnote).foregroundStyle(.red)
        }
      }
      Spacer(minLength: 0)
      switch model.state {
      case .ready: Image(systemName: "checkmark.circle.fill").font(.title2)
      case .downloading: ProgressView()
      case .missing, .failed:
        Button { model.download() } label: { Image(systemName: "arrow.down.circle").font(.title2) }
          .accessibilityLabel(title)
      }
    }
  }

  private func page<Content: View>(
    _ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(spacing: 18) {
      Spacer(minLength: 20)
      Image(systemName: symbol)
        .font(.system(size: 56, weight: .light))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(title).font(.title.weight(.bold)).multilineTextAlignment(.center)
      Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
      content()
      Spacer(minLength: 12)
      primary("Next") { step += 1 }
      Button("Back") { step -= 1 }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .font(.callout)
        .padding(.bottom, 4)
    }
  }

  private var connect: some View {
    VStack(spacing: 18) {
      Spacer(minLength: 20)
      Image(systemName: "music.note.house")
        .font(.system(size: 56, weight: .light))
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text("Connect your YouTube Music account")
        .font(.title.weight(.bold))
        .multilineTextAlignment(.center)
      Text("Bring your library, playlists and mixes with you.")
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      Spacer(minLength: 12)
      primary(app.signedIn ? "Done" : "Sign In with Google") {
        finish()
        if !app.signedIn { onSignIn() }
      }
      Button("Not Now") { finish() }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.vertical, 6)
      Button("Back") { step = 3 }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .font(.callout)
        .padding(.bottom, 4)
    }
  }

  private func feature(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: symbol)
        .font(.title3.weight(.semibold))
        .foregroundStyle(.tint)
        .frame(width: 30)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }

  private func primary(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
    }
    .buttonStyle(.borderedProminent)
    .controlSize(.large)
    .buttonBorderShape(.capsule)
  }

  private func finish() {
    done = true
    dismiss()
  }
}
