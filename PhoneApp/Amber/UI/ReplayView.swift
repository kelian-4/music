import AVFoundation
import SwiftUI

struct ReplayView: View {
  private let history = ListeningHistory.shared
  @State private var period: ListeningPeriod = .thisYear
  @State private var genres: [(String, Int)] = []
  @AppStorage("replay_genres") private var worksOutGenres = true
  private var summary: ListeningSummary { history.summary(period) }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        Text("Replay").font(.amber(size: 42, weight: .bold))
        Picker("Period", selection: $period) {
          ForEach(ListeningPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        HStack {
          ReplayMetric(
            value: "\(summary.milliseconds / 60_000)", label: "minutes")
          ReplayMetric(value: "\(summary.plays)", label: "plays")
          ReplayMetric(
            value: "\(summary.artists.count)", label: "artists")
        }
        replaySection("Top Songs", rows: topSongs)
        replaySection("Top Artists", rows: topArtists)
        if worksOutGenres && !genres.isEmpty { replaySection("Top Genres", rows: genres) }
      }.padding(20).padding(.bottom, 120)
    }.task(id: "\(period.rawValue):\(worksOutGenres)") {
      let key = LastFmAccount.read("key")
      guard worksOutGenres, !key.isEmpty else {
        genres = []
        return
      }
      genres = await ArtistGenres.shared.top(artists: topArtists, apiKey: key)
    }.navigationTitle("Replay").navigationBarTitleDisplayMode(.inline)
  }
  private var topSongs: [(String, Int)] {
    summary.tracks.prefix(10).map { ($0.song.title + " - " + $0.song.artist, $0.plays) }
  }
  private var topArtists: [(String, Int)] {
    summary.artists.prefix(10).map { ($0.title, $0.plays) }
  }
  @ViewBuilder private func replaySection(_ title: String, rows: [(String, Int)]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.title.bold()).padding(.bottom, 10)
      if rows.isEmpty {
        Text("Your listening story will appear here.").foregroundStyle(.secondary).padding(
          .vertical)
      }
      ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
        HStack {
          Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 28)
          Text(row.0).lineLimit(1)
          Spacer()
          Text("\(row.1)").foregroundStyle(.tint)
        }.padding(.vertical, 12)
        if index < rows.count - 1 { Divider() }
      }
    }.padding(18).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
  }
}
struct ReplayMetric: View {
  let value: String, label: String
  var body: some View {
    VStack {
      Text(value).font(.title.bold()).foregroundStyle(.tint)
      Text(label).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity).padding().background(
      .thinMaterial, in: RoundedRectangle(cornerRadius: 18))
  }
}

struct ReplayLibraryCards: View {
  let summary: ListeningSummary
  let memberMonth: String?
  private struct Headline: Identifiable {
    let id: String, value: String, detail: String
    let artworkURL: URL?
  }
  private var cards: [Headline] {
    guard let song = summary.tracks.first else { return [] }
    var cards = [
      Headline(
        id: "Minutes listened", value: "\(summary.milliseconds / 60_000)",
        detail: "\(summary.plays) plays · \(Calendar.current.component(.year, from: .now))",
        artworkURL: song.song.thumbnailURL),
      Headline(
        id: "Top song", value: song.song.title, detail: "\(song.song.artist) · \(song.plays) plays",
        artworkURL: song.song.thumbnailURL),
    ]
    if let artist = summary.artists.first {
      cards.append(
        Headline(
          id: "Top artist", value: artist.title,
          detail: "\(artist.milliseconds / 60_000) min · \(artist.plays) plays",
          artworkURL: artist.artworkURL))
    }
    if let album = summary.albums.first {
      cards.append(
        Headline(
          id: "Top album", value: album.title,
          detail: [album.subtitle, "\(album.milliseconds / 60_000) min"].compactMap { $0 }.joined(
            separator: " · "),
          artworkURL: album.artworkURL))
    }
    return cards
  }
  var body: some View {
    if !cards.isEmpty {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
          ForEach(cards) { card in
            NavigationLink {
              ReplayView()
            } label: {
              ReplayCreditCard(
                label: card.id, value: card.value, detail: card.detail,
                artworkURL: card.artworkURL, memberMonth: memberMonth)
            }.buttonStyle(.plain)
          }
        }.padding(.horizontal, 16).padding(.vertical, 6)
      }
    }
  }
}

private struct ReplayCreditCard: View {
  let label: String, value: String, detail: String
  let artworkURL: URL?
  let memberMonth: String?
  private let ink = LinearGradient(
    colors: [
      .white, Color(red: 243 / 255, green: 244 / 255, blue: 248 / 255),
      Color(red: 201 / 255, green: 204 / 255, blue: 214 / 255),
    ], startPoint: .top, endPoint: .bottom)
  private var memberSince: String? {
    guard let memberMonth else { return nil }
    let parts = memberMonth.split(separator: "-")
    guard parts.count == 2 else { return nil }
    return "\(parts[1])/\(parts[0].suffix(2))"
  }
  var body: some View {
    ZStack {
      Backdrop(url: artworkURL, fullArtwork: false, replayCard: true)
      ReplayCardContentLayout {
        HStack(alignment: .top, spacing: 10) {
          Text("YOUR LISTENING EXPERIENCE").font(.amber(size: 11, weight: .bold))
            .tracking(1.4).foregroundStyle(.white.opacity(0.72)).frame(
              maxWidth: .infinity, alignment: .leading)
          ReplayBrandIcon(size: 28)
        }
        VStack(alignment: .leading, spacing: 0) {
          Text(value).font(.amber(size: 27, weight: .heavy)).foregroundStyle(ink)
            .shadow(color: .black.opacity(0.6), radius: 4, y: 2.5).lineLimit(2)
          Text(label.uppercased()).font(.amber(size: 11, weight: .bold)).tracking(1.8)
            .foregroundStyle(.white.opacity(0.65))
        }
        HStack(alignment: .bottom, spacing: 10) {
          VStack(alignment: .leading, spacing: 0) {
            Text("AMBER LISTENER").font(
              .system(size: 13, weight: .semibold, design: .monospaced)
            )
            .tracking(1.6).foregroundStyle(ink).shadow(
              color: .black.opacity(0.6), radius: 4, y: 2.5
            )
            .lineLimit(1)
            Text(detail).font(.amber(size: 11)).foregroundStyle(.white.opacity(0.6))
              .lineLimit(1)
          }.frame(maxWidth: .infinity, alignment: .leading)
          if let memberSince {
            VStack(alignment: .trailing, spacing: 0) {
              Text("MEMBER SINCE").font(.amber(size: 7)).tracking(0.8)
                .foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.trailing)
              Text(memberSince).font(.system(size: 12, weight: .semibold, design: .monospaced))
                .tracking(1.6).foregroundStyle(ink).shadow(
                  color: .black.opacity(0.6), radius: 4, y: 2.5)
            }
          }
        }
      }.padding(.horizontal, 18).padding(.vertical, 16)
    }.frame(width: 300, height: 300 / 1.586).clipShape(RoundedRectangle(cornerRadius: 20))
      .shadow(color: .black.opacity(0.35), radius: 16, y: 4)
      .accessibilityElement(children: .ignore).accessibilityLabel("\(label): \(value). \(detail)")
  }
}

