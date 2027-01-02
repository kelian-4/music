import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

enum FeedKind { case home, explore }
private enum ExploreDestination: Hashable { case categories }

struct ReplayEntrySection: View {
  @State private var replay: AnnualReplay?
  @State private var showReplayStories = false
  @State private var showReplayPlaylist = false
  @State private var replayPreview: UserPlaylist?
  @State private var openReplayPlaylistAfterStories = false

  var body: some View {
    Group {
      if let replay {
        AnnualReplayHome(replay: replay, openStories: {
          updateReplay()
          showReplayStories = true
        }, openPlaylist: {
          updateReplay()
          openReplayPlaylist()
        })
      }
    }
    .task { updateReplay() }
    .fullScreenCover(isPresented: $showReplayStories, onDismiss: {
      if openReplayPlaylistAfterStories {
        openReplayPlaylistAfterStories = false
        openReplayPlaylist()
      }
    }) {
      if let replay {
        AnnualReplayStories(replay: replay) {
          openReplayPlaylistAfterStories = true
          showReplayStories = false
        }
      }
    }
    .navigationDestination(isPresented: $showReplayPlaylist) {
      if let replayPreview {
        LocalPlaylistView(playlistID: replayPreview.id, preview: replayPreview)
      }
    }
  }

  private func openReplayPlaylist() {
    guard let replay, !replay.playlist.isEmpty else { return }
    replayPreview = replayPlaylistPreview(replay)
    showReplayPlaylist = true
  }

  private func updateReplay() {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-replay-2026") {
        let history = ListeningHistory()
        let date = Date(timeIntervalSince1970: 1_798_000_000)
        let tracks = [
          Song(videoId: "4ujBQOzs6Lw", title: "Rolling in the Deep", artist: "Adele",
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Music221/v4/eb/ca/25/ebca2596-cd1e-b295-91a3-771c868d0a79/191404113868.png/600x600bb.jpg"),
            durationText: "3:49", albumName: "21"),
          Song(videoId: "cfhwSpSDA9c", title: "Unstoppable", artist: "Sia",
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Music115/v4/bc/13/27/bc13275c-8b26-802d-771b-d15ae00fb530/mzm.hvpwjsvi.jpg/600x600bb.jpg"),
            durationText: "3:37", albumName: "This Is Acting"),
          Song(videoId: "tmbEePmIFkI", title: "Superheroes", artist: "The Script",
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Music124/v4/d3/3e/f2/d33ef26f-a350-aa1f-ee21-218f095c9014/886444765046.jpg/600x600bb.jpg"),
            durationText: "4:02", albumName: "No Sound Without Silence"),
          Song(videoId: "owTWCbq_nSk", title: "Something Just Like This", artist: "The Chainsmokers & Coldplay",
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/9d/56/6f/9d566f55-5253-bed6-5c31-df952dae649d/886446379289.jpg/600x600bb.jpg"),
            durationText: "4:07", albumName: "Memories…Do Not Open"),
        ]
        for (index, song) in tracks.enumerated() {
          for _ in 0..<(5 - index) {
            history.record(song, contribution: .init(milliseconds: 185_000, countsAsPlay: true),
              at: date.addingTimeInterval(-Double(index * 28) * 86_400))
          }
        }
        replay = history.replay()
        return
      }
    #endif
    replay = ListeningHistory.shared.replay()
  }
}

