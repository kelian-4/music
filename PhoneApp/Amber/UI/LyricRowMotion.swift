import SwiftUI

enum LyricRowMotion {
  static let staggerSpan = 1.18

  static func curve(wordTimed: Bool) -> UnitCurve {
    wordTimed
      ? .bezier(startControlPoint: .init(x: 0.25, y: 0.1), endControlPoint: .init(x: 0.25, y: 1))
      : .bezier(startControlPoint: .init(x: 0.41, y: 0), endControlPoint: .init(x: 0.12, y: 0.99))
  }
  static func offset(delta: Double, progress: Double, steps: Int, wordTimed: Bool = false) -> Double {
    let steps = min(3, max(0, steps))
    guard steps > 0 else { return 0 }
    let elapsed = min(1, max(0, progress)) * staggerSpan
    let curve = curve(wordTimed: wordTimed)
    let leading = curve.value(at: min(1, elapsed))
    let trailing = curve.value(at: min(1, max(0, elapsed - Double(steps) * 0.06)))
    return delta * (leading - trailing)
  }
}

struct LyricRowStagger: GeometryEffect {
  var progress: Double
  var origin: Double = 0
  let delta: Double
  let steps: Int
  var wordTimed = false
  var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }
  func effectValue(size: CGSize) -> ProjectionTransform {
    ProjectionTransform(
      CGAffineTransform(
        translationX: 0,
        y: LyricRowMotion.offset(
          delta: delta, progress: progress - origin, steps: steps, wordTimed: wordTimed)))
  }
}

struct LyricRowPositions: PreferenceKey {
  static let defaultValue: [UUID: CGFloat] = [:]
  static func reduce(value: inout [UUID: CGFloat], nextValue: () -> [UUID: CGFloat]) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

@MainActor
final class LyricRowPositionStore {
  var values: [UUID: CGFloat] = [:]
  var hitRects: [UUID: CGRect] = [:]
}

struct LyricRowHitRects: PreferenceKey {
  static let defaultValue: [UUID: CGRect] = [:]
  static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

struct LyricRowGeometryProbe: View {
  let id: UUID
  var body: some View {
    GeometryReader { row in
      let rect = row.frame(in: .named("lyricsPanel"))
      Color.clear
        .preference(key: LyricRowPositions.self, value: [id: rect.minY])
        .preference(key: LyricRowHitRects.self, value: [id: rect])
    }
  }
}
