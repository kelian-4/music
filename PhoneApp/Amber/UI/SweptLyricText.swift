import AmberAudioCore
import SwiftUI
import UIKit

struct LyricRenderFrame {
  let values: [Float]
  func get(index: Int32) -> Float { values[Int(index)] }
}

enum LyricMotionStyle { case android, appleMusic }



struct AppleHeldLyricMotion {
  struct Peak {
    let scale: Float, shift: Float, rise: Float, bloom: Float
  }
  let startMs: Int64
  let endMs: Int64
  let textStart: Int
  let peaks: [Peak]

  func apply(positionMs: Int64, to values: inout [Float]) {
    let duration = Double(max(1, endMs - startMs))
    let fall = smooth(Double(endMs + 700 - positionMs) / 700)
    for (character, peak) in peaks.enumerated() {
      let elapsed = Double(positionMs - startMs) - Double(character) * duration * 0.12
      let attack = smooth(elapsed / (duration * 0.60))
      let release = smooth((elapsed - duration * 0.81) / (duration * 0.19 + 700))
      let pulse = Float(attack * (1 - release) * fall)
      let offset = 1 + (textStart + character) * 4
      guard offset + 3 < values.count else { continue }
      values[offset] = 1 + (peak.scale - 1) * 1.17 * pulse


      values[offset + 1] = peak.shift * 0.55 * pulse
      values[offset + 2] = peak.rise * 2.1 * pulse
      values[offset + 3] = peak.bloom * pulse
    }
  }
  private func smooth(_ value: Double) -> Double {
    let t = min(1, max(0, value))
    return t * t * (3 - 2 * t)
  }

  static func window(words: [LyricWord]) -> ClosedRange<Double> {
    let start = words.map(\.start).min() ?? 0
    let end = words.map(\.end).max() ?? start
    return start...max(start, end + 0.7)
  }
}

@MainActor
final class LyricFrameSampler {
  private var key = ""
  private var animation: AndroidLyricAnimation?
  private let style: LyricMotionStyle
  private var heldMotion: [AppleHeldLyricMotion] = []
  private var lastPosition: Int64?
  private var lastFrame: LyricRenderFrame?
  private var values: [Float] = []
  private(set) var sampleCount = 0
  var hasHeldMotion: Bool { !heldMotion.isEmpty }

  init(style: LyricMotionStyle = .appleMusic) { self.style = style }

  func configure(key: String, text: String, words: [AmberAudioCore.LyricWord]) {
    guard self.key != key else { return }
    self.key = key
    animation = AndroidLyricAnimation(text: text, words: words)
    heldMotion = []
    if style == .appleMusic {
      let line = AmberAudioCore.LyricLine(
        timeMs: words.first?.startMs ?? 0, text: text, words: words,
        sungUntilMs: nil, background: nil, alignment: .start, timingSource: nil)
      let source = text as NSString
      var searchFrom = 0
      let growth = CharGrowth()
      for (index, word) in words.enumerated() {
        let found = source.range(
          of: word.text,
          range: NSRange(
            location: min(searchFrom, source.length), length: max(0, source.length - searchFrom)))
        let start = found.location == NSNotFound ? searchFrom : found.location
        let count = min((word.text as NSString).length, max(0, source.length - start))
        searchFrom = start + count
        guard let held = line.growingAt(index: Int32(index)), count > 0 else { continue }
        let duration = Double(max(1, word.endMs - word.startMs))



        let medium = min(1, max(0, (2800 - duration) / 800))
        let response = Float(medium * medium * (3 - 2 * medium))
        let peaks = (0..<count).map { character -> AppleHeldLyricMotion.Peak in


          let peakAt = word.startMs + Int64((Double(character) * 0.09 + 0.375) * duration) + 1
          held.sampleInto(charIndex: Int32(character), positionMs: peakAt, into: growth)
          return .init(
            scale: 1 + (growth.scale - 1) * (1 + 2.5 * response),
            shift: growth.shift * (1 + 1.5 * response),
            rise: growth.rise * (1 + 0.55 * response),
            bloom: growth.bloom * (1 + 2.5 * response))
        }
        heldMotion.append(
          .init(startMs: word.startMs, endMs: word.endMs, textStart: start, peaks: peaks))
      }
    }
    lastPosition = nil
    lastFrame = nil
    sampleCount = 0
  }

