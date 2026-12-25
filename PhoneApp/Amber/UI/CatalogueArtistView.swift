import Observation
import SwiftUI

struct CatalogueArtistView: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  let page: DetailPage
  let wash: Color
  var artworkRequest: @Sendable (DetailPage) async -> ArtistArtwork? = {
    await ArtistArtworkRepository.shared.artwork(for: $0)
  }
  var networkAvailable: () -> Bool? = { ConnectionCost.shared.isAvailable }
  @State private var signature: ArtistSignature?
  @AppStorage("artist_signatures_enabled") private var showsSignatures = true
  @AppStorage("artist_signatures_wikimedia_url") private var signatureEndpoint = ""
  @State private var artworkIdentity: ArtistArtworkIdentity?
  @State private var information = false
  @State private var headerCollapsed = false
  @State private var artistArtwork: ArtistArtwork?
  @State private var logo: UIImage?
  @State private var visible = false
  private var background: Color {
    guard let value = ArtistPageTone.background(artistArtwork?.backgroundHex) else { return wash }
    return Color(argb: Int32(bitPattern: 0xff000000 | value))
  }
  private var animation: Animation? { app.settings.reduceAnimation || reduceMotion ? nil : .smooth(duration: 0.4) }
  private var toolbarTint: Color { colorScheme == .dark ? .white : .black }
  private var motionAllowed: Bool {
    app.settings.animatedCanvas && !reduceMotion
      && ((app.settings.canvasOverCellular && !UserDefaults.standard.bool(forKey: "data_saver")) || ConnectionCost.shared.isMetered != true)
  }
  private var favorite: Bool {
    app.musicLibrary.favoriteArtistIDs?.contains(MusicLibrary.collectionID(page.browseId)) == true
  }
  private var shareURL: URL? { URL(string: "https://music.youtube.com/channel/" + page.browseId) }
  private var songShelf: HomeShelf? {
    page.sections.first { !$0.items.isEmpty && $0.items.allSatisfy { $0.catalogueSong != nil } }
  }
  private var topSongs: [Song] { page.songs.isEmpty ? songShelf?.items.compactMap(\.catalogueSong) ?? [] : page.songs }
  private var hasBiography: Bool { page.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false }

  private struct ArtworkLookup: Equatable {
    let identity: ArtistArtworkIdentity
    let networkAvailable: Bool
  }

  var body: some View {
    GeometryReader { geometry in
      let wideDisplay = UIDevice.current.userInterfaceIdiom == .pad || MusicDisplayLayout.hasDivision(in: geometry)
      let landscapeArtwork = wideDisplay && geometry.size.width > geometry.size.height
      let heroHeight = ArtistHeroLayout.height(in: geometry.size, wideDisplay: wideDisplay,
        expansive: landscapeArtwork && geometry.size.width >= 760)
      ScrollView {
        VStack(spacing: 28) {
          hero(width: geometry.size.width, height: heroHeight, landscapeArtwork: landscapeArtwork)
          catalogueHighlights(width: geometry.size.width, wideDisplay: wideDisplay)
          ForEach(page.sections.filter { $0.id != songShelf?.id }) { shelf in
            NewMusicShelf(shelf: shelf)
          }
          if hasBiography {
            Button { information = true } label: {
              VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 5) {
                  Text("About").font(.system(size: 20, weight: .bold))
                  Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).opacity(0.55)
                }
                Text(page.description ?? "").font(.system(size: 15)).opacity(0.75).lineLimit(3)
                  .frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
              }.padding(.horizontal, 20)
            }.buttonStyle(.plain).accessibilityIdentifier("artist-biography")
          }
        }.padding(.bottom, 32)
      }
      .coordinateSpace(name: "catalogueArtistScroll")
      .ignoresSafeArea(edges: .top)
      .onPreferenceChange(ArtistHeroOffset.self) { value in
        headerCollapsed = value < 48 - heroHeight
      }
      .environment(\.colorScheme, .dark)
      .tint(.white)
    }
    .background(background.ignoresSafeArea()).foregroundStyle(.white).tint(toolbarTint)
    .preference(key: ChromeSchemePreference.self, value: .dark)
    .navigationTitle(headerCollapsed ? page.title : "").navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .toolbarBackground(headerCollapsed ? .automatic : .hidden, for: .navigationBar)
    .toolbar {
      ToolbarItemGroup(placement: .topBarTrailing) {
        if let shareURL {
          ShareLink(item: shareURL) { Image(systemName: "square.and.arrow.up").foregroundStyle(toolbarTint) }
            .tint(toolbarTint)
        }
        artistMenu.tint(toolbarTint)
      }
    }
    .sheet(isPresented: $information) {
      ArtistInformationView(page: page, wash: background)
        .presentationDetents([.large]).presentationDragIndicator(.hidden)
    }
    .accessibilityIdentifier("catalogueArtist-" + page.browseId)
    .onAppear { visible = true }.onDisappear { visible = false }
    .task(id: ArtworkLookup(identity: ArtistArtworkIdentity(page), networkAvailable: networkAvailable() != false)) {
      let identity = ArtistArtworkIdentity(page)
      if artworkIdentity != identity {
        artworkIdentity = identity
        artistArtwork = nil
        logo = nil
      }
      guard networkAvailable() != false else { return }
      let resolved: ArtistArtwork?
      if let artistArtwork { resolved = artistArtwork }
      else { resolved = await artworkRequest(page) }
      guard !Task.isCancelled, let resolved else { return }
      let image: UIImage?
      if let logo { image = logo }
      else if let url = resolved.logoURL { image = await ArtworkImageStore.shared.image(for: url, pixels: 1200) }
      else { image = nil }
      guard !Task.isCancelled else { return }
      withAnimation(animation) {
        artistArtwork = resolved
        logo = image
      }
    }
  }

  private func catalogueHighlights(width: CGFloat, wideDisplay: Bool) -> some View {
    let release = ArtistReleaseSelection.featured(in: page.sections)
    let sideBySide = wideDisplay && width >= 760
      && release != nil && !topSongs.isEmpty
    let layout = sideBySide
      ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
      : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
    return layout {
      if let release {
        ArtistFeaturedReleaseCard(item: release).id(release.browseId ?? release.id)
          .padding(.horizontal, 20)
          .frame(maxWidth: sideBySide ? width * 0.38 : .infinity)
      }
      if !topSongs.isEmpty { songPreview }
    }
  }

  private func hero(width: CGFloat, height: CGFloat, landscapeArtwork: Bool) -> some View {
    let wideStill = landscapeArtwork ? artistArtwork?.wideStillURL : nil
    let wideVideo = landscapeArtwork ? artistArtwork?.wideVideoURL : nil
    let video = wideVideo ?? (wideStill == nil ? artistArtwork?.videoURL : nil)
    let logoWidth = max(1, width - 100)
    let logoHeight = logo == nil ? 41 : min(110, logoWidth / max(0.1, artistArtwork?.logoAspectRatio ?? 3))
    return ZStack(alignment: .bottom) {
      ArtistPhotoBackdrop(url: wideStill ?? artistArtwork?.stillURL ?? page.thumbnailURL, wash: background,
        height: height, videoURL: motionAllowed ? video : nil,
        active: visible && !headerCollapsed && !information)
      VStack(spacing: 16) {
        Group {
        if let logo {
          Image(uiImage: logo).resizable().scaledToFit().frame(width: logoWidth, height: logoHeight)
            .accessibilityLabel(page.title).accessibilityIdentifier("artist-logo")
        } else if showsSignatures, let signature, signature.artistName == page.title {
          VStack(spacing: 3) {
            AsyncImage(url: signature.imageURL) { image in
              image.resizable().renderingMode(.template).scaledToFit()
            } placeholder: {
              Text(page.title).font(.system(size: 34, weight: .bold))
            }
            .frame(maxWidth: 300, maxHeight: 84)
            .accessibilityLabel(page.title)
            Text(page.title).font(.caption.weight(.medium)).opacity(0.85)
          }
        } else {
        Text(page.title).font(.system(size: 34, weight: .bold)).multilineTextAlignment(.center)
        }
        }.accessibilityAddTraits(.isHeader).accessibilityIdentifier("artist-title")
          .task(id: "\(page.title):\(showsSignatures):\(signatureEndpoint)") {
            signature = nil
            guard showsSignatures, !page.title.isEmpty else { return }
            if case .found(let found) = await ArtistSignatureRepository.shared.signature(
              for: page.title, endpointOverride: signatureEndpoint)
            {
              signature = found
            }
          }
        HStack(spacing: 24) {
          Button { information = true } label: {
            Image(systemName: "info").font(.system(size: 22, weight: .semibold))
              .frame(width: 48, height: 48)
          }.buttonStyle(ArtistGlassButtonStyle()).disabled(!hasBiography)
            .accessibilityLabel("Artist information").accessibilityIdentifier("artist-information")
          Button { player.playQueue(topSongs, source: page.title) } label: {
            Image(systemName: "play.fill").font(.system(size: 28, weight: .semibold))
              .frame(width: 72, height: 72)
          }.buttonStyle(ArtistGlassButtonStyle(prominent: true)).disabled(topSongs.isEmpty)
            .accessibilityLabel("Play").accessibilityIdentifier("artist-play")
          Button { app.toggleCatalogueArtistFavorite(page) } label: {
            Image(systemName: favorite ? "star.fill" : "star").font(.system(size: 23, weight: .medium))
              .frame(width: 48, height: 48)
          }.buttonStyle(ArtistGlassButtonStyle())
            .accessibilityLabel(favorite ? "Undo Favorite" : "Favorite")
            .accessibilityValue(favorite ? "On" : "Off").accessibilityIdentifier("artist-favorite")
        }
      }.padding(.horizontal, 20)
    }.frame(height: height)
      .background {
        GeometryReader { geometry in
          Color.clear.preference(key: ArtistHeroOffset.self,
            value: geometry.frame(in: .named("catalogueArtistScroll")).minY)
        }
      }
  }

  private var songPreview: some View {
    VStack(alignment: .leading, spacing: 12) {
      NavigationLink(value: ArtistSongsDestination(page: page, preview: topSongs)) {
        HStack(spacing: 5) {
          Text("Top Songs").font(.system(size: 20, weight: .bold))
          Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).opacity(0.55)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.horizontal, 20).accessibilityIdentifier("artist-all-songs")
      VStack(spacing: 0) {
        ForEach(Array(topSongs.prefix(5))) { song in
          NewMusicSongRow(song: song, songs: topSongs, source: page.title, subtitle: song.albumName)
          if song.id != topSongs.prefix(5).last?.id {
            Divider().overlay(.white.opacity(0.12)).padding(.leading, 60)
          }
        }
      }.padding(.horizontal, 20)
    }
  }

  private var artistMenu: some View {
    Menu {
      Button { app.toggleCatalogueArtistFavorite(page) } label: {
        Label(LocalizedStringKey(favorite ? "Undo Favorite" : "Favorite"), systemImage: "star")
      }
      if let seed = topSongs.first(where: \.isYouTube) {
        Divider()
        Button { player.playRadio(seed, source: page.title) } label: {
          Label("Create Station", systemImage: "dot.radiowaves.left.and.right")
        }
      }
      if !topSongs.isEmpty {
        Divider()
        Button { player.addToQueue(topSongs, playNext: true) } label: {
          Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward")
        }
        Button { player.addToQueue(topSongs) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
      }
      if hasBiography {
        Divider()
        Button { information = true } label: { Label("Artist information", systemImage: "info.circle") }
      }
    } label: { Image(systemName: "ellipsis").foregroundStyle(toolbarTint) }.accessibilityLabel("Artist options")
  }
}

