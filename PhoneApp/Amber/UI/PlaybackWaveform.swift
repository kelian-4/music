import SwiftUI

struct SongArtworkPlaybackOverlay: View {
  @Environment(PlayerModel.self) private var player
  let songID: String?
  var radius: CGFloat = 4

  var body: some View {
    if let songID, player.current?.id == songID {
      RoundedRectangle(cornerRadius: radius).fill(.black.opacity(0.18))
        .overlay { PlaybackWaveform().foregroundStyle(.white) }
        .allowsHitTesting(false)
    }
  }
}

struct PlaybackWaveform: View {
  @Environment(PlayerModel.self) private var player
  @Environment(AppModel.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var activity: CGFloat = 0
  private var animates: Bool { player.isPlaying && !app.settings.reduceAnimation && !reduceMotion }

  var body: some View {
    TimelineView(.animation(paused: !animates)) { timeline in
      let time = timeline.date.timeIntervalSinceReferenceDate
      HStack(alignment: .center, spacing: 1.75) {
        ForEach(0..<5) { index in
          Capsule().frame(width: 1.75, height: 1.75 + activity * excursion(index, time: time))
        }
      }.frame(width: 15.75, height: 13)
    }
    .onChange(of: player.isPlaying, initial: true) { _, playing in
      withAnimation(app.settings.reduceAnimation || reduceMotion ? nil : .easeOut(duration: 0.2)) {
        activity = playing ? 1 : 0
      }
    }
    .allowsHitTesting(false).accessibilityHidden(true)
  }

  private func excursion(_ index: Int, time: Double) -> CGFloat {
    let envelopes: [Double] = [2.2, 9.2, 8.0, 9.2, 2.2]
    let phase = Double(index) * 1.9
    let wave = (sin(time * (7.2 + Double(index) * 0.9) + phase)
      + sin(time * (4.3 + Double(index) * 0.6) - phase) + 2) / 4
    return envelopes[index] * (0.25 + 0.75 * wave)
  }
}