struct ReplayScreen: View {
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        ReplayEntrySection()
        NavigationLink { ReplayView() } label: {
          HStack {
            Text("Listening details").font(.system(size: 20, weight: .semibold))
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundStyle(.tertiary)
          }.padding(.horizontal, 20).padding(.vertical, 16)
        }.buttonStyle(.plain)
      }.padding(.bottom, 28)
    }
    .navigationTitle(Text("Replay"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct FeedView: View {
  @Environment(AppModel.self) var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let kind: FeedKind
  let onAccount: () -> Void
  var onSignIn: () -> Void = {}
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        LazyVStack(alignment: .leading, spacing: 32) {
          content
          if kind == .home { ReplayEntrySection() }
          if kind == .explore, case .value = app.explore {
            NavigationLink(value: ExploreDestination.categories) {
              HStack {
                Text("Browse Categories").font(.system(size: 20, weight: .semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold))
                  .foregroundStyle(.tertiary)
              }.padding(.horizontal, 20).padding(.vertical, 16)
            }.buttonStyle(.plain).accessibilityIdentifier("browseCategories")
          }
        }
      }.padding(.bottom, 28)
    }.background(Color(.systemBackground))
      .navigationTitle(Text(LocalizedStringKey(kind == .home ? "Home" : "New")))
      .toolbarTitleDisplayMode(.inlineLarge)
      .toolbar {
        if UIDevice.current.userInterfaceIdiom != .pad {
          ToolbarItem(placement: .topBarTrailing) { AccountButton(action: onAccount, inToolbar: true) }
        }
      }.navigationDestination(for: ExploreDestination.self) { _ in
        ExploreView(onAccount: onAccount)
      }.task {
      if kind == .home {
        await app.loadHome()
      } else { await app.loadExplore() }
    }.refreshable {
      if kind == .home {
        await app.loadHome(force: true)
      } else {
        await app.loadExplore(force: true)
      }
    }
  }

  @ViewBuilder var content: some View {
    let state = kind == .home ? app.home : app.explore
    switch state {
    case .idle, .loading:
      ForEach(0..<4, id: \.self) { index in ShelfSkeleton(hero: index == 0) }
    case .failed(let e):
      LoadFailureView(message: e) {
        if kind == .home { await app.loadHome(force: true) } else { await app.loadExplore(force: true) }
      }
    case .value(let shelves):
      ForEach(Array(shelves.enumerated()), id: \.element.id) { index, shelf in
        Group {
          ShelfView(shelf: shelf, hero: index == 0)
        }
          .onAppear {
            if kind == .home && index >= shelves.count - 2 {
              Task { await app.loadMoreHome() }
            }
          }
      }
      if kind == .home && app.homeLoadingMore { ProgressView().frame(maxWidth: .infinity) }
    }
  }
}

private struct SupportBannerCollapse: Layout {
  var visibility: CGFloat
  let bottomSpacing: CGFloat

  var animatableData: CGFloat {
    get { visibility }
    set { visibility = newValue }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let size = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
    return CGSize(width: size.width, height: (size.height + bottomSpacing) * visibility)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let widthProposal = ProposedViewSize(width: bounds.width, height: nil)
    let fullHeight = subviews[0].sizeThatFits(widthProposal).height
    subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.minY - fullHeight * (1 - visibility)),
      anchor: .topLeading, proposal: widthProposal)
  }
}

struct NewMusicShelf: View {
  let shelf: HomeShelf
  @State private var availableWidth: CGFloat = 390
  private var songs: [Song] { shelf.items.compactMap(\.catalogueSong) }
  private var isSongShelf: Bool { !songs.isEmpty && songs.count == shelf.items.count }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      NavigationLink(value: CatalogueShelfDestination(shelf: shelf)) {
        HStack(spacing: 5) {
          Text(shelf.title).font(.system(size: 20, weight: .bold)).lineLimit(2)
          Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.tertiary)
        }.frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.horizontal, 20).accessibilityIdentifier("shelf-all-" + shelf.title)
      if !shelf.subtitle.isEmpty {
        Text(shelf.subtitle).font(.system(size: 15)).foregroundStyle(.secondary)
          .padding(.horizontal, 20)
      }
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(alignment: .top, spacing: 12) {
          if isSongShelf {
            ForEach(Array(stride(from: 0, to: songs.count, by: 4)), id: \.self) { start in
              VStack(spacing: 0) {
                ForEach(Array(songs[start..<min(start + 4, songs.count)])) { song in
                  NewMusicSongRow(song: song, songs: songs, source: shelf.title)
                  if song.id != songs[min(start + 4, songs.count) - 1].id {
                    Divider().padding(.leading, 60)
                  }
                }
              }.frame(width: max(260, min(440, availableWidth - 66)))
            }
          } else {
            ForEach(shelf.items) { item in
              NewMusicItem(item: item, songs: songs, source: shelf.title,
                width: max(140, min(224, availableWidth * 0.4)))
            }
          }
        }.scrollTargetLayout()
      }.contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }.background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in availableWidth = width }
      }
    }
  }
}

