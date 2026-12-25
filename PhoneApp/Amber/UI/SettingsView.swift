import AVFAudio
import SwiftUI
import WebKit

struct SettingsView: View {
  @Environment(AppModel.self) var app
  @Environment(\.dismiss) var dismiss
  @Binding var showLogin: Bool
  @State private var confirmClearCache = false
  @State private var clearingCache = false
  @State private var cacheCleared = false
  @State private var cacheError: String?
  @Environment(PlayerModel.self) private var player
  @Environment(\.colorScheme) private var colorScheme
  @State private var query = ""
  @State private var searchFocused = false
  @State private var showLibraryTransfer = false
  @State private var newReleases = NewReleaseNotifier.shared.enabled
  var effectsOnly = false
  var onClose: (() -> Void)? = nil

  private var groups: [SettingsCardGroup] {
    if effectsOnly {
      return ([
        SettingsCardGroup(id: "effects-shortcut", title: "Player", controls: [.effectsShortcut]),
        SettingsCardGroup(id: "effects-playback", title: "Speed & pitch", controls: [.speed, .pitch]),
      ] + EffectGroup.allCases.map { group in
        SettingsCardGroup(id: "effects-" + group.rawValue, title: group.rawValue,
          controls: AudioEffectOption.all.filter { $0.group == group }.map(SettingsControl.effect))
      } + [SettingsCardGroup(id: "effects-reset", title: nil, controls: [.resetAudio])])
        .compactMap { $0.filtered(by: query) }
    }
    let sections = AmberSettingsSection.visible.flatMap { section in
      sectionGroups(section).compactMap { group in
        SettingsCardGroup(id: group.id, title: section.title, controls: group.controls)
          .filtered(by: query)
      }
    }
    return sections
  }

