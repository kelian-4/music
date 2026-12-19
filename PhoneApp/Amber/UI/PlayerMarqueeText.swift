import SwiftUI

struct PlayerMarqueeText: View {
  @Environment(AppModel.self) private var app
  let text: String
  var weight: Font.Weight = .semibold
  var size: CGFloat = 20
  var color: Color = .white
  var enabled = true
  var startDelay: TimeInterval = 0
  var onOverflow: (Bool) -> Void = { _ in }
  @State private var started = Date()
  @State private var frozenElapsed: TimeInterval = 0
  private var font: UIFont {
    UIFont.systemFont(ofSize: size, weight: weight == .bold ? .bold : weight == .semibold ? .semibold : weight == .medium ? .medium : .regular)
  }
  var body: some View {
    GeometryReader { geometry in
      let measured = (text as NSString).size(withAttributes: [.font: font, .kern: -0.3]).width
        .rounded(.up)
      let overflowing = geometry.size.width > 0 && measured > geometry.size.width
      let scrolling = enabled && !app.settings.reduceAnimation && overflowing
      TimelineView(.animation(minimumInterval: 1 / 60, paused: !scrolling)) { timeline in
        let elapsed = enabled ? timeline.date.timeIntervalSince(started) : frozenElapsed
        let offset = overflowing && !app.settings.reduceAnimation
          ? Self.offset(at: elapsed, textWidth: measured, startDelay: startDelay) : 0
        HStack(spacing: 48) {
          Text(text).fixedSize()
          if overflowing {
            Text(text).fixedSize().accessibilityHidden(true)
          }
        }
        .offset(x: -offset)
        .frame(width: geometry.size.width, alignment: .leading)
        .mask {
          let edge = min(0.5, 16 / max(1, geometry.size.width))
          LinearGradient(stops: [
            .init(color: offset > 0.1 ? .clear : .white, location: 0),
            .init(color: .white, location: edge),
            .init(color: .white, location: 1 - edge),
            .init(color: overflowing ? .clear : .white, location: 1),
          ], startPoint: .leading, endPoint: .trailing)
        }
        .transaction { if UIDevice.current.userInterfaceIdiom != .pad { $0.animation = nil } }
      }
      .font(.system(size: size, weight: weight)).tracking(-0.3).foregroundStyle(color)
      .frame(width: geometry.size.width, height: font.lineHeight, alignment: .leading)
      .clipped()
      .task(id: "\(text):\(geometry.size.width):\(startDelay)") {
        started = Date()
        frozenElapsed = 0
        onOverflow(overflowing)
      }
      .onChange(of: overflowing) { _, value in onOverflow(value) }
      .onChange(of: enabled) { _, enabled in
        if enabled { started = Date(); frozenElapsed = 0 }
        else { frozenElapsed = Date().timeIntervalSince(started) }
      }
    }.frame(height: font.lineHeight)
  }
  static func offset(at elapsed: TimeInterval, textWidth: CGFloat, startDelay: TimeInterval)
    -> CGFloat
  {
    guard textWidth > 0, elapsed > startDelay else { return 0 }
    let travel = textWidth + 48
    let duration = travel / 26
    let phase = (elapsed - startDelay).truncatingRemainder(dividingBy: duration + 5)
    return phase < duration ? phase * 26 : 0
  }
}