struct NewMusicItem: View {
  @Namespace private var transitions
  @Environment(PlayerModel.self) private var player
  let item: ShelfItem
  let songs: [Song]
  let source: String
  let width: CGFloat
  var hero = false
  var pinned = false
  var body: some View {
    if let browseID = item.browseId {
      NavigationLink(value: CatalogueDestination(id: browseID,
        preview: item.albumTransitionPreview, namespace: transitions)) {
        MediaCard(item: item, hero: hero, width: width, isPinned: pinned, transitionNamespace: transitions)
      }.buttonStyle(.plain).accessibilityIdentifier("browseCard-" + browseID)
        .collectionContextMenu(target: CollectionActionTarget(
          id: browseID, title: item.title, subtitle: item.subtitle, thumbnailURL: item.thumbnailURL,
          songs: [], browseID: browseID))
    } else if let song = item.catalogueSong {
      Button { player.play(song, context: songs, source: source) } label: {
        MediaCard(item: item, hero: hero, width: width, isPinned: pinned)
      }.buttonStyle(.plain).accessibilityIdentifier("songCard-" + song.id)
        .songContextMenu(song: song)
    }
  }
}

struct NewMusicSongRow: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let song: Song
  let songs: [Song]
  let source: String
  var subtitle: String? = nil
  @State private var playlist = false
  private var current: Bool { player.current?.id == song.id }
  var body: some View {
    HStack(spacing: 0) {
      Button { player.play(song, context: songs, source: source) } label: {
        HStack(spacing: 12) {
          Artwork(url: song.thumbnailURL, radius: 4).frame(width: 48, height: 48)
            .overlay { SongArtworkPlaybackOverlay(songID: song.id, radius: 4) }
          VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
              Text(song.title).font(.system(size: 16)).lineLimit(1)
                .foregroundStyle(.primary)
              if song.isExplicit == true { ExplicitBadge() }
            }
            Text(subtitle ?? song.artist).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("newSong-" + song.id)
      Menu { SongNativeActions(song: song, onPlaylist: { playlist = true }, beforeAction: {}) } label: {
        Image(systemName: "ellipsis").font(.system(size: 16)).foregroundStyle(.secondary)
          .frame(width: 32, height: 48).contentShape(Rectangle())
      }.tint(.primary).accessibilityLabel("Options for " + song.title)
    }.frame(height: 56).songContextMenu(song: song)
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }
  }
}

extension ShelfItem {
  var catalogueSong: Song? {
    guard browseId == nil, let videoId else { return nil }
    return Song(videoId: videoId, title: title,
      artist: InnertubeParser.artistFromSubtitle(subtitle) ?? "Artist unavailable",
      thumbnailURL: thumbnailURL, isExplicit: isExplicit, allowsOriginalVideoPlayback: true)
  }
}

struct ShelfView: View {
  let shelf: HomeShelf
  var hero = false
  var pinnedIDs: [String] = []
  var vertical = false
  @State private var availableWidth: CGFloat = 390
  private var gridWidth: CGFloat {
    let columns: CGFloat = tablet ? 4 : 2
    let margin: CGFloat = tablet ? 34 : 20
    let spacing: CGFloat = tablet ? 16 : 12
    return max(100, ((availableWidth - margin * 2 - spacing * (columns - 1)) / columns).rounded(.down))
  }
  private var songs: [Song] { shelf.items.compactMap(\.catalogueSong) }
  private var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
  private var cardWidth: CGFloat {
    if tablet { return hero ? min(260, max(180, (availableWidth - 100) / 3))
      : max(160, min(224, (availableWidth - 116) / 4)) }
    return hero ? min(availableWidth * 0.615, 340) : max(140, min(224, availableWidth * 0.4))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(shelf.title).font(.system(size: 20, weight: .bold)).lineLimit(2)
        if !shelf.subtitle.isEmpty {
          Text(shelf.subtitle).font(.system(size: 15)).foregroundStyle(.secondary).lineLimit(1)
        }
      }.padding(.horizontal, tablet ? 34 : 20)
      if vertical {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(gridWidth), spacing: tablet ? 16 : 12, alignment: .top),
          count: tablet ? 4 : 2), alignment: .leading, spacing: 18) {
          ForEach(shelf.items) { item in
            NewMusicItem(item: item, songs: songs, source: shelf.title, width: gridWidth,
              hero: false, pinned: item.browseId.map { pinnedIDs.contains($0) } == true)
          }
        }.padding(.horizontal, tablet ? 34 : 20)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(alignment: .top, spacing: tablet ? 16 : 12) {
            ForEach(shelf.items) { item in
              NewMusicItem(item: item, songs: songs, source: shelf.title,
                width: cardWidth,
                hero: hero, pinned: item.browseId.map { pinnedIDs.contains($0) } == true)
            }
          }.scrollTargetLayout()
        }.contentMargins(.horizontal, tablet ? 34 : 20, for: .scrollContent)
          .scrollTargetBehavior(.viewAligned)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in availableWidth = width }
      }
    }
  }
}