  func sample(positionMs: Int64) -> LyricRenderFrame? {
    if lastPosition == positionMs { return lastFrame }
    guard let animation else { return nil }
    let native = animation.sample(positionMs: positionMs)



    lastFrame = nil
    if values.count != Int(native.size) { values = [Float](repeating: 0, count: Int(native.size)) }
    values.withUnsafeMutableBufferPointer { buffer in
      for index in buffer.indices { buffer[index] = native.get(index: Int32(index)) }
    }
    for motion in heldMotion { motion.apply(positionMs: positionMs, to: &values) }
    let frame = LyricRenderFrame(values: values)
    lastPosition = positionMs
    lastFrame = frame
    sampleCount += 1
    return frame
  }
}

enum AndroidLyricTiming {
  static func word(_ word: LyricWord) -> AmberAudioCore.LyricWord {
    AmberAudioCore.LyricWord(
      startMs: Int64(word.start * 1000), endMs: Int64(word.end * 1000), text: word.text,
      syllables: word.syllables.map {
        AmberAudioCore.LyricSyllable(
          startMs: Int64($0.start * 1000), endMs: Int64($0.end * 1000),
          startChar: Int32($0.startCharacter), endChar: Int32($0.endCharacter))
      })
  }

  static func window(text: String, words: [LyricWord]) -> ClosedRange<Double> {
    let line = AmberAudioCore.LyricLine(
      timeMs: Int64((words.first?.start ?? 0) * 1000), text: text, words: words.map(word),
      sungUntilMs: nil, background: nil, alignment: .start, timingSource: nil)
    return Double(line.animatesFromMs) / 1000...Double(line.animatesUntilMs) / 1000
  }
}



struct SweptLyricText: View {
  let identity: UUID
  let text: String
  let words: [LyricWord]
  let position: Double
  let fontSize: CGFloat
  let alignEnd: Bool
  let animate: Bool
  let glow: Bool
  var active = true
  var maxLines = 0
  var unsungAlpha = 0.45
  var sungAlpha = 1.0
  var clock: LyricFrameClock?
  var animationWindow = 0...Double.greatestFiniteMagnitude
  var lyricsOffset = 0.0
  @State private var sampler = LyricFrameSampler()

  var body: some View {
    ZStack(alignment: .topLeading) {
      if animate || glow {
        canvas(.glow)
          .padding(24).blur(radius: 6, opaque: false).padding(-24)
          .opacity(glow ? 0.62 : 0)
          .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.42), value: glow)
          .accessibilityHidden(true)
      }
      canvas(.text)
        .animation(
          .timingCurve(0.41, 0, 0.12, 0.99, duration: active ? 0.4 : 0.12), value: active)
    }
  }
  private func canvas(_ pass: LyricRenderPass) -> some View {
    NativeLyricCanvas(
      identity: identity, text: text, words: words, position: position,
      fontSize: fontSize, alignEnd: alignEnd, animate: animate, renderPass: pass,
      dimAlpha: unsungAlpha, highlightAlpha: active ? sungAlpha : unsungAlpha,
      maxLines: maxLines, sampler: sampler,
      renderOutset: maxLines == 1 ? 2 : 24, clock: clock, animationWindow: animationWindow,
      lyricsOffset: lyricsOffset
    ).equatable().padding(-(maxLines == 1 ? 2 : 24))
  }
}

enum LyricRenderPass { case text, glow }

private struct NativeLyricCanvas: UIViewRepresentable, @MainActor Animatable, @MainActor Equatable {
  let identity: UUID
  let text: String
  let words: [LyricWord]
  let position: Double
  let fontSize: CGFloat
  let alignEnd: Bool
  let animate: Bool
  let renderPass: LyricRenderPass
  var dimAlpha: Double
  var highlightAlpha: Double
  let maxLines: Int
  let sampler: LyricFrameSampler
  var renderOutset: CGFloat = 0
  let clock: LyricFrameClock?
  let animationWindow: ClosedRange<Double>
  let lyricsOffset: Double
  var animatableData: AnimatablePair<Double, Double> {
    get { .init(dimAlpha, highlightAlpha) }
    set {
      dimAlpha = newValue.first
      highlightAlpha = newValue.second
    }
  }
  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.identity == rhs.identity && lhs.text == rhs.text && lhs.position == rhs.position
      && lhs.fontSize == rhs.fontSize && lhs.alignEnd == rhs.alignEnd
      && lhs.animate == rhs.animate && lhs.renderPass == rhs.renderPass
      && lhs.dimAlpha == rhs.dimAlpha && lhs.highlightAlpha == rhs.highlightAlpha
      && lhs.maxLines == rhs.maxLines
      && lhs.sampler === rhs.sampler && lhs.renderOutset == rhs.renderOutset
      && lhs.clock === rhs.clock && lhs.animationWindow == rhs.animationWindow
      && lhs.lyricsOffset == rhs.lyricsOffset
  }
  func makeUIView(context: Context) -> SweptLyricUIView { SweptLyricUIView() }
  static func dismantleUIView(_ view: SweptLyricUIView, coordinator: ()) { view.stopSweepClock() }
  func updateUIView(_ view: SweptLyricUIView, context: Context) {
    view.configure(
      identity: identity, text: text, words: words, size: fontSize, alignEnd: alignEnd,
      maxLines: maxLines, sampler: sampler, renderOutset: renderOutset)
    view.animateLetters = animate
    view.renderPass = renderPass
    view.isAccessibilityElement = renderPass == .text
    view.accessibilityElementsHidden = renderPass == .glow
    view.dimAlpha = dimAlpha
    view.highlightAlpha = highlightAlpha
    view.setSweepClock(clock, position: position, window: animationWindow, lyricsOffset: lyricsOffset)
    view.setNeedsDisplay()
  }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: SweptLyricUIView, context: Context)
    -> CGSize?
  {
    uiView.measure(width: proposal.width ?? 320)
  }
}

