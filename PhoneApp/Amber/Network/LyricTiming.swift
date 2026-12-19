import Foundation

struct TimedLyricRun: Sendable {
  let start: Double
  let end: Double
  let raw: String
}

struct TabletLyricRowOffsets {
  struct Segment {
    let firstRow: Int
    let offset: Double
  }

  let segments: [Segment]

  func offset(at row: Int) -> Double {
    segments.last { $0.firstRow <= row }?.offset ?? 0
  }
}

struct TabletLyricHandoff {
  let focus: Int
  let duration: Double
  let travel: Double
  let phraseTimed: Bool
  let initialSlope: Double
  let previousOffsets: TabletLyricRowOffsets
  private let boundaryRows: [Int]

  init(focus: Int, duration: Double, travel: Double, phraseTimed: Bool = false, initialVelocity: Double = 0,
    previousOffsets: TabletLyricRowOffsets = .init(segments: [])) {
    self.focus = focus
    self.duration = duration
    self.travel = travel
    self.phraseTimed = phraseTimed
    let activeTime = max(0.001, duration - 3 * Self.stagger(for: duration))
    initialSlope = travel == 0 ? 0 : initialVelocity * activeTime / travel
    self.previousOffsets = previousOffsets
    boundaryRows = Set(previousOffsets.segments.map(\.firstRow) + (0...2).map { focus + $0 }).sorted()
  }

  private static func stagger(for duration: Double) -> Double { min(0.05, duration * 0.10) }

  var stagger: Double { Self.stagger(for: duration) }

  private var travelDuration: Double { max(0.001, duration - 3 * stagger) }

  static func renderDuration(_ preferred: Double, travel: Double?, phraseTimed: Bool = false, vocalGap: Double = 0) -> Double {
    let minimum = travel.map { min(0.52, max(0.13, abs($0) / 920 + 0.07)) } ?? 0.19
    let tailAllowance = min(1, max(0, (preferred - 0.34) / 0.20))
    let breath = min(1, max(0, (vocalGap - 0.15) / 0.65))
    let tail = tailAllowance * (phraseTimed ? 0.16 : 0.21 + 0.39 * breath)
    return max(preferred + tail, minimum)
  }

  private func trajectory(at elapsed: Double) -> Double {
    let progress = min(1, max(0, elapsed / travelDuration))
    if duration < 0.37 {
      return LyricTiming.tabletPhraseTravel(at: progress, initialSlope: initialSlope)
    }
    let response = phraseTimed ? 0 : min(1, max(0, (duration - 0.54) / 0.18))
    let breath = min(1, max(0, (duration - 0.78) / 0.36))
    let damping = 0.91 - response * (0.023 + 0.112 * breath)
    let frequency = 6.0 + response * (2.15 + 0.40 * breath)
    let decay = damping * frequency
    let oscillation = frequency * sqrt(1 - damping * damping)
    let momentum = min(3, max(0, initialSlope))
    let remaining = exp(-decay * progress) * (cos(oscillation * progress)
      + (decay - momentum) / oscillation * sin(oscillation * progress))
    let settlingDuration = 0.21 - 0.06 * response
    let settling = fade(at: progress - (1 - settlingDuration), over: settlingDuration)
    return 1 - remaining * (1 - settling)
  }

  func progress(at elapsed: Double) -> Double {
    min(1, trajectory(at: elapsed))
  }

  func velocity(at elapsed: Double) -> Double {
    let step = min(0.001, travelDuration * 0.01)
    return travel * (progress(at: elapsed + step) - progress(at: elapsed)) / step
  }

  private func shiftDelay(for row: Int) -> Double {
    guard row >= focus else { return 0 }
    return stagger * Double(1 + min(2, row - focus))
  }

  func appearanceProgress(at elapsed: Double, row: Int) -> TabletLyricAppearanceProgress {
    let residual = 1 - min(1, max(0, elapsed / min(travelDuration, 0.024)))
    let outgoingHalo = 1 - residual * residual
    if !phraseTimed, row < focus {
      let duration = min(travelDuration, 0.095)
      let remaining = 1 - min(1, max(0, elapsed / duration))
      return .init(contrast: 1 - remaining * remaining * remaining,
        blur: 1 - remaining * remaining, halo: outgoingHalo)
    }
    let contrastDelay = max(0, shiftDelay(for: row) - stagger)
    let contrastDuration = min(travelDuration, max(0.065, min(phraseTimed ? 0.12 : 0.14, travelDuration * 0.42)))
    let contrast = fade(at: elapsed - contrastDelay, over: contrastDuration)
    let halo = row < focus ? outgoingHalo : contrast
    if phraseTimed { return .init(contrast: contrast, blur: contrast, halo: halo) }
    let blurDuration = row == focus ? min(0.09, contrastDuration) : contrastDuration
    return .init(contrast: contrast,
      blur: fade(at: elapsed - contrastDelay, over: blurDuration), halo: halo)
  }

