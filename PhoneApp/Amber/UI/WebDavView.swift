import SwiftUI

struct WebDavView: View {
  @Environment(PlayerModel.self) private var player
  @State private var store = WebDavStore.shared
  @State private var configuring = false

  var body: some View {
    List {
      switch store.state {
      case .notConfigured:
        ContentUnavailableView {
          Label("WebDAV", systemImage: "externaldrive.connected.to.line.below")
        } description: {
          Text("Add a WebDAV share to play the music stored on it.")
        } actions: {
          Button("Set Up WebDAV") { configuring = true }.buttonStyle(.borderedProminent)
        }.listRowSeparator(.hidden).listRowBackground(Color.clear)
      case .loading:
        ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
      case .empty:
        ContentUnavailableView(
          "No Audio Files", systemImage: "folder",
          description: Text("This share has no audio files."))
          .listRowBackground(Color.clear)
      case .failed(let message):
        ContentUnavailableView(
          "Couldn’t load music", systemImage: "wifi.exclamationmark", description: Text(message))
          .listRowBackground(Color.clear)
      case .loaded:
        ForEach(store.albums) { album in
          NavigationLink(value: album) {
            VStack(alignment: .leading, spacing: 2) {
              Text(album.name.isEmpty ? "WebDAV" : album.name).lineLimit(1)
              Text("\(album.songs.count) songs").font(.footnote).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
    .navigationTitle(Text("WebDAV"))
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button { configuring = true } label: { Image(systemName: "gearshape") }
      }
    }
    .navigationDestination(for: WebDavAlbum.self) { WebDavAlbumView(album: $0) }
    .sheet(isPresented: $configuring, onDismiss: { Task { await store.load(force: true) } }) {
      WebDavSettingsSheet(store: store)
    }
    .task { await store.load() }
    .refreshable { await store.load(force: true) }
  }
}

struct WebDavAlbumView: View {
  let album: WebDavAlbum
  var body: some View {
    List {
      ForEach(album.songs) { song in
        SongRow(song: song, context: album.songs)
      }
    }
    .listStyle(.plain)
    .navigationTitle(Text(album.name.isEmpty ? "WebDAV" : album.name))
  }
}

struct WebDavSettingsSheet: View {
  @Environment(\.dismiss) private var dismiss
  let store: WebDavStore
  @State private var address = WebDavSource.url
  @State private var user = WebDavSource.username
  @State private var secret = ""
  @State private var changedSecret = false

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("https://server/music/", text: $address)
            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
          TextField("Username", text: $user)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          SecureField(WebDavSource.password.isEmpty ? "Password" : "Password (unchanged)", text: $secret)
            .onChange(of: secret) { changedSecret = true }
        } footer: {
          Text("The password is kept in the iOS keychain on this device.")
        }
        if WebDavSource.isConfigured {
          Section {
            Button("Remove WebDAV", role: .destructive) {
              store.forget()
              dismiss()
            }
          }
        }
      }
      .navigationTitle(Text("WebDAV"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            store.save(url: address, username: user, password: changedSecret ? secret : nil)
            dismiss()
          }.disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    }
  }
}
