import Observation
import SwiftUI

@MainActor @Observable
final class CatalogueShelfModel {
  private(set) var page: CatalogueShelfPage?
  private(set) var error: String?
  private(set) var moreError: String?
  private(set) var loadingMore = false
  private var generation = 0
  private let request: @Sendable (BrowseEndpoint) async throws -> CatalogueShelfPage
  private let continuationRequest: @Sendable (String) async throws -> CatalogueShelfPage

  init(
    request: @escaping @Sendable (BrowseEndpoint) async throws -> CatalogueShelfPage = {
      try await MusicRepository.shared.catalogueShelf($0)
    },
    continuationRequest: @escaping @Sendable (String) async throws -> CatalogueShelfPage = {
      try await MusicRepository.shared.catalogueShelfContinuation($0)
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
      let result = try await continuationRequest(token)
      try Task.checkCancellation()
      guard page?.continuation == token else { return }
      var seen = Set(current.items.map(\.id))
      page?.items.append(contentsOf: result.items.filter { seen.insert($0.id).inserted })
      page?.continuation = result.continuation == token ? nil : result.continuation
    } catch {
      guard !Task.isCancelled, !(error is CancellationError) else { return }
      moreError = error.localizedDescription
    }
  }
}

struct NewMusicShelfContents: View {
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let shelf: HomeShelf
  @State private var model = CatalogueShelfModel()
  @State private var retry = 0
  @State private var loadingIndicatorVisible = false
  private var items: [ShelfItem] { model.page?.items ?? (shelf.moreEndpoint == nil ? shelf.items : []) }
  private var songs: [Song] { items.compactMap(\.catalogueSong) }

  var body: some View {
    Group {
      if model.page != nil || shelf.moreEndpoint == nil {
        contents.transition(.opacity)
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
      .navigationTitle(shelf.title).navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(.automatic, for: .navigationBar)
      .animation(reduceMotion || app.settings.reduceAnimation ? nil : .easeOut(duration: 0.18), value: model.page != nil)
      .task(id: retry) {
        guard let endpoint = shelf.moreEndpoint else { return }
        await model.load(endpoint)
      }
  }

  @ViewBuilder private var contents: some View {
    if items.isEmpty {
      ContentUnavailableView("No results", systemImage: "music.note")
    } else if !songs.isEmpty && songs.count == items.count {
      List {
        ForEach(songs) { song in
          NewMusicSongRow(song: song, songs: songs, source: shelf.title)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
        }
        moreContent
      }.listStyle(.plain)
        .accessibilityIdentifier("catalogue-shelf-list").accessibilityValue(String(items.count))
    } else {
      GeometryReader { geometry in
        ScrollView {
          LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], alignment: .leading, spacing: 20) {
            ForEach(items) { item in
              NewMusicItem(item: item, songs: songs, source: shelf.title, width: (geometry.size.width - 56) / 2)
            }
          }.padding(.horizontal, 20).padding(.top, 12)
          moreContent
        }.contentMargins(.bottom, 24, for: .scrollContent)
          .accessibilityIdentifier("catalogue-shelf-grid").accessibilityValue(String(items.count))
      }
    }
  }

  @ViewBuilder private var moreContent: some View {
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
  }
}