  private func fade(at time: Double, over duration: Double) -> Double {
    let phase = min(1, max(0, time / duration))
    return phase * phase * (3 - 2 * phase)
  }

  func offsets(at elapsed: Double) -> TabletLyricRowOffsets {
    guard elapsed < duration else { return .init(segments: []) }
    let leader = progress(at: elapsed)
    let carry = 1 - leader
    var previous = 0.0
    var segments: [TabletLyricRowOffsets.Segment] = []
    for row in boundaryRows {
      let localTime = elapsed - shiftDelay(for: row)
      let rowProgress = row < focus ? leader : trajectory(at: localTime)
      let offset = travel * (leader - rowProgress) + previousOffsets.offset(at: row) * carry
      if abs(offset - previous) > 0.001 {
        segments.append(.init(firstRow: row, offset: offset))
        previous = offset
      }
    }
    return .init(segments: segments)
  }
}

struct TabletLyricDepth {
  let opacity: Double
  let blurRadius: Double

  init(rowsFromFocus: Int, active: Bool, browsing: Bool, synced: Bool, allowsBlur: Bool,
    phraseTimed: Bool = false) {
    if !synced || browsing || active || rowsFromFocus == 0 {
      blurRadius = 0
      opacity = !synced ? 0.92 : browsing ? 0.76 : phraseTimed ? 0.53 : 0.38
      return
    }

    let distance = Double(min(5, abs(rowsFromFocus)))
    if rowsFromFocus < 0 {
      let nearestOpacity = phraseTimed ? 0.18 : (allowsBlur ? 0.19 : 0.24)
      let blurBase = phraseTimed ? 2.45 : 1.65
      opacity = max(allowsBlur ? 0.10 : 0.27, nearestOpacity - (distance - 1) * 0.047)
      blurRadius = allowsBlur ? min(phraseTimed ? 4.5 : 4.2, blurBase + distance * 0.55) : 0
    } else {
      let nearestOpacity = phraseTimed ? 0.20 : (allowsBlur ? 0.23 : 0.36)
      let blurBase = phraseTimed ? 1.10 : 0.88
      let contrastFloor = if allowsBlur { phraseTimed ? 0.10 : 0.15 } else { 0.33 }
      opacity = max(contrastFloor, nearestOpacity - (distance - 1) * 0.054)
      blurRadius = allowsBlur ? min(4, blurBase + distance * 0.75) : 0
    }
  }
}

struct TabletLyricRowAppearance: Equatable {
  let opacity: Double
  let blurRadius: Double
  let vocalEmphasis: Double
  let haloEmphasis: Double

  init(depth: TabletLyricDepth, active: Bool) {
    opacity = depth.opacity
    blurRadius = depth.blurRadius
    vocalEmphasis = active ? 1 : 0
    haloEmphasis = vocalEmphasis
  }

  private init(opacity: Double, blurRadius: Double, vocalEmphasis: Double, haloEmphasis: Double) {
    self.opacity = opacity
    self.blurRadius = blurRadius
    self.vocalEmphasis = vocalEmphasis
    self.haloEmphasis = haloEmphasis
  }

  func blended(toward target: Self, progress: TabletLyricAppearanceProgress) -> Self {
    guard progress != .initial else { return self }
    guard progress != .complete else { return target }
    return .init(opacity: opacity + (target.opacity - opacity) * progress.contrast,
      blurRadius: blurRadius + (target.blurRadius - blurRadius) * progress.blur,
      vocalEmphasis: vocalEmphasis + (target.vocalEmphasis - vocalEmphasis) * progress.contrast,
      haloEmphasis: haloEmphasis + (target.haloEmphasis - haloEmphasis) * progress.halo)
  }
}