enum ArtistHeroLayout {
  static func height(in viewport: CGSize, wideDisplay: Bool, expansive: Bool) -> CGFloat {
    let naturalHeight = viewport.width * 1.21
    guard wideDisplay else { return naturalHeight }
    if expansive {
      return min(naturalHeight, max(viewport.height * 0.68,
        min(viewport.width * 0.52, viewport.height * 0.84)))
    }
    return min(naturalHeight, max(320, viewport.height * 0.68))
  }
}

enum ArtistPageTone {
  static func background(_ hex: String?) -> UInt32? {
    guard let hex, hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
    let channels = [Int((value >> 16) & 255), Int((value >> 8) & 255), Int(value & 255)]
    let highest = channels.max() ?? 0
    let lowest = channels.min() ?? 0
    let ceiling = highest - lowest <= 1 ? 89 : 102
    let reduction = max(0, highest - ceiling)
    let rgb = channels.map { UInt32(max(0, $0 - reduction)) }
    return rgb[0] << 16 | rgb[1] << 8 | rgb[2]
  }
}

enum ArtistReleaseSelection {
  static func year(_ subtitle: String) -> Int? {
    subtitle.components(separatedBy: CharacterSet.decimalDigits.inverted)
      .first { $0.count == 4 && (1900...2100).contains(Int($0) ?? 0) }.flatMap(Int.init)
  }

