import SwiftUI

enum ImportPlatform: Sendable {
  case spotify, appleMusic
}

struct SpotifyImportView: View {
  var platform: ImportPlatform = .spotify
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss

  private struct Row: Identifiable {
    let id: Int
    let track: SpotifyTrack
    var status = "pending"
    var song: Song?
  }

  @State private var input = ""
  @State private var name = ""
  @State private var rows: [Row] = []
  @State private var loading = false
  @State private var matching = false
  @State private var error: String?
  @State private var task: Task<Void, Never>?

  private var matched: [Song] { rows.compactMap { $0.status == "matched" ? $0.song : nil } }
  private var ambiguous: [Song] { rows.compactMap { $0.status == "ambiguous" ? $0.song : nil } }
  private var missing: Int { rows.filter { $0.status == "missing" }.count }

  var body: some View {
    NavigationStack {
      List {
        if rows.isEmpty {
          Section {
            TextField(platform == .spotify ? "Spotify playlist link" : "Apple Music playlist link", text: $input)
              .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            Button("Load Playlist") { load() }
              .disabled(loading || input.trimmingCharacters(in: .whitespaces).isEmpty)
            if loading { ProgressView() }
          } footer: {
            Text(platform == .spotify ? "Paste the link of a public Spotify playlist. Each track is matched with a song on YouTube Music." : "Paste the link of a public Apple Music playlist. Each track is matched with a song on YouTube Music.")
          }
          if let error { Section { Text(error).foregroundStyle(.red) } }
        } else {
          Section {
            TextField("Playlist name", text: $name)
          } footer: {
            Text(summary)
          }
          Section {
            ForEach(rows) { row in
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(row.track.title).lineLimit(1)
                  Text(row.song.map { $0.title + " · " + $0.artist } ?? row.track.artists)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                icon(row.status)
              }
            }
          }
        }
      }
      .navigationTitle(Text(platform == .spotify ? "Import from Spotify" : "Import from Apple Music"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { task?.cancel(); dismiss() }
        }
        if !rows.isEmpty {
          ToolbarItem(placement: .confirmationAction) {
            Button("Create") { create() }
              .disabled(matching || matched.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
          }
        }
      }
    }
  }

  private var summary: String {
    if matching { return String(localized: "Matching tracks…") }
    return String(format: String(localized: "%lld matched, %lld to check, %lld not found"), matched.count, ambiguous.count, missing)
  }

  @ViewBuilder private func icon(_ status: String) -> some View {
    switch status {
    case "matched": Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
    case "ambiguous": Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
    case "missing": Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
    default: ProgressView()
    }
  }

  private func load() {
    error = nil
    loading = true
    let link = input
    let source = platform
    task = Task {
      do {
        let playlist = source == .spotify ? try await SpotifyImport.playlist(link) : try await AppleMusicImport.playlist(link)
        guard !Task.isCancelled else { return }
        name = playlist.name
        rows = playlist.tracks.enumerated().map { Row(id: $0.offset, track: $0.element) }
        loading = false
        await matchAll()
      } catch {
        loading = false
        self.error = error.localizedDescription
      }
    }
  }

  private func matchAll() async {
    matching = true
    let items = rows.map { ($0.id, $0.track) }
    var next = 0
    await withTaskGroup(of: (Int, SpotifyMatch, Song?).self) { group in
      func add() {
        guard next < items.count, !Task.isCancelled else { return }
        let (id, track) = items[next]
        next += 1
        group.addTask {
          let (match, song) = await SpotifyImport.match(track)
          return (id, match, song)
        }
      }
      for _ in 0..<4 { add() }
      while let (id, match, song) = await group.next() {
        if let index = rows.firstIndex(where: { $0.id == id }) {
          rows[index].status = match.status
          rows[index].song = song
        }
        add()
      }
    }
    matching = false
  }

  private func create() {
    app.createPlaylist(named: name, songs: matched)
    dismiss()
  }
}