struct TabletLyricAppearanceProgress: Equatable {
  let contrast: Double
  let blur: Double
  let halo: Double

  static let initial = Self(contrast: 0, blur: 0, halo: 0)
  static let complete = Self(contrast: 1, blur: 1, halo: 1)
}

struct TabletLyricAppearanceBlend: Equatable {
  let origin: TabletLyricRowAppearance
  var progress = TabletLyricAppearanceProgress.initial

  func appearance(toward target: TabletLyricRowAppearance) -> TabletLyricRowAppearance {
    origin.blended(toward: target, progress: progress)
  }
}

struct TabletLyricGlowSpan: Hashable {
  let start: Double
  let end: Double
  let strength: Double

  init?(segments: [LyricWord]) {
    let minimum = segments.count > 1 ? LyricTiming.tabletGlowMinimumDuration : 0.82
    let held = segments.filter { segment in
      let duration = segment.end - segment.start
      return duration.isFinite && duration > minimum
    }
    guard let first = held.first, let last = held.last,
      let longest = held.map({ $0.end - $0.start }).max() else { return nil }
    start = first.start
    end = last.end
    let continuity = held.reduce(0) { $0 + ($1.end - $1.start) }
    strength = 0.40 * min(1, max(longest - minimum, (continuity - minimum) * 0.35) / 0.48)
  }

  var releaseDuration: Double { min(0.94, max(0.46, (end - start) * 0.62)) }

  func opacity(at position: Double) -> Double {
    guard position.isFinite, position > start else { return 0 }
    let duration = end - start
    let minimum = Self.remaining(at: 1)
    if position <= end {
      let phase = min(1, (position - start) / min(3, duration))
      return strength * (1 - Self.remaining(at: phase)) / (1 - minimum)
    }
    let phase = min(1, (position - end) / releaseDuration)
    return strength * (1 - phase * phase * phase * (10 + phase * (6 * phase - 15)))
  }

  func renderedOpacity(at position: Double, lineEnd: Double) -> Double {
    let base = opacity(at: position)
    guard base > 0 else { return 0 }
    let continuation = min(1, max(0, (lineEnd - end) / releaseDuration))
    let sustain = min(1, max(0, (end - start - 1) / 0.8))
    let rise = position < end ? 1 - base / strength : 0
    let remaining = min(1, max(0, 1 - (position - end) / releaseDuration))
    let weight = continuation * sustain
    if position > end {
      let tail = strength * remaining * remaining * (3 - 2 * remaining)
      return base + weight * (tail * (1 + 0.12 * remaining * remaining) - base)
    }
    let boost = 0.12 + rise * (0.72 + 1.4 * rise)
    return base * (1 + weight * boost)
  }

  private static func remaining(at phase: Double) -> Double {
    let time = phase * 5.2
    return (1 + time) * exp(-time)
  }
}

struct TabletInstrumentalProgress {
  private let phase: Double
  let opacity: Double
  let scale: Double
  let pitch: Double

  var diameter: Double { 14.5 * scale }

  init(start: Double, end: Double, position: Double, motion: Bool) {
    let duration = end - start
    guard start.isFinite, end.isFinite, duration.isFinite, duration > 0, position.isFinite, position >= start else {
      phase = 0
      opacity = 0
      scale = 1
      pitch = 23.125
      return
    }
    let elapsed = position - start
    let readingTime = duration - Self.releaseLead(for: duration)
    let remaining = max(0, readingTime - elapsed)
    let leadIn = start == 0 ? 0 : min(1.05, readingTime * 0.11)
    let reserve = min(1.75, readingTime * 0.20)
    let beat = (readingTime - leadIn - reserve) / 3
    phase = max(0, elapsed - leadIn) / beat
    let entrance = start == 0 ? 1 : min(1, elapsed / min(0.16, readingTime * 0.2))
    let release = min(1, remaining / min(0.23, readingTime * 0.2))
    let visibility = min(entrance, release)
    opacity = visibility * (1.32 - 0.32 * visibility)
    guard motion else {
      scale = 1
      pitch = 23.125
      return
    }
    let period = min(4.24, max(3.92, 3.92 + (readingTime - 9) * 0.018))
    let angle = (remaining + 0.46) * 2 * Double.pi / period
    let breath = min(1, max(0, 0.5 + 0.54 * cos(angle)))
    let swell = min(1, max(0, (1.26 - remaining) / 0.96))
    let pulse = max(breath, 1 - pow(1 - swell, 2.4))
    let exit = pow(1 - min(1, remaining / min(0.33, readingTime * 0.25)), 1.65)
    scale = (0.753 + 0.247 * pulse) * (1 - 0.35 * exit)
    pitch = (18.45 + 4.675 * pulse) * (1 - 0.28 * exit)
  }

