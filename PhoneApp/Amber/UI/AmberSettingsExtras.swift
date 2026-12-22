import AVFAudio
import SwiftUI
import UIKit

enum AmberPrefs {
  static func mixWithOthers() -> Bool { UserDefaults.standard.bool(forKey: "pref_mix_with_others") }
  static func stopWhenBackgrounded() -> Bool { UserDefaults.standard.bool(forKey: "pref_stop_backgrounded") }

  static func applySessionOptions() {
    let session = AVAudioSession.sharedInstance()
    let options: AVAudioSession.CategoryOptions = mixWithOthers() ? [.mixWithOthers] : []
    try? session.setCategory(.playback, mode: .default, options: options)
  }

  static func clearImageCache() {
    URLCache.shared.removeAllCachedResponses()
    let fm = FileManager.default
    if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
      let items = try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)
    {
      for item in items where item.lastPathComponent.lowercased().contains("image")
        || item.lastPathComponent.lowercased().contains("artwork")
        || item.lastPathComponent.lowercased().contains("thumb")
      {
        try? fm.removeItem(at: item)
      }
    }
  }
}

struct AmberExtraSettings: View {
  let section: AmberSettingsSection
  @AppStorage("pref_mix_with_others") private var mixWithOthers = false
  @AppStorage("pref_stop_backgrounded") private var stopWhenBackgrounded = false
  @AppStorage("audio_cache_limit_bytes") private var cacheLimit = 0
  @AppStorage("show_queue_history") private var queueHistory = false
  @State private var imageCacheCleared = false
  @AppStorage("automix") private var automix = false
  @State private var beat = ModelStore.beat
  @AppStorage("skip_silence") private var skipSilence = false
  @AppStorage("trim_edge_silence") private var trimEdges = false
  @AppStorage("skip_non_music") private var skipNonMusic = false
  @AppStorage("hide_status_bar_in_player") private var hideStatusBar = false

  var body: some View {
    switch section {
    case .audioQuality:
      SoundQualitySettings()
    case .playback:
      Section {
        Toggle("Automix", isOn: $automix)
        if automix {
          switch beat.state {
          case .ready:
            Button("Delete Beat Model", role: .destructive) { beat.remove() }
          case .downloading:
            LabeledContent("Beat Detection Model") { ProgressView() }
          case .missing, .failed:
            Button("Download Beat Detection Model (23 MB)") { beat.download() }
            if beat.state == .failed { Text("The download failed. Try again.").foregroundStyle(.red) }
          }
        }
      } footer: {
        Text("Mixes songs like a DJ. It replaces the crossfade for downloaded and cached songs. The beat model makes the tempo matching possible.")
      }
      Section {
        Toggle("Skip Silences", isOn: $skipSilence)
        Toggle("Trim Silence at Start and End", isOn: $trimEdges)
        Toggle("Skip Non-Music Sections", isOn: $skipNonMusic)
      } footer: {
        Text("Silences are detected on your iPhone. Non-music sections come from SponsorBlock, which receives the video identifier.")
      }
      Section {
        Toggle(isOn: $mixWithOthers) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Play Alongside Other Apps")
            Text("Keep playing when another app plays audio").font(.footnote).foregroundStyle(.secondary)
          }
        }
        .onChange(of: mixWithOthers) { _, _ in AmberPrefs.applySessionOptions() }
        Toggle(isOn: $queueHistory) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Show Queue History")
            Text("Show the songs already played above the queue").font(.footnote).foregroundStyle(.secondary)
          }
        }
        Toggle(isOn: $stopWhenBackgrounded) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Stop When Backgrounded")
            Text("Pause playback when you leave the app").font(.footnote).foregroundStyle(.secondary)
          }
        }
      }
    case .downloads:
      Section {
        Picker("Audio Cache Limit", selection: $cacheLimit) {
          Text("No limit").tag(0)
          Text(verbatim: "256 MB").tag(268_435_456)
          Text(verbatim: "512 MB").tag(536_870_912)
          Text(verbatim: "1 GB").tag(1_073_741_824)
          Text(verbatim: "2 GB").tag(2_147_483_648)
          Text(verbatim: "4 GB").tag(4_294_967_296)
        }
        .onChange(of: cacheLimit) { _, _ in AudioCacheStore().trim() }
      } footer: {
        Text("The oldest cached songs are removed first. Downloads are not affected.")
      }
      Section {
        Button {
          AmberPrefs.clearImageCache()
          imageCacheCleared = true
        } label: {
          HStack {
            Text("Clear Image Cache")
            Spacer()
            if imageCacheCleared { Image(systemName: "checkmark") }
          }
        }
        .foregroundStyle(.primary)
      }
    case .appearance:
      Section {
        Toggle("Hide Status Bar in Player", isOn: $hideStatusBar)
      }
      Section {
        Button {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
        } label: {
          HStack {
            Text("App Language")
            Spacer()
            Image(systemName: "arrow.up.forward.app").foregroundStyle(.secondary)
          }
        }
        .foregroundStyle(.primary)
      } footer: {
        Text("Opens the system settings, where you can choose the language for Amber")
      }
    case .about:
      Section {
        Link(destination: URL(string: "https://github.com/kelian-4/music")!) {
          HStack {
            Text("GitHub")
            Spacer()
            Image(systemName: "arrow.up.forward").foregroundStyle(.secondary)
          }
        }
        .foregroundStyle(.primary)
        NavigationLink("Open-source licenses") { AmberLicensesView() }
      }
    case .account:
      LastFmSettingsSection()
    default:
      EmptyView()
    }
  }
}

