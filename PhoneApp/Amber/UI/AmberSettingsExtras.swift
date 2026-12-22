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

  var body: some View {
    switch section {
    case .playback:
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