  func fill(of dot: Int) -> Double {
    guard (0..<3).contains(dot) else { return 0 }
    return min(1, max(0, (phase - Double(dot) - 0.10) / 0.80))
  }

  func intensity(of dot: Int) -> Double {
    0.11 + 0.89 * fill(of: dot)
  }

  static func releaseLead(for duration: Double) -> Double {
    min(0.33, max(0, duration) * 0.18)
  }
}

enum LyricTiming {
  static let tabletGlowMinimumDuration = 0.60
  static let tabletLiftMinimumDuration = 0.36

  static func activeRows(_ lines: [LyricLine], position: Double) -> [Int] {
    guard let latest = lines.lastIndex(where: { $0.time <= position }) else { return [] }
    return (0...latest).filter { index in
      let line = lines[index]
      let knownEnd = line.hasKnownEnd || line.backingEnd != nil
      return index == latest || (!line.isGap && knownEnd && position < line.end)
    }
  }



  static func presentationFocus(_ lines: [LyricLine], position: Double,
    forTablet: Bool = false) -> Int? {
    guard let current = lines.lastIndex(where: { $0.time <= position }) else { return nil }
    if let held = lines[..<current].lastIndex(where: { line in
      (line.backingEnd ?? -.infinity) > position
    }) { return held }
    let incoming = current + 1
    guard lines.indices.contains(incoming) else { return current }
    let lead = presentationLead(lines, index: incoming, forTablet: forTablet)
    return position >= lines[incoming].time - lead ? incoming : current
  }

  static func nextPresentationBoundary(
    _ lines: [LyricLine], after position: Double, activeRows: [Int],
    forTablet: Bool = false
  ) -> Double {
    var boundary = Double.infinity
    for line in lines where line.time > position { boundary = min(boundary, line.time) }


    for index in activeRows.dropLast() {
      boundary = min(boundary, lines[index].end)
      if let backingEnd = lines[index].backingEnd,
        backingEnd > position {
        boundary = min(boundary, backingEnd)
      }
    }
    if let latest = activeRows.last, lines.indices.contains(latest + 1) {
      let incoming = latest + 1
      let preview = lines[incoming].time - presentationLead(lines, index: incoming,
        forTablet: forTablet)
      if preview > position { boundary = min(boundary, preview) }
    }
    return boundary
  }

  private static func presentationLead(_ lines: [LyricLine], index: Int,
    forTablet: Bool = false) -> Double {
    guard index > 0, !lines[index].isGap else { return 0 }
    let previous = lines[index - 1]
    if previous.isGap {
      return forTablet
        ? TabletInstrumentalProgress.releaseLead(for: lines[index].time - previous.time) : 0
    }
    guard !lines[index].words.isEmpty else { return 0 }
    let lastWord = previous.words.max(by: { $0.end < $1.end }).flatMap { word in
      word.start.isFinite && word.end.isFinite && word.end > word.start ? word : nil
    }
    let lastWordRelease = lastWord.map { word in
      let length = word.end - word.start
      return word.end - min(0.35, length * 0.25)
    }
    let explicitEnd = previous.sungUntil.flatMap { $0.isFinite && $0 > previous.time ? $0 : nil }
    var leadEnd = explicitEnd ?? lastWordRelease
    if forTablet, let lastWord, lastWord.end - lastWord.start >= 0.9 {
      let heldRelease = lastWord.end - min(0.42, (lastWord.end - lastWord.start) * 0.25)
      leadEnd = min(heldRelease, explicitEnd ?? heldRelease)
    }
    if forTablet, let lastWord, let release = leadEnd, lastWord.end - lastWord.start > tabletLiftMinimumDuration {
      let next = lines[index].time
      let rest = next - lastWord.end
      if rest > 0 {
        let duration = lastWord.end - lastWord.start
        let overlap = min(0.30, max(0, duration * 0.42))
        let readiness = min(rest + overlap, 1)
        let earliest = max(previous.time, next - readiness)
        let blend = min(1, rest / 0.30)
        leadEnd = release + (earliest - release) * blend
      }
    }
    let vocalEnd = max(leadEnd ?? 0, previous.backingEnd ?? 0)
    guard vocalEnd > previous.time else {
      return min(0.4, max(0, lines[index].time - previous.time) * 0.45)
    }
    return max(0, lines[index].time - vocalEnd)
  }