  static func featured(in shelves: [HomeShelf]) -> ShelfItem? {
    let releaseTitles: Set<String> = ["albums", "singles & eps", "singles", "eps"]
    var seen = Set<String>()
    let candidates = shelves.filter {
      $0.moreEndpoint?.id.hasPrefix("MPAD") == true
        || releaseTitles.contains($0.title.lowercased())
    }.compactMap { shelf in
      shelf.items.first { $0.browseId?.hasPrefix("MPRE") == true }
    }.filter { seen.insert($0.browseId ?? $0.id).inserted }
    guard candidates.count > 1 else { return candidates.first }
    guard candidates.allSatisfy({ year($0.subtitle) != nil }),
      let newest = candidates.compactMap({ year($0.subtitle) }).max() else { return nil }
    let matches = candidates.filter { year($0.subtitle) == newest }
    return matches.count == 1 ? matches.first : nil
  }
}

private struct ArtistFeaturedReleaseCard: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var transition
  let item: ShelfItem
  @State private var details: DetailPage?
  @State private var adding = false
  @State private var failure: String?
  private var id: String { item.browseId ?? item.id }
  private var saved: Bool {
    let key = MusicLibrary.collectionID(id)
    guard details != nil || app.musicLibrary.collections.first(where: { $0.id == key })?.catalogueSongIDs != nil
    else { return false }
    return app.musicLibrary.containsCompleteCollection(key, catalogue: details)
  }
  private var preview: DetailPage {
    details ?? DetailPage(browseId: id, title: item.title, subtitle: item.subtitle,
      thumbnailURL: item.thumbnailURL, kind: .album, songs: [], sections: [])
  }
  var body: some View {
    HStack(spacing: 12) {
      NavigationLink(value: CatalogueDestination(id: id, preview: preview, namespace: transition)) {
        HStack(spacing: 12) {
          Artwork(url: item.thumbnailURL, radius: 9, pixels: 600)
            .frame(width: 96, height: 96)
            .modifier(CatalogueAlbumZoomSource(id: id, namespace: transition))
          VStack(alignment: .leading, spacing: 3) {
            if let year = ArtistReleaseSelection.year(details?.subtitle ?? item.subtitle) {
              Text(String(year)).font(.system(size: 13)).foregroundStyle(.white.opacity(0.65))
            }
            Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(2)
            if let details, details.continuation == nil, !details.songs.isEmpty {
              Text("\(details.songs.count) songs").font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.65))
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("artist-featured-release")
        Button {
          guard !adding && !saved else { return }
          adding = true
          Task {
            defer { adding = false }
            do {
              let page: DetailPage
              if let details { page = details }
              else { page = try await MusicRepository.shared.detail(id) }
              try await app.addToMusicLibrary(page)
              details = page
            } catch { failure = error.localizedDescription }
          }
        } label: {
          Image(systemName: saved ? "checkmark" : "plus")
            .font(.system(size: 19, weight: .semibold))
            .contentTransition(app.settings.reduceAnimation || reduceMotion ? .identity : .symbolEffect(.replace))
            .opacity(adding ? 0 : saved ? 0.65 : 1)
            .frame(width: 32, height: 32)
            .overlay { if adding { ProgressView().tint(.white) } }
            .background(.white.opacity(saved ? 0 : 0.15), in: Circle())
        }.buttonStyle(.plain).disabled(adding || saved)
          .accessibilityLabel(saved ? "Added to Library" : "Add album to Library")
          .accessibilityIdentifier(saved ? "artist-featured-saved" : "artist-featured-add")
    }.padding(12).foregroundStyle(.white)
      .modifier(ArtistFeaturedCardBackground())
      .collectionContextMenu(target: CollectionActionTarget(id: id, title: item.title,
        subtitle: item.subtitle, thumbnailURL: item.thumbnailURL, songs: details?.songs ?? [],
        page: details, browseID: id, kind: .album))
      .task(id: id) {
        let page = try? await MusicRepository.shared.detail(id)
        guard !Task.isCancelled else { return }
        details = page
      }
      .alert("Library", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
        Button("OK", role: .cancel) { failure = nil }
      } message: { Text(failure ?? "") }
  }
}

private struct ArtistFeaturedCardBackground: ViewModifier {
  @Environment(AppModel.self) private var app
  @ViewBuilder func body(content: Content) -> some View {
    if app.settings.reduceBlur {
      content.background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    } else if #available(iOS 26.0, *) {
      content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    } else {
      content.background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
  }
}

private struct ArtistPhotoBackdrop: View {
  @Environment(AppModel.self) private var app
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let url: URL?
  let wash: Color
  let height: CGFloat
  var videoURL: URL? = nil
  var active = true
  @State private var rendered = false
  @State private var image: UIImage?
  @State private var imageSource: URL?
  var body: some View {
    GeometryReader { geometry in
      ZStack {
      wash
      if let source = url, let picture = imageSource == source ? image : ArtworkImageStore.shared.cached(for: source, pixels: 1200) {
        Image(uiImage: picture).resizable().scaledToFill().transition(.opacity)
      }
      if let videoURL {
        CanvasView(url: videoURL, isPlaying: active && scenePhase == .active && !reduceMotion,
          onFrame: nil, onRenderedChanged: { rendered = $0 })
          .opacity(rendered ? 1 : 0).animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: rendered)
          .accessibilityIdentifier("artist-motion-artwork")
      }
      }
      .frame(width: geometry.size.width, height: height).clipped()
      .overlay {
          LinearGradient(stops: [.init(color: .clear, location: 0.36),
            .init(color: wash.opacity(0.45), location: 0.6), .init(color: wash, location: 1)],
            startPoint: .top, endPoint: .bottom)
        }
    }.frame(height: height).accessibilityHidden(true)
      .onChange(of: videoURL) { _, _ in rendered = false }
      .task(id: url) {
        guard let url else { image = nil; imageSource = nil; return }
        let cached = ArtworkImageStore.shared.cached(for: url, pixels: 1200) != nil
        let picture = await ArtworkImageStore.shared.image(for: url, pixels: 1200)
        guard !Task.isCancelled else { return }
        withAnimation(cached || reduceMotion || app.settings.reduceAnimation ? nil : .easeOut(duration: 0.2)) {
          image = picture
          imageSource = url
        }
      }
  }
}