private struct ReplayCardContentLayout: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    guard subviews.count == 3 else { return }
    let sizes = subviews.map { $0.sizeThatFits(.init(width: bounds.width, height: nil)) }
    let space = max(0, bounds.height - sizes.reduce(0) { $0 + $1.height })
    let positions = [
      bounds.minY, bounds.minY + sizes[0].height + space / 1.85, bounds.maxY - sizes[2].height,
    ]
    for i in 0..<3 {
      subviews[i].place(
        at: CGPoint(x: bounds.minX, y: positions[i]), anchor: .topLeading,
        proposal: .init(width: bounds.width, height: sizes[i].height))
    }
  }
}

struct AnnualReplayHome: View {
  let replay: AnnualReplay
  let openStories: () -> Void
  let openPlaylist: () -> Void

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) {
        storyCard.frame(minWidth: 280)
        if !replay.playlist.isEmpty { playlistCard.frame(minWidth: 230) }
      }
      VStack(spacing: 12) {
        storyCard
        if !replay.playlist.isEmpty { playlistCard }
      }
    }.padding(.horizontal, 20)
      .task(id: Array(replay.rankedTracks.prefix(3).map(\.song.thumbnailURL))) {
        await withTaskGroup(of: Void.self) { group in
          for track in replay.rankedTracks.prefix(3) {
            guard let url = track.song.thumbnailURL else { continue }
            group.addTask { _ = await ArtworkImageStore.shared.image(for: url, pixels: 600) }
          }
        }
      }
  }

  private var storyCard: some View {
    Button(action: openStories) {
      ZStack(alignment: .bottomLeading) {
        ReplayArtwork(pattern: 0).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 6) {
          ReplayBrandIcon(size: 34)
          Spacer(minLength: 12)
          Text(replay.title).font(.amber(size: 36, weight: .heavy))
          Label("Your year in music", systemImage: "play.fill")
            .font(.subheadline.weight(.semibold))
        }.padding(20)
      }
      .foregroundStyle(.white)
      .frame(height: 180)
      .clipShape(.rect(cornerRadius: 24))
      .contentShape(.rect(cornerRadius: 24))
    }.buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("annualReplayStories")
  }

  private var playlistCard: some View {
    Button(action: openPlaylist) {
      let tracks = replay.rankedTracks
      ZStack(alignment: .bottomLeading) {
        ReplayArtwork(pattern: 7)
          .accessibilityHidden(true)
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 7) {
            Label("Your Replay playlist", systemImage: "music.note.list").font(.headline)
            Text("\(replay.playlist.count) Replay tracks").font(.caption.monospacedDigit())
              .foregroundStyle(.white.opacity(0.78))
            Spacer(minLength: 3)
            if let top = tracks.first {
              Text(top.song.title).font(.title3.bold()).lineLimit(1)
              Text(top.song.artist).font(.footnote).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
          ReplayPlaylistArtwork(tracks: Array(tracks.prefix(3)))
            .frame(width: 104, height: 112).accessibilityHidden(true)
        }.padding(17)
      }
      .foregroundStyle(.white).frame(height: 180)
      .clipShape(.rect(cornerRadius: 24))
      .contentShape(.rect(cornerRadius: 24))
    }.buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("annualReplayPlaylist")
  }
}

@MainActor
func replayPlaylistPreview(_ replay: AnnualReplay) -> UserPlaylist {
  let artworkName = "replay-\(replay.year).png"
  let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("LocalArtwork", isDirectory: true)
  let artwork = directory.appendingPathComponent(artworkName)
  if !FileManager.default.fileExists(atPath: artwork.path) {
    let rendition = ImageRenderer(content: ReplayArtwork(pattern: 7).overlay(alignment: .bottomLeading) {
      VStack(alignment: .leading, spacing: 8) {
        ReplayBrandIcon(size: 74).padding(.bottom, 15)
        Text("Replay").font(.amber(size: 79, weight: .heavy))
        Text(replay.year.formatted(.number.grouping(.never)))
          .font(.amber(size: 106, weight: .heavy)).foregroundStyle(.white.opacity(0.75))
      }.foregroundStyle(.white).padding(42)
    }.frame(width: 512, height: 512))
    if let image = rendition.uiImage?.pngData() {
      try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try? image.write(to: artwork, options: .atomic)
    }
  }
  let appearance = FileManager.default.fileExists(atPath: artwork.path)
    ? PlaylistAppearance(artworkFile: artworkName) : nil
  return UserPlaylist(id: replay.playlistID, name: replay.title, songs: replay.playlist, appearance: appearance)
}

private struct ReplayBrandIcon: View {
  let size: CGFloat

  var body: some View {
    Image("ReplayAppIcon").resizable().scaledToFit()
      .frame(width: size, height: size)
      .clipShape(.rect(cornerRadius: size * 0.225))
      .accessibilityHidden(true)
  }
}

private struct ReplayPlaylistArtwork: View {
  let tracks: [ListeningTrack]
  var side: CGFloat = 76
  var animated = false