  static func handoverDuration(
    _ lines: [LyricLine], index: Int, travel: Double = 0, playbackRate: Double = 1
  ) -> Double {
    guard lines.indices.contains(index) else { return 0.78 }
    let wordTimed = !lines[index].words.isEmpty





    let base = wordTimed ? 0.40 : 0.65
    let distance = travel.isFinite ? abs(travel) : 0
    let spatial = wordTimed ? base : min(1.0, base * max(1, sqrt(distance / 150.0)))
    let rate = playbackRate.isFinite && playbackRate > 0 ? playbackRate : 1
    let next = lines.indices.dropFirst(index + 1).first { lines[$0].time > lines[index].time + 0.001 }


    let presentationStart = lines[index].time - presentationLead(lines, index: index)
    let preferredDuration = max(0.08, spatial / rate)
    guard let next else { return preferredDuration }
    let nextStart = lines[next].time - presentationLead(lines, index: next)
    let availableTime = (nextStart - presentationStart) / rate
    guard availableTime > 0 else { return 0 }
    return min(preferredDuration, availableTime / LyricRowMotion.staggerSpan)
  }

  static func tabletFollowDuration(
    _ lines: [LyricLine], index: Int, position: Double, playbackRate: Double,
    travelFraction: Double? = nil
  ) -> Double {
    guard lines.indices.contains(index) else { return 0 }
    let phraseTimed = lines[index].isPhraseTimed
    let rate = playbackRate.isFinite && playbackRate > 0 ? playbackRate : 1
    let baseDuration: Double
    if let travelFraction, travelFraction.isFinite, travelFraction > 0 {
      let minimum = phraseTimed ? 0.54 : 0.36
      let maximum = phraseTimed ? 0.63 : 0.57
      baseDuration = min(maximum, max(minimum, 0.29 + travelFraction * 1.15))
    } else {
      baseDuration = phraseTimed ? 0.59 : 0.39
    }
    let preferred = max(0.13, baseDuration / rate)
    guard let next = lines.indices.dropFirst(index + 1).first(where: { lines[$0].time > lines[index].time })
    else { return preferred }
    let nextFocus = lines[next].time - presentationLead(lines, index: next, forTablet: true)
    return min(preferred, max(0.065, (nextFocus - position) / rate))
  }

  static func tabletPhraseTravel(at progress: Double, initialSlope: Double = 0) -> Double {
    let phase = min(1, max(0, progress))
    let remaining = 1 - phase
    let slope = min(3, max(0, initialSlope))
    return phase * phase * (6 - phase * (8 - 3 * phase))
      + slope * phase * remaining * remaining * remaining
  }

  static func tabletPhraseSpeed(at progress: Double, initialSlope: Double) -> Double {
    let phase = min(1, max(0, progress))
    let slope = min(3, max(0, initialSlope))
    let remaining = 1 - phase
    return remaining * remaining * (12 * phase + slope * (1 - 4 * phase))
  }

  static func tabletDisplaySegments(of word: LyricWord, displayedText: String) -> [LyricWord] {
    let length = displayedText.utf16.count
    guard word.syllables.count > 1, length == word.text.utf16.count else { return [word] }
    let boundaries = Set(displayedText.indices).union([displayedText.endIndex])
    var segments: [LyricWord] = []
    var offset = 0
    var previousEnd = word.start
    for syllable in word.syllables {
      guard syllable.start.isFinite, syllable.end.isFinite, syllable.start >= previousEnd,
        syllable.end >= syllable.start, syllable.startCharacter == offset,
        syllable.endCharacter > offset, syllable.endCharacter <= length,
        let range = Range(NSRange(location: offset, length: syllable.endCharacter - offset), in: displayedText),
        boundaries.contains(range.lowerBound), boundaries.contains(range.upperBound) else { return [word] }
      segments.append(LyricWord(start: syllable.start, end: syllable.end, text: String(displayedText[range])))
      offset = syllable.endCharacter
      previousEnd = syllable.end
    }
    return offset == length && previousEnd <= word.end ? segments : [word]
  }