final class SweptLyricUIView: UIView {
  private let storage = NSTextStorage()
  private let layout = NSLayoutManager()
  private let container = NSTextContainer(size: .zero)
  private var sampler = LyricFrameSampler()
  private let featherWidth: CGFloat = 30
  private let sweepGradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray,
    locations: [0, 1])!
  private struct LayoutKey: Equatable {
    let identity: UUID
    let size: CGFloat
    let alignEnd: Bool
    let maxLines: Int
    let renderOutset: CGFloat
  }
  private var layoutKey: LayoutKey?
  private var size: CGFloat = 34
  private var spans: [NSRange] = []
  private var characterSpans: [NSRange] = []
  private struct GlyphGeometry {
    let character: Int
    let lineGlyphs: NSRange
    let lineCharacters: NSRange
    let lineBox: CGRect
  }
  private var geometryWidth: CGFloat?
  private var glyphGeometry: [GlyphGeometry] = []
  private var characterBoxes: [CGRect] = []
  private var continuousSweepRows: [Int: [CGFloat]] = [:]
  private var glyphBounds: [NSRange: CGRect] = [:]
  private weak var sweepClock: LyricFrameClock?
  private var animationWindow = 0...Double.greatestFiniteMagnitude
  private var lyricsOffset = 0.0
  private(set) var renderOutset: CGFloat = 0
  var position = 0.0
  var animateLetters = true
  var renderPass: LyricRenderPass = .text
  var dimAlpha = 0.45
  var highlightAlpha = 1.0
  var feather = true
  var usesContinuousSweep = UIDevice.current.userInterfaceIdiom == .pad {
    didSet { if oldValue != usesContinuousSweep { geometryWidth = nil } }
  }

  init() {
    super.init(frame: .zero)
    contentMode = .redraw
    isOpaque = false
    backgroundColor = .clear
    clipsToBounds = false
    isUserInteractionEnabled = false
    container.lineFragmentPadding = 0
    layout.addTextContainer(container)
    storage.addLayoutManager(layout)
    isAccessibilityElement = true
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

  func setSweepClock(_ clock: LyricFrameClock?, position: Double,
    window: ClosedRange<Double>, lyricsOffset: Double
  ) {

    let driver = renderPass == .text || sampler.hasHeldMotion ? clock : nil
    if sweepClock !== driver {
      stopSweepClock()
      sweepClock = driver
      driver?.add(self)
    }
    animationWindow = window
    self.lyricsOffset = lyricsOffset
    self.position = sweepPosition(driver?.position ?? position)
  }

  func stopSweepClock() {
    sweepClock?.remove(self)
    sweepClock = nil
  }

  func advanceSweep(to audioPosition: Double) {
    let next = sweepPosition(audioPosition)
    guard Int64(next * 1000) != Int64(position * 1000) else { return }
    position = next
    setNeedsDisplay()
  }

  private func sweepPosition(_ audioPosition: Double) -> Double {
    let adjusted = max(0, audioPosition - lyricsOffset)
    if adjusted < animationWindow.lowerBound { return animationWindow.lowerBound - 0.001 }
    return min(adjusted, animationWindow.upperBound + 0.001)
  }

  func configure(
    identity: UUID, text: String, words: [LyricWord], size: CGFloat, alignEnd: Bool,
    maxLines: Int = 0, sampler: LyricFrameSampler? = nil, renderOutset: CGFloat = 0
  ) {
    if let sampler, sampler !== self.sampler {
      self.sampler = sampler
      layoutKey = nil
    }
    let nextKey = LayoutKey(identity: identity, size: size, alignEnd: alignEnd,
      maxLines: maxLines, renderOutset: renderOutset)
    guard layoutKey != nextKey else { return }
    layoutKey = nextKey
    self.size = size
    self.renderOutset = max(0, renderOutset)
    container.maximumNumberOfLines = maxLines
    container.lineBreakMode = maxLines == 1 ? .byTruncatingTail : .byWordWrapping
    accessibilityLabel = text
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = alignEnd ? .right : .left
    paragraph.lineBreakStrategy = .standard
    paragraph.minimumLineHeight =
      size == 48 ? 76 : size == 34 ? 41 : size == 23 ? 29 : size == 22 ? 28 : size == 16 ? 19.3 : size * 38 / 30
    paragraph.maximumLineHeight = paragraph.minimumLineHeight
    var attributes: [NSAttributedString.Key: Any] = [
      .font: LyricTypography.font(size: size), .paragraphStyle: paragraph,
      .foregroundColor: UIColor.white,
    ]
    if UIDevice.current.userInterfaceIdiom != .pad || size != 48 {
      attributes[.kern] = LyricTypography.tracking(size: size)
    }
    storage.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    geometryWidth = nil
    glyphBounds.removeAll(keepingCapacity: true)
    var searchFrom = 0
    spans = []
    let source = text as NSString
    let native = words.map { word -> AmberAudioCore.LyricWord in
      let found = source.range(
        of: word.text,
        range: NSRange(
          location: min(searchFrom, source.length), length: max(0, source.length - searchFrom)))
      let start = found.location == NSNotFound ? searchFrom : found.location
      let length = (word.text as NSString).length
      searchFrom = start + length
      if word.syllables.isEmpty {
        spans.append(NSRange(location: start, length: length))
      } else {
        spans += word.syllables.map {
          NSRange(location: start + $0.startCharacter, length: $0.endCharacter - $0.startCharacter)
        }
      }
      return AndroidLyricTiming.word(word)
    }
    characterSpans = (0..<storage.length).map { NSRange(location: $0, length: 1) }
    for span in spans {
      let valid = NSIntersectionRange(span, NSRange(location: 0, length: storage.length))
      for character in valid.location..<NSMaxRange(valid) {
        characterSpans[character] = valid
      }
    }
    let samplingKey = "\(identity):\(size):\(alignEnd):\(maxLines):\(renderOutset)"
    self.sampler.configure(key: samplingKey, text: text, words: native)
    invalidateIntrinsicContentSize()
  }
  func measure(width: CGFloat) -> CGSize {
    let textWidth = max(1, width - 2 * renderOutset)
    if container.size.width != textWidth {
      container.size = CGSize(width: textWidth, height: .greatestFiniteMagnitude)
    }
    if geometryWidth != textWidth {
      layout.ensureLayout(for: container)
      prepareGeometry()
      geometryWidth = textWidth
    }
    return CGSize(
      width: width, height: ceil(layout.usedRect(for: container).height) + 2 * renderOutset)
  }
  private func prepareGeometry() {



    glyphBounds.removeAll(keepingCapacity: true)
    glyphGeometry = (0..<layout.numberOfGlyphs).map { glyph in
      var line = NSRange()
      let box = layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: &line)
      return GlyphGeometry(
        character: layout.characterIndexForGlyph(at: glyph), lineGlyphs: line,
        lineCharacters: layout.characterRange(forGlyphRange: line, actualGlyphRange: nil),
        lineBox: box)
    }
    characterBoxes = (0..<storage.length).map { character in
      let range = layout.glyphRange(
        forCharacterRange: NSRange(location: character, length: 1), actualCharacterRange: nil)
      return bounds(for: range)
    }
    continuousSweepRows.removeAll(keepingCapacity: true)
    if usesContinuousSweep, container.maximumNumberOfLines == 0 {
      layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) {
        _, _, _, glyphRange, _ in
        let range = self.layout.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let characters = self.storage.string as NSString
        var end = NSMaxRange(range)
        while end > range.location,
          let scalar = UnicodeScalar(characters.character(at: end - 1)),
          CharacterSet.whitespacesAndNewlines.contains(scalar)
        {
          end -= 1
        }
        let visible = range.location..<end
        if !visible.isEmpty, zip(visible, visible.dropFirst()).allSatisfy({
          self.box($0).minX <= self.box($1).minX
        }) {
          var edges: [CGFloat] = []
          var spaceStart: CGFloat?
          var lastWord = 0
          for character in visible {
            let x = self.box(character).minX
            let isSpace = UnicodeScalar(characters.character(at: character))
              .map(CharacterSet.whitespacesAndNewlines.contains) ?? false
            if isSpace { spaceStart = spaceStart ?? x }
            edges.append(spaceStart ?? x)
            if !isSpace, spaceStart != nil {
              lastWord = character - range.location
              spaceStart = nil
            }
          }
          let count = edges.count
          let tailStart = max(lastWord, count - 3)
          for index in (tailStart + 1)..<count {
            let progress = CGFloat(index - tailStart) / CGFloat(count - tailStart)
            edges[index] += self.featherWidth * progress
          }
          edges.append(self.box(end - 1).maxX + self.featherWidth)
          self.continuousSweepRows[range.location] = edges
        }
      }
    }
  }

  private func bounds(for range: NSRange) -> CGRect {
    if let cached = glyphBounds[range] { return cached }
    let box = layout.boundingRect(forGlyphRange: range, in: container)
    glyphBounds[range] = box
    return box
  }
  #if DEBUG
    func laidOutLinesForAudit(width: CGFloat) -> [String] {
      _ = measure(width: width)
      var lines: [String] = []
      layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) {
        _, _, _, glyphRange, _ in
        let range = self.layout.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        lines.append(
          (self.storage.string as NSString).substring(with: range)
            .trimmingCharacters(in: .whitespacesAndNewlines))
      }
      return lines
    }
  #endif
  override func layoutSubviews() {
    super.layoutSubviews()
    _ = measure(width: bounds.width)
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-lyrics-layout-audit") {
        var ancestors: [String] = []
        var parent = superview
        for _ in 0..<7 {
          guard let view = parent else { break }
          ancestors.append("\(type(of: view)): \(view.frame) clips=\(view.clipsToBounds)")
          parent = view.superview
        }
        print(
          "LYRIC_LAYOUT text=\(storage.string) frame=\(frame) bounds=\(bounds) outset=\(renderOutset) ancestors=\(ancestors)"
        )
      }
    #endif
  }
  private func box(_ character: Int) -> CGRect {
    characterBoxes[character]
  }
  private func edge(_ revealed: CGFloat, span: NSRange) -> CGFloat {


    let start = box(span.location).minX
    let end = box(NSMaxRange(span) - 1).maxX
    let softness = feather ? featherWidth : 0
    let through = min(1, max(0, (revealed - CGFloat(span.location)) / CGFloat(span.length)))


    return start + (end - start + softness) * through
  }
  private func sweepEdge(_ revealed: CGFloat, span: NSRange, row: NSRange)
    -> (boundary: CGFloat, hasStarted: Bool)
  {
    guard feather, let edges = continuousSweepRows[row.location] else {
      return (edge(revealed, span: span), revealed > CGFloat(span.location))
    }
    let progress = revealed - CGFloat(row.location)
    guard progress > 0 else { return (edges[0], false) }
    let last = edges.count - 1
    guard progress < CGFloat(last) else { return (edges[last], true) }
    let index = Int(progress)
    let fraction = progress - CGFloat(index)
    return (edges[index] + (edges[index + 1] - edges[index]) * fraction, true)
  }

  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext(), storage.length > 0,
      let frame = sampler.sample(positionMs: Int64(position * 1000))
    else {
      return
    }
    _ = measure(width: bounds.width)
    context.saveGState()
    defer { context.restoreGState() }
    context.translateBy(x: renderOutset, y: renderOutset)
    if renderPass == .glow {
      drawGlow(context: context, frame: frame)
      return
    }
    let revealed = CGFloat(frame.get(index: 0))



    let highlight = dimAlpha < 1
      ? max(0, min(1, (highlightAlpha - dimAlpha) / (1 - dimAlpha))) : 0
    let visibleGlyphs = layout.glyphRange(for: container)
    var glyph = visibleGlyphs.location
    while glyph < NSMaxRange(visibleGlyphs) {
      let geometry = glyphGeometry[glyph]
      let character = geometry.character
      guard character < storage.length else {
        glyph += 1
        continue
      }
      let offset = Int32(1 + character * 4)
      let scale = animateLetters ? CGFloat(frame.get(index: offset)) : 1
      let shift = animateLetters ? CGFloat(frame.get(index: offset + 1)) * size : 0
      let lift = animateLetters ? CGFloat(frame.get(index: offset + 2)) * -2 : 0
      let lineGlyphs = geometry.lineGlyphs
      let rowBox = geometry.lineBox

      var endGlyph = glyph + 1
      while endGlyph < NSMaxRange(lineGlyphs) {
        let nextCharacter = glyphGeometry[endGlyph].character
        guard nextCharacter < storage.length else { break }
        guard characterSpans[nextCharacter] == characterSpans[character] else { break }
        let nextOffset = Int32(1 + nextCharacter * 4)
        guard
          (0..<4).allSatisfy({
            frame.get(index: offset + Int32($0)) == frame.get(index: nextOffset + Int32($0))
          })
        else { break }
        endGlyph += 1
      }
      let glyphRange = NSRange(location: glyph, length: endGlyph - glyph)
      let glyphBox = bounds(for: glyphRange)
      glyph = endGlyph
      let row = geometry.lineCharacters
      let span = NSIntersectionRange(characterSpans[character], row)
      let (boundary, hasStarted) = sweepEdge(revealed, span: span, row: row)
      context.saveGState()
      context.translateBy(x: glyphBox.midX + shift, y: rowBox.midY + lift)
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: -glyphBox.midX, y: -rowBox.midY)
      context.saveGState()
      context.setAlpha(dimAlpha)
      layout.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
      context.restoreGState()
      if highlight > 0 && hasStarted && boundary > glyphBox.minX {
        context.saveGState()
        context.setAlpha(highlight)
        let edgeStart = boundary - (feather ? featherWidth : 0)
        if edgeStart >= glyphBox.maxX {


          layout.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
        } else {
          let maskLeft = max(-renderOutset, glyphBox.minX - 32)
          let maskRight = min(boundary, glyphBox.maxX + 32)
          context.clip(to: CGRect(x: maskLeft, y: rowBox.minY - 8,
            width: max(0, maskRight - maskLeft), height: rowBox.height + 16))
          if feather {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            layout.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(sweepGradient, start: CGPoint(x: edgeStart, y: 0),
              end: CGPoint(x: boundary, y: 0),
              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.endTransparencyLayer()
          } else {
            layout.drawGlyphs(forGlyphRange: glyphRange, at: .zero)
          }
        }
        context.restoreGState()
      }
      context.restoreGState()
    }
  }
  private func drawGlow(context: CGContext, frame: LyricRenderFrame) {
    guard animateLetters else { return }
    let revealed = CGFloat(frame.get(index: 0))
    let focus = dimAlpha < 1 ? max(0, min(1, (highlightAlpha - dimAlpha) / (1 - dimAlpha))) : 0
    guard focus > 0 else { return }
    for glyph in 0..<layout.numberOfGlyphs {
      let geometry = glyphGeometry[glyph]
      let character = geometry.character
      guard character < storage.length else { continue }
      let offset = Int32(1 + character * 4)
      let bloom = CGFloat(frame.get(index: offset + 3))
      guard bloom > 0.01 else { continue }
      let scale = CGFloat(frame.get(index: offset))
      let shift = CGFloat(frame.get(index: offset + 1)) * size
      let lift = CGFloat(frame.get(index: offset + 2)) * -2
      let characterBox = box(character)
      let row = geometry.lineBox
      let rowCharacters = geometry.lineCharacters
      let span = NSIntersectionRange(characterSpans[character], rowCharacters)
      let (boundary, hasStarted) = sweepEdge(revealed, span: span, row: rowCharacters)
      guard hasStarted, boundary > characterBox.minX else { continue }
      context.saveGState()


      context.setAlpha(bloom * focus)


      context.beginTransparencyLayer(auxiliaryInfo: nil)
      context.saveGState()
      context.translateBy(x: characterBox.midX + shift, y: row.midY + lift)
      context.scaleBy(x: scale, y: scale)
      context.translateBy(x: -characterBox.midX, y: -row.midY)
      layout.drawGlyphs(forGlyphRange: NSRange(location: glyph, length: 1), at: .zero)
      context.setBlendMode(.destinationIn)
      context.drawLinearGradient(
        sweepGradient, start: CGPoint(x: boundary - featherWidth, y: 0),
        end: CGPoint(x: boundary, y: 0),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
      context.restoreGState()
      context.endTransparencyLayer()
      context.restoreGState()
    }
  }

}