  var body: some View {
    ZStack {
      ForEach(Array(tracks.enumerated().reversed()), id: \.element.id) { index, track in
        Group {
          if let url = track.song.thumbnailURL {
            Artwork(url: url, radius: 12, pixels: side > 100 ? 600 : 220)
          } else {
            ReplayArtwork(pattern: index + 2).overlay {
              Image(systemName: "waveform").font(.title.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
            }.clipShape(.rect(cornerRadius: 12))
          }
        }.frame(width: side, height: side)
          .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.28)) }
          .rotationEffect(.degrees(Double(index) * 11 - 7))
          .offset(x: side * (0.13 * CGFloat(index) - 0.1), y: side * (0.08 - 0.14 * CGFloat(index)))
          .shadow(color: .black.opacity(0.34), radius: 15, y: 8)
          .modifier(ReplayStoryEntrance(animate: animated,
            delay: Double(tracks.count - index - 1) * 0.14, travel: 32))
      }
    }
  }
}

struct AnnualReplayStories: View {
  private enum Chapter: Int, CaseIterable {
    case intro, time, rhythm, quiz, songs, artists, albums, playlist
    var colors: [Color] {
      switch self {
      case .intro: [Color(red: 0.44, green: 0.03, blue: 0.25), .black]
      case .time: [Color(red: 0.25, green: 0.08, blue: 0.52), .black]
      case .rhythm: [Color(red: 0.16, green: 0.21, blue: 0.52), .black]
      case .quiz: [Color(red: 0.43, green: 0.12, blue: 0.25), .black]
      case .songs: [Color(red: 0.05, green: 0.29, blue: 0.42), .black]
      case .artists: [Color(red: 0.33, green: 0.15, blue: 0.45), .black]
      case .albums: [Color(red: 0.33, green: 0.19, blue: 0.09), .black]
      case .playlist: [Color(red: 0.38, green: 0.04, blue: 0.21), .black]
      }
    }
  }

  let replay: AnnualReplay
  let openPlaylist: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @State private var soundtrack = ReplaySoundtrack()
  @State private var artistPortrait: URL?
  @State private var artistThumbnails: [String: URL] = [:]
  @State private var soundOn = true
  @State private var pausedSongID: String?
  @State private var answer: String?
  @State private var quizTimedOut = false
  @State private var index = 0
  @State private var paused = false
  @State private var backwards = false
  @State private var started = Date.now
  @State private var accrued: TimeInterval = 0
  private var interval: TimeInterval {
    switch chapter {
    case .intro, .time, .rhythm: return 13
    case .quiz: return 10
    case .songs, .artists, .albums, .playlist: return 12
    }
  }
  private var chapters: [Chapter] {
    if replay.summary.milliseconds == 0 { return [.intro] }
    return Chapter.allCases.filter {
      switch $0 {
      case .songs, .playlist: !replay.playlist.isEmpty
      case .rhythm: replay.summary.days.count > 1
      case .quiz: replay.hasQualifiedPlays && replay.rankedTracks.count >= 3
      case .artists: !replay.summary.artists.isEmpty
      case .albums: !replay.albums.isEmpty
      default: true
      }
    }
  }
  private var chapter: Chapter { chapters[index] }
  private var motionAllowed: Bool { !reduceMotion && !app.settings.reduceAnimation }
  private func chapterArtwork(for chapter: Chapter) -> URL? {
    switch chapter {
    case .intro, .time, .rhythm, .playlist: return soundtrackSong(for: chapter)?.thumbnailURL
    case .quiz: return soundtrackSong(for: chapter)?.thumbnailURL
    case .songs: return replay.rankedTracks.first?.song.thumbnailURL
    case .artists: return artistPortrait ?? replay.summary.artists.first?.artworkURL
    case .albums: return replay.albums.first?.artworkURL
    }
  }
  private var running: Bool {
    !paused && motionAllowed && !voiceOver && scenePhase == .active && index < chapters.count - 1
  }

  private func soundtrackSong(for chapter: Chapter) -> Song? {
    switch chapter {
    case .intro: return replay.playlist.dropFirst().first ?? replay.playlist.first
    case .time: return replay.playlist.dropFirst(2).first ?? replay.playlist.first
    case .rhythm: return replay.peakMonthTrack
    case .quiz:
      return answer == nil ? replay.playlist.dropFirst(3).first ?? replay.playlist.dropFirst().first
        : replay.playlist.first
    case .songs:
      return replay.playlist.first
    case .artists:
      guard let title = replay.summary.artists.first?.title else { return nil }
      return replay.summary.tracks.first { ListeningHistory.primaryArtist($0.song.artist) == title }?.song
    case .albums: return replay.albums.first?.tracks.first?.song
    case .playlist:
      return replay.playlist.dropFirst(2).first ?? replay.playlist.first
    }
  }

  private func downloadedURL(for song: Song) -> URL? {
    app.downloads.first { $0.id == song.id }?.fileURL
  }