  static func tabletSweepJoins(_ first: LyricWord, _ second: LyricWord) -> Bool {
    let gap = second.start - first.end
    return gap >= -0.02 && gap < 0.05
  }

  static func tabletPhraseAnchor(height: CGFloat, viewport: CGFloat) -> CGFloat {
    guard height.isFinite, viewport.isFinite, height > 0, viewport > height else { return 0.287 }
    let center = 0.34 - 0.01 * min(1, max(0, (height / viewport - 0.23) / 0.08))
    return min(0.34, max(0.10, (viewport * center - height * 0.5) / (viewport - height)))
  }

  static func tabletEntranceFeather(width: Double, travel: Double, maximum: Double) -> Double {
    guard width > 0 else { return maximum }
    return min(maximum, width * 0.35 + max(0, travel - width) * 0.5)
  }

  static func tabletSweepProgress(_ cue: LyricWord, at position: Double) -> Double {
    let progress = cue.progress(at: position)
    let duration = cue.end - cue.start
    guard progress > 0, progress < 1, duration.isFinite, duration > tabletGlowMinimumDuration else {
      return progress
    }
    let hold = min(1, (duration - tabletGlowMinimumDuration) / 0.65)
    return progress + 0.18 * hold * progress * (1 - progress)
  }

  static func tabletVocalRelease(at position: Double, after end: Double) -> Double {
    let elapsed = position - end
    guard elapsed.isFinite, elapsed > 0 else { return 1 }
    let phase = min(1, elapsed / 0.22)
    return 1 - phase * phase * (3 - 2 * phase)
  }

  static func tabletGlyphLift(span: TabletLyricGlowSpan, at position: Double, fraction: Double) -> Double {
    let duration = span.end - span.start
    guard duration > 0, position.isFinite, fraction.isFinite, position > span.start else { return 0 }
    let elapsed = position - span.start
    let normalizedX = min(1, max(0, fraction))
    let delay = min(duration * 0.30, 0.68) * normalizedX + max(0, min(0.16, (duration - 2) * 0.62))
    let rise = min(1.16, duration * 0.53)
    let peak = rise + delay
    let release = span.releaseDuration
    let height = min(5.6, max(0, duration - tabletLiftMinimumDuration) * 2.95)
    if elapsed < peak {
      let phase = max(0, (elapsed - delay) / rise)
      return height * phase * phase * (3 - 2 * phase)
    }
    let phase = min(1, (elapsed - peak) / (duration + release - peak))
    return height * (1 - phase) * (1 - phase) * (1 + 2 * phase)
  }

  static func tabletSyllableLift(_ cue: LyricWord, at position: Double) -> Double {
    let duration = cue.end - cue.start
    guard duration.isFinite, duration > tabletLiftMinimumDuration,
      position > cue.start, position < cue.end else { return 0 }

    let rise = (position - cue.start) / min(0.23, duration * 0.36)
    let returnToBaseline = (cue.end - position) / min(0.28, duration * 0.39)
    let phase = min(1, rise, returnToBaseline)
    let height = min(2.6, (duration - tabletLiftMinimumDuration) * 3)
    return height * phase * phase * (3 - 2 * phase)
  }

  static func scrollLead(_ lines: [LyricLine], position: Double) -> Double {
    guard let current = lines.lastIndex(where: { $0.time <= position }),
      lines.indices.contains(current + 1)
    else { return 0.35 }
    return min(0.5, max(0.35, lines[current + 1].time - lines[current].end))
  }