struct MediaCard: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  let item: ShelfItem
  var hero = false
  var width: CGFloat = 150
  var isPinned = false
  var transitionNamespace: Namespace.ID? = nil
  private var isCurrent: Bool {
    item.browseId == nil && item.videoId != nil && item.videoId == player.current?.videoId
  }
  private var artist: Bool { item.browseId?.hasPrefix("UC") == true }
  private var titleColor: Color { .primary }
  var body: some View {
    if hero {
      ZStack(alignment: .bottomLeading) {
        Artwork(url: item.thumbnailURL, radius: 12).frame(width: width, height: width * 4 / 3)
          .overlay { SongArtworkPlaybackOverlay(songID: item.videoId, radius: hero ? 12 : artist ? width / 2 : 5) }
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 3) {
            if isPinned { Image(systemName: "pin.fill").font(.system(size: 12)) }
            Text(item.title).font(.system(size: 15, weight: .medium)).lineLimit(2)
              .foregroundStyle(.white)
            if item.isExplicit == true { ExplicitBadge() }
          }
          if !item.subtitle.isEmpty {
            Text(item.subtitle).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7))
              .lineLimit(1)
          }
        }.padding(.horizontal, 16).padding(.top, 48).padding(.bottom, 16)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(LinearGradient(colors: [.clear, .black.opacity(0.68)],
            startPoint: .top, endPoint: .bottom))
      }.frame(width: width).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
        .modifier(CatalogueAlbumZoomSource(id: item.browseId, namespace: transitionNamespace))
    } else {
      VStack(alignment: .leading, spacing: 0) {
        Artwork(url: item.thumbnailURL, radius: artist ? width / 2 : 5)
          .frame(width: width, height: width)
          .overlay { SongArtworkPlaybackOverlay(songID: item.videoId, radius: hero ? 12 : artist ? width / 2 : 5) }
          .overlay(RoundedRectangle(cornerRadius: artist ? width / 2 : 5)
            .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5))
          .modifier(CatalogueAlbumZoomSource(id: item.browseId, namespace: transitionNamespace))
          .padding(.bottom, 5)
        HStack(spacing: 3) {
          if isPinned {
            Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(.secondary)
              .accessibilityLabel("Pinned")
          }
          Text(item.title).font(.system(size: 13)).foregroundStyle(titleColor).lineLimit(1)
          if item.isExplicit == true { ExplicitBadge() }
        }
        if !item.subtitle.isEmpty {
          Text(InnertubeParser.artistFromSubtitle(item.subtitle) ?? item.subtitle)
            .font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
        }
      }.frame(width: width, alignment: .leading)
    }
  }
}