  private var browsing: Bool {
    !effectsOnly && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func sectionGroups(_ section: AmberSettingsSection) -> [SettingsCardGroup] {
    let appearance: [SettingsControl] =
      [
        .theme, .accentColor, .reduceAnimation, .reduceBlur, .fullBleedArtwork, .animatedCanvas,
      ] + (app.settings.animatedCanvas ? [.canvasOverCellular] : [])
      + [.syncedLyrics]
      + (app.settings.syncedLyrics ? [.lyricsBlur, .lyricsSources] : [])
      + [.hideVolumeBar]
    let playback: [SettingsControl] =
      (UIDevice.current.userInterfaceIdiom == .pad ? [.autoplay] : [.autoplay, .musicHaptics])
      + [.swipeToNext]
    switch section {
    case .sources: return [SettingsCardGroup(id: "quality", title: nil, controls: [.sources])]
    case .audioQuality: return [SettingsCardGroup(id: "musicplay", title: nil, controls: [.audioEffects])]
    case .playback: return [SettingsCardGroup(id: "playback", title: nil, controls: playback)]
    case .downloads:
      return [
        SettingsCardGroup(id: "download-settings", title: nil, controls: [.wifiOnlyDownloads]),
        SettingsCardGroup(id: "storage", title: nil, controls: [.downloads, .clearCache]),
      ]
    case .appearance: return [SettingsCardGroup(id: "appearance", title: nil, controls: appearance)]
    case .account: return [SettingsCardGroup(id: "account", title: nil, controls: [.account])]
    case .yourData:
      return [SettingsCardGroup(id: "data", title: nil, controls: [.libraryTransfer, .replay])]
    case .advanced: return []
    case .about: return []
    }
  }

  private var versionText: String {
    "Amber " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
  }

  private func sectionPage(_ section: AmberSettingsSection) -> some View {
    Form {
      ForEach(Array(sectionGroups(section).enumerated()), id: \.element.id) { index, group in
        Section {
          ForEach(group.controls) { control in settingsControl(control) }
        } header: {
          if index == 0 { Text(LocalizedStringKey(section.title)) }
        }
      }
      if section == .account {
        Section {
          NavigationLink("Listen Together") { ListenTogetherView() }
        } footer: {
          Text("Share a code and play the same music, in time")
        }
        Section {
          Toggle(isOn: $newReleases) {
            VStack(alignment: .leading, spacing: 2) {
              Text("New Release Notifications")
              Text("Get notified when an artist you follow releases something new. Checked on Wi-Fi only")
                .font(.footnote).foregroundStyle(.secondary)
            }
          }
          .onChange(of: newReleases) { _, value in
            Task { newReleases = await NewReleaseNotifier.shared.setEnabled(value) }
          }
        }
      }
      if section == .audioQuality {
        Section { NavigationLink("Equalizer") { EqualizerView() } }
      }
      if section == .playback { CrossfadeSection() }
      AmberExtraSettings(section: section)
      if section == .yourData { SettingsBackupSection() }
      if section == .about {
        Section {
          Text(versionText).accessibilityIdentifier("appVersion")
        }
        Section { DiagnosticsShareRow() } footer: { Text("Share the log of the last unexpected closes") }
      }
    }
    .navigationTitle(LocalizedStringKey(section.title))
    .navigationBarTitleDisplayMode(.inline)
    .navigationDestination(isPresented: $showLibraryTransfer) { LibraryTransferSettingsView() }
    .onDisappear { app.save() }
  }

  private var matchingExtras: [AmberSettingsSection] {
    let words = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !effectsOnly, !words.isEmpty else { return [] }
    return AmberSettingsSection.visible.filter { $0.extraKeywords.contains(words) }
  }

  private var sectionList: some View {
    Section {
      ForEach(AmberSettingsSection.visible) { section in
        NavigationLink { sectionPage(section) } label: {
          VStack(alignment: .leading, spacing: 4) {
            Label(LocalizedStringKey(section.title), systemImage: section.systemImage)
            Text(LocalizedStringKey(section.summary)).font(.caption).foregroundStyle(.secondary)
          }.padding(.vertical, 3)
        }.accessibilityIdentifier("settings-section-" + section.rawValue)
      }
    } header: {
      Text("Settings")
    }
  }

  var body: some View {
    Form {
      NativeSearchBar(text: $query, focus: $searchFocused,
        placeholder: effectsOnly ? "Search audio effects" : "Search settings")
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        .listRowBackground(Color.clear)
      if browsing {
        sectionList
      } else {
        ForEach(groups) { group in settingsGroup(group) }
        ForEach(matchingExtras) { section in AmberExtraSettings(section: section) }
        if groups.isEmpty && matchingExtras.isEmpty { ContentUnavailableView.search(text: query) }
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(effectsOnly ? "Audio effects" : "Settings").navigationBarTitleDisplayMode(.large)
    .navigationDestination(isPresented: $showLibraryTransfer) { LibraryTransferSettingsView() }
    .toolbar {
      if !effectsOnly {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            app.save()
            if let onClose { onClose() }
            else { dismiss() }
          }
        }
      }
    }
    .onDisappear {
      searchFocused = false
      app.save()
    }
    .alert("Clear song cache?", isPresented: $confirmClearCache) {
      Button("Cancel", role: .cancel) {}
      Button("Clear", role: .destructive, action: clearCache)
    } message: {
      Text(
        "Cached songs will stream again the next time you play them. Downloads and imported files will be kept."
      )
    }
    .alert(
      "Couldn’t clear song cache",
      isPresented: Binding(get: { cacheError != nil }, set: { if !$0 { cacheError = nil } })
    ) {
      Button("OK", role: .cancel) { cacheError = nil }
    } message: {
      Text(cacheError ?? "")
    }
  }

  private func settingsGroup(_ group: SettingsCardGroup) -> some View {
    Section {
      ForEach(group.controls) { control in settingsControl(control) }
    } header: {
      if let title = group.title { Text(LocalizedStringKey(title)) }
    }
  }

  @ViewBuilder
  private func settingsControl(_ control: SettingsControl) -> some View {
    if let path = control.togglePath {
      settingsToggle(control, value: setting(path))
    } else {
      switch control {
      case .account:
        navigationRow(control) { AccountIntegrationsSettingsView() }
      case .sources:
        navigationRow(control) { SourcesView() }
      case .downloads:
        navigationRow(control) { DownloadsView() }
      case .replay:
        navigationRow(control) { ReplayView() }
      case .libraryTransfer:
        Button {
          searchFocused = false
          showLibraryTransfer = true
        } label: {
          HStack(spacing: 12) {
            SettingsCardLabel(control: control)
            chevron
          }.frame(minHeight: 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("settings-" + control.id)
      case .lyricsSources:
        navigationRow(control) { LyricsSourcesSettingsView() }
      case .musicHaptics:
        navigationRow(control) { MusicHapticsSettingsView() }
      case .audioEffects:
        navigationRow(control) { SettingsView(showLogin: $showLogin, effectsOnly: true) }
      case .effectsShortcut:
        settingsToggle(control, value: Binding(
          get: { app.settings.showsPlayerEffects },
          set: { app.settings.playerEffectsButton = $0; app.save() }))
      case .resetAudio:
        Button { player.resetSound() } label: {
          SettingsCardLabel(control: control)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("settings-" + control.id)
      case .lyricsBlur:
        settingsToggle(
          control,
          value: Binding(
            get: { app.settings.lyricsBlur ?? true },
            set: {
              app.settings.lyricsBlur = $0
              app.save()
            }))
      case .wifiOnlyDownloads:
        settingsToggle(
          control,
          value: Binding(
            get: { app.settings.wifiOnlyDownloads ?? true },
            set: {
              app.settings.wifiOnlyDownloads = $0
              app.save()
            }))
      case .effect(let effect):
        settingsToggle(
          control,
          value: Binding(
            get: { player.effects.contains(effect.id) },
            set: { enabled in
              if player.effects.contains(effect.id) != enabled { player.toggleEffect(effect.id) }
            }))
      case .speed:
        settingsSlider(
          control,
          value: Binding(
            get: { Double(player.speed) }, set: { player.speed = Float($0) }),
          range: 0.5...2, step: 0.25, label: "\(player.speed)×")
      case .pitch:
        settingsSlider(
          control,
          value: Binding(
            get: { Double(player.pitch) }, set: { player.pitch = Int($0.rounded()) }),
          range: -12...12, step: 1,
          label: player.pitch > 0 ? "+\(player.pitch)" : "\(player.pitch)")
      case .theme:
        VStack(alignment: .leading, spacing: 10) {
          SettingsCardLabel(control: control)
          Picker("Theme", selection: setting(\.theme)) {
            ForEach([ThemeChoice.system, .light, .dark], id: \.self) {
              Text(LocalizedStringKey($0.rawValue.capitalized)).tag($0)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .padding(.leading, 41)
        }
        .padding(.vertical, 4)
      case .accentColor:
        navigationRow(control) { AccentColorSettingsView() }
      case .clearCache:
        Button {
          searchFocused = false
          confirmClearCache = true
        } label: {
          HStack(spacing: 12) {
            SettingsCardLabel(control: control)
            if clearingCache {
              ProgressView()
            } else if cacheCleared {
              Image(systemName: "checkmark").accessibilityLabel("Song cache cleared")
            } else {
              chevron
            }
          }.frame(minHeight: 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(clearingCache)
      default:
        EmptyView()
      }
    }
  }

  private var chevron: some View {
    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
      .foregroundStyle(.tertiary).accessibilityHidden(true)
  }

  private func navigationRow<Destination: View>(
    _ control: SettingsControl, @ViewBuilder destination: () -> Destination
  ) -> some View {
    NavigationLink(destination: destination()) {
      SettingsCardLabel(control: control)
    }.buttonStyle(.plain).accessibilityIdentifier("settings-" + control.id)
  }

  private func settingsToggle(_ control: SettingsControl, value: Binding<Bool>) -> some View {
    Toggle(isOn: value) { SettingsCardLabel(control: control) }
      .toggleStyle(.switch)
      .accessibilityIdentifier("settings-" + control.id)
  }

  private func settingsSlider(
    _ control: SettingsControl, value: Binding<Double>, range: ClosedRange<Double>,
    step: Double, label: String
  ) -> some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        SettingsCardLabel(control: control)
        Text(label).font(.amber(size: 16)).monospacedDigit()
      }
      Slider(value: value, in: range, step: step).tint(app.accentColor)
        .accessibilityLabel(control.title).accessibilityValue(label)
        .accessibilityIdentifier("settings-" + control.id)
        .padding(.top, 8).padding(.leading, 41)
    }
  }

  private func setting<Value>(_ path: WritableKeyPath<Settings, Value>) -> Binding<Value> {
    Binding(
      get: { app.settings[keyPath: path] },
      set: {
        app.settings[keyPath: path] = $0
        app.save()
      })
  }

  private func clearCache() {
    guard !clearingCache else { return }
    clearingCache = true
    cacheCleared = false
    Task { @MainActor in
      defer { clearingCache = false }
      do {

        try AudioCacheStore().clear()
        cacheCleared = true
      } catch { cacheError = error.localizedDescription }
    }
  }

}

private struct AccentColorSettingsView: View {
  @Environment(AppModel.self) private var app
  private enum Preset: String, CaseIterable, Identifiable {
    case blue = "Blue", purple = "Purple", pink = "Pink", red = "Red"
    case orange = "Orange", yellow = "Yellow", green = "Green", teal = "Teal"
    var id: Self { self }
    var color: Color {
      switch self {
      case .blue: .blue
      case .purple: .purple
      case .pink: .pink
      case .red: .red
      case .orange: .orange
      case .yellow: .yellow
      case .green: .green
      case .teal: .teal
      }
    }
  }
  var body: some View {
    Form {
      Section {
        ForEach(Preset.allCases) { preset in
          Button {
            app.settings.accentColor = preset == .blue ? nil : AppAccentColor(color: preset.color)
            app.save()
          } label: {
            HStack(spacing: 12) {
              Circle().fill(preset.color).frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
              Text(LocalizedStringKey(preset.rawValue)).foregroundStyle(.primary)
              if preset == .blue { Text("Default").font(.subheadline).foregroundStyle(.secondary) }
              Spacer()
              if selected(preset) { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }.contentShape(Rectangle())
          }.accessibilityIdentifier("accent-preset-" + preset.rawValue.lowercased())
            .accessibilityAddTraits(selected(preset) ? .isSelected : [])
        }
      }
      Section {
        ColorPicker("Custom color", selection: Binding(
          get: { app.settings.accentColor?.color ?? .blue },
          set: { color in
            guard let chosen = AppAccentColor(color: color) else { return }
            app.settings.accentColor = chosen
            app.save()
          }), supportsOpacity: false)
          .accessibilityIdentifier("accent-custom-color")
        Button("Reset to blue") {
          app.settings.accentColor = nil
          app.save()
        }.accessibilityIdentifier("settings-resetAccentColor")
      } footer: {
        Text("Controls adjust your accent color for contrast. Neutral colors can switch between black and white.")
      }
    }.navigationTitle("Accent color").navigationBarTitleDisplayMode(.inline)
      .tint(app.accentColor)
  }
  private func selected(_ preset: Preset) -> Bool {
    if preset == .blue { return app.settings.accentColor == nil }
    return app.settings.accentColor == AppAccentColor(color: preset.color)
  }
}

enum AmberSettingsSection: String, CaseIterable, Identifiable {
  case sources, audioQuality, playback, downloads, appearance, account, advanced, yourData, about
  var id: String { rawValue }
  static var visible: [AmberSettingsSection] { allCases.filter { $0 != .advanced } }
  var title: String {
    switch self {
    case .sources: "Sources"
    case .account: "Account & Integrations"
    case .audioQuality: "Sound & Quality"
    case .downloads: "Downloads & Storage"
    case .playback: "Playback"
    case .appearance: "Appearance"
    case .yourData: "Your Data & Backup"
    case .advanced: "Advanced Options"
    case .about: "About & Updates"
    }
  }
  var summary: String {
    switch self {
    case .sources: "Addons, source order, renewal and your libraries"
    case .audioQuality: "Requested quality, decoded format, effects and device output"
    case .playback: "Queue, transitions, speed and background playback"
    case .downloads: "Offline quality, local folders and temporary storage"
    case .appearance: "Player, lyrics, language and visual preferences"
    case .account: "Sign-in, sharing and connected services"
    case .advanced: "Models, analysis, performance and version alignment"
    case .yourData: "Listening history, export and importing a backup"
    case .about: "Installed build, latest release and installation"
    }
  }
  var systemImage: String {
    switch self {
    case .sources: "square.stack.3d.up"
    case .account: "person.crop.circle"
    case .audioQuality: "waveform"
    case .downloads: "arrow.down.circle"
    case .playback: "play.circle"
    case .appearance: "paintbrush"
    case .yourData: "externaldrive"
    case .advanced: "gearshape.2"
    case .about: "info.circle"
    }
  }
}

private struct SettingsCardGroup: Identifiable {
  let id: String
  let title: String?
  var controls: [SettingsControl]

  func filtered(by query: String) -> Self? {
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return self }
    var result = self
    result.controls = controls.filter { control in
      ([title, control.title, control.subtitle, control.keywords].compactMap { $0 })
        .contains { $0.localizedStandardContains(query) }
    }
    return result.controls.isEmpty ? nil : result
  }
}

private enum SettingsControl: Hashable, Identifiable {
  case account, sources, autoplay, musicHaptics, speed, pitch, theme, accentColor, reduceAnimation, reduceBlur
  case audioEffects, effectsShortcut, resetAudio, libraryTransfer
  case fullBleedArtwork, animatedCanvas, canvasOverCellular, syncedLyrics, lyricsBlur, lyricsSources
  case downloads, clearCache, replay, swipeToNext, hideVolumeBar, showNerdStats, wifiOnlyDownloads
  case effect(AudioEffectOption)

  var id: String {
    if case .effect(let effect) = self { return "effect-" + effect.id }
    return String(describing: self)
  }
  var title: String {
    switch self {
    case .account: "Account & Integrations"
    case .sources: "Sources"
    case .autoplay: "Autoplay"
    case .musicHaptics: "Music Haptics"
    case .audioEffects: "Audio effects"
    case .effectsShortcut: "Show effects in player"
    case .resetAudio: "Reset audio settings"
    case .speed: "Playback Speed"
    case .pitch: "Pitch"
    case .theme: "Theme"
    case .accentColor: "Accent color"
    case .reduceAnimation: "Reduce Animation"
    case .reduceBlur: "Reduce Dynamic Blur"
    case .fullBleedArtwork: "Full-Screen Cover Art"
    case .animatedCanvas: "Animated Cover Art"
    case .canvasOverCellular: "Play Animated Cover over Cellular"
    case .syncedLyrics: "Synced Lyrics"
    case .lyricsBlur: "Blur Unfocused Lyrics"
    case .lyricsSources: "Lyrics Sources"
    case .downloads: "Downloads"
    case .wifiOnlyDownloads: "Download over Wi-Fi Only"
    case .clearCache: "Clear Song Cache"
    case .replay: "Replay"
    case .libraryTransfer: "Import / Export"
    case .swipeToNext: "Play Next on Swipe"
    case .hideVolumeBar: "Hide Volume Bar"
    case .showNerdStats: "Show stats for nerds"
    case .effect(let effect): effect.label
    }
  }
  var subtitle: String? {
    switch self {
    case .sources: "YouTube Music and local files"
    case .autoplay: "Continue with related songs when the queue ends"
    case .musicHaptics: "Feel the rhythm through tactile feedback"
    case .audioEffects: "Effects, speed & pitch"
    case .effectsShortcut: "Shows the Audio shortcut in the player. Your audio settings stay active."
    case .pitch: "Semitones"
    case .reduceAnimation: "Freezes the main player's gradient instead of drifting"
    case .reduceBlur: "Reduces blur in the player and lyrics"
    case .fullBleedArtwork: "Runs the cover to the edges of the player instead of a square sleeve"
    case .animatedCanvas: "Plays the looping video some releases ship instead of a still sleeve"
    case .syncedLyrics: "Lights up the words on the player as they’re sung"
    case .lyricsBlur: "Keeps the spotlight on the current line"
    case .replay: "Your top songs, artists, albums and genres"
    case .libraryTransfer: "Save or merge your music library"
    case .hideVolumeBar: "Removes the volume slider from the main player"
    case .showNerdStats: "Codec, bitrate and sample rate on the player"
    case .effect(let effect): effect.group.rawValue
    default: nil
    }
  }
  var keywords: String {
    switch self {
    case .account: "YouTube Music sign in login account ListenBrainz scrobble token"
    case .libraryTransfer: "library bibliothèque import export backup sauvegarde restore restaurer Apple Music JSON playlists"
    case .speed: "vitesse tempo"
    case .pitch: "tonalité hauteur"
    case .musicHaptics: "haptics musique tactile vibration rhythm rythme"
    case .audioEffects, .effectsShortcut, .resetAudio:
      "MusicPlay audio effects effets vitesse tempo pitch tonalité hauteur "
        + AudioEffectOption.all.map { $0.label + " " + $0.group.rawValue }.joined(separator: " ")
    case .theme: "dark mode light mode system"
    case .accentColor: "accent couleur color bleu blue rose pink violet purple vert green"
    case .reduceAnimation: "motion"
    case .reduceBlur: "blur performance"
    case .animatedCanvas: "canvas video cellular"
    case .canvasOverCellular: "canvas cellular"
    case .syncedLyrics: "lyrics paroles blur sources LRCLIB lrc.red"
    case .lyricsSources: "providers order LRCLIB lrc.red paroles"
    case .clearCache: "cached storage clear delete songs"
    case .wifiOnlyDownloads: "wi-fi cellular mobile metered offline"
    case .swipeToNext: "swipe queue next"
    default: ""
    }
  }
  var icon: String? {
    switch self {
    case .account: "person.crop.circle"
    case .sources: "antenna.radiowaves.left.and.right"
    case .autoplay: "infinity"
    case .audioEffects, .effectsShortcut, .effect: "waveform.path"
    case .resetAudio: "arrow.counterclockwise"
    case .speed: "speedometer"
    case .pitch: "music.note"
    case .theme: "circle.lefthalf.filled"
    case .accentColor, .musicHaptics, .libraryTransfer: nil
    case .reduceAnimation: "figure.walk.motion"
    case .reduceBlur, .lyricsBlur: "circle.dotted"
    case .fullBleedArtwork: "arrow.up.left.and.arrow.down.right"
    case .animatedCanvas: "livephoto"
    case .syncedLyrics: "quote.bubble"
    case .lyricsSources: "globe"
    case .downloads: "arrow.down.circle"
    case .clearCache: "trash"
    case .replay: "clock.arrow.circlepath"
    case .swipeToNext: "text.badge.plus"
    case .hideVolumeBar: "speaker.slash"
    case .showNerdStats: "chart.bar"
    case .canvasOverCellular, .wifiOnlyDownloads: nil
    }
  }
  var isSubrow: Bool { self == .canvasOverCellular || self == .wifiOnlyDownloads }
  var togglePath: WritableKeyPath<Settings, Bool>? {
    switch self {
    case .autoplay: \.autoplay
    case .reduceAnimation: \.reduceAnimation
    case .reduceBlur: \.reduceBlur
    case .fullBleedArtwork: \.fullBleedArtwork
    case .animatedCanvas: \.animatedCanvas
    case .canvasOverCellular: \.canvasOverCellular
    case .syncedLyrics: \.syncedLyrics
    case .swipeToNext: \.swipeToNext
    case .hideVolumeBar: \.hideVolumeBar
    case .showNerdStats: \.showNerdStats
    default: nil
    }
  }
}

private struct SettingsCardLabel: View {
  @Environment(AppModel.self) private var app
  let control: SettingsControl
  private var subtitle: String? {
    switch control {
    case .swipeToNext:
      app.settings.swipeToNext
        ? "Swiping a song plays it next"
        : "When disabled, swiping adds the song to the end of the queue"
    case .downloads: "\(app.downloads.count) tracks"
    default: control.subtitle
    }
  }
  private var glyph: SettingsGlyph.Kind {
    switch control {
    case .account: .person
    case .sources: .sources
    case .autoplay: .swipe
    case .musicHaptics: .haptics
    case .audioEffects, .effectsShortcut, .effect: .equalizer
    case .resetAudio: .dontRepeat
    case .speed: .speed
    case .pitch: .musicOnly
    case .theme: .theme
    case .accentColor: .accent
    case .reduceAnimation: .reduceMotion
    case .reduceBlur, .lyricsBlur: .reduceBlur
    case .fullBleedArtwork: .fullBleed
    case .animatedCanvas: .canvas
    case .canvasOverCellular: .cellular
    case .syncedLyrics: .lyrics
    case .lyricsSources: .lyricsSources
    case .downloads: .download
    case .wifiOnlyDownloads: .wifi
    case .clearCache: .clearSongs
    case .replay: .replay
    case .libraryTransfer: .importData
    case .swipeToNext: .swipe
    case .hideVolumeBar: .hideVolume
    case .showNerdStats: .nerd
    }
  }
  var body: some View {
    SettingsLine(
      glyph: glyph, title: control.title, subtitle: subtitle,
      badge: control == .wifiOnlyDownloads && !app.downloadsAllowedNow ? "Blocking" : nil
    ) {
      EmptyView()
    }
  }
}

private struct AccountSynchronizationFailuresView: View {
  @Environment(AppModel.self) private var app
  @State private var retrying = false
  var body: some View {
    List {
      Section {
        ForEach(app.accountSyncFailedSongs) { song in
          HStack(spacing: 12) {
            Artwork(url: song.thumbnailURL, radius: 5).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
              Text(song.title).lineLimit(2)
              Text(song.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
          }
        }
      } footer: {
        Text("These recordings remain in Amber. YouTube Music has not confirmed their addition to your library.")
      }
      Section {
        Button("Retry synchronization") {
          retrying = true
          Task {
            await app.retryAccountSongSynchronization()
            retrying = false
          }
        }.disabled(retrying || app.accountSyncFailedSongs.isEmpty)
      }
    }.navigationTitle("Library synchronization").navigationBarTitleDisplayMode(.inline)
  }
}

private struct AccountIntegrationsSettingsView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.colorScheme) private var colorScheme
  @State private var editToken = false
  @State private var tokenDraft = ""
  @State private var confirmSignOut = false
  @State private var signingOut = false
  @State private var sessionError: String?
  @State private var showLogin = false

  private var connected: Bool {
    app.settings.listenBrainzEnabled
      && !app.settings.listenBrainzToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    Form {
      Section {
        Button { showLogin = true } label: {
          HStack(spacing: 14) {
            AsyncImage(url: app.accountProfile?.thumbnailURL) { phase in
              if let image = phase.image { image.resizable().scaledToFill() }
              else { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary) }
            }.frame(width: 48, height: 48).clipShape(Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
              Text(app.accountProfile?.name ?? String(localized: "YouTube Music account"))
                .font(.headline).lineLimit(1)
              Text(accountSubtitle).font(.subheadline)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if app.accountProfileLoading { ProgressView().accessibilityLabel("Loading account") }
          }
        }.disabled(signingOut)
          .accessibilityIdentifier("settings-youtube-account")
        if let error = app.accountProfileError {
          Text(error).font(.footnote).foregroundStyle(.secondary)
          Button("Retry") { Task { await app.loadAccount(force: true) } }
            .accessibilityIdentifier("settings-account-retry")
        }
        if let sessionError { Text(sessionError).font(.footnote).foregroundStyle(.secondary) }
        if app.signedIn, !app.accountSyncFailedSongs.isEmpty {
          NavigationLink("Songs awaiting synchronization") { AccountSynchronizationFailuresView() }
        }
        if app.signedIn {
          Button("Sign out", role: .destructive) { confirmSignOut = true }.disabled(signingOut)
        }
      }
      Section {
        HStack(spacing: 12) {
          Button(action: openToken) {
            accountLabel(icon: "cloud", title: "ListenBrainz", subtitle: connected ? "Connected" : "Enter token to enable")
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("settings-listenbrainz-token")
          Toggle("ListenBrainz", isOn: Binding(
            get: { app.settings.listenBrainzEnabled },
            set: { value in
              if value && app.settings.listenBrainzToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                openToken()
              } else { app.settings.listenBrainzEnabled = value; app.save() }
            }))
            .labelsHidden().toggleStyle(.switch).fixedSize()
            .accessibilityIdentifier("settings-listenbrainz-enabled")
        }
        if connected {
          Toggle(isOn: Binding(
            get: { app.settings.listenBrainzPrimaryArtistOnly ?? false },
            set: { app.settings.listenBrainzPrimaryArtistOnly = $0; app.save() })) {
              accountLabel(icon: "waveform", title: "Only scrobble primary artist",
                subtitle: "Use the first artist when a track credits multiple artists")
            }.toggleStyle(.switch).accessibilityIdentifier("settings-listenbrainz-primary")
        }
      } header: { Text("Scrobbling") }
      footer: { Text("Scrobble your listens to ListenBrainz.") }
    }
    .navigationTitle("Account & Integrations").navigationBarTitleDisplayMode(.large)
    .fullScreenCover(isPresented: $showLogin) { YouTubeLoginView() }
    .task(id: app.signedIn) { await app.loadAccount() }
    .alert("Sign out?", isPresented: $confirmSignOut) {
      Button("Cancel", role: .cancel) {}
      Button("Sign out", role: .destructive) {
        signingOut = true
        Task { @MainActor in
          do { try await app.setYouTubeSession(nil) }
          catch { sessionError = error.localizedDescription }
          signingOut = false
        }
      }
    } message: {
      Text("Sign out of YouTube Music? Your downloads and local files will stay on this device.")
    }
    .alert("ListenBrainz token", isPresented: $editToken) {
      SecureField("API token", text: $tokenDraft).textInputAutocapitalization(.never)
        .autocorrectionDisabled()
      Button("Save") {
        app.settings.listenBrainzToken = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        app.save()
        tokenDraft = ""
      }
      Button("Cancel", role: .cancel) { tokenDraft = "" }
    } message: {
      Text("Paste your ListenBrainz user token to enable scrobbling.")
    }
    .onDisappear {
      tokenDraft = ""
      app.save()
    }
  }

  private func openToken() {
    tokenDraft = app.settings.listenBrainzToken
    editToken = true
  }
  private var accountSubtitle: String {
    if let email = app.accountProfile?.email, !email.isEmpty { return email }
    return app.signedIn ? String(localized: "YouTube Music account")
      : String(localized: "Sign in")
  }
  private func accountLabel(icon: String, title: String, subtitle: String) -> some View {
    HStack(spacing: 14) {
      Image(systemName: icon).frame(width: 22).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(LocalizedStringKey(title)).font(.body)
        Text(LocalizedStringKey(subtitle)).font(.subheadline).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }
  }

}

struct SettingsRow: View {
  let icon: String, title: String, detail: String
  var body: some View {
    HStack {
      Image(systemName: icon).frame(width: 25)
      Text(title)
      Spacer()
      Text(detail).foregroundStyle(.secondary)
    }
  }
}
struct SourcesView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.colorScheme) private var colorScheme
  @State private var editor: AudioSourceEditorTarget?
  @State private var error: String?
  private var sources: AudioSourceRegistry { app.audioSources }
  var body: some View {
    Form {
      Section {
        ForEach(Array(sources.configurations.enumerated()), id: \.element.id) { index, config in
          sourceRow(config, position: index + 1)
        }
        HStack(spacing: 12) {
          number(sources.configurations.count + 1)
          Image(systemName: "play.circle").frame(width: 22).accessibilityHidden(true)
          label("YouTube Music", detail: "Lossy · Full catalogue · Radio")
          Text("Always on").font(.subheadline).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
        Button { editor = AudioSourceEditorTarget(config: nil) } label: {
          Label("Add addon", systemImage: "plus")
        }.accessibilityIdentifier("addAudioSource")
      } header: { Text("Sources, tried in this order") }
      footer: { Text("Amber keeps the selected recording. A title match never replaces it automatically.") }
      if let message = sources.storageError {
        Section { Text(message).font(.footnote).foregroundStyle(.red) }
      }
      Section("On this device") {
        HStack(spacing: 14) {
          Image(systemName: "folder").frame(width: 22).accessibilityHidden(true)
          label("Local Music", detail: "\(app.localSongs.count) tracks")
        }
      }
    }
      .navigationTitle("Sources").navigationBarTitleDisplayMode(.large)
      .task(id: sources.revision) { await sources.refreshHealth() }
      .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { _ in
        Task { await sources.refreshHealth() }
      }
      .sheet(item: $editor) { target in
        AudioSourceEditor(config: target.config).environment(app)
      }
      .alert("Audio source", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("OK", role: .cancel) { error = nil }
      } message: { Text(error ?? "") }
  }
  private func sourceRow(_ config: AudioSourceConfiguration, position: Int) -> some View {
    HStack(spacing: 0) {
      Button { editor = AudioSourceEditorTarget(config: config) } label: {
        HStack(spacing: 0) {
          number(position)
          Image(systemName: "puzzlepiece.extension").frame(width: 22).padding(.trailing, 14).accessibilityHidden(true)
          label(config.displayName, detail: sources.awaitsOutput(config)
            ? AudioSourceFailure.needsOutput.localizedDescription
            : (sources.health[config.id] ?? "Checking…"))
        }.opacity(config.enabled && !sources.awaitsOutput(config) ? 1 : 0.4)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("editAudioSource-" + config.id)
      Toggle("Enable " + config.displayName, isOn: Binding(
        get: { sources.configuration(for: config.id)?.enabled ?? false },
        set: { value in change { try sources.setEnabled(config.id, value) } }
      )).labelsHidden().toggleStyle(.switch).padding(.leading, 8)
      Image(systemName: "line.3.horizontal").frame(width: 20, height: 20)
        .padding(.leading, 8).frame(minWidth: 28, minHeight: 44)
        .draggable(config.id).accessibilityLabel("Reorder " + config.displayName)
        .accessibilityAction(named: "Move up") { move(config.id, to: max(0, position - 2)) }
        .accessibilityAction(named: "Move down") { move(config.id, to: min(sources.configurations.count - 1, position)) }
    }.frame(minHeight: 44)
      .dropDestination(for: String.self) { ids, _ in
        guard let id = ids.first, sources.configuration(for: id) != nil else { return false }
        move(id, to: position - 1)
        return true
      }
  }
  private func move(_ id: String, to index: Int) {
    var ids = sources.configurations.map(\.id)
    guard let old = ids.firstIndex(of: id), old != index else { return }
    ids.remove(at: old)
    ids.insert(id, at: min(max(0, index), ids.count))
    change { try sources.reorder(ids) }
  }
  private func change(_ action: () throws -> Void) {
    do { try action() } catch { self.error = error.localizedDescription }
  }
  private func number(_ value: Int) -> some View {
    Text("\(value)").font(.amber(size: 16)).foregroundStyle(.secondary).frame(width: 18)
      .padding(.trailing, 6)
  }
  private func label(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(LocalizedStringKey(title)).font(.body).lineLimit(1)
      Text(LocalizedStringKey(detail)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct AudioSourceEditorTarget: Identifiable {
  let config: AudioSourceConfiguration?
  var id: String { config?.id ?? "new" }
}

private struct AudioSourceEditor: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  let config: AudioSourceConfiguration?
  @State private var address = ""
  @State private var status: String?
  @State private var busy = false
  @State private var remove = false
  @State private var request: Task<Void, Never>?
  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("https://my-addon.example.com", text: $address)
            .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never)
            .autocorrectionDisabled().privacySensitive()
            .accessibilityIdentifier("audioSourceAddress")
        } footer: { Text("Connect an audio addon using its server address.") }
        if busy { Section { ProgressView() } }
        if let status {
          Section { Text(status).font(.footnote).foregroundStyle(.secondary)
            .accessibilityIdentifier("audioSourceStatus") }
        }
        Section {
          editorButton("Test", identifier: "testAudioSource") { run(save: false) }
          editorButton("Save", identifier: "saveAudioSource") { run(save: true) }
        }
        if config != nil {
          Section { Button("Remove source", role: .destructive) { remove = true }.disabled(busy) }
        }
      }.scrollDismissesKeyboard(.interactively)
        .navigationTitle(config?.displayName ?? "Add addon").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .alert("Remove source?", isPresented: $remove) {
          Button("Cancel", role: .cancel) {}
          Button("Remove source", role: .destructive) {
            guard let config else { return }
            do { try app.audioSources.remove(config.id); dismiss() }
            catch { status = error.localizedDescription }
          }
        } message: { Text("Tracks already downloaded stay on this device.") }
    }.presentationDetents([.medium, .large])
      .onAppear { address = config?.baseURL ?? "" }
      .onChange(of: address) { _, _ in request?.cancel(); busy = false; status = nil }
      .onDisappear { request?.cancel() }
  }
  private func editorButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
    Button(LocalizedStringKey(title), action: action)
      .disabled(busy || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      .accessibilityIdentifier(identifier)
  }
  private func run(save: Bool) {
    request?.cancel()
    busy = true
    status = nil
    let input = address
    request = Task {
      defer { if !Task.isCancelled { busy = false } }
      do {
        let found = try await app.audioSources.identify(input, existing: config)
        try Task.checkCancellation()
        guard address == input else { return }
        if save { try app.audioSources.save(found); dismiss() }
        else { status = "Connected · " + found.displayName }
      } catch is CancellationError {} catch {
        guard !Task.isCancelled, address == input else { return }
        status = error.localizedDescription
      }
    }
  }
}

struct DownloadsView: View {
  @Environment(AppModel.self) private var app
  var onAccount: (() -> Void)? = nil
  var initialCollectionID: String? = nil
  @State private var showTransfers = false
  @State private var showSettings = false
  @State private var showLogin = false
  private var hasTransfers: Bool {
    app.downloadSongs.keys.contains { app.downloadStates[$0] != .complete }
  }
  var body: some View {
    DownloadedMusicView(initialCollectionID: initialCollectionID,
      onTransfers: hasTransfers ? { showTransfers = true } : nil)
    .fullScreenCover(isPresented: $showTransfers) {
      NavigationStack {
        DownloadTransfersView().toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") { showTransfers = false }
          }
        }
      }
    }
    .fullScreenCover(isPresented: $showSettings) {
      NavigationStack { SettingsView(showLogin: $showLogin, onClose: { showSettings = false }) }
    }
    .sheet(isPresented: $showLogin) { YouTubeLoginView() }
  }
}