  static func words(_ runs: [TimedLyricRun], spacingExplicit: Bool = false) -> [LyricWord] {
    let glue = spacingExplicit || runs.contains { $0.raw.contains(where: \.isWhitespace) }
    var words: [LyricWord] = []
    var parts: [LyricSyllable] = []
    var current = ""
    var start = 0.0
    var end = 0.0
    func flush() {
      if !current.isEmpty {
        let length = (current as NSString).length
        let syllables = parts.enumerated().map { index, part in
          LyricSyllable(
            start: part.start, end: max(part.start, part.end),
            startCharacter: index == 0 ? 0 : part.startCharacter,
            endCharacter: index + 1 < parts.count ? parts[index + 1].startCharacter : length)
        }
        words.append(
          LyricWord(
            start: start, end: max(start, end), text: current,
            syllables: syllables.count >= 2 ? syllables : []))
      }
      current = ""
      parts = []
    }
    for run in runs {
      let content = run.raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if content.isEmpty {
        flush()
        continue
      }
      let joins =
        glue && !current.isEmpty && run.raw.first?.isWhitespace != true && !unspaced(current.last)
        && !unspaced(content.first)
      if !joins { flush() }
      if current.isEmpty {
        start = run.start
        end = run.start
      }
      let from = (current as NSString).length
      current += content
      let until = max(run.start, run.end)
      parts.append(
        LyricSyllable(
          start: run.start, end: until, startCharacter: from,
          endCharacter: (current as NSString).length))
      end = max(end, until)
      if !glue || run.raw.last?.isWhitespace == true { flush() }
    }
    flush()
    return words
  }
  private static func unspaced(_ character: Character?) -> Bool {
    guard let scalar = character?.unicodeScalars.first?.value else { return false }
    return (0x3400...0x9fff).contains(scalar) || (0x3040...0x30ff).contains(scalar)
      || (0x3000...0x303f).contains(scalar) || (0xff00...0xffef).contains(scalar)
      || (0x0e00...0x0e7f).contains(scalar)
  }
}


struct LyricPresentationSnapshot: Equatable {
  let documentID: UUID?
  let activeRows: [Int]
  private(set) var focus: Int?

  init(lines: [LyricLine], position: Double, forTablet: Bool = false) {
    documentID = lines.first?.id
    activeRows = LyricTiming.activeRows(lines, position: position)
    focus = LyricTiming.presentationFocus(lines, position: position,
      forTablet: forTablet)
  }

  func holdingCurrentCue() -> Self {
    guard let focus, let current = activeRows.last, focus > current else { return self }
    var snapshot = self
    snapshot.focus = current
    return snapshot
  }
}



final class LyricPresentationSampler {
  private let forTablet: Bool
  private var snapshot: LyricPresentationSnapshot?
  private var lineCount = 0
  private var from = Double.infinity
  private var until = -Double.infinity

  init(forTablet: Bool = false) {
    self.forTablet = forTablet
  }

  func sample(lines: [LyricLine], position: Double) -> LyricPresentationSnapshot {
    if let snapshot, snapshot.documentID == lines.first?.id, lineCount == lines.count,
      position >= from, position < until {
      return snapshot
    }
    let fresh = LyricPresentationSnapshot(lines: lines, position: position,
      forTablet: forTablet)
    snapshot = fresh
    lineCount = lines.count
    from = position
    until = LyricTiming.nextPresentationBoundary(lines, after: position, activeRows: fresh.activeRows,
      forTablet: forTablet)
    return fresh
  }
}



struct InstrumentalLyricMotion {
  let scale: Double
  let opacity: Double
  let dotOpacities: [Double]

  static func sample(
    position: Double, start: Double, end: Double, reduceMotion: Bool = false
  ) -> Self {
    guard position.isFinite, start.isFinite, end.isFinite, end > start else {
      return Self(scale: 1, opacity: 0, dotOpacities: [0.1, 0.1, 0.1])
    }
    let duration = end - start
    let elapsed = max(0, position - start)
    let remaining = end - position
    func unit(_ value: Double) -> Double { min(1, max(0, value)) }
    func smooth(_ value: Double) -> Double {
      let t = unit(value)
      return t * t * (3 - 2 * t)
    }
    let delay = min(1.65, duration * 0.115)
    let tail = min(1.4, duration * 0.1)
    let slot = max(0.001, (duration - delay - tail) / 3)
    let dots = (0..<3).map { index in
      0.1 + 0.9 * unit((elapsed - delay - Double(index) * slot) / (slot * 0.83))
    }
    let breathing = 1.0402 + 0.1202 * sin(elapsed * 2 * .pi / 4.095 - 2)
    let swell = smooth((1.35 - remaining) / 0.65)
    let expanded = breathing + (1.16 - breathing) * swell
    let departure = smooth((0.35 - remaining) / 0.3)
    let scale = reduceMotion ? 1 : expanded + (0.76 - expanded) * departure

    let opacity = position < start ? 0 : unit((remaining - 0.1) / 0.17)
    return Self(scale: scale, opacity: opacity, dotOpacities: dots)
  }
}