struct ShelfSkeleton: View {
  var hero = false
  @State private var availableWidth: CGFloat = 390
  var body: some View {
    let width = hero ? min(availableWidth * 0.615, 340) : max(140, min(224, availableWidth * 0.4))
    VStack(alignment: .leading, spacing: 12) {
      RoundedRectangle(cornerRadius: 5).fill(.secondary.opacity(0.2)).frame(width: 170, height: 24)
        .padding(.horizontal, 20)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: 12) {
          ForEach(0..<3, id: \.self) { _ in
            VStack(alignment: .leading, spacing: 5) {
              RoundedRectangle(cornerRadius: hero ? 12 : 5).fill(.secondary.opacity(0.13))
                .frame(width: width, height: hero ? width * 4 / 3 : width)
              if !hero {
                RoundedRectangle(cornerRadius: 3).fill(.secondary.opacity(0.13)).frame(width: width * 0.8, height: 13)
                RoundedRectangle(cornerRadius: 3).fill(.secondary.opacity(0.08)).frame(width: width * 0.6, height: 13)
              }
            }
          }
        }.padding(.horizontal, 20)
      }
    }.accessibilityHidden(true).background {
      GeometryReader { geometry in
        Color.clear.onChange(of: geometry.size.width, initial: true) { _, width in availableWidth = width }
      }
    }
  }
}

struct SongRow: View {
  @Environment(AppModel.self) var app
  @Environment(PlayerModel.self) var p
  let song: Song
  let context: [Song]
  var searchStyle = false
  var radioPlayback = false
  var trackNumber: Int? = nil
  var onSelect: (() -> Void)? = nil
  var selectionAction: (() -> Void)? = nil
  var onHold: (() -> Void)? = nil
  var selected = false
  @State private var playlist = false
  private var isCurrent: Bool {
    p.current?.videoId == song.videoId
  }
  private var activeTint: Color { app.accentColor }
  var body: some View {
    HStack(spacing: 0) {
      Button {
        if let selectionAction {
          selectionAction()
          return
        }
        onSelect?()
        if radioPlayback {
          p.playRadio(song, source: "Search")
        } else {
          p.play(song, context: context)
        }
      } label: {
        HStack(spacing: trackNumber != nil ? 16 : searchStyle ? 14 : 12) {
          if let trackNumber {
            Group {
              if isCurrent {
                PlaybackWaveform()
              } else {
                Text("\(trackNumber)").font(.amber(size: 16)).foregroundStyle(.secondary)
              }
            }.frame(width: 24, height: 52)
          } else {
            Artwork(
              url: song.thumbnailURL, radius: searchStyle ? 8 : 9,
              contentMode: song.videoThumbnail == true ? .fit : .fill,
              showPlaceholderIcon: !song.isLocal
            ).frame(width: searchStyle ? 52 : 54, height: searchStyle ? 52 : 54)
              .overlay {
                SongArtworkPlaybackOverlay(songID: song.id, radius: searchStyle ? 8 : 9)
              }
          }
          VStack(alignment: .leading, spacing: searchStyle ? 2 : 0) {
            Text(song.title).font(.amber(size: 16, weight: .medium))
              .foregroundStyle(.primary).lineLimit(1)
            HStack(spacing: 4) {
              if song.isExplicit == true { ExplicitBadge() }
              Text(song.artist).font(.amber(size: 14)).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer()
          if selected {
            Image("AndroidCheckCircle").resizable().frame(width: 20, height: 20).foregroundStyle(
              activeTint)
          }
          if let duration = song.durationText {
            Text(duration).font(.amber(size: 12, weight: .medium)).foregroundStyle(.secondary)
          }
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)

      Menu {
        SongNativeActions(song: song, onPlaylist: { playlist = true }, beforeAction: { onSelect?() })
      } label: {
        Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold))
          .frame(width: 40, height: 48).contentShape(Rectangle())
      }.accessibilityLabel("Options for " + song.title + " by " + song.artist)
        .accessibilityIdentifier("songOptions-" + song.videoId)
    }.padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 4)
      .background(selected ? activeTint.opacity(0.14) : .clear)
      .animation(.easeInOut(duration: 0.25), value: isCurrent)
      .songContextMenu(song: song, selectionHold: onHold, onPresent: onSelect)
      .sheet(isPresented: $playlist) { NavigationStack { AddToPlaylistView(song: song) } }

  }
}

@MainActor @Observable
final class ExplorePage<Element: Sendable> {
  private(set) var state: AppModel.FeedState<[Element]> = .idle
  @ObservationIgnored private var generation = 0