struct DownloadTransfersView: View {
  @Environment(AppModel.self) var app
  @Environment(PlayerModel.self) var player
  private var pendingIDs: [String] {
    app.downloadSongs.keys.filter { app.downloadStates[$0] != .complete }.sorted {
      (app.downloadSongs[$0]?.title ?? "") < (app.downloadSongs[$1]?.title ?? "")
    }
  }
  var body: some View {
    List {
      if !pendingIDs.isEmpty {
        Section("Transfers") {
          ForEach(pendingIDs, id: \.self) { id in
            if let song = app.downloadSongs[id], let status = app.downloadStates[id] {
              VStack(alignment: .leading, spacing: 8) {
                Text(song.title).font(.headline)
                Text(song.artist).font(.caption).foregroundStyle(.secondary)
                switch status {
                case .queued:
                  HStack {
                    ProgressView()
                    Text("Preparing download…")
                    Spacer()
                    Button("Cancel") { app.cancelDownload(id) }
                  }
                case .downloading(let progress):
                  ProgressView(value: progress)
                  HStack {
                    Text("\(Int(progress * 100))%").monospacedDigit()
                    Spacer()
                    Button("Cancel") { app.cancelDownload(id) }
                  }
                case .failed(let message):
                  Text(message).font(.caption).foregroundStyle(.red)
                  retryActions(id)
                case .cancelled:
                  Text("Cancelled").font(.caption).foregroundStyle(.secondary)
                  retryActions(id)
                case .complete: EmptyView()
                }
              }.padding(.vertical, 4).buttonStyle(.borderless)
            }
          }
        }
      }
    }
    .overlay {
      if pendingIDs.isEmpty {
        ContentUnavailableView(
          "No transfers", systemImage: "arrow.down.circle",
          description: Text("Your downloads are up to date."))
      }
    }
    .navigationTitle("Transfers")
  }
  private func retryActions(_ id: String) -> some View {
    HStack {
      Button("Retry") { app.retryDownload(id) }
      Spacer()
      Button("Dismiss") { app.dismissDownload(id) }
    }
  }
}