private struct ArtistGlassButtonStyle: ButtonStyle {
  var prominent = false
  func makeBody(configuration: Configuration) -> some View {
    Group {
      if #available(iOS 26.0, *) {
        configuration.label.foregroundStyle(prominent ? Color.black.opacity(0.8) : .white)
          .glassEffect(prominent ? .regular.tint(.white.opacity(0.8)).interactive() : .regular.interactive(), in: .circle)
      } else {
        configuration.label.background(prominent ? .thickMaterial : .ultraThinMaterial, in: Circle())
      }
    }.opacity(configuration.isPressed ? 0.75 : 1)
  }
}

private struct ArtistInformationView: View {
  @Environment(\.dismiss) private var dismiss
  let page: DetailPage
  let wash: Color
  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        ScrollView {
          VStack(alignment: .leading, spacing: 32) {
            ArtistPhotoBackdrop(url: page.thumbnailURL, wash: wash, height: geometry.size.width * 0.94)
              .overlay(alignment: .bottomLeading) {
                Text(page.title).font(.system(size: 34, weight: .bold)).padding(.horizontal, 20)
                  .accessibilityAddTraits(.isHeader)
              }
            if let description = page.description, !description.isEmpty {
              VStack(alignment: .leading, spacing: 12) {
                Text("About").font(.system(size: 20, weight: .bold))
                Text(description).font(.system(size: 17)).foregroundStyle(.white.opacity(0.8))
                  .lineSpacing(3).textSelection(.enabled)
              }.padding(.horizontal, 20)
            }
          }.padding(.bottom, 32)
        }.ignoresSafeArea(edges: .top)
      }.background(wash.ignoresSafeArea()).foregroundStyle(.white).tint(.white)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: { Image(systemName: "xmark") }
              .accessibilityLabel("Close").accessibilityIdentifier("artist-information-close")
          }
        }
    }.accessibilityIdentifier("artist-information-sheet")
  }
}