struct AmberLicensesView: View {
  var body: some View {
    List {
      Section {
        Text("Amber is free software distributed under the GNU General Public License, version 3.")
        Text("It derives from the BitChord project and its forks, whose copyright and attributions are kept in the NOTICE and README files of the repository.")
      }
      Section {
        Link("Source code", destination: URL(string: "https://github.com/kelian-4/music")!)
      }
    }
    .navigationTitle("Open-source licenses")
    .navigationBarTitleDisplayMode(.inline)
  }
}


struct LastFmSettingsSection: View {
  @AppStorage("lastfm_enabled") private var enabled = false
  @State private var key = LastFmAccount.read("key")
  @State private var secret = LastFmAccount.read("secret")
  @State private var username = LastFmAccount.read("username")
  @State private var password = ""
  @State private var signedIn = LastFmAccount.signedIn
  @State private var busy = false
  @State private var message: String?

  var body: some View {
    Section {
      Toggle("Scrobble to Last.fm", isOn: $enabled)
      if enabled {
        if signedIn {
          LabeledContent("Signed in as", value: username)
          Button("Sign out", role: .destructive) {
            LastFmAccount.write(nil, "session")
            signedIn = false
          }
        } else {
          TextField("API key", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
          SecureField("API secret", text: $secret)
          TextField("Username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
          SecureField("Password", text: $password)
          Button {
            signIn()
          } label: {
            HStack {
              Text("Sign in")
              if busy { ProgressView() }
            }
          }
          .disabled(busy || key.isEmpty || secret.isEmpty || username.isEmpty || password.isEmpty)
        }
        if let message { Text(message).font(.footnote).foregroundStyle(.red) }
      }
    } header: {
      Text("Last.fm")
    } footer: {
      Text("Use the API key and secret of your own Last.fm API account. Your password is only sent to Last.fm to get a session.")
    }
  }

  private func signIn() {
    busy = true
    message = nil
    let values = (key.trimmingCharacters(in: .whitespaces), secret.trimmingCharacters(in: .whitespaces), username.trimmingCharacters(in: .whitespaces), password)
    Task {
      do {
        try await LastFmService.shared.signIn(username: values.2, password: values.3, key: values.0, secret: values.1)
        signedIn = true
        password = ""
      } catch {
        message = error.localizedDescription
      }
      busy = false
    }
  }
}

enum AmberPlaybackPrefs {
  private static func flag(_ key: String, _ fallback: Bool) -> Bool {
    UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
  }
  static var skipSilence: Bool { flag("skip_silence", false) }
  static var trimEdges: Bool { flag("trim_edge_silence", false) }
  static var automix: Bool { flag("automix", false) }
  static var skipNonMusic: Bool { flag("skip_non_music", false) }
  static var normalizes: Bool {
    guard (UserDefaults.standard.string(forKey: "loudness_mode") ?? "TRACK") == "TRACK" else { return false }
    guard flag("loudness_off_on_speaker", true) else { return true }
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    return !outputs.contains { $0.portType == .builtInSpeaker }
  }
  static var needsAnalysis: Bool {
    skipSilence || trimEdges || (UserDefaults.standard.string(forKey: "loudness_mode") ?? "TRACK") == "TRACK"
  }
}

enum AmberQuality {
  static func isLow(metered: Bool) -> Bool {
    let defaults = UserDefaults.standard
    if metered && defaults.bool(forKey: "data_saver") { return true }
    return defaults.string(forKey: metered ? "audio_quality_cellular" : "audio_quality_wifi") == "LOW"
  }
}

struct SoundQualitySettings: View {
  @AppStorage("audio_quality_wifi") private var wifi = "LOSSLESS"
  @AppStorage("audio_quality_cellular") private var cellular = "LOSSLESS"
  @AppStorage("data_saver") private var dataSaver = false
  @AppStorage("loudness_mode") private var loudness = "TRACK"
  @AppStorage("loudness_off_on_speaker") private var offOnSpeaker = true
  @State private var model = ModelStore.vocals

  var body: some View {
    Section {
      qualityPicker("Wi-Fi Quality", selection: $wifi)
      qualityPicker("Cellular Quality", selection: $cellular).disabled(dataSaver)
      Toggle("Data Saver", isOn: $dataSaver)
    } footer: {
      Text("Data Saver uses low quality on cellular data. Low quality applies when the source offers it.")
    }
    Section {
      Picker("Volume Normalization", selection: $loudness) {
        Text("Off").tag("OFF")
        Text("Per Track").tag("TRACK")
      }
      Toggle("Off on the iPhone Speaker", isOn: $offOnSpeaker).disabled(loudness == "OFF")
    } footer: {
      Text("Evens out the volume of downloaded and cached songs")
    }
    Section {
      switch model.state {
      case .ready:
        LabeledContent("Vocal Removal Model") { Image(systemName: "checkmark.circle.fill") }
        Button("Delete Model", role: .destructive) { model.remove() }
      case .downloading:
        LabeledContent("Vocal Removal Model") { ProgressView() }
      case .missing, .failed:
        Button("Download Vocal Removal Model (23 MB)") { model.download() }
        if model.state == .failed { Text("The download failed. Try again.").foregroundStyle(.red) }
      }
    } footer: {
      Text("An AI model that runs on your iPhone. With it, the Karaoke effect removes the voice after a short preparation.")
    }
  }

  private func qualityPicker(_ title: LocalizedStringKey, selection: Binding<String>) -> some View {
    Picker(title, selection: selection) {
      Text("Low").tag("LOW")
      Text("Best Available").tag("LOSSLESS")
    }
  }
}