struct YouTubeLoginView: View {
  @Environment(AppModel.self) var app
  @Environment(\.dismiss) var dismiss
  @State private var captureRequest = 0
  @State private var connecting = false
  @State private var error: String?
  var body: some View {
    NavigationStack {
      LoginWebView(captureRequest: captureRequest, pageReady: { _ in },
        pageFailed: { error = $0; connecting = false }, captureStarted: { connecting = true }) { session in
        guard let session else {
          error = String(localized: "Choose your YouTube Music profile before continuing.")
          connecting = false
          return
        }
        Task {
          do {
            let verification = InnertubeClient(
              sessionCookie: { session.cookie }, sessionIdentity: { session.identity })
            _ = try await MusicRepository(api: verification).account()
            try await app.setYouTubeSession(session)
            dismiss()
          } catch {
            self.error = error.localizedDescription
            connecting = false
          }
        }
      }
      .navigationTitle("YouTube Music").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(connecting)
        }
        ToolbarItem(placement: .confirmationAction) {
          if connecting { ProgressView() }
        }
      }
      .alert("YouTube Music", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("Retry") { error = nil; captureRequest += 1 }
        Button("OK") { error = nil }
      } message: { Text(error ?? "") }
    }
  }
}
struct LoginWebView: UIViewRepresentable {
  let captureRequest: Int
  let pageReady: (Bool) -> Void
  var pageFailed: (String) -> Void = { _ in }
  var captureStarted: () -> Void = {}
  let completed: (YouTubeAccountSession?) -> Void
  #if DEBUG
    @MainActor private static var publicPageForAudit: URL? {
      let arguments = ProcessInfo.processInfo.arguments
      if arguments.contains("--ui-test-youtube-music-explore") {
        return URL(string: "https://music.youtube.com/explore")
      }
      if arguments.contains("--ui-test-youtube-music-home") {
        return URL(string: "https://music.youtube.com/")
      }
      return nil
    }
  #endif

