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
        Toggle(isOn: $stopWhenBackgrounded) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Stop When Backgrounded")
            Text("Pause playback when you leave the app").font(.footnote).foregroundStyle(.secondary)
          }
        }
      }
    case .downloads:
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
