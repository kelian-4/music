import PhotosUI
import SwiftUI

struct NewMusicPlaylistView: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  var playlistID: UUID? = nil
  @State private var name = ""
  @State private var description = ""
  @State private var songs: [Song] = []
  @State private var removed = Set<String>()
  @State private var initialized = false
  @State private var addingMusic = false
  @State private var coverStyle: Int? = 0
  @State private var coverFile: String?
  @State private var photo: PhotosPickerItem?
  @State private var photoData: Data?
  @State private var photoPreview: UIImage?
  @State private var error: String?
  private var playlist: UserPlaylist? { app.playlists.first { $0.id == playlistID } }
  private var previewURL: URL? {
    coverFile.map {
      FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalArtwork", isDirectory: true).appendingPathComponent($0)
    } ?? songs.first?.thumbnailURL
  }
  var body: some View {
    List(selection: $removed) {
      VStack(spacing: 0) {
        coverCarousel.padding(.top, 26).padding(.bottom, 28)
        TextField("Playlist name", text: $name, axis: .vertical)
          .font(.system(size: 20, weight: .semibold)).multilineTextAlignment(.center)
          .padding(.horizontal, 16).padding(.bottom, 12).accessibilityIdentifier("newLibraryPlaylistName")
        Divider().padding(.horizontal, 16)
        TextField("Description", text: $description, axis: .vertical)
          .font(.system(size: 17)).lineLimit(2...4).padding(.horizontal, 16).padding(.vertical, 12)
          .accessibilityIdentifier("playlist-description")
        Divider().padding(.horizontal, 16)
      }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
      ForEach(songs) { song in
        HStack(spacing: 10) {
          Artwork(url: song.thumbnailURL, radius: 4).frame(width: 48, height: 48)
          VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
              Text(song.title).font(.system(size: 17)).lineLimit(2)
              if song.isExplicit == true { ExplicitBadge() }
            }
            Text(song.artist).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
          }
        }.tag(song.id).listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
      }.onMove { source, destination in songs.move(fromOffsets: source, toOffset: destination) }
    }.listStyle(.plain).scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively).environment(\.editMode, .constant(.active))
      .background(Color(.systemBackground))
      .navigationTitle("").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button { dismiss() } label: { Image(systemName: "xmark").foregroundStyle(Color.primary) }
            .tint(.primary).accessibilityLabel("Cancel")
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(action: save) { Image(systemName: "checkmark").font(.system(size: 20)).foregroundStyle(.white) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Done").accessibilityIdentifier("playlist-editor-save")
        }
      }
      .safeAreaInset(edge: .bottom) {
        HStack {
          Button(role: .destructive) {
            withAnimation(app.settings.reduceAnimation ? nil : .smooth(duration: 0.35)) {
              songs.removeAll { removed.contains($0.id) }; removed = []
            }
          } label: { Image(systemName: "trash").font(.system(size: 22)).frame(width: 36, height: 36) }
            .disabled(removed.isEmpty).accessibilityLabel("Remove selected songs")
          Spacer()
          Button { addingMusic = true } label: { Image(systemName: "plus").font(.system(size: 26)).frame(width: 36, height: 36) }
            .tint(.primary).accessibilityLabel("Add Music").accessibilityIdentifier("playlist-editor-add")
        }.buttonStyle(.bordered).buttonBorderShape(.circle)
          .padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 14)
      }
      .sheet(isPresented: $addingMusic) {
        PlaylistMusicPicker(playlistName: name.isEmpty ? String(localized: "New Playlist") : name, existingSongs: songs) { additions in
          var seen = Set(songs.map(\.id))
          songs.append(contentsOf: additions.filter { seen.insert($0.id).inserted })
        }
      }
      .alert("Playlist", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("OK", role: .cancel) { error = nil }
      } message: { Text(error ?? "") }
      .task(id: photo) {
        guard let photo else { return }
        do {
          guard let data = try await photo.loadTransferable(type: Data.self), let image = UIImage(data: data), !Task.isCancelled else { return }
          photoData = data; photoPreview = image
          withAnimation(app.settings.reduceAnimation ? nil : .smooth) { coverStyle = -1 }
        } catch { self.error = error.localizedDescription }
      }
      .onAppear {
        guard !initialized else { return }
        initialized = true
        if let playlist {
          name = playlist.name; songs = playlist.songs
          description = playlist.appearance?.description ?? ""
          coverStyle = playlist.appearance?.style ?? (playlist.appearance?.artworkFile == nil ? 0 : -1)
          coverFile = playlist.appearance?.artworkFile
        }
      }
  }
  private var coverCarousel: some View {
    let photoLabel = PlaylistPhotoArtwork(image: photoPreview, url: previewURL, accent: app.accentColor)
    return GeometryReader { geometry in
      VStack(spacing: 22) {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 16) {
            PhotosPicker(selection: $photo, matching: .images) { photoLabel }
              .buttonStyle(.plain).id(-1).accessibilityLabel("Choose playlist artwork")
            ForEach(0..<PlaylistCoverArtwork.styleCount, id: \.self) { style in
              PlaylistCoverArtwork(name: name.isEmpty ? String(localized: "New Playlist") : name, style: style)
                .frame(width: 180, height: 180).clipShape(RoundedRectangle(cornerRadius: 6)).id(style)
                .onTapGesture { withAnimation(app.settings.reduceAnimation ? nil : .smooth) { coverStyle = style } }
                .accessibilityLabel("Playlist artwork style \(style + 1)")
            }
          }.scrollTargetLayout()
        }.contentMargins(.horizontal, max(0, (geometry.size.width - 180) / 2), for: .scrollContent)
          .scrollPosition(id: $coverStyle, anchor: .center).scrollTargetBehavior(.viewAligned)
          .task { await Task.yield(); proxy.scrollTo(coverStyle ?? 0, anchor: .center) }
        }
        HStack(spacing: 10) {
          Image(systemName: "camera.fill").font(.system(size: 10)).foregroundStyle(coverStyle == -1 ? .primary : .tertiary)
          ForEach(0..<PlaylistCoverArtwork.styleCount, id: \.self) { style in
            Circle().fill(coverStyle == style ? Color.primary : Color.primary.opacity(0.2)).frame(width: 7, height: 7)
          }
        }
      }
    }.frame(height: 212)
  }
  private func save() {
    do {
      var file = coverFile
      if coverStyle == -1, let photoData, let image = UIImage(data: photoData) {
        let scale = min(1, 1200 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let data = resized.jpegData(compressionQuality: 0.94) else { return }
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("LocalArtwork", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let filename = "playlist-" + UUID().uuidString + ".jpg"
        try data.write(to: folder.appendingPathComponent(filename), options: .atomic)
        file = filename
      }
      let appearance = PlaylistAppearance(description: description, artworkFile: coverStyle == -1 ? file : nil,
        style: coverStyle == -1 ? nil : coverStyle)
      if let playlistID { app.updatePlaylist(playlistID, title: name, songs: songs, appearance: appearance) }
      else { app.createPlaylist(named: name, songs: songs, appearance: appearance) }
      dismiss()
    } catch { self.error = error.localizedDescription }
  }
}

private struct PlaylistPhotoArtwork: View {
  let image: UIImage?
  let url: URL?
  let accent: Color
  var body: some View {
    ZStack {
      if let image { Image(uiImage: image).resizable().scaledToFill() }
      else { Artwork(url: url, radius: 6) }
      Image(systemName: "photo").font(.system(size: 26)).foregroundStyle(.white)
        .frame(width: 64, height: 64).background(accent, in: Circle())
    }.frame(width: 180, height: 180).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
      .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
  }
}

struct PlaylistCoverArtwork: View {
  let name: String
  var style: Int? = nil
  var url: URL? = nil
  var header = false
  static let styleCount = 8
  static func background(style: Int) -> Color { colors.indices.contains(style) ? colors[style].1 : Color(white: 0.08) }
  private static let colors: [(Color, Color)] = [
    (Color(red: 0.77, green: 0.81, blue: 0.87), Color(red: 0.04, green: 0.18, blue: 0.40)),
    (Color(red: 0.72, green: 0.58, blue: 0.35), Color(red: 0.22, green: 0.27, blue: 0.38)),
    (Color(red: 0.95, green: 0.72, blue: 0.89), Color(red: 0.53, green: 0.16, blue: 0.68)),
    (Color(red: 0.30, green: 0.95, blue: 0.83), Color(red: 0.02, green: 0.28, blue: 0.29)),
    (Color(red: 0.95, green: 0.44, blue: 0.33), Color(red: 0.32, green: 0.09, blue: 0.27)),
    (Color(red: 0.87, green: 0.89, blue: 0.61), Color(red: 0.37, green: 0.49, blue: 0.28)),
    (Color(red: 0.63, green: 0.67, blue: 0.97), Color(red: 0.17, green: 0.10, blue: 0.43)),
    (Color(red: 0.90, green: 0.90, blue: 0.90), Color(red: 0.30, green: 0.31, blue: 0.34))
  ]
  var body: some View {
    GeometryReader { geometry in
      if let style, Self.colors.indices.contains(style) {
        LinearGradient(colors: [Self.colors[style].0, Self.colors[style].0.opacity(0.9), Self.colors[style].1],
          startPoint: .topLeading, endPoint: .bottomTrailing)
          .overlay(alignment: .topLeading) {
            Text(name).font(.system(size: geometry.size.width * 0.12, weight: .semibold))
              .foregroundStyle(style == 1 || style == 4 || style == 6 ? .white : .black)
              .lineLimit(3).multilineTextAlignment(.leading)
              .padding(.horizontal, geometry.size.width * 0.075)
              .padding(.top, header ? geometry.size.width * 0.30 : geometry.size.height * 0.105)
          }
      } else { Artwork(url: url, radius: 0, pixels: 1200) }
    }.clipped().accessibilityHidden(true)
  }
}
