import SwiftUI
import UniformTypeIdentifiers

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
    var included = false
  }

  @State private var input = ""
  @State private var name = ""
  @State private var rows: [Row] = []
  @State private var loading = false
  @State private var matching = false
  @State private var error: String?
  @State private var task: Task<Void, Never>?
  @State private var entries: [ImportEntry] = []
  @State private var loadingEntries = false
  @State private var signingIn = false
  @State private var pickingFile = false
  @State private var signedIn = false
  @State private var clientID = SpotifyOAuth.clientID

  private var matched: [Song] { rows.compactMap { $0.status == "matched" ? $0.song : nil } }
  private var ambiguous: [Song] { rows.compactMap { $0.status == "ambiguous" ? $0.song : nil } }
  private var selected: [Song] { rows.compactMap { $0.included ? $0.song : nil } }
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
          Section {
            if signedIn {
              Button { loadAccount() } label: { Label("Show my playlists", systemImage: "music.note.list") }
                .disabled(loadingEntries)
              Button("Sign out", role: .destructive) { signOut() }
            } else {
              if platform == .spotify {
                TextField("Spotify Client ID", text: $clientID)
                  .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                  if clientID.trimmingCharacters(in: .whitespaces).isEmpty { signingIn = true } else { signInSpotify() }
                } label: { Label("Sign in with Spotify", systemImage: "person.crop.circle") }
              } else {
                Button { signingIn = true } label: { Label("Sign in", systemImage: "person.crop.circle") }
              }
            }
            if loadingEntries { ProgressView() }
          } header: {
            Text("Account")
          } footer: {
            Text("Imports your own playlists and liked songs, private ones included. This uses the website’s session and is not an official connection, so it can stop working.")
          }
          if platform == .appleMusic {
            Section {
              Button { loadDevice() } label: { Label("Import from this iPhone", systemImage: "iphone") }
            } header: {
              Text("Music app")
            } footer: {
              Text("Reads the songs and playlists of the Music app on this iPhone. Only the search for matches goes online.")
            }
          }
          Section {
            Button { pickingFile = true } label: { Label("Import from export file", systemImage: "doc") }
          } header: {
            Text("File")
          } footer: {
            Text("Open the JSON or CSV files from your data export. Unzip the archive in Files first.")
          }
          if !entries.isEmpty {
            Section("Your library") {
              ForEach(entries) { entry in
                Button { begin { try await entry.load() } } label: {
                  HStack {
                    Text(entry.name).lineLimit(1)
                    Spacer()
                    if entry.count > 0 { Text("\(entry.count)").foregroundStyle(.secondary) }
                  }
                }
              }
            }
          }
          if let error { Section { Text(error).foregroundStyle(.red) } }
        } else {
          Section {
            TextField("Playlist name", text: $name)
          } footer: {
            Text(summary)
          }
          if !ambiguous.isEmpty && !matching {
            Section {
              Button("Add All Songs to Check") {
                for index in rows.indices where rows[index].status == "ambiguous" { rows[index].included = true }
              }
            } footer: {
              Text("Tap a song to add it to the playlist or remove it.")
            }
          }
          Section {
            ForEach(rows) { row in
              HStack {
                if row.song != nil {
                  Image(systemName: row.included ? "checkmark.square.fill" : "square")
                    .foregroundStyle(row.included ? Color.accentColor : Color.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                  Text(row.track.title).lineLimit(1)
                  Text(row.song.map { $0.title + " · " + $0.artist } ?? row.track.artists)
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                icon(row.status)
              }
              .contentShape(Rectangle())
              .onTapGesture {
                if row.song != nil, let index = rows.firstIndex(where: { $0.id == row.id }) {
                  rows[index].included.toggle()
                }
              }
            }
          }
        }
      }
      .onAppear { signedIn = platform == .spotify ? SpotifyOAuth.signedIn || SpotifyAccount.signedIn : AppleMusicAccount.signedIn }
      .fullScreenCover(isPresented: $signingIn) {
        AccountLoginView(platform: platform) {
          signedIn = true
          loadAccount()
        }
      }
      .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.json, .commaSeparatedText, .plainText], allowsMultipleSelection: true) { result in
        guard case .success(let urls) = result else { return }
        do {
          entries = try LibraryFileImport.entries(from: urls)
          error = nil
        } catch {
          self.error = error.localizedDescription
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
              .disabled(matching || selected.isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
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

  private func signOut() {
    switch platform {
    case .spotify:
      SpotifyOAuth.signOut()
      SpotifyAccount.store(nil)
    case .appleMusic: AppleMusicAccount.store(nil)
    }
    signedIn = false
    entries = []
  }

  private func loadAccount() {
    error = nil
    loadingEntries = true
    let source = platform
    task = Task {
      do {
        let list: [ImportEntry]
        if source == .appleMusic {
          list = try await AppleMusicAccount.entries()
        } else if SpotifyOAuth.signedIn {
          list = try await SpotifyOAuth.entries()
        } else {
          list = try await SpotifyAccount.entries()
        }
        guard !Task.isCancelled else { return }
        entries = list
      } catch {
        self.error = error.localizedDescription
      }
      loadingEntries = false
    }
  }

  private func signInSpotify() {
    error = nil
    SpotifyOAuth.clientID = clientID
    task = Task {
      do {
        try await SpotifyOAuth.signIn()
        signedIn = true
        loadAccount()
      } catch {
        self.error = error.localizedDescription
      }
    }
  }

  private func loadDevice() {
    error = nil
    loadingEntries = true
    task = Task {
      do {
        let list = try await DeviceMusicLibrary.entries()
        guard !Task.isCancelled else { return }
        entries = list
        if list.isEmpty { error = String(localized: "No songs found.") }
      } catch {
        self.error = error.localizedDescription
      }
      loadingEntries = false
    }
  }

  private func load() {
    let link = input
    let source = platform
    begin { source == .spotify ? try await SpotifyImport.playlist(link) : try await AppleMusicImport.playlist(link) }
  }

  private func begin(_ fetch: @escaping @Sendable () async throws -> SpotifyPlaylist) {
    error = nil
    loading = true
    task = Task {
      do {
        let playlist = try await fetch()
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
          rows[index].included = match.status == "matched" && song != nil
        }
        add()
      }
    }
    matching = false
  }

  private func create() {
    app.createPlaylist(named: name, songs: selected)
    dismiss()
  }
}