@MainActor @Observable
final class ArtistSongsModel {
  private(set) var page: DetailPage?
  private(set) var error: String?
  private(set) var moreError: String?
  private(set) var loadingMore = false
  private var generation = 0
  private let request: @Sendable (BrowseEndpoint) async throws -> DetailPage
  private let continuationRequest: @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?)

  init(
    request: @escaping @Sendable (BrowseEndpoint) async throws -> DetailPage = {
      try await MusicRepository.shared.detail($0.id, params: $0.params)
    },
    continuationRequest: @escaping @Sendable (String, DetailPage) async throws -> (songs: [Song], token: String?) = {
      try await MusicRepository.shared.detailContinuation($0, page: $1)
    }
  ) {
    self.request = request
    self.continuationRequest = continuationRequest
  }

  func load(_ endpoint: BrowseEndpoint) async {
    guard page == nil else { return }
    generation += 1
    let current = generation
    error = nil
    do {
      let result = try await request(endpoint)
      try Task.checkCancellation()
      guard current == generation else { return }
      page = result
    } catch {
      guard current == generation, !Task.isCancelled, !(error is CancellationError) else { return }
      self.error = error.localizedDescription
    }
  }

  func loadMore() async {
    guard !loadingMore, let current = page, let token = current.continuation else { return }
    loadingMore = true
    moreError = nil
    defer { loadingMore = false }
    do {
      let next = try await continuationRequest(token, current)
      try Task.checkCancellation()
      guard page?.browseId == current.browseId, page?.continuation == token else { return }
      var seen = Set(current.songs.map(\.id))
      page?.songs.append(contentsOf: next.songs.filter { seen.insert($0.id).inserted })
      page?.continuation = next.token == token ? nil : next.token
    } catch {
      guard !Task.isCancelled, !(error is CancellationError) else { return }
      moreError = error.localizedDescription
    }
  }
}