  var body: some View {
    GeometryReader { geometry in
      let wide = geometry.size.width > 640
      VStack(spacing: 4) {
          HStack(spacing: 5) {
          TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { context in
            let elapsed = accrued + (running ? max(0, context.date.timeIntervalSince(started)) : 0)
            HStack(spacing: 5) {
              ForEach(chapters.indices, id: \.self) { position in
                GeometryReader { bar in
                  Capsule().fill(.white.opacity(0.25)).overlay(alignment: .leading) {
                    let progress = position < index ? 1 : position == index
                      ? (index == chapters.count - 1 ? 1 : min(1, elapsed / interval)) : 0
                    Capsule().fill(.white).frame(width: bar.size.width * progress)
                  }
                }.frame(height: 3)
              }
            }
          }.accessibilityHidden(true)
        }.padding(.bottom, 6)
        HStack {
          ReplayBrandIcon(size: 34)
          Spacer()
          if !replay.playlist.isEmpty {
            control(soundOn ? "Mute Replay" : "Unmute Replay",
              icon: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill") { soundOn.toggle() }
          }
          if !reduceMotion && !voiceOver && index < chapters.count - 1 {
            control(paused ? "Resume story" : "Pause story", icon: paused ? "play.fill" : "pause.fill") {
              paused.toggle()
            }
          }
          control("Close", icon: "xmark") { dismiss() }
        }
        ScrollView {
          ZStack {
            chapterContent(wide: wide)
              .frame(maxWidth: wide ? 790 : 470)
              .frame(maxWidth: .infinity, minHeight: max(0, geometry.size.height - 155), alignment: .center)
              .id(chapter)
              .transition(motionAllowed ? .asymmetric(
                insertion: .offset(x: backwards ? -28 : 28).combined(with: .opacity)
                  .animation(.easeOut(duration: 0.30).delay(0.13)),
                removal: .offset(x: backwards ? 18 : -18).combined(with: .opacity)
                  .animation(.easeIn(duration: 0.17))) : .identity)
          }
        }.scrollIndicators(.hidden)
          .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) * 1.6 {
              move(value.translation.width < 0 ? 1 : -1)
            }
          })
        VStack(spacing: 3) {
          if let song = soundtrack.currentSong {
            Text(song.title).font(.caption.weight(.semibold))
              .lineLimit(1)
          }
          Text("\(index + 1) / \(chapters.count)").font(.caption.monospacedDigit())
        }.foregroundStyle(.white.opacity(0.78))
          .frame(maxWidth: .infinity, minHeight: 34)
      }.padding(.horizontal, wide ? 44 : 24).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture().onEnded { tap in
          let midpoint = geometry.size.width * 0.5
          let distance = tap.location.x - midpoint
          guard abs(distance) > min(22, midpoint * 0.08) else { return }
          move(distance < 0 ? -1 : 1)
        })
        .accessibilityAction(named: Text("Previous story")) { move(-1) }
        .accessibilityAction(named: Text("Next story")) { move(1) }
        .accessibilityAction(named: Text("Replay from the beginning")) { move(-index) }
    }
    .foregroundStyle(.white)
    .background {
      ZStack {
        ReplayArtwork(pattern: chapter.rawValue,
          animated: !paused && motionAllowed && scenePhase == .active,
          cover: chapterArtwork(for: chapter), reducedBlur: app.settings.reduceBlur,
          audioLevel: { soundtrack.backdropAudioLevel })
      }.ignoresSafeArea().accessibilityHidden(true)
    }
    .preferredColorScheme(.dark)
    .accessibilityIdentifier("annualReplayStoriesScreen")
    .task(id: soundOn && scenePhase == .active && !paused
      ? "\(chapter.rawValue):\(soundtrackSong(for: chapter)?.id ?? "")" : nil) {
      guard soundOn, scenePhase == .active, !paused else { soundtrack.pause(); return }
      let song = soundtrackSong(for: chapter)
      let following = chapters.dropFirst(index + 1).first.flatMap(soundtrackSong(for:))
      soundtrack.prepare(current: song.map { ($0, downloadedURL(for: $0)) },
        next: following.map { ($0, downloadedURL(for: $0)) })
      guard let song else { soundtrack.clearPlayback(); return }
      if player.playWhenReady {
        pausedSongID = player.current?.id
        player.pause()
      }
      await soundtrack.play(song, chapter: chapter.rawValue)
    }
    .task(id: chapter) {
      guard let following = chapters.dropFirst(index + 1).first,
        let art = chapterArtwork(for: following) else { return }
      _ = await ArtworkImageStore.shared.image(for: art, pixels: 160)
      guard !Task.isCancelled else { return }
      _ = await ArtworkImageStore.shared.image(for: art, pixels: 560)
    }
    .task {
      let artists = replay.summary.artists.prefix(5)
      let onlineArtists = Set(replay.summary.tracks.filter { $0.song.isYouTube }
        .compactMap { ListeningHistory.primaryArtist($0.song.artist) }.map { $0.lowercased() })
      await withTaskGroup(of: (String, URL?).self) { group in
        for (position, artist) in artists.enumerated() {
          guard artist.browseID != nil || onlineArtists.contains(artist.id) else { continue }
          group.addTask {
            let portrait = await Self.artistImage(artist, featured: position == 0)
            return (artist.id, portrait)
          }
        }
        for await (id, portrait) in group where !Task.isCancelled {
          artistThumbnails[id] = portrait
          if id == artists.first?.id { artistPortrait = portrait }
        }
      }
    }
    .onDisappear {
      soundtrack.stop()
      if let pausedSongID, player.current?.id == pausedSongID, !player.playWhenReady {
        player.resume()
      }
    }
    .onChange(of: running) { wasRunning, isRunning in
      if wasRunning && index < chapters.count - 1 {
        accrued += max(0, Date.now.timeIntervalSince(started))
      }
      if isRunning { started = .now }
    }
    .task(id: [running ? 1 : 0, index, chapter == .quiz && answer != nil ? 1 : 0]) {
      guard running else { return }
      do {
        try await Task.sleep(for: .seconds(max(0, interval - accrued)))
        try Task.checkCancellation()
        if chapter == .quiz, answer == nil, let correct = replay.rankedTracks.first {
          quizTimedOut = true
          revealQuiz(correct.id, minimumTime: interval)
        } else {
          move(1)
        }
      } catch {}
    }
  }

  private nonisolated static func artistImage(_ artist: ListeningName, featured: Bool) async -> URL? {
    let repository = MusicRepository.shared
    let id: String?
    if let browseID = artist.browseID {
      id = browseID
    } else {
      let results = try? await repository.search(artist.title, filter: .artists)
      id = results?.compactMap { result -> BrowseItem? in
        if case .browse(let item) = result { return item }
        return nil
      }.first {
        $0.kind == .artist && $0.title.localizedCaseInsensitiveCompare(artist.title) == .orderedSame
      }?.browseId
    }
    guard let id, let page = try? await repository.detail(id), page.kind == .artist else { return nil }
    if featured, let art = await ArtistArtworkRepository.shared.artwork(for: page)?.stillURL { return art }
    return page.thumbnailURL
  }

  private func move(_ step: Int) {
    let destination = min(chapters.count - 1, max(0, index + step))
    guard index != destination else { return }
    if destination == 0 {
      answer = nil
      quizTimedOut = false
    }
    backwards = step < 0
    accrued = 0
    started = .now
    withAnimation(motionAllowed ? .easeInOut(duration: 0.52) : nil) {
      index = destination
    }
  }

  private func revealQuiz(_ selected: String, minimumTime: TimeInterval) {
    let elapsed = accrued + (running ? max(0, Date.now.timeIntervalSince(started)) : 0)
    accrued = min(elapsed, max(0, interval - minimumTime))
    started = .now
    withAnimation(motionAllowed ? .easeInOut(duration: 0.32) : nil) { answer = selected }
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-replay-2026") {
        print("REPLAY_QUIZ timedOut=\(quizTimedOut)")
      }
    #endif
  }

  private func control(_ label: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 16, weight: .semibold))
        .frame(width: 46, height: 46).background(.white.opacity(0.13), in: Circle())
        .contentShape(Circle())
    }.buttonStyle(.plain).accessibilityLabel(label)
  }

  @ViewBuilder private func chapterContent(wide: Bool) -> some View {
    switch chapter {
    case .intro:
      introduction(wide: wide)
    case .time:
      let units: Set<Duration.UnitsFormatStyle.Unit> = replay.summary.milliseconds < 60_000
        ? [.seconds] : [.hours, .minutes]
      VStack(alignment: .leading, spacing: 14) {
        Text("Time spent listening").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
          .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.05))
        ReplayListeningTime(milliseconds: replay.summary.milliseconds, units: units, animated: motionAllowed)
          .font(.amber(size: wide ? 92 : 56, weight: .heavy)).minimumScaleFactor(0.4).lineLimit(1)
          .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.16, travel: 36))
        let timeLayout = wide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        timeLayout {
          timeBadge("\(replay.summary.plays) listening plays")
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.40))
          timeBadge("\(replay.summary.days.count) listening days")
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.54))
        }
        if replay.summary.days.count > 1, let day = replay.summary.longestDay {
          let date = Text(day.date.formatted(.dateTime.day().month(.wide))).bold()
          let time = Text(replayDuration(day.milliseconds)).bold()
          Text("You spent \(time) listening on \(date), your biggest day of the year.")
            .font(.title3).foregroundStyle(.white.opacity(0.82))
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.73))
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    case .rhythm:
      rhythmChapter(wide: wide)
    case .quiz:
      quizChapter
    case .songs:
      if let top = replay.rankedTracks.first {
        feature(replay.hasQualifiedPlays ? "Most played song" : "Most listening time",
          name: top.song.title, detail: top.song.artist,
          artwork: top.song.thumbnailURL, wide: wide) {
          if top.plays >= 5 {
            Text("You played this song \(top.plays) times in \(replay.year.formatted(.number.grouping(.never))).")
          } else if top.plays > 0 {
            Text("\(top.plays) listening plays")
          } else {
            Text(replayDuration(top.milliseconds))
          }
        }
      }
    case .artists:
      if let top = replay.summary.artists.first {
        feature("Top artist", name: top.title, detail: nil, artwork: artistPortrait ?? top.artworkURL, wide: wide) {
          let time = Text(replayDuration(top.milliseconds)).bold().foregroundStyle(.white)
          let total = max(1, replay.summary.milliseconds)
          let share = (Double(top.milliseconds) / Double(total)).formatted(.percent.precision(.fractionLength(0)))
          if replay.summary.artists.count > 1 {
            Text("Of the \(replay.summary.artists.count) artists you listened to, this one stayed with you the longest.")
            Text("You spent \(time) listening to them, or \(share) of your year in music.")
          } else {
            Text("This artist soundtracked the \(time) of listening in your Replay.")
          }
          if let months = replay.summary.artistMonths[top.id], months >= 2 {
            Text("You listened to them in \(months) different months.")
          }
        }
      }
    case .albums:
      if let top = replay.albums.first {
        feature("Top album", name: top.title, detail: top.artist, artwork: top.artworkURL, wide: wide) {
          let time = Text(replayDuration(top.milliseconds)).bold().foregroundStyle(.white)
          Text("You spent \(time) with this album across \(top.trackCount) different tracks.")
        }
      }
    case .playlist:
      finalChapter(wide: wide)
    }
  }

  private func introduction(wide: Bool) -> some View {
    let hasTracks = !replay.rankedTracks.isEmpty
    let layout = wide && hasTracks ? AnyLayout(HStackLayout(spacing: 48))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
    return layout {
      if hasTracks {
        ReplayPlaylistArtwork(tracks: Array(replay.rankedTracks.prefix(3)),
          side: wide ? 208 : 147, animated: motionAllowed)
          .frame(width: wide ? 278 : 210, height: wide ? 260 : 197)
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 11) {
        Text(replay.title).font(.amber(size: wide ? 85 : 63, weight: .heavy))
          .minimumScaleFactor(0.55).accessibilityAddTraits(.isHeader)
          .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.18, travel: 35))
        if hasTracks {
          Text("You listened to \(replay.summary.tracks.count) different songs.").font(.title2.weight(.semibold))
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.48))
          Text("Here’s what stayed with you.").font(.title2).foregroundStyle(.white.opacity(0.78))
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.78))
        } else {
          Text("Your Replay will appear here as you listen.").font(.title2)
          Text("Replay uses listening history saved by Amber on this device.")
            .foregroundStyle(.white.opacity(0.76))
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func timeBadge(_ title: LocalizedStringKey) -> some View {
    Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
      .background(.white.opacity(0.12), in: Capsule())
  }

  private func rhythmChapter(wide: Bool) -> some View {
    let months = replay.summary.monthlyListening
    let peakDate = replay.peakMonth.flatMap {
      Calendar(identifier: .gregorian).date(from: DateComponents(year: replay.year, month: $0))
    }
    return VStack(alignment: .leading, spacing: 16) {
      Text("Your year had a rhythm").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
      if let peakDate {
        Text(peakDate.formatted(.dateTime.month(.wide)))
          .font(.amber(size: wide ? 84 : 46, weight: .heavy)).minimumScaleFactor(0.5).lineLimit(1)
          .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.14, travel: 36))
        Text("The month you spent the most time listening.").foregroundStyle(.white.opacity(0.8))
      }
      ReplayMonthBars(months: months, peak: replay.peakMonth.map { $0 - 1 }, animated: motionAllowed)
        .frame(height: wide ? 165 : 116)
      if let song = replay.peakMonthTrack {
        HStack(spacing: 12) {
          Artwork(url: song.thumbnailURL, radius: 8, pixels: 120).frame(width: 48, height: 48)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 3) {
            Text("Most time on repeat that month").font(.caption).foregroundStyle(.white.opacity(0.76))
            Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(2)
          }
        }.modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.45))
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var quizChapter: some View {
    let tracks = Array(replay.rankedTracks.prefix(3))
    let correct = tracks.first
    let ordered = tracks.sorted { $0.song.title.localizedStandardCompare($1.song.title) == .orderedAscending }
    return VStack(alignment: .leading, spacing: 15) {
      Text("Which song did you play most in \(replay.year.formatted(.number.grouping(.never)))?")
        .font(.amber(size: 42, weight: .heavy))
        .accessibilityAddTraits(.isHeader)
      ForEach(Array(ordered.enumerated()), id: \.element.id) { position, track in
        let isCorrect = correct?.id == track.id
        Button {
          revealQuiz(track.id, minimumTime: 4)
        } label: {
          HStack(spacing: 10) {
            if answer != nil && isCorrect {
              Artwork(url: track.song.thumbnailURL, radius: 7, pixels: 120)
                .frame(width: 38, height: 38).accessibilityHidden(true)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
            Text(track.song.title).fontWeight(.semibold).lineLimit(2)
            Spacer()
            if answer != nil && (answer == track.id || isCorrect) {
              Image(systemName: isCorrect ? "checkmark.circle.fill" : "xmark.circle")
            }
          }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(answer != nil && isCorrect ? 0.27 : 0.12), in: .rect(cornerRadius: 13))
        }.buttonStyle(.plain)
          .disabled(answer != nil)
          .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: Double(position) * 0.12 + 0.12))
      }
      if let answer {
        Text(quizTimedOut ? "Time’s up. Here’s your most played track."
          : answer == correct?.id ? "You knew it." : "That one was close. Here’s the winner.")
          .font(.headline).transition(.opacity)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func replayDuration(_ milliseconds: Int64) -> String {
    let units: Set<Duration.UnitsFormatStyle.Unit> = milliseconds < 60_000 ? [.seconds] : [.hours, .minutes]
    return Duration.seconds(milliseconds / 1000)
      .formatted(.units(allowed: units, width: .abbreviated, maximumUnitCount: 2))
  }

  private func finalChapter(wide: Bool) -> some View {
    let artists = Array(replay.summary.artists.prefix(5))
    let songs = Array(replay.rankedTracks.prefix(5))
    let albums = Array(replay.albums.prefix(5))
    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 15))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
    return VStack(alignment: .leading, spacing: 18) {
      Text("Your 2026 in music").font(.amber(size: wide ? 52 : 37, weight: .heavy))
        .accessibilityAddTraits(.isHeader)
        .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.05))
      layout {
        if !artists.isEmpty {
          ranking("Your most listened-to artists", items: artists, delay: 0.14) { artist in
            let portrait = artist.id == replay.summary.artists.first?.id ? artistPortrait : nil
            return (artist.title, replayDuration(artist.milliseconds),
              portrait ?? artistThumbnails[artist.id], "person.fill")
          }
        }
        ranking("Your top songs", items: songs, delay: 0.28) { track in
          (track.song.title, track.song.artist, track.song.thumbnailURL, "music.note")
        }
        if !albums.isEmpty {
          ranking("Top Albums", items: albums, delay: 0.42) { album in
            (album.title, replayDuration(album.milliseconds), album.artworkURL, "square.stack")
          }
        } else {
          VStack(alignment: .leading, spacing: 10) {
            Text("Top Albums").font(.headline)
            Text("Listen to several tracks from the same album to see your ranking.")
              .font(.subheadline).foregroundStyle(.white.opacity(0.76))
          }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.white.opacity(0.10), in: .rect(cornerRadius: 18))
            .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.42))
        }
      }
      Button(action: openPlaylist) {
        Label("View playlist", systemImage: "music.note.list")
      }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
        .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.62))
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func ranking<Item: Identifiable>(_ label: LocalizedStringKey, items: [Item], delay: Double,
    row: @escaping (Item) -> (title: String, subtitle: String, artwork: URL?, fallback: String)
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(label).font(.headline).accessibilityAddTraits(.isHeader)
      ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
        let detail = row(item)
        HStack(spacing: 7) {
          Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.68))
            .frame(width: 15)
          Group {
            if let artwork = detail.artwork {
              Artwork(url: artwork, radius: 6, pixels: 100)
            } else {
              Image(systemName: detail.fallback).font(.caption).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white.opacity(0.11), in: .rect(cornerRadius: 6))
            }
          }.frame(width: 34, height: 34).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(detail.title).font(.subheadline.weight(.semibold))
            Text(detail.subtitle).font(.caption).foregroundStyle(.white.opacity(0.68))
          }.lineLimit(1)
        }.accessibilityElement(children: .combine)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
      .background(.white.opacity(0.10), in: .rect(cornerRadius: 18))
      .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: delay))
  }

  private func feature<Stat: View>(_ headline: LocalizedStringKey, name: String, detail: String?,
    artwork: URL?, wide: Bool, @ViewBuilder stat: () -> Stat) -> some View {
    ViewThatFits(in: .horizontal) {
      if wide {
        HStack(spacing: 28) {
          featureArtwork(artwork, size: 245)
          featureText(headline, name: name, detail: detail, stat: stat)
        }
      }
      VStack(alignment: .leading, spacing: 20) {
        featureArtwork(artwork, size: 184)
        featureText(headline, name: name, detail: detail, stat: stat)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func featureArtwork(_ artwork: URL?, size: CGFloat) -> some View {
    Artwork(url: artwork, radius: 19, pixels: 560)
      .frame(width: size, height: size)
      .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.18)) }
      .rotationEffect(.degrees(-3))
      .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.05, travel: 40))
      .accessibilityHidden(true)
  }

  private func featureText<Stat: View>(_ headline: LocalizedStringKey, name: String, detail: String?,
    @ViewBuilder stat: () -> Stat) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(headline).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.76))
        .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.11))
      Text(name).font(.amber(size: 42, weight: .heavy)).minimumScaleFactor(0.55).lineLimit(3)
        .accessibilityAddTraits(.isHeader)
        .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.18, travel: 30))
      if let detail { Text(detail).font(.headline) }
      stat().font(.callout).lineSpacing(3).foregroundStyle(.white.opacity(0.82))
        .modifier(ReplayStoryEntrance(animate: motionAllowed, delay: 0.32))
    }
  }

  fileprivate static func backdropColors(_ pattern: Int) -> [Color] {
    Chapter(rawValue: pattern)?.colors ?? Chapter.intro.colors
  }
}