  static func isMusicPage(_ url: URL?) -> Bool {
    url?.scheme == "https" && url?.host == "music.youtube.com"
  }

  static func allowsLoginNavigation(_ url: URL?) -> Bool {
    guard let url else { return false }
    return url.scheme == "https" || url.absoluteString == "about:blank"
  }

  static func musicPageUserAgent(for url: URL?, idiom: UIUserInterfaceIdiom = .phone) -> String? {
    guard isMusicPage(url), idiom == .phone else { return nil }
    return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
  }

  static func musicPageRejectsBrowser(_ text: String) -> Bool {
    let message = text.lowercased().replacingOccurrences(of: "’", with: "'")
    return (message.contains("browser") || message.contains("navigateur"))
      && (message.contains("not optimized") || message.contains("not optimised")
        || message.contains("not supported") || message.contains("pas optimisé")
        || message.contains("pas compatible") || message.contains("pas pris en charge"))
  }

  static func isMusicCookieDomain(_ domain: String) -> Bool {
    ["music.youtube.com", ".music.youtube.com", ".youtube.com"]
      .contains(domain.lowercased())
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }
  static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
    coordinator.automaticCapture?.cancel()
    uiView.navigationDelegate = nil
    uiView.stopLoading()
  }
  func makeUIView(context: Context) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.preferredContentMode = .mobile
    let view = WKWebView(frame: .zero, configuration: config)
    view.navigationDelegate = context.coordinator
    #if DEBUG
      if let publicPage = Self.publicPageForAudit {
        view.load(URLRequest(url: publicPage))
        return view
      }
    #endif
    view.load(
      URLRequest(
        url: URL(
          string:
            "https://accounts.google.com/ServiceLogin?ltmpl=music&service=youtube&prompt=select_account&continue=https%3A%2F%2Fmusic.youtube.com%2F"
        )!))
    return view
  }
  func updateUIView(_ uiView: WKWebView, context: Context) {
    let coordinator = context.coordinator
    coordinator.parent = self
    guard captureRequest != coordinator.lastCapture else { return }
    coordinator.lastCapture = captureRequest
    Task { await coordinator.capture(uiView) }
  }
  final class Coordinator: NSObject, WKNavigationDelegate {
    var parent: LoginWebView
    var lastCapture = 0
    var automaticCapture: Task<Void, Never>?
    private var musicCompatibilityRetry: URL?
    private var useDesktopMusic = false
    init(_ parent: LoginWebView) { self.parent = parent }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
      preferences: WKWebpagePreferences,
      decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
      guard LoginWebView.allowsLoginNavigation(action.request.url) else {
        decisionHandler(.cancel, preferences)
        return
      }
      guard action.targetFrame?.isMainFrame != false else {
        decisionHandler(.allow, preferences)
        return
      }
      let isMusic = LoginWebView.isMusicPage(action.request.url)
      if !isMusic { useDesktopMusic = false }
      let agent = LoginWebView.musicPageUserAgent(for: action.request.url, idiom: webView.traitCollection.userInterfaceIdiom)
      if agent == nil { musicCompatibilityRetry = nil }
      preferences.preferredContentMode = agent != nil || useDesktopMusic ? .desktop : .mobile
      let agentChanged = webView.customUserAgent != agent
      if agentChanged {
        webView.customUserAgent = agent
      }
      let musicLink = LoginWebView.isMusicPage(action.request.url)
        && (action.navigationType == .linkActivated || action.targetFrame == nil)
      if (agentChanged || musicLink), action.request.httpMethod == nil || action.request.httpMethod == "GET" {
        var request = action.request
        request.setValue(agent, forHTTPHeaderField: "User-Agent")
        decisionHandler(.cancel, preferences)
        webView.load(request)
        return
      }
      decisionHandler(.allow, preferences)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
      automaticCapture?.cancel()
      parent.pageReady(false)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      guard let url = webView.url, LoginWebView.isMusicPage(url) else {
        parent.pageReady(false)
        return
      }
      automaticCapture?.cancel()
      automaticCapture = Task { [weak self, weak webView] in
        guard let self, let webView else { return }
        if let agent = LoginWebView.musicPageUserAgent(for: url, idiom: webView.traitCollection.userInterfaceIdiom) {
          let reportedAgent = try? await webView.evaluateJavaScript("navigator.userAgent") as? String
          guard !Task.isCancelled, webView.url == url else { return }
          if reportedAgent != agent, self.musicCompatibilityRetry == nil {
            self.musicCompatibilityRetry = url
            webView.customUserAgent = agent
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.setValue(agent, forHTTPHeaderField: "User-Agent")
            webView.load(request)
            return
          }
        }
        self.parent.pageReady(true)
        var sawSignedInPage = false
        #if DEBUG
          var sawPublicContent = false
        #endif
        for _ in 0..<60 {
          guard !Task.isCancelled, LoginWebView.isMusicPage(webView.url) else { return }
          let config = try? await webView.evaluateJavaScript(Self.identityScript) as? [String: Any]
          if config?["loggedIn"] as? Bool == true {
            sawSignedInPage = true
            if await self.capture(webView, reportFailure: false) { return }
          } else if webView.traitCollection.userInterfaceIdiom == .pad,
            let message = config?["browserMessage"] as? String,
            LoginWebView.musicPageRejectsBrowser(message),
            !Task.isCancelled, webView.url == url
          {
            #if DEBUG
              if LoginWebView.publicPageForAudit != nil {
                print("YT_PUBLIC_PAGE rejected=true desktop=\(self.useDesktopMusic) path=\(url.path)")
              }
            #endif
            if self.useDesktopMusic {
              self.parent.pageFailed(String(localized: "YouTube Music did not accept the browser on this iPad."))
            } else {
              self.useDesktopMusic = true
              webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
            }
            return
          }
          #if DEBUG
            if LoginWebView.publicPageForAudit != nil, !sawPublicContent, let config,
              config["loggedIn"] as? Bool != true,
              let visible = try? await webView.evaluateJavaScript("""
                [...document.querySelectorAll('ytmusic-shelf-renderer, ytmusic-carousel-shelf-renderer, ytmusic-grid-renderer')]
                  .some(node => node.getBoundingClientRect().height > 0 && node.innerText.trim().length > 0)
                """) as? Bool, visible, !Task.isCancelled, webView.url == url
            {
              sawPublicContent = true
              print("YT_PUBLIC_PAGE content=true rejected=false desktop=\(self.useDesktopMusic) path=\(url.path)")
            }
          #endif
          do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
        }
        if sawSignedInPage, !Task.isCancelled { self.parent.completed(nil) }
        #if DEBUG
          if LoginWebView.publicPageForAudit != nil, !Task.isCancelled {
            print("YT_PUBLIC_PAGE_OBSERVATION content=\(sawPublicContent) signedIn=\(sawSignedInPage) desktop=\(self.useDesktopMusic) path=\(url.path)")
          }
        #endif
      }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
      withError error: Error) {
      reportNavigationError(error)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
      reportNavigationError(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      parent.pageReady(false)
      webView.reload()
    }
    private func reportNavigationError(_ error: Error) {
      guard (error as NSError).code != NSURLErrorCancelled else { return }
      parent.pageReady(false)
      parent.pageFailed(error.localizedDescription)
    }
    @discardableResult
    func capture(_ webView: WKWebView, reportFailure: Bool = true) async -> Bool {
      guard !Task.isCancelled, LoginWebView.isMusicPage(webView.url),
        let config = try? await webView.evaluateJavaScript(Self.identityScript) as? [String: Any],
        config["loggedIn"] as? Bool == true
      else { if reportFailure && !Task.isCancelled { parent.completed(nil) }; return false }
      let now = Date()
      let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
      guard !Task.isCancelled, LoginWebView.isMusicPage(webView.url),
        let current = try? await webView.evaluateJavaScript(Self.identityScript) as? [String: Any],
        NSDictionary(dictionary: config).isEqual(to: current)
      else {
        if reportFailure && !Task.isCancelled { parent.completed(nil) }; return false
      }
      guard !Task.isCancelled else { return false }
      let header = cookies.filter { cookie in
        return LoginWebView.isMusicCookieDomain(cookie.domain)
          && cookie.path == "/" && (cookie.expiresDate ?? .distantFuture) > now
      }.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
      func field(_ name: String) -> String? {
        (config[name] as? String).flatMap { $0.isEmpty ? nil : $0 }
      }
      let session = YouTubeAccountSession(cookie: header,
        identity: .init(pageID: field("pageId"), dataSyncID: field("dataSyncId"),
          authUser: field("authUser"), visitorData: field("visitorData"),
          clientVersion: field("clientVersion")))
      guard session.canSignRequests else {
        if reportFailure { parent.completed(nil) }
        return false
      }
      parent.captureStarted()
      parent.completed(session)
      return true
    }
    private static let identityScript = """
      (() => {
        const cfg = window.ytcfg;
        if (!cfg || !cfg.get || cfg.get('LOGGED_IN') !== true) {
          return { browserMessage: document.body?.innerText?.slice(0, 800) ?? '' };
        }
        const field = (key) => { const value = cfg.get(key); return value == null ? null : String(value); };
        return { loggedIn: cfg.get('LOGGED_IN') === true,
          pageId: field('DELEGATED_SESSION_ID'), dataSyncId: field('DATASYNC_ID'),
          authUser: field('SESSION_INDEX'), visitorData: field('VISITOR_DATA'),
          clientVersion: field('INNERTUBE_CLIENT_VERSION') };
      })()
      """
  }
}
