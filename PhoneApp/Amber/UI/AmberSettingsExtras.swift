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
  @Environment(AppModel.self) private var app
  @AppStorage("pref_mix_with_others") private var mixWithOthers = false
  @AppStorage("pref_stop_backgrounded") private var stopWhenBackgrounded = false
  @AppStorage("audio_cache_limit_bytes") private var cacheLimit = 0
  @AppStorage("show_queue_history") private var queueHistory = false
  @State private var imageCacheCleared = false
  @AppStorage("export_downloads") private var exportDownloads = false
  @AppStorage(BackgroundKeepAlive.key) private var keepAlive = false
  @AppStorage(SystemLyricsCard.key) private var systemLyrics = true
  @AppStorage("automix") private var automix = false
  @AppStorage("dont_repeat_suggestions") private var dontRepeat = false
  @AppStorage("smart_version_alignment") private var smartAlign = true
  @AppStorage("show_cached_songs_in_library") private var showCached = false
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
        SettingsToggleLine(glyph: .automix, title: "Automix", subtitle: "Mixes songs like a DJ", isOn: $automix)
        if automix {
          AutomixSettings()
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
      VideoSettings()
      Section {
        SettingsToggleLine(glyph: .align, title: "Smart Version Alignment",
          subtitle: "Keeps your place when switching between versions of a track", isOn: $smartAlign)
        SettingsToggleLine(glyph: .dontRepeat, title: "Don’t Repeat Songs in Current Session",
          subtitle: "AutoPlay won’t suggest a song already played this session", isOn: $dontRepeat)
      }
      Section {
        SettingsToggleLine(glyph: .skipSilence, title: "Skip Silences", subtitle: "Trim gaps longer than a second", isOn: $skipSilence)
        SettingsToggleLine(glyph: .skipSilence, title: "Trim Silence at Start and End", isOn: $trimEdges)
        SettingsToggleLine(glyph: .filter, title: "Skip Non-Music Sections", isOn: $skipNonMusic)
      } footer: {
        Text("Silences are detected on your iPhone. Non-music sections come from SponsorBlock, which receives the video identifier.")
      }
      Section {
        SettingsToggleLine(glyph: .musicOnly, title: "Play Alongside Other Apps",
          subtitle: "Keep playing when another app plays audio", isOn: $mixWithOthers)
          .onChange(of: mixWithOthers) { _, _ in AmberPrefs.applySessionOptions() }
        SettingsToggleLine(glyph: .replay, title: "Show Queue History",
          subtitle: "Show the songs already played above the queue", isOn: $queueHistory)
        SettingsToggleLine(glyph: .skipSilence, title: "Stop When Backgrounded",
          subtitle: "Pause playback when you leave the app", isOn: $stopWhenBackgrounded)
      }
      Section {
        SettingsToggleLine(glyph: .liveActivity, title: "Apple System Style for Lyrics",
          subtitle: "Shows the current line in the system progress card instead of Amber’s own Live Activity. It has a Stop button.",
          isOn: $systemLyrics)
        SettingsToggleLine(glyph: .liveActivity, title: "Keep Lyrics Updating When Locked",
          subtitle: "Keeps Amber awake with your location so the Live Activity and downloads do not freeze. iOS shows a blue pill around the clock. Uses more battery.",
          isOn: $keepAlive)
      } header: {
        Text("Lock Screen")
      } footer: {
        Text("iOS blocks Live Activity updates from apps that only play audio. Your position is never read or stored.")
      }
    case .downloads:
      Section {
        SettingsToggleLine(glyph: .folder, title: "Show Cached Songs in Library",
          subtitle: "Adds the stream cache to the Library's folders", isOn: $showCached)
      }
      Section {
        SettingsToggleLine(glyph: .sharedFolder, title: "Export Compatible Downloads",
          subtitle: "Copies downloads with readable names to Music/Amber in the Files app", isOn: $exportDownloads)
          .onChange(of: exportDownloads) { _, value in
            if value { app.exportAllDownloads() }
          }
      }
      Section {
        Picker(selection: $cacheLimit) {
          Text("No limit").tag(0)
          Text(verbatim: "256 MB").tag(268_435_456)
          Text(verbatim: "512 MB").tag(536_870_912)
          Text(verbatim: "1 GB").tag(1_073_741_824)
          Text(verbatim: "2 GB").tag(2_147_483_648)
          Text(verbatim: "4 GB").tag(4_294_967_296)
        } label: {
          SettingsLine(glyph: .storage, title: "Audio Cache Limit") { EmptyView() }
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
          SettingsLine(glyph: .clearImages, title: "Clear Image Cache") {
            if imageCacheCleared { Image(systemName: "checkmark") }
          }
        }
        .foregroundStyle(.primary)
      }
    case .appearance:
      LyricsExtraSettings()
      LookSettings()
      Section {
        SettingsToggleLine(glyph: .fullBleed, title: "Hide Status Bar in Player",
          subtitle: "Hides the iPhone status bar while Now Playing is open", isOn: $hideStatusBar)
      }
      Section {
        Button {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
        } label: {
          SettingsLine(glyph: .lyricsSources, title: "App Language", subtitle: "Follows system unless you pick one") {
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
      SpotifyCanvasSettings()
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
  static var smartSequencing: Bool { flag("automix_smart_sequence", true) }
  static var mixOnSkip: Bool { flag("automix_on_skip", false) }
  static var automixPerformance: UInt32 {
    switch UserDefaults.standard.string(forKey: "automix_performance") {
    case "EFFICIENT": 0
    case "PERFORMANCE": 2
    default: 1
    }
  }
  static var phraseBars: UInt32 { UInt32(max(0, UserDefaults.standard.integer(forKey: "automix_phrase_bars"))) }
  private static var loudnessMode: String { UserDefaults.standard.string(forKey: "loudness_mode") ?? "TRACK" }
  static var albumMode: Bool { loudnessMode == "ALBUM" }
  static var normalizes: Bool {
    guard loudnessMode != "OFF" else { return false }
    guard flag("loudness_off_on_speaker", true) else { return true }
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    return !outputs.contains { $0.portType == .builtInSpeaker }
  }
  static var needsAnalysis: Bool {
    skipSilence || trimEdges || loudnessMode != "OFF"
  }
}

enum AmberOutput {
  private static func flag(_ key: String, _ fallback: Bool) -> Bool {
    UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
  }

  static var wiredRoute: Bool {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    let lossy: [AVAudioSession.Port] = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .airPlay, .builtInSpeaker]
    return !outputs.isEmpty && !outputs.contains { lossy.contains($0.portType) }
  }

  static func graphRate(for file: AVAudioFile) -> Double {
    guard flag("match_source_sample_rate", true), wiredRoute else { return 44100 }
    return min(max(file.processingFormat.sampleRate, 44100), 192_000)
  }

  static func bitPerfect(for file: AVAudioFile?) -> Bool {
    guard flag("bit_perfect_output", false), wiredRoute, let file else { return false }
    let format = file.fileFormat.streamDescription.pointee.mFormatID
    return format == kAudioFormatFLAC || format == kAudioFormatAppleLossless || format == kAudioFormatLinearPCM
  }
}

enum AmberQuality {
  static func isLow(metered: Bool) -> Bool {
    let defaults = UserDefaults.standard
    if metered && defaults.bool(forKey: "data_saver") { return true }
    return defaults.string(forKey: metered ? "audio_quality_cellular" : "audio_quality_wifi") == "LOW"
  }
}

struct SoundModeSettings: View {
  @Environment(PlayerModel.self) private var player
  @AppStorage("sound_mode") private var mode = "TRANSPARENT"
  @AppStorage("clarity_preset") private var preset = "REFERENCE"
  @AppStorage("clarity_wet") private var wet = 1.0
  @AppStorage("clarity_trims") private var trims = ""
  @AppStorage("spatial_audio") private var spatial = false
  @AppStorage("match_source_sample_rate") private var matchRate = true
  @AppStorage("bit_perfect_output") private var bitPerfect = false

  private static let bands = ["Bass", "Warmth", "Body", "Mids", "Presence", "Detail", "Air", "Output"]

  private var values: [Double] {
    let saved = trims.split(separator: ",").compactMap { Double($0) }
    return saved.count == 8 ? saved : Array(repeating: 0, count: 8)
  }

  var body: some View {
    Section {
      Picker("Sound Mode", selection: $mode) {
        Text("Transparent").tag("TRANSPARENT")
        Text("Enhanced").tag("ENHANCED")
      }
      .pickerStyle(.segmented)
      if mode == "ENHANCED" {
        Picker("Clarity", selection: $preset) {
          Text("Reference").tag("REFERENCE")
          Text("Speaker").tag("SPEAKER")
          Text("Headphone").tag("HEADPHONE")
          Text("DAC").tag("DAC")
        }
        LabeledContent("Mix") { Slider(value: $wet, in: 0...1) }
        DisclosureGroup("Fine Tuning") {
          ForEach(0..<8, id: \.self) { index in
            LabeledContent(LocalizedStringKey(Self.bands[index])) {
              Slider(value: Binding(
                get: { values[index] },
                set: { value in
                  var next = values
                  next[index] = value
                  trims = next.map { String(format: "%.1f", $0) }.joined(separator: ",")
                }), in: -6...6, step: 0.5)
            }
          }
          Button("Reset") { trims = "" }
        }
        SettingsToggleLine(glyph: .spatial, title: "Spatial Audio",
          subtitle: "Widens the sound and follows your head with AirPods", isOn: $spatial)
      }
    } header: {
      Text("Sound")
    } footer: {
      Text("Transparent leaves the signal untouched. Enhanced adds Clarity and spatial widening.")
    }
    Section {
      LabeledContent("Output Precision", value: "32-bit float")
      SettingsToggleLine(glyph: .precision, title: "Match Source Sample Rate",
        subtitle: "Runs the engine at the rate of the file on wired outputs", isOn: $matchRate)
      SettingsToggleLine(glyph: .precision, title: "Bit-Perfect Output",
        subtitle: "Turns off all processing for lossless files on wired outputs", isOn: $bitPerfect)
    } header: {
      Text("Output")
    } footer: {
      Text("iOS always mixes in 32-bit float and chooses the output device itself.")
    }
    .onChange(of: [mode, preset, trims, String(wet), String(spatial), String(matchRate), String(bitPerfect)]) { _, _ in
      player.applyOutputSettings()
    }
  }
}

struct AutomixSettings: View {
  @AppStorage("automix_on_skip") private var onSkip = false
  @AppStorage("automix_phrase_bars") private var phraseBars = 0
  @AppStorage("automix_smart_sequence") private var smart = true
  @AppStorage("automix_performance") private var performance = "BALANCED"

  var body: some View {
    SettingsSubToggle(title: "Mix on Skip", isOn: $onSkip)
    SettingsSubToggle(title: "Smart Sequencing", isOn: $smart)
    Picker("Phrase Length", selection: $phraseBars) {
      Text("Adaptive").tag(0)
      Text("8 bars").tag(8)
      Text("16 bars").tag(16)
    }
    Picker("Automix Performance", selection: $performance) {
      Text("Efficient").tag("EFFICIENT")
      Text("Balanced").tag("BALANCED")
      Text("Performance").tag("PERFORMANCE")
    }
  }
}

struct LyricsExtraSettings: View {
  @Environment(AppModel.self) private var app
  @AppStorage("player_lyric_line") private var lyricLine = false
  @AppStorage("translation_language") private var language = ""

  var body: some View {
    Section {
      SettingsToggleLine(glyph: .lyrics, title: "Prefer Word-Synced Lyrics",
        subtitle: "Keeps looking for a source that lights up word by word",
        isOn: Binding(
          get: { app.settings.prioritizeSyllableLyrics ?? true },
          set: { app.settings.prioritizeSyllableLyrics = $0; app.save() }))
      SettingsToggleLine(glyph: .lyrics, title: "Lyrics on Player",
        subtitle: "Shows the current line above the progress bar", isOn: $lyricLine)
      Picker("Translation Language", selection: $language) {
        Text("Off").tag("")
        ForEach(LyricsTranslationStore.languages, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
      }
    } header: {
      Text("Lyrics")
    } footer: {
      Text("Translations are made by Apple on your iPhone. iOS asks before downloading a language.")
    }
  }
}

struct LookSettings: View {
  @AppStorage("artist_signatures_enabled") private var signatures = true
  @AppStorage("artist_signatures_wikimedia_url") private var endpoint = ""
  @AppStorage("legacy_mesh_gradient") private var legacyMesh = false
  @AppStorage("high_performance_mode") private var performance = false
  @AppStorage("performance_refresh_rate") private var rate = 120

  var body: some View {
    Section {
      SettingsToggleLine(glyph: .theme, title: "Artist Signatures",
        subtitle: "Shows the signature of an artist when Wikimedia has one", isOn: $signatures)
      if signatures {
        TextField("Wikimedia API address (optional)", text: $endpoint)
          .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
      }
      SettingsToggleLine(glyph: .mesh, title: "Legacy Mesh",
        subtitle: "A still background instead of moving colors", isOn: $legacyMesh)
    }
    Section {
      SettingsToggleLine(glyph: .performance, title: "High Performance Mode",
        subtitle: "Requests a sustained high refresh rate. Uses more battery.", isOn: $performance)
      if performance {
        Picker("Refresh Rate", selection: $rate) {
          ForEach(PerformanceTuner.rates, id: \.self) { Text(verbatim: "\($0) Hz").tag($0) }
        }
      }
    }
    .onChange(of: [performance ? rate : 0]) { _, _ in PerformanceTuner.shared.applyStored() }
  }
}

struct VideoSettings: View {
  @AppStorage("show_music_videos") private var show = false
  @AppStorage("video_over_cellular") private var cellular = false
  @AppStorage("convert_video_to_audio") private var convert = true
  @AppStorage("prefer_music_only") private var musicOnly = false

  var body: some View {
    Section {
      SettingsToggleLine(glyph: .video, title: "Show Music Videos",
        subtitle: "Plays the video over the cover while the player is open. Off at every launch.", isOn: $show)
      SettingsSubToggle(title: "Play Music Videos over Cellular", isOn: $cellular).disabled(!show)
      SettingsToggleLine(glyph: .video, title: "Stop Converting Video Songs to Audio",
        subtitle: "Plays a music video upload as itself",
        isOn: Binding(get: { !convert }, set: { convert = !$0 }))
      SettingsToggleLine(glyph: .musicOnly, title: "Prefer Music Only",
        subtitle: "Starts a music video result on its audio release", isOn: $musicOnly)
    } header: {
      Text("Music Videos")
    }
  }
}

struct SpotifyCanvasSettings: View {
  @AppStorage("prioritize_spotify_canvas") private var preferred = false
  @AppStorage("replay_genres") private var genres = true
  @State private var cookie = ""
  @State private var saved = SpotifyAccount.signedIn

  var body: some View {
    Section {
      if saved {
        LabeledContent("Spotify Session") { Image(systemName: "checkmark.circle.fill") }
        Button("Remove Cookie", role: .destructive) {
          SpotifyAccount.store(nil)
          saved = false
        }
      } else {
        SecureField("sp_dc cookie", text: $cookie)
          .textInputAutocapitalization(.never).autocorrectionDisabled()
        Button("Save Cookie") {
          SpotifyAccount.store(cookie.trimmingCharacters(in: .whitespacesAndNewlines))
          cookie = ""
          saved = SpotifyAccount.signedIn
        }
        .disabled(cookie.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      SettingsToggleLine(glyph: .canvas, title: "Prefer Spotify Canvas",
        subtitle: "Asks Spotify first for the looping motion art", isOn: $preferred)
    } header: {
      Text("Spotify Canvas")
    } footer: {
      Text("Paste the sp_dc cookie of a Spotify web session, or sign in from the import screen.")
    }
    Section {
      SettingsToggleLine(glyph: .genres, title: "Work Out Genres",
        subtitle: "Adds Top Genres to Replay. Needs a Last.fm API key.", isOn: $genres)
    }
  }
}

struct SoundQualitySettings: View {
  @AppStorage("audio_quality_wifi") private var wifi = "LOSSLESS"
  @AppStorage("audio_quality_cellular") private var cellular = "LOSSLESS"
  @AppStorage("data_saver") private var dataSaver = false
  @AppStorage("loudness_mode") private var loudness = "TRACK"
  @AppStorage("loudness_off_on_speaker") private var offOnSpeaker = true
  @AppStorage("dolby_atmos") private var atmos = false
  @State private var model = ModelStore.vocals

  var body: some View {
    Section {
      qualityPicker(.wifi, "Wi-Fi Quality", selection: $wifi)
      qualityPicker(.cellular, "Cellular Quality", selection: $cellular).disabled(dataSaver)
      SettingsToggleLine(glyph: .download, title: "Data Saver", isOn: $dataSaver)
    } footer: {
      Text("Data Saver uses low quality on cellular data. Low quality applies when the source offers it.")
    }
    Section {
      Picker(selection: $loudness) {
        Text("Off").tag("OFF")
        Text("Per Track").tag("TRACK")
        Text("Per Album").tag("ALBUM")
      } label: {
        SettingsLine(glyph: .loudness, title: "Volume Normalization") { EmptyView() }
      }
      SettingsToggleLine(glyph: .hideVolume, title: "Off on the iPhone Speaker", isOn: $offOnSpeaker)
        .disabled(loudness == "OFF")
    } footer: {
      Text("Evens out the volume of downloaded and cached songs")
    }
    SoundModeSettings()
    Section {
      SettingsToggleLine(glyph: .dolby, title: "Dolby Atmos",
        subtitle: "Asks your addon sources for the Atmos version when they have one", isOn: $atmos)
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

  private func qualityPicker(_ glyph: SettingsGlyph.Kind, _ title: String, selection: Binding<String>) -> some View {
    Picker(selection: selection) {
      Text("Low").tag("LOW")
      Text("Best Available").tag("LOSSLESS")
    } label: {
      SettingsLine(glyph: glyph, title: title) { EmptyView() }
    }
  }
}

extension AmberSettingsSection {
  var extraKeywords: String {
    switch self {
    case .audioQuality: "quality qualité wifi cellular data saver normalization normalisation loudness volume vocal model modèle karaoke sound mode son clarity spatial bit perfect sample rate fréquence dac precision précision dolby atmos"
    case .playback: "video vidéo clip version alignment automix dj mix skip phrase sequencing enchaînement performance repeat répéter silence non-music queue history background live activity lock screen verrouillé paroles lyrics other apps"
    case .downloads: "cache storage stockage image limit limite export cached songs titres en cache"
    case .appearance: "status bar language langue lyrics paroles translation traduction word synced mot song status signature mesh performance refresh"
    case .about: "github license licence"
    case .account: "last.fm lastfm scrobble spotify canvas sp_dc genres"
    default: ""
    }
  }
}