private struct ReplayListeningTime: View {
  let milliseconds: Int64
  let units: Set<Duration.UnitsFormatStyle.Unit>
  let animated: Bool
  @State private var displayedSeconds: Int64?

  var body: some View {
    let total = milliseconds / 1000
    Text(Duration.seconds(animated ? displayedSeconds ?? 0 : total)
      .formatted(.units(allowed: units, width: .abbreviated, maximumUnitCount: 2)))
      .monospacedDigit()
      .contentTransition(.numericText(countsDown: false))
      .accessibilityLabel(Duration.seconds(total).formatted(.units(allowed: units, width: .wide)))
      .task {
        guard animated else { return }
        do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
        withAnimation(.easeOut(duration: 0.7)) { displayedSeconds = total }
      }
  }
}

private struct ReplayMonthBars: View {
  let months: [Int64]
  let peak: Int?
  let animated: Bool
  @State private var revealed = false

  var body: some View {
    let maximum = max(1, months.max() ?? 1)
    HStack(alignment: .bottom, spacing: 5) {
      ForEach(months.indices, id: \.self) { month in
        GeometryReader { geometry in
          VStack {
            Spacer(minLength: 0)
            Capsule().fill(month == peak ? Color.pink : .white.opacity(0.62))
              .frame(height: (revealed ? max(2, Double(months[month]) / Double(maximum)
                * geometry.size.height) : 2))
          }.frame(maxHeight: .infinity)
        }.animation(animated ? .spring(response: 0.64, dampingFraction: 0.69)
          .delay(Double(month) * 0.035) : nil, value: revealed)
      }
    }.accessibilityHidden(true)
      .onAppear { revealed = true }
  }
}

