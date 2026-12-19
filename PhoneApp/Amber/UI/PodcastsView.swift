import SwiftUI

struct PodcastsView: View {
  @Environment(AppModel.self) var app
  let onAccount: () -> Void
  var onSignIn: () -> Void = {}

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 32) { content }
        .padding(.bottom, 28)
    }
    .background(Color(.systemBackground))
    .navigationTitle(Text("Podcasts"))
    .toolbarTitleDisplayMode(.inlineLarge)
    .toolbar {
      if UIDevice.current.userInterfaceIdiom != .pad {
        ToolbarItem(placement: .topBarTrailing) { AccountButton(action: onAccount, inToolbar: true) }
      }
    }
    .task(id: app.signedIn) { await app.loadPodcasts() }
    .refreshable { await app.loadPodcasts(force: true) }
  }

  @ViewBuilder private var content: some View {
    if !app.signedIn {
      ContentUnavailableView {
        Label("Podcasts", systemImage: "mic.fill")
      } description: {
        Text("Sign in to see the podcasts you follow.")
      } actions: {
        Button("Sign in", action: onSignIn).buttonStyle(.borderedProminent)
      }
    } else {
      switch app.podcasts {
      case .idle, .loading:
        ForEach(0..<3, id: \.self) { _ in ShelfSkeleton(hero: false) }
      case .failed(let message):
        ContentUnavailableView(
          "Couldn’t load music", systemImage: "wifi.exclamationmark", description: Text(message))
      case .value(let shelves):
        if shelves.isEmpty {
          ContentUnavailableView {
            Label("No Podcasts", systemImage: "mic.fill")
          } description: {
            Text("Podcasts you follow show up here.")
          }
        } else {
          ForEach(shelves) { shelf in ShelfView(shelf: shelf) }
        }
      }
    }
  }
}