  func load(refresh: Bool = false, request: () async throws -> [Element]) async {
    guard !Task.isCancelled else { return }
    if case .value = state {
      guard refresh else { return }
    } else {
      state = .loading
    }
    generation += 1
    let current = generation
    defer {
      if current == generation, Task.isCancelled, case .loading = state { state = .idle }
    }
    do {
      let items = try await request()
      guard current == generation, !Task.isCancelled else { return }
      if items.isEmpty, case .value = state { return }
      state = .value(items)
    } catch {
      guard current == generation, !Task.isCancelled else { return }
      if case .value = state { return }
      state = .failed(error.localizedDescription)
    }
  }
}

private struct ExploreBackGesture: ViewModifier {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.layoutDirection) private var direction
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    content
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      .simultaneousGesture(
        DragGesture(minimumDistance: 16, coordinateSpace: .local).onEnded { value in
          let rtl = direction == .rightToLeft
          let start = rtl ? width - value.startLocation.x : value.startLocation.x
          let travel = rtl ? -value.translation.width : value.translation.width
          guard width > 0, (0...20).contains(start), travel > width * 0.5,
            travel > abs(value.translation.height) * 2 else { return }
          dismiss()
        }
      )
  }
}

struct ExploreView: View {
  let onAccount: () -> Void
  @State private var page = ExplorePage<MoodGenreSection>()
  var body: some View {
    GeometryReader { geometry in
      let columns = max(2, min(6, Int((geometry.size.width - 20) / 232)))
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 22) {
          PageHeader(title: "Explore", account: onAccount)
          switch page.state {
          case .idle, .loading: ShelfSkeleton()
          case .failed(let error):
            ContentUnavailableView {
              Label("Couldn’t load categories", systemImage: "wifi.exclamationmark")
            } description: {
              Text(error)
            } actions: {
              Button("Retry") { Task { await load() } }
            }
          case .value(let sections):
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
              spacing: 12
            ) {
              ForEach(categories(sections)) { category in
                NavigationLink(value: category) {
                  MoodGenreCard(category: category)
                }.buttonStyle(.plain).accessibilityIdentifier("exploreCategory-" + category.id)
              }
            }.padding(.horizontal, 16)
          }
        }.padding(.bottom, 180)
      }.refreshable { await load(refresh: true) }.task { await load() }
        .modifier(ExploreBackGesture())
    }
  }
  private func categories(_ sections: [MoodGenreSection]) -> [MoodGenre] {
    var seen = Set<String>()
    return sections.flatMap(\.items).filter { seen.insert($0.id).inserted }
  }
  private func load(refresh: Bool = false) async {
    await page.load(refresh: refresh) { try await MusicRepository.shared.moodsAndGenres() }
  }
}

struct MoodGenreCard: View {
  let category: MoodGenre
  var searchStyle = false
  var artworkActive = true
  @State private var artwork: UIImage?
  private var rgb: UInt32 {
    let colors: [UInt32] = [
      0xCC6A55, 0xC07A92, 0x9C8AC0, 0x8090C8, 0xD0A060, 0x6A88B0, 0x7AAED0, 0x86B890,
    ]

    let hash = category.title.utf16.reduce(Int32(0)) { ($0 &* 31) &+ Int32($1) }
    return category.stripeColor ?? colors[Int(UInt32(bitPattern: hash) & 0x7fff_ffff) % 8]
  }
  private var color: Color {
    Color(
      red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: searchStyle ? .bottomLeading : .topLeading) {
        color.brightness(-0.08)
        ZStack {
          color.brightness(-0.25)
          if let artwork { Image(uiImage: artwork).resizable().scaledToFill() }
        }.frame(width: geometry.size.width * (searchStyle ? 1 : 0.72), height: geometry.size.height).clipped()
          .frame(maxWidth: .infinity, alignment: .trailing)
        LinearGradient(colors: searchStyle ? [.clear, .black.opacity(0.36)] : [.black.opacity(0.24), .clear], startPoint: .top, endPoint: .bottom)
        Text(category.title).font(searchStyle ? .system(size: 16, weight: .semibold) : .amber(size: 16, weight: .bold)).foregroundStyle(.white)
          .shadow(color: .black.opacity(0.35), radius: 6, y: 1).lineLimit(2)
          .padding(.horizontal, searchStyle ? 12 : 14).padding(.vertical, 12)
      }.clipShape(RoundedRectangle(cornerRadius: searchStyle ? 14 : 18))
    }.aspectRatio(searchStyle ? 1.78 : 1.72, contentMode: .fit)
      .task(id: artworkActive ? category.id : nil) {
        guard artworkActive, artwork == nil else { return }
        await loadArtwork()
      }
  }
  @MainActor private func loadArtwork() async {
    guard let shelves = try? await MusicRepository.shared.moodShelves(category),
      !Task.isCancelled,
      let url = shelves.lazy.flatMap(\.items).compactMap(\.thumbnailURL).first,
      let image = await ArtworkImageStore.shared.image(for: url, pixels: 720), !Task.isCancelled
    else { return }
    if searchStyle { artwork = image; return }
    let rendered = await MoodArtworkRenderer.shared.duotone(image, rgb: rgb)
    guard !Task.isCancelled else { return }
    artwork = rendered
  }
}