@MainActor @Observable
private final class ReplaySoundtrack {
  private struct Excerpt: Sendable {
    let start: TimeInterval
    let levels: [PlaybackBackdropAudioLevel]

    static let duration: TimeInterval = 14
    static let sampleInterval = 1.0 / 40

    nonisolated init(url: URL) throws {
      let source = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
      let format = source.processingFormat
      let rate = format.sampleRate
      guard rate.isFinite, rate > 0 else { throw NetworkError.noAudio }
      let seconds = Double(source.length) / rate
      guard seconds.isFinite, seconds > 0 else { throw NetworkError.noAudio }
      let lower = min(8, seconds * 0.08)
      let upper = max(lower, seconds - Self.duration - 1)
      start = Double.random(in: lower...upper)
      source.framePosition = AVAudioFramePosition(start * rate)
      let frameCount = AVAudioFrameCount(max(1, (rate * Self.sampleInterval).rounded()))
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
        throw NetworkError.noAudio
      }
      let meter = PlaybackBackdropMeter()
      meter.prepare(sampleRate: rate)
      meter.setEnabled(true)
      var envelopes = [PlaybackBackdropAudioLevel]()
      envelopes.reserveCapacity(Int(Self.duration / Self.sampleInterval))
      while envelopes.count < Int(Self.duration / Self.sampleInterval), source.framePosition < source.length {
        try Task.checkCancellation()
        try source.read(into: buffer, frameCount: frameCount)
        guard buffer.frameLength > 0, let samples = buffer.int16ChannelData?.pointee else { break }
        meter.consume(samples, frames: Int(buffer.frameLength), channels: Int(format.channelCount))
        envelopes.append(meter.level)
      }
      levels = envelopes
    }

