import Photos
import SwiftUI
import UIKit

struct LyricsShareRequest: Identifiable {
  let id = UUID()
  var selected: Int? = nil
}

private struct LyricShareCard: View {
  struct Line {
    var text: String
    var isGap = false
  }

  let lines: [Line]
  let title: String
  let artist: String
  let wash: Color
  let accent: Color
  let artwork: UIImage?
  let storyFormat: Bool

  private var fontSize: CGFloat {
    switch lines.reduce(0, { $0 + ($1.isGap ? 0 : $1.text.count) }) {
    case ..<80: 36
    case ..<160: 32
    default: 28
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: storyFormat ? 22 : 18) {
      HStack(spacing: 12) {
        cover(side: 56, radius: 10)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.headline).foregroundStyle(.white).lineLimit(1)
          Text(artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      VStack(alignment: .leading, spacing: 10) {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
          if line.isGap {
            Text("(…)").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.4))
          } else {
            Text(line.text)
              .font(.system(size: fontSize, weight: .semibold))
              .foregroundStyle(.white)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
      Spacer(minLength: 0)
      HStack {
        Text(verbatim: "Amber").font(.caption.weight(.semibold))
        Spacer(minLength: 8)
        Text(artist).font(.caption).lineLimit(1)
      }
      .foregroundStyle(.white.opacity(0.55))
    }
    .padding(28)
    .frame(width: 540, height: storyFormat ? 960 : nil, alignment: .topLeading)
    .background {
      ZStack {
        wash
        LinearGradient(colors: [accent.opacity(0.38), wash, .black.opacity(0.86)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
      }
    }
  }

  @ViewBuilder private func cover(side: CGFloat, radius: CGFloat) -> some View {
    Group {
      if let artwork {
        Image(uiImage: artwork).resizable().scaledToFill()
      } else {
        Color.white.opacity(0.14).overlay(Image(systemName: "music.note").foregroundStyle(.white))
      }
    }
    .frame(width: side, height: side)
    .clipShape(.rect(cornerRadius: radius, style: .continuous))
  }
}

struct LyricsShareSheet: View {
  let song: Song
  let lines: [LyricLine]
  let initialSelection: Int?

  @Environment(\.dismiss) private var dismiss
  @State private var selection: Set<Int> = []
  @State private var artwork: UIImage?
  @State private var wash = Color(white: 0.2)
  @State private var accent = Color(white: 0.4)
  @State private var shareImage: Image?
  @State private var shareData: Data?
  @State private var storyFormat = false
  @State private var saveMessage: LocalizedStringKey?

  private let limit = 250

  private var characterCount: Int {
    selection.reduce(0) { $0 + text(at: $1).count }
  }

  private func text(at index: Int) -> String {
    lines.indices.contains(index) ? lines[index].text : ""
  }

  private var songURL: URL? {
    song.isYouTube ? URL(string: "https://music.youtube.com/watch?v=" + song.videoId) : nil
  }

  private struct CardKey: Equatable {
    var selection: Set<Int>
    var story: Bool
    var hasArtwork: Bool
    var accent: Color
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 10) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
              if !line.text.trimmingCharacters(in: .whitespaces).isEmpty {
                lineCard(index: index, text: line.text).id(index)
              }
            }
          }
          .padding(.horizontal, 20)
          .padding(.vertical, 8)
        }
        .task {
          guard let initialSelection, lines.indices.contains(initialSelection),
            !text(at: initialSelection).isEmpty else { return }
          selection = [initialSelection]
          proxy.scrollTo(initialSelection, anchor: .center)
        }
      }
      actions
    }
    .background(Color(white: 0.11).ignoresSafeArea())
    .preferredColorScheme(.dark)
    .presentationDetents([.large])
    .task { await loadArtwork() }
    .task(id: CardKey(selection: selection, story: storyFormat, hasArtwork: artwork != nil, accent: accent)) { render() }
    .alert(saveMessage ?? "", isPresented: Binding(
      get: { saveMessage != nil }, set: { if !$0 { saveMessage = nil } })
    ) {
      Button("OK", role: .cancel) {}
    }
  }

  private var header: some View {
    HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Share Lyrics").font(.title3.weight(.bold))
        Text("\(characterCount) of \(limit) characters")
          .font(.subheadline).foregroundStyle(.white.opacity(0.6))
      }
      Spacer(minLength: 0)
      Button { dismiss() } label: {
        Image(systemName: "xmark")
          .font(.system(size: 17, weight: .bold))
          .frame(width: 44, height: 44)
          .background(.white.opacity(0.16), in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Close")
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 20)
    .padding(.top, 22)
    .padding(.bottom, 12)
  }

  private func lineCard(index: Int, text: String) -> some View {
    let picked = selection.contains(index)
    return Text(text)
      .font(.system(size: 26, weight: .bold))
      .foregroundStyle(.white.opacity(picked ? 1 : 0.7))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
      .background(
        picked ? accent.opacity(0.85) : Color.white.opacity(0.14),
        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
      .onTapGesture { toggle(index) }
      .accessibilityAddTraits(picked ? [.isSelected, .isButton] : .isButton)
  }

  private var actions: some View {
    VStack(spacing: 14) {
      Divider().overlay(Color.white.opacity(0.15))
      HStack(alignment: .top, spacing: 12) {
        if let shareImage {
          ShareLink(item: shareImage, preview: SharePreview(song.title, image: shareImage)) {
            actionLabel("square.and.arrow.up", "Share Lyrics")
          }
          Button(action: saveToPhotos) {
            actionLabel("square.and.arrow.down", "Save to Photos")
          }
          .buttonStyle(.plain)
          Button { storyFormat.toggle() } label: {
            actionLabel("aspectratio", storyFormat ? "Story · 9:16" : "Card")
          }
          .buttonStyle(.plain)
        } else {
          Text("Pick lines to share")
            .font(.subheadline).foregroundStyle(.white.opacity(0.6))
            .frame(maxWidth: .infinity, minHeight: 90)
        }
        if let songURL {
          ShareLink(item: songURL) {
            actionLabel("link", "Share Song")
          }
        }
      }
      .padding(.horizontal, 20)
    }
    .padding(.bottom, 24)
  }

  private func actionLabel(_ symbol: String, _ label: LocalizedStringKey) -> some View {
    VStack(spacing: 8) {
      Image(systemName: symbol)
        .font(.system(size: 24))
        .frame(width: 58, height: 58)
        .background(.white.opacity(0.16), in: Circle())
      Text(label).font(.footnote).multilineTextAlignment(.center).lineLimit(2)
    }
    .foregroundStyle(.white)
    .frame(maxWidth: .infinity)
  }

  private func toggle(_ index: Int) {
    if selection.contains(index) {
      selection.remove(index)
    } else if selection.isEmpty || characterCount + text(at: index).count <= limit {
      selection.insert(index)
    }
    UISelectionFeedbackGenerator().selectionChanged()
  }

  private func loadArtwork() async {
    guard let url = song.thumbnailURL else { return }
    if let data = try? await ArtworkData.load(url.artworkAt(1200)) {
      artwork = UIImage(data: data)
    }
    if let colors = await ArtworkPaletteStore.shared.colors(for: url) {
      wash = Color(argb: colors.background)
      accent = Color(argb: colors.accent)
    }
  }

  private var cardLines: [LyricShareCard.Line] {
    var result: [LyricShareCard.Line] = []
    var last: Int?
    for index in selection.sorted() {
      if let last, lines[(last + 1)..<index].contains(where: { !$0.isGap }) {
        result.append(.init(text: "", isGap: true))
      }
      result.append(.init(text: text(at: index)))
      last = index
    }
    return result
  }

  private func render() {
    guard !selection.isEmpty else {
      shareImage = nil
      shareData = nil
      return
    }
    let renderer = ImageRenderer(content: LyricShareCard(
      lines: cardLines, title: song.title, artist: song.artist, wash: wash, accent: accent,
      artwork: artwork, storyFormat: storyFormat
    ).environment(\.colorScheme, .dark))
    renderer.scale = 2
    guard let image = renderer.uiImage else { return }
    shareImage = Image(uiImage: image)
    shareData = image.pngData()
  }

  private func saveToPhotos() {
    guard let shareData else { return }
    Task {
      let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
      guard status == .authorized || status == .limited else {
        saveMessage = "Allow photo access in Settings to save the card."
        return
      }
      do {
        try await Self.save(shareData)
        saveMessage = "Saved to Photos"
      } catch {
        saveMessage = "Could not save the image."
      }
    }
  }

  private nonisolated static func save(_ data: Data) async throws {
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
    }
  }
}
