import AVFoundation
import SwiftUI
import UIKit

private final class VideoLayerHost: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var videoLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
}

private struct VideoLayer: UIViewRepresentable {
  let player: AVPlayer

  func makeUIView(context: Context) -> VideoLayerHost {
    let view = VideoLayerHost()
    view.backgroundColor = .black
    view.videoLayer?.player = player
    view.videoLayer?.videoGravity = .resizeAspect
    return view
  }

  func updateUIView(_ view: VideoLayerHost, context: Context) { view.videoLayer?.player = player }
}

@MainActor
enum MusicVideoLookup {
  private static var cache: [String: URL] = [:]

  static func url(for song: Song) async -> URL? {
    guard song.isYouTube else { return nil }
    if let found = cache[song.videoId] { return found }
    var candidates: [String] = []
    if song.isMusicVideo {
      candidates = [song.videoId]
    } else if let results = try? await MusicRepository.shared.search(
      "\(song.title) \(song.artist)", filter: .videos)
    {
      candidates = results.compactMap(\.track).filter {
        $0.title.localizedCaseInsensitiveContains(song.title)
          && song.durationSeconds > 0 && abs($0.durationSeconds - song.durationSeconds) <= 3
      }.prefix(2).map(\.videoId)
    }
    for id in candidates {
      if let url = await InnertubeClient.shared.musicVideoURL(for: id) {
        if cache.count > 32 { cache.removeAll() }
        cache[song.videoId] = url
        return url
      }
    }
    return nil
  }
}

struct MusicVideoSurface: View {
  @Environment(PlayerModel.self) private var player
  @Environment(\.scenePhase) private var scenePhase
  @AppStorage("video_over_cellular") private var overCellular = false
  @State private var video = AVPlayer()
  @State private var ready = false
  @State private var notice: String?

  var body: some View {
    ZStack {
      if ready { VideoLayer(player: video) }
      if let notice {
        Text(LocalizedStringKey(notice)).font(.caption.weight(.medium)).padding(8)
          .background(.ultraThinMaterial, in: Capsule())
          .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
      }
    }
    .allowsHitTesting(false)
    .task(id: "\(player.current?.videoId ?? ""):\(overCellular):\(scenePhase == .active)") {
      ready = false
      notice = nil
      video.replaceCurrentItem(with: nil)
      guard scenePhase == .active, let song = player.current else { return }
      if ConnectionCost.shared.isMetered == true && !overCellular {
        notice = "Music video paused on cellular"
        return
      }
      guard let url = await MusicVideoLookup.url(for: song), !Task.isCancelled else {
        if !Task.isCancelled { notice = "No music video for this song" }
        return
      }
      video.isMuted = true
      video.allowsExternalPlayback = false
      video.preventsDisplaySleepDuringVideoPlayback = false
      video.replaceCurrentItem(with: AVPlayerItem(url: url))
      while !Task.isCancelled {
        if video.currentItem?.status == .failed {
          notice = "No music video for this song"
          ready = false
          return
        }
        if video.currentItem?.status == .readyToPlay {
          ready = true
          let target = player.position
          if abs(video.currentTime().seconds - target) > 0.4 {
            video.seek(to: CMTime(seconds: target, preferredTimescale: 600), completionHandler: { _ in })
          }
          if player.isPlaying { if video.rate == 0 { video.play() } }
          else if video.rate != 0 { video.pause() }
        }
        try? await Task.sleep(for: .milliseconds(500))
      }
      video.pause()
    }
    .onDisappear { video.replaceCurrentItem(with: nil) }
  }
}