    func level(at time: TimeInterval) -> PlaybackBackdropAudioLevel {
      let position = max(0, (time - start) / Self.sampleInterval)
      guard position.isFinite, position < Double(levels.count) else { return .silence }
      let index = Int(position)
      guard levels.indices.contains(index) else { return .silence }
      let current = levels[index]
      guard levels.indices.contains(index + 1) else { return current }
      let next = levels[index + 1]
      let fraction = Float(position - Double(index))
      return .init(bass: current.bass + (next.bass - current.bass) * fraction,
        detail: current.detail + (next.detail - current.detail) * fraction)
    }
  }

  private final class AudioFile: Sendable {
    let url: URL
    let temporary: Bool
    let excerpts: [Excerpt]

    init(_ url: URL, temporary: Bool) {
      self.url = url
      self.temporary = temporary
      excerpts = (0..<2).compactMap { _ in try? Excerpt(url: url) }
    }

    deinit {
      if temporary { try? FileManager.default.removeItem(at: url) }
    }
  }

  private var files: [String: Task<AudioFile, Error>] = [:]
  private var audio: AVAudioPlayer?
  private var file: AudioFile?
  private var activeExcerpt: Excerpt?
  private var playingChapter: Int?
  private var clipEnd: TimeInterval = 0
  private var clipTask: Task<Void, Never>?
  private(set) var currentSong: Song?
  var backdropAudioLevel: PlaybackBackdropAudioLevel {
    guard let audio, audio.isPlaying else { return .silence }
    return activeExcerpt?.level(at: audio.currentTime) ?? .silence
  }

  func prepare(current: (Song, URL?)?, next: (Song, URL?)?) {
    let requests = [current, next].compactMap { $0 }
    let ids = Set(requests.map { $0.0.id })
    for id in files.keys.filter({ !ids.contains($0) }) {
      files.removeValue(forKey: id)?.cancel()
    }
    for (song, downloadedURL) in requests where files[song.id] == nil {
      files[song.id] = Task.detached(priority: song.id == current?.0.id ? .userInitiated : .utility) {
        try await Self.load(song, downloadedURL: downloadedURL)
      }
    }
  }

  func play(_ song: Song, chapter: Int) async {
    if playingChapter == chapter, currentSong?.id == song.id, let audio, audio.currentTime < clipEnd - 0.1 {
      if audio.play() { limitClip(audio) }
      return
    }
    clearPlayback()
    guard let loading = files[song.id] else { return }
    do {
      #if DEBUG
        let waitStarted = ContinuousClock.now
      #endif
      let file = try await loading.value
      #if DEBUG
        let preparedAfter = waitStarted.duration(to: .now)
      #endif
      try Task.checkCancellation()
      try await PlayerModel.activateAudioSession()
      try Task.checkCancellation()
      let audio = try AVAudioPlayer(contentsOf: file.url)
      guard audio.duration.isFinite, audio.duration > 0 else { throw NetworkError.noAudio }
      let excerpt = file.excerpts.isEmpty ? nil : file.excerpts[chapter % file.excerpts.count]
      let upper = max(0, audio.duration - Excerpt.duration)
      audio.currentTime = excerpt.map { min($0.start, upper) } ?? Double.random(in: 0...upper)
      let level: Float
      #if DEBUG
        let muted = ProcessInfo.processInfo.arguments.contains("--ui-test-muted")
        level = muted ? 0 : 0.74
      #else
        level = 0.74
      #endif
      audio.volume = 0
      audio.prepareToPlay()
      guard audio.play() else { throw NetworkError.noAudio }
      audio.setVolume(level, fadeDuration: 0.22)
      self.audio = audio
      self.file = file
      activeExcerpt = excerpt
      currentSong = song
      playingChapter = chapter
      clipEnd = min(audio.duration, audio.currentTime + Excerpt.duration)
      limitClip(audio)
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-replay-2026") {
          let levels = excerpt?.levels ?? []
          print("REPLAY_SOUNDTRACK chapter=\(chapter) playing=true start=\(audio.currentTime) duration=\(audio.duration) wait=\(preparedAfter) bass=\(levels.map(\.bass).max() ?? 0) detail=\(levels.map(\.detail).max() ?? 0)")
        }
      #endif
    } catch {
      guard !Task.isCancelled else { return }
      files[song.id] = nil
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test-replay-2026") {
          print("REPLAY_SOUNDTRACK chapter=\(chapter) failed: \(error)")
        }
      #endif
    }
  }

  func pause() {
    clipTask?.cancel()
    clipTask = nil
    audio?.pause()
  }

  func stop() {
    clearPlayback()
    for task in files.values { task.cancel() }
    files.removeAll()
  }

  func clearPlayback() {
    pause()
    audio?.stop()
    audio = nil
    file = nil
    activeExcerpt = nil
    currentSong = nil
    playingChapter = nil
  }

  private func limitClip(_ audio: AVAudioPlayer) {
    clipTask?.cancel()
    let remaining = max(0, clipEnd - audio.currentTime)
    clipTask = Task { [weak self, weak audio] in
      do {
        try await Task.sleep(for: .seconds(remaining))
        guard let self, self.audio === audio else { return }
        self.clearPlayback()
      } catch {}
    }
  }

  private nonisolated static func load(_ song: Song, downloadedURL: URL?) async throws -> AudioFile {
    let local = downloadedURL ?? song.localFile.map {
      FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent($0)
    }
    if let local, FileManager.default.fileExists(atPath: local.path) {
      return AudioFile(local, temporary: false)
    }
    guard !song.isLocal else { throw NetworkError.noAudio }
    let repository = MusicRepository.shared
    let resolvedSong = AudioEditionPolicy.needsAudioReplacement(song)
      ? try await repository.preferredPlaybackSong(song) : song
    let stream = try await repository.stream(resolvedSong.id, prepareFirstRange: true)
    let file: AudioFile
    if resolvedSong.isYouTube, let bytes = stream.rangeContentLength, bytes > 0,
      bytes <= 16 * 1024 * 1024 {
      file = AudioFile(try await NetworkAudioDownloader.downloadAndroidRanges(stream,
        videoId: resolvedSong.id, progress: nil), temporary: true)
    } else {
      file = AudioFile(try await NetworkAudioDownloader.replayExcerpt(stream), temporary: true)
    }
    try Task.checkCancellation()
    if let audio = try? AVAudioPlayer(contentsOf: file.url), audio.duration > 0 {
      return file
    }
    return AudioFile(try await PlayerModel.decodeStartupAudio(file.url), temporary: true)
  }
}