actor MoodArtworkRenderer {
  static let shared = MoodArtworkRenderer()
  private var cachedContext: CIContext?

  func duotone(_ source: UIImage, rgb: UInt32) -> UIImage? {
    guard !Task.isCancelled, let image = CIImage(image: source) else { return nil }
    let context: CIContext
    if let cachedContext { context = cachedContext }
    else {
      context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
      cachedContext = context
    }

    let base = [Double((rgb >> 16) & 255), Double((rgb >> 8) & 255), Double(rgb & 255)].map {
      $0 / 255
    }
    let shadow = base.map { $0 * 0.32 }
    let highlight = base.map { $0 * 0.68 + 0.32 }
    func vector(_ channel: Int) -> CIVector {
      let span = highlight[channel] - shadow[channel]
      return CIVector(x: span * 0.299, y: span * 0.587, z: span * 0.114, w: 0)
    }
    let filter = CIFilter.colorMatrix()
    filter.inputImage = image
    filter.rVector = vector(0)
    filter.gVector = vector(1)
    filter.bVector = vector(2)
    filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
    filter.biasVector = CIVector(x: shadow[0], y: shadow[1], z: shadow[2], w: 0)
    guard let output = filter.outputImage,
      let rendered = context.createCGImage(output, from: output.extent), !Task.isCancelled
    else { return nil }
    return UIImage(cgImage: rendered)
  }
}
struct MoodGenreView: View {
  let category: MoodGenre
  @State private var page = ExplorePage<HomeShelf>()
  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 26) {
        switch page.state {
        case .idle, .loading: ShelfSkeleton()
        case .failed(let error): Text(error).foregroundStyle(.secondary).padding()
        case .value(let shelves): ForEach(shelves) { ShelfView(shelf: $0) }
        }
      }.padding(.bottom, 180)
    }.modifier(ExploreBackGesture()).navigationTitle(category.title).task {
      await page.load { try await MusicRepository.shared.moodShelves(category) }
    }
  }
}

private extension ShelfItem {
  var albumTransitionPreview: DetailPage? {
    guard let id = browseId, id.hasPrefix("MPRE") || id.hasPrefix("OLAK") else { return nil }
    return DetailPage(browseId: id, title: title, subtitle: subtitle, thumbnailURL: thumbnailURL,
      kind: .album, songs: [], sections: [])
  }
}

struct CatalogueAlbumZoomSource: ViewModifier {
  let id: String?
  let namespace: Namespace.ID?
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *), !app.settings.reduceAnimation, !reduceMotion,
      let id, let namespace, id.hasPrefix("MPRE") || id.hasPrefix("OLAK") {
      content.matchedTransitionSource(id: id, in: namespace)
    } else { content }
  }
}
struct CatalogueAlbumZoomDestination: ViewModifier {
  let id: String
  let namespace: Namespace.ID?
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ViewBuilder func body(content: Content) -> some View {
    if #available(iOS 18.0, *), !app.settings.reduceAnimation, !reduceMotion, let namespace,
      id.hasPrefix("MPRE") || id.hasPrefix("OLAK") {
      content.navigationTransition(.zoom(sourceID: id, in: namespace))
    } else { content }
  }
}
