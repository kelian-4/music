import SwiftUI

struct LyricsLoadingView: View {
  @Environment(AppModel.self) private var app
  @State private var started = Date()
  private let blocks: [[CGFloat]] = [
    [0.97, 0.54], [0.92, 0.99, 0.41], [0.68], [0.95, 0.73], [0.89, 0.96, 0.37],
  ]
  var body: some View {
    GeometryReader { geometry in
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: app.settings.reduceAnimation)) {
        clock in
        let phase =
          app.settings.reduceAnimation
          ? 0.5 : clock.date.timeIntervalSince(started).truncatingRemainder(dividingBy: 1.4) / 1.4
        let width = geometry.size.width
        let band = width * 0.45
        let start = -band + phase * (width + band * 2)
        VStack(alignment: .leading, spacing: 35) {
          ForEach(blocks.indices, id: \.self) { block in
            VStack(alignment: .leading, spacing: 15) {
              ForEach(blocks[block].indices, id: \.self) { row in
                LinearGradient(
                  colors: [.white.opacity(0.10), .white.opacity(0.26), .white.opacity(0.10)],
                  startPoint: UnitPoint(x: start / width, y: 0.5),
                  endPoint: UnitPoint(x: (start + band) / width, y: 0.5)
                ).frame(width: width, height: 26, alignment: .leading)
                  .mask(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).frame(width: width * blocks[block][row])
                  }
              }
            }
          }
        }.padding(.top, 40)
      }
    }.clipped().accessibilityLabel("Fetching lyrics")
  }
}