private struct ReplayStoryEntrance: ViewModifier {
  let animate: Bool
  var delay: Double = 0
  var travel: CGFloat = 20
  @State private var entered = false

  func body(content: Content) -> some View {
    content
      .opacity(!animate || entered ? 1 : 0)
      .scaleEffect(!animate || entered ? 1 : 0.93, anchor: .bottomLeading)
      .offset(y: !animate || entered ? 0 : travel)
      .task {
        guard animate else { return }
        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        withAnimation(.spring(response: 0.53, dampingFraction: 0.8)) { entered = true }
      }
  }
}

private struct ReplayArtwork: View {
  let pattern: Int
  var animated = false
  var cover: URL?
  var reducedBlur = false
  var audioLevel: (() -> PlaybackBackdropAudioLevel)? = nil

  var body: some View {
    ZStack {
      ForEach(0..<8, id: \.self) { index in
        if index == pattern {
          LinearGradient(colors: AnnualReplayStories.backdropColors(index),
            startPoint: .topTrailing, endPoint: .bottomLeading).transition(.opacity)
        }
      }
      if cover != nil {
        Backdrop(url: cover, extendsIntoSafeArea: false, isActive: animated, audioLevel: audioLevel)
          .blur(radius: reducedBlur ? 0 : 16, opaque: true)
          .overlay {
            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
          }
          .opacity(0.8)
          .transition(.opacity)
      } else if let audioLevel, animated {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
          let level = audioLevel()
          RadialGradient(colors: [AnnualReplayStories.backdropColors(pattern)[0], .clear],
            center: .topTrailing, startRadius: 0, endRadius: 310 + 170 * CGFloat(level.bass))
            .opacity(0.15 + Double(level.bass) * 0.30)
        }.transition(.opacity)
      }
    }.background(.black)
      .clipped()
  }
}