struct ArtistSongsView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let destination: ArtistSongsDestination
  @State private var model = ArtistSongsModel()
  @State private var retry = 0
  @State private var loadingIndicatorVisible = false
  private var songs: [Song] { model.page?.songs ?? (destination.endpoint == nil ? destination.preview : []) }

  var body: some View {
    Group {
      if model.page != nil || destination.endpoint == nil {
        List {
          ForEach(songs) { song in
            NewMusicSongRow(song: song, songs: songs, source: destination.artistName, subtitle: song.albumName)
              .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
          }
          if let token = model.page?.continuation {
            if let error = model.moreError {
              VStack(spacing: 8) {
                Text(error).font(.footnote).foregroundStyle(.secondary)
                Button("Retry") { Task { await model.loadMore() } }
              }.frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
              ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                .task(id: token) { await model.loadMore() }
            }
          }
        }.listStyle(.plain).transition(.opacity)
          .accessibilityIdentifier("artist-top-songs-list").accessibilityValue(String(songs.count))
      } else if let error = model.error {
        ContentUnavailableView {
          Label("Couldn’t open this page", systemImage: "exclamationmark.triangle")
        } description: { Text(error) } actions: { Button("Retry") { retry += 1 } }
      } else {
        ZStack {
          Color(.systemBackground)
          if loadingIndicatorVisible { ProgressView() }
        }.task {
          loadingIndicatorVisible = false
          do { try await Task.sleep(for: .seconds(1)) } catch { return }
          loadingIndicatorVisible = true
        }
      }
    }.background(Color(.systemBackground)).foregroundStyle(.primary).tint(app.accentColor)
      .navigationTitle("Top Songs").navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(.automatic, for: .navigationBar)
      .animation(reduceMotion || app.settings.reduceAnimation ? nil : .easeOut(duration: 0.18), value: model.page != nil)
      .task(id: retry) {
        guard let endpoint = destination.endpoint else { return }
        await model.load(endpoint)
      }
  }
}

private struct ArtistHeroOffset: PreferenceKey {
  static let defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
