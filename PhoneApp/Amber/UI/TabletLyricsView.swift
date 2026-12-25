import SwiftUI
import UIKit
#if DEBUG
  import OSLog
#endif

struct TabletLyricsView: View {
  private enum ScrollTarget: Hashable { case top }
  private static let eagerRowLimit = 120

  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.lyricRenderingEnabled) private var renderingEnabled

  let visible: Bool
  let landscape: Bool
  let controlsOpen: Bool
  let revealControls: () -> Void
  let hideControls: () -> Void

  @State private var sampler = LyricPresentationSampler(forTablet: true)
  @State private var current: LyricPresentationSnapshot?
  @State private var revealsRows = false
  @State private var liftsOnEntry = false
  @State private var lastPresentedDocument: UUID?
  @State private var shareRequest: LyricsShareRequest?
  @State private var scrollReader: ScrollViewProxy?
  @State private var requestedFocus: UUID?
  @State private var scrollPhase = ScrollPhase.idle
  @State private var needsSeekAlignment = false
  @State private var holdsPausedSeekFocus = false
  @State private var browsing = false
  @State private var resumeAt: ContinuousClock.Instant?
  @State private var returningFromBrowse = false
  @State private var returnJumpTarget: UUID?
  @State private var obscuresReturnJump = false
  @State private var dragStartY: CGFloat?
  @State private var visibleLyricIDs: [UUID] = []
  @State private var firstRowSize: TabletLyricFirstRowSize?
  @State private var frameContinuity = TabletLyricFrameContinuity()
  @State private var rowGeometry = TabletLyricRowGeometry()
  @State private var translation = LyricsTranslationStore()
  @State private var textCache = TabletLyricTextCache()
  #if DEBUG
    @State private var scrollAudit = TabletLyricScrollAudit()
  #endif

  private var motion: Bool { !reduceMotion && !app.settings.reduceAnimation }
  private var isReading: Bool { visible && renderingEnabled }
  private var hasCurrentDocument: Bool { app.lyricsBelong(to: player.current) }
  private var lines: [LyricLine] { hasCurrentDocument ? app.playerLyrics : [] }
  private var playbackTime: Double {
    let sample = player.renderedPlaybackPosition(at: .now)
    return player.isPlaying ? frameContinuity.stablePosition(sample, revision: player.presentationRevision) : sample
  }
  private var synced: Bool {
    app.settings.syncedLyrics && lines.contains {
      $0.time > 0 || !$0.words.isEmpty || $0.background?.words.isEmpty == false
    }
  }
  private func readingAnchor(for line: LyricLine?) -> UnitPoint {
    guard landscape else { return UnitPoint(x: 0.5, y: 0.28) }
    if line?.isGap == true { return UnitPoint(x: 0.5, y: 0.32) }
    guard let line, line.isPhraseTimed, let measured = rowGeometry.frames[line.id],
      abs(measured.viewportWidth - rowGeometry.viewportSize.width) < 1 else {
      return UnitPoint(x: 0.5, y: 0.287)
    }
    return UnitPoint(x: 0.5, y: LyricTiming.tabletPhraseAnchor(
      height: measured.frame.height, viewport: rowGeometry.viewportSize.height))
  }
  private var userNavigating: Bool {
    scrollPhase == .tracking || scrollPhase == .interacting || scrollPhase == .decelerating
  }
  private var usesLazyRows: Bool { lines.count > Self.eagerRowLimit }

  var body: some View {
    GeometryReader { geometry in
      Group {
        if lines.isEmpty && (app.lyricsLoading || (player.current != nil && !hasCurrentDocument)) {
          LyricsLoadingView()
        } else if lines.isEmpty {
          Text("No lyrics for this track")
            .font(.amber(size: 16, weight: .medium))
            .foregroundStyle(.white.opacity(0.65))
        } else {
          let expansion = landscape ? min(1, max(0, (geometry.size.width - 440) / 120)) : 0
          lyrics(height: geometry.size.height, width: geometry.size.width + 46 * expansion)
            .padding(.leading, -30 * expansion)
            .padding(.trailing, -16 * expansion)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .opacity(visible || !lines.isEmpty ? 1 : 0)
      .translatesLyrics(lines, into: translation)
      .sheet(item: $shareRequest) { request in
        if let song = player.current {
          LyricsShareSheet(song: song, lines: lines, initialSelection: request.selected)
        }
      }
      .animation(motion ? .easeOut(duration: visible ? 0.28 : 0.16) : nil, value: visible)
      .clipped()
      .task(id: geometry.size) {
        guard isReading, revealsRows, !browsing, !userNavigating else { return }
        cancelRecentering()
        alignWithPlayback()
      }
    }
    .lyricFrameClock(playing: isReading && synced && (player.isPlaying || rowGeometry.hasActiveTransition)) {
      frame, timestamp, interval in
      let accepted = frameContinuity.publish(frame)
      rowGeometry.advanceRecentering(frameTime: timestamp, frameInterval: interval)
      return accepted
    }
    .task(id: visible) {
      guard visible else {
        resetBrowsing(clearingRows: false)
        revealsRows = false
        return
      }
      let target = snapshot(at: playbackTime)
      liftsOnEntry = player.isPlaying && target.focus != nil &&
        (lastPresentedDocument != target.documentID || current?.focus != target.focus)
      resetBrowsing()
      current = target
      scrollToFocus(animated: false, forceAlignment: true)
      await Task.yield()
      guard !Task.isCancelled else { return }
      lastPresentedDocument = target.documentID
      revealsRows = true
    }
    .task(id: player.isPlaying && isReading && scenePhase == .active ? resumeAt : nil) {
      guard let resumeAt, player.isPlaying, isReading else { return }
      do { try await ContinuousClock().sleep(until: resumeAt) } catch { return }
      guard !Task.isCancelled, scrollPhase == .idle else { return }
      browsing = false
      self.resumeAt = nil
      current = snapshot(at: playbackTime)
      scrollToFocus(animated: true, returningFromBrowse: true)
    }
    .task(id: returnJumpTarget) {
      guard let returnJumpTarget else { return }
      await fadeToReadingPosition(from: returnJumpTarget)
    }
    .onChange(of: isReading) { _, reading in
      if !reading {
        cancelRecentering(clearingRows: false)
      } else if revealsRows, !browsing, !userNavigating {
        let previous = current
        current = snapshot(at: playbackTime)
        scrollToFocus(animated: player.isPlaying, forceAlignment: true,
          previousPresentation: previous?.documentID == current?.documentID ? previous : nil)
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active {
        cancelRecentering()
      } else if isReading, !browsing, !userNavigating {
        alignWithPlayback()
      }
    }
    .onChange(of: motion) { _, allowsMotion in
      if !allowsMotion, returningFromBrowse || rowGeometry.isFollowingLyrics {
        cancelRecentering()
        alignWithPlayback()
      }
    }
    .onChange(of: synced) { _, isSynced in
      resetBrowsing()
      if isSynced, isReading {
        alignWithPlayback()
      } else {
        current = nil
        requestedFocus = nil
        scrollToBeginning()
      }
    }
    .onChange(of: player.seekRevision) { _, _ in
      holdsPausedSeekFocus = !player.isPlaying
      guard isReading else { return }
      if userNavigating {
        needsSeekAlignment = true
        return
      }
      resetBrowsing()
      alignWithPlayback(at: player.position)
    }
    .onChange(of: player.isPlaying) { _, playing in
      if playing { holdsPausedSeekFocus = false }
    }
    .onChange(of: lines.first?.id) { _, _ in
      resetBrowsing()
      current = nil
      requestedFocus = nil
      let documentRows = Set(lines.map(\.id))
      rowGeometry.frames = rowGeometry.frames.filter { documentRows.contains($0.key) }
      rowGeometry.rowMotion.clearDocument()
      textCache.rows = textCache.rows.filter { documentRows.contains($0.key) }
      if isReading {
        alignWithPlayback()
        if revealsRows { lastPresentedDocument = lines.first?.id }
      }
    }
    .onDisappear { rowGeometry.stopRecentering() }
  }

  private func lyrics(height: CGFloat, width: CGFloat) -> some View {
    ScrollViewReader { proxy in
      lyricsScroll(height: height, width: width)
        .onAppear {
          scrollReader = proxy
          if isReading, !browsing, !userNavigating { alignWithPlayback() }
        }
        .onDisappear { scrollReader = nil }
    }
  }

  private func lyricsScroll(height: CGFloat, width: CGFloat) -> some View {
    let lines = self.lines
    let isSynced = synced
    let timedLines = isSynced ? lines : []
    let fontSize = min(landscape ? 48 : 44, max(30, width * 0.085))
    let rowSpacing: CGFloat = isSynced ? (landscape ? max(18, fontSize * 0.59) : 18) : 12
    let firstRowHeight = if let firstRowSize, firstRowSize.id == lines.first?.id, abs(firstRowSize.width - width) < 1 {
      firstRowSize.height
    } else {
      lines.first?.isGap == true ? TabletInstrumentalCue.height : fontSize + 14
    }
    let topInset = isSynced ? max(0, (height - firstRowHeight) * readingAnchor(for: lines.first).y) : height * 0.16
    let matchingSnapshot = current?.documentID == lines.first?.id ? current : nil
    let active = Set(matchingSnapshot?.activeRows ?? [])
    let focus = matchingSnapshot?.focus
    let phraseHandoff = focus.map { lines.indices.contains($0) && lines[$0].isPhraseTimed } ?? false
    let layout = RowLayout(fontSize: fontSize, viewportWidth: width,
      synced: isSynced, focus: focus, phraseHandoff: phraseHandoff, motion: motion,
      allowsBlur: !app.settings.reduceBlur && (app.settings.lyricsBlur ?? true),
      measure: motion && (browsing || (isReading && isSynced)))
    let rows = ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
      lyricRow(line, index: index, active: active.contains(index), layout: layout,
        nextCue: lines.indices.contains(index + 1) ? lines[index + 1].time : nil)
    }
    let panel = ScrollView {
      VStack(spacing: 0) {
        Color.clear.frame(height: 0)
          .accessibilityHidden(true)
          .id(ScrollTarget.top)
        Group {
          if lines.count <= Self.eagerRowLimit {
            VStack(alignment: .leading, spacing: rowSpacing) { rows }
              .scrollTargetLayout()
          } else {
            LazyVStack(alignment: .leading, spacing: rowSpacing) { rows }
              .scrollTargetLayout()
          }
        }
        .padding(.horizontal, width < 400 ? 20 : 32)
        .padding(.top, topInset)
        .padding(.bottom, height * 0.76)
      }
      .coordinateSpace(name: "tabletLyricsContent")
      .background(alignment: .topLeading) {
        TabletLyricScrollConnection(geometry: rowGeometry)
          .frame(width: 0, height: 0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      #if DEBUG
        .background(alignment: .topLeading) {
          if scrollAudit.enabled {
            TabletLyricDisplayProbe(audit: scrollAudit)
              .frame(width: 0, height: 0)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
        }
      #endif
    }
    .onScrollGeometryChange(for: CGSize.self, of: { $0.containerSize }) { _, size in
      rowGeometry.viewportSize = size
    }
    .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.2) { identifiers in
      #if DEBUG
        if scrollAudit.enabled { visibleLyricIDs = identifiers; return }
      #endif
      if usesLazyRows || browsing || returningFromBrowse { visibleLyricIDs = identifiers }
    }
    .scrollIndicators(.hidden)
    .accessibilityIdentifier("lyricsViewport")
    .accessibilityHidden(!visible || !revealsRows)
    .allowsHitTesting(revealsRows)
    .opacity(obscuresReturnJump ? 0 : 1)
    .mask {
      VStack(spacing: 0) {
        LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom).frame(height: 32)
        Color.white
        LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .bottom).frame(height: 54)
      }
    }
    .onScrollPhaseChange { previous, phase, context in
      scrollPhase = phase
      if phase == .tracking {
        if returningFromBrowse || rowGeometry.isFollowingLyrics {
          withAnimation(.easeOut(duration: 0.15)) { cancelRecentering() }
          requestedFocus = nil
        }
      } else if phase == .interacting {
        #if DEBUG
          scrollAudit.end(reason: "gesture")
        #endif
        browsing = true
        cancelRecentering()
        resumeAt = nil
        dragStartY = context.geometry.contentOffset.y
      } else if phase == .idle {
        if needsSeekAlignment {
          resetBrowsing()
          if isReading { alignWithPlayback() }
          return
        }
        if let dragStartY {
          let travel = context.geometry.contentOffset.y - dragStartY
          if travel > 20 { hideControls() }
          if travel < -20 { revealControls() }
        }
        dragStartY = nil
        if browsing {
          resumeAt = .now.advanced(by: .seconds(4))
        } else if isReading, !returningFromBrowse, requestedFocus != focusedID {
          scrollToFocus(animated: true, returningFromBrowse: previous == .tracking)
        }
      }
    }
    .onTapGesture {
      if !controlsOpen { revealControls() }
    }
    .overlay(alignment: .topLeading) {
      LyricsTimeline(paused: !player.isPlaying || !isReading) { frame in
        let sample = presented(sampler.sample(lines: timedLines, position: app.settings.tabletLyricsPosition(frame.position)))
        Color.clear
          .onChange(of: sample, initial: true) { _, next in
            guard isReading else { return }
            let previous = current
            current = next
            let sameDocument = previous?.documentID == next.documentID
            if !browsing, !userNavigating, !returningFromBrowse,
              !sameDocument || previous?.focus != next.focus || requestedFocus == nil {
              scrollToFocus(animated: player.isPlaying && revealsRows && sameDocument && previous?.focus != nil,
                previousPresentation: sameDocument ? previous : nil)
            }
          }
      }
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
      .allowsHitTesting(false)
    }
    #if DEBUG
      let cueVisible = focusedID.map { visibleLyricIDs.contains($0) } ?? false
      let cueState = cueVisible ? "Current cue visible" : "Current cue outside viewport"
      return panel
        .accessibilityValue(Text(verbatim: scrollAudit.enabled ? cueState : ""))
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, offset in
          scrollAudit.sample(offset: offset)
        }
    #else
      return panel
    #endif
  }

  private struct RowLayout {
    let fontSize: CGFloat
    let viewportWidth: CGFloat
    let synced: Bool
    let focus: Int?
    let phraseHandoff: Bool
    let motion: Bool
    let allowsBlur: Bool
    let measure: Bool
  }

  @ViewBuilder private func lyricRow(_ line: LyricLine, index: Int, active: Bool,
    layout: RowLayout, nextCue: Double?) -> some View {
    let rowsFromFocus = index - (layout.focus ?? 0)
    let retiring = rowsFromFocus < 0
    let phraseHandoff = layout.phraseHandoff
    let motion = layout.motion
    let rowsBelowFocus = min(3, max(0, rowsFromFocus))
    let entryDelay = revealsRows ? Double(rowsBelowFocus) * 0.036 : 0
    let lift = liftsOnEntry ? CGFloat((landscape ? 28 : 18) + rowsBelowFocus * 2) : 0
    let revealOffset = revealsRows ? 0 : (visible ? lift : (landscape ? 0 : 14))
    let target = readingAppearance(for: line, rowsFromFocus: rowsFromFocus, active: active,
      browsing: browsing, synced: layout.synced, allowsBlur: layout.allowsBlur)
    let focusDuration = phraseHandoff ? (retiring ? 0.12 : 0.14) : (retiring ? 0.17 : 0.14)
    let focusAnimation: Animation = phraseHandoff
      ? .easeOut(duration: focusDuration) : .easeInOut(duration: focusDuration)
    let blurAnimation = Animation.timingCurve(0.22, 0.10, 0.30, 1, duration: focusDuration)
      .delay(!phraseHandoff && retiring && !browsing ? 0.05 : 0)
    let text = textCache.content(for: line, synced: layout.synced, width: layout.viewportWidth, size: layout.fontSize)
    let leadReleasesDuringBacking = if let leadEnd = text.primary.end, let backingEnd = text.background?.end {
      leadEnd < backingEnd
    } else {
      false
    }
    let content = TabletLyricLineAppearance(row: rowGeometry.rowMotion.row(at: index), target: target) {
      appearance, blendsAppearance in
      VStack(alignment: line.alignedEnd ? .trailing : .leading, spacing: 8) {
        if line.isGap {
          if layout.synced {
            TabletInstrumentalCue(start: line.time, end: nextCue ?? line.end,
              active: active, motion: motion)
          }
        } else {
          TabletLyricVocal(source: text.primary, compactSpacing: text.compactSpacing, size: layout.fontSize,
            emphasized: active, fadesAtEnd: retiring || leadReleasesDuringBacking,
            carriesHalo: rowsFromFocus == -1 && blendsAppearance,
            idleOpacity: appearance.opacity, vocalEmphasis: appearance.vocalEmphasis,
            haloEmphasis: appearance.haloEmphasis)
          if let background = text.background {
            TabletLyricVocal(source: background, compactSpacing: false, size: layout.fontSize * 0.55,
              emphasized: active, fadesAtEnd: retiring, carriesHalo: false, idleOpacity: browsing ? 0.58 : 0.42,
              vocalEmphasis: appearance.vocalEmphasis, haloEmphasis: appearance.haloEmphasis)
              .opacity(browsing || !layout.synced ? 0.83 : appearance.vocalEmphasis * 0.83)
              .accessibilityHidden(!active && !browsing && layout.synced)
          }
        }
      }
      .modifier(LyricTranslationLine(text: translation.lines[line.id], trailing: line.alignedEnd, size: 22))
      .padding(.vertical, line.isGap ? 0 : 7)
      .multilineTextAlignment(line.alignedEnd ? .trailing : .leading)
      .contentShape(Rectangle())
      .animation(motion && !blendsAppearance ? focusAnimation : nil, value: target.vocalEmphasis)
      .animation(motion && !blendsAppearance ? focusAnimation : nil, value: target.opacity)
      .animation(motion && !blendsAppearance ? blurAnimation : nil) { content in
        content.blur(radius: layout.allowsBlur && !line.isGap ? appearance.blurRadius : 0)
      }
    }

    TabletLyricMovingRow(row: rowGeometry.rowMotion.row(at: index)) {
      Group {
        if layout.synced && !line.isGap {
          Button {
            resetBrowsing()
            player.seek(app.settings.tabletLyricsSeekTarget(line.time))
            hideControls()
          } label: { content }
          .buttonStyle(TabletLyricSeekButtonStyle(alignedEnd: line.alignedEnd, motion: motion))
          .contextMenu {
            Button { shareRequest = LyricsShareRequest(selected: index) } label: {
              Label("Share Lyrics", systemImage: "quote.bubble")
            }
          }
        } else {
          content.accessibilityElement(children: .ignore)
        }
      }
      #if DEBUG
        .background(alignment: .topLeading) {
          if scrollAudit.enabled, let focus = layout.focus, abs(index - focus) <= 2 {
            TabletLyricRowProbe(index: index, audit: scrollAudit)
              .frame(width: 0, height: 0)
              .allowsHitTesting(false)
              .accessibilityHidden(true)
          }
        }
      #endif
    }
    .accessibilityLabel(line.isGap ? Text("Instrumental") : Text(verbatim: line.text))
    .accessibilityValue(active ? Text("Current lyric") : Text(verbatim: ""))
    .accessibilityIdentifier("lyricRow-\(index)")
    .offset(y: motion ? revealOffset : 0)
    .animation(motion ? .easeOut(duration: revealsRows ? 0.21 : 0.16)
      .delay(revealsRows ? 0.16 + entryDelay : 0) : nil, value: revealsRows)
    .opacity(revealsRows ? 1 : 0)
    .animation(motion ? .easeInOut(duration: revealsRows ? 0.18 : 0.13)
      .delay(revealsRows ? 0.18 + entryDelay : 0) : nil, value: revealsRows)
    .frame(maxWidth: .infinity, alignment: line.alignedEnd ? .trailing : .leading)
    .onGeometryChange(for: TabletLyricMeasuredRow?.self, of: {
      layout.measure || index == 0 ? .init(index: index, frame: $0.frame(in: .named("tabletLyricsContent")),
        viewportWidth: layout.viewportWidth) : nil
    }) { measurement in
      guard let measurement else { return }
      if layout.measure { rowGeometry.frames[line.id] = measurement }
      if index == 0, measurement.frame.height > 0 {
        let measuredSize = TabletLyricFirstRowSize(id: line.id, width: measurement.viewportWidth,
          height: measurement.frame.height)
        if firstRowSize != measuredSize { firstRowSize = measuredSize }
      }
    }
  }

  private func snapshot(at time: Double) -> LyricPresentationSnapshot {
    presented(sampler.sample(lines: synced ? lines : [], position: app.settings.tabletLyricsPosition(time)))
  }

  private func presented(_ sample: LyricPresentationSnapshot) -> LyricPresentationSnapshot {
    holdsPausedSeekFocus && !player.isPlaying ? sample.holdingCurrentCue() : sample
  }

  private var focusedID: UUID? {
    guard let index = current?.focus, lines.indices.contains(index) else { return nil }
    return lines[index].id
  }

  private func alignWithPlayback(at position: Double? = nil) {
    current = snapshot(at: position ?? playbackTime)
    scrollToFocus(animated: false, forceAlignment: true)
  }

  private func scrollToBeginning() {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) { scrollReader?.scrollTo(ScrollTarget.top, anchor: .top) }
  }

  private func readingAppearance(at row: Int, for presentation: LyricPresentationSnapshot?)
    -> TabletLyricRowAppearance? {
    guard let presentation, let focus = presentation.focus, lines.indices.contains(row), !lines[row].isGap
    else { return nil }
    return readingAppearance(for: lines[row], rowsFromFocus: row - focus,
      active: presentation.activeRows.contains(row), browsing: false, synced: true,
      allowsBlur: !app.settings.reduceBlur && (app.settings.lyricsBlur ?? true))
  }

  private func readingAppearance(for line: LyricLine, rowsFromFocus: Int, active: Bool,
    browsing: Bool, synced: Bool, allowsBlur: Bool) -> TabletLyricRowAppearance {
    let leaving = synced && !browsing && rowsFromFocus < 0 && !line.isPhraseTimed && !line.isGap
    let illuminated = active && !leaving
    let depth = TabletLyricDepth(rowsFromFocus: rowsFromFocus, active: illuminated,
      browsing: browsing, synced: synced, allowsBlur: allowsBlur, phraseTimed: line.isPhraseTimed)
    return TabletLyricRowAppearance(depth: depth, active: illuminated)
  }

  private func scrollToFocus(animated: Bool, returningFromBrowse: Bool = false, forceAlignment: Bool = false,
    previousPresentation: LyricPresentationSnapshot? = nil) {
    guard synced else { return }
    guard let focusedID, let index = current?.focus else {
      guard requestedFocus != nil || forceAlignment else { return }
      requestedFocus = nil
      rowGeometry.stopRecentering()
      #if DEBUG
        scrollAudit.end(reason: "beforeFirstCue")
      #endif
      scrollToBeginning()
      return
    }
    let followLyrics = animated && motion && !returningFromBrowse
    if followLyrics, usesLazyRows, scrollPhase == .animating, !forceAlignment,
      let requestedIndex = lines.firstIndex(where: { $0.id == requestedFocus }),
      abs(index - requestedIndex) < 3 { return }
    requestedFocus = focusedID
    let anchor = readingAnchor(for: lines[index])
    let now = app.settings.tabletLyricsPosition(playbackTime)
    let travel = rowGeometry.travel(to: focusedID, anchor: anchor.y)
    let fraction = travel.map { $0 / rowGeometry.viewportSize.height }
    let cueDuration = LyricTiming.tabletFollowDuration(
      lines, index: index, position: now, playbackRate: Double(player.effectivePlaybackRate),
      travelFraction: fraction)
    let distant = returningFromBrowse && !visibleLyricIDs.contains(focusedID)
    let targetIsNearby = visibleLyricIDs.contains(focusedID) && (travel ?? .infinity) <= rowGeometry.viewportSize.height * 0.8
    let usesMeasuredHandoff = followLyrics && (!usesLazyRows || (targetIsNearby && cueDuration >= 0.36))
    let duration = if distant { 0.68 }
      else if usesMeasuredHandoff {
        TabletLyricHandoff.renderDuration(cueDuration, travel: travel, phraseTimed: lines[index].isPhraseTimed,
          vocalGap: index > 0 ? lines[index].time - lines[index - 1].end : 0)
      }
      else if followLyrics { max(0.1, cueDuration) }
      else { cueDuration }
    #if DEBUG
      scrollAudit.begin(index: index, duration: animated && motion ? duration : nil)
    #endif
    if distant, animated, motion {
      self.returningFromBrowse = true
      if usesLazyRows ||
        !rowGeometry.recenter(row: focusedID, anchor: anchor.y, duration: duration, completion: finishRecentering) {
        #if DEBUG
          scrollAudit.end(reason: "fadeReturn")
        #endif
        returnJumpTarget = focusedID
      }
      return
    }
    let phraseTimed = lines[index].isPhraseTimed
    let appearance: (Int) -> TabletLyricRowMotionState.AppearanceChange? = { row in
      guard let before = readingAppearance(at: row, for: previousPresentation),
        let after = readingAppearance(at: row, for: current) else { return nil }
      return (before, after)
    }
    if usesMeasuredHandoff, scrollPhase != .animating || rowGeometry.isWritingScrollOffset,
      rowGeometry.recenter(row: focusedID, anchor: anchor.y, duration: duration,
        focusIndex: index, phraseTimed: phraseTimed, appearance: appearance) {
      #if DEBUG
        scrollAudit.recordFollowDriver(index: index, direct: true, rows: rowGeometry.rowMotion.movingCount)
      #endif
      return
    }
    if followLyrics, previousPresentation?.focus != nil {
      rowGeometry.animateAppearance(focus: index, duration: duration, phraseTimed: phraseTimed, appearance: appearance)
      #if DEBUG
        scrollAudit.recordFollowDriver(index: index, direct: false, rows: rowGeometry.rowMotion.movingCount)
      #endif
    } else {
      rowGeometry.stopRecentering()
    }
    let animation: Animation? = if followLyrics {
      .timingCurve(0.30, 0.13, 0.29, 1, duration: duration)
    } else {
      animated && motion ? .smooth(duration: duration) : nil
    }
    withAnimation(animation) {
      scrollReader?.scrollTo(focusedID, anchor: anchor)
    }
  }

  private func resetBrowsing(clearingRows: Bool = true) {
    cancelRecentering(clearingRows: clearingRows)
    needsSeekAlignment = false
    browsing = false
    resumeAt = nil
    dragStartY = nil
  }

  private func cancelRecentering(clearingRows: Bool = true) {
    rowGeometry.stopRecentering(clearingRows: clearingRows)
    returningFromBrowse = false
    returnJumpTarget = nil
    obscuresReturnJump = false
  }

  private func finishRecentering() {
    returningFromBrowse = false
    if isReading, !browsing, !userNavigating, requestedFocus != focusedID {
      scrollToFocus(animated: true)
    }
  }

  private func fadeToReadingPosition(from originalFocus: UUID) async {
    await withCheckedContinuation { completion in
      withAnimation(.easeOut(duration: 0.14), completionCriteria: .logicallyComplete) {
        obscuresReturnJump = true
      } completion: {
        completion.resume()
      }
    }
    guard !Task.isCancelled else { return }
    let target = focusedID ?? originalFocus
    requestedFocus = target
    #if DEBUG
      scrollAudit.recordOccludedReturn()
    #endif
    var transaction = Transaction()
    transaction.disablesAnimations = true
    let anchor = readingAnchor(for: lines.first { $0.id == target })
    withTransaction(transaction) { scrollReader?.scrollTo(target, anchor: anchor) }
    let deadline = ContinuousClock.now.advanced(by: .milliseconds(220))
    while !visibleLyricIDs.contains(target), ContinuousClock.now < deadline {
      do { try await Task.sleep(for: .milliseconds(20)) } catch { return }
    }
    guard !Task.isCancelled else { return }
    withAnimation(.easeOut(duration: 0.22)) { obscuresReturnJump = false }
    returnJumpTarget = nil
    finishRecentering()
  }
}

@MainActor private final class TabletLyricRowMotionState {
  typealias AppearanceChange = (before: TabletLyricRowAppearance, after: TabletLyricRowAppearance)

  @Observable final class Row {
    var displacement: CGFloat = 0
    var appearanceBlend: TabletLyricAppearanceBlend?
  }

  private var rows: [Int: Row] = [:]
  private var movingRows: Set<Int> = []
  private(set) var offsets = TabletLyricRowOffsets(segments: [])
  #if DEBUG
    var movingCount: Int { movingRows.count }
    private let auditsMotion = ProcessInfo.processInfo.arguments.contains("--ui-test-audit-tablet-scroll")
    private var peakRowDisplacement: CGFloat = 0
  #endif

  func row(at index: Int) -> Row {
    if let row = rows[index] { return row }
    let row = Row()
    if movingRows.contains(index) { row.displacement = offsets.offset(at: index) }
    rows[index] = row
    return row
  }

  func prepare(_ indices: Set<Int>, appearance: (Int) -> AppearanceChange?) {
    #if DEBUG
      reportDisplacement()
    #endif
    for index in movingRows.subtracting(indices) {
      guard let row = rows[index] else { continue }
      if row.displacement != 0 { row.displacement = 0 }
      row.appearanceBlend = nil
    }
    movingRows = indices
    for index in movingRows {
      guard let row = rows[index] else { continue }
      row.appearanceBlend = appearance(index).flatMap { change in
        let origin = row.appearanceBlend?.appearance(toward: change.before) ?? change.before
        return origin == change.after ? nil : .init(origin: origin)
      }
    }
  }

  func apply(_ offsets: TabletLyricRowOffsets,
    appearanceProgress: (Int) -> TabletLyricAppearanceProgress = { _ in .complete }) {
    self.offsets = offsets
    for index in movingRows {
      guard let row = rows[index] else { continue }
      let displacement = offsets.offset(at: index)
      if row.displacement != displacement { row.displacement = displacement }
      #if DEBUG
        if auditsMotion { peakRowDisplacement = max(peakRowDisplacement, abs(displacement)) }
      #endif
      if var blend = row.appearanceBlend, blend.progress != .complete {
        let progress = appearanceProgress(index)
        if blend.progress != progress {
          blend.progress = progress
          row.appearanceBlend = blend
        }
      }
    }
  }

  func clear() {
    #if DEBUG
      reportDisplacement()
    #endif
    if !offsets.segments.isEmpty { apply(.init(segments: [])) }
    for index in movingRows { rows[index]?.appearanceBlend = nil }
    movingRows.removeAll(keepingCapacity: true)
  }

  func clearDocument() {
    clear()
    rows.removeAll(keepingCapacity: true)
  }

  #if DEBUG
    private func reportDisplacement() {
      guard auditsMotion, peakRowDisplacement > 0 else { return }
      Logger(subsystem: "app.amber.Amber", category: "TabletLyricMotion").notice(
        "lyricRowDisplacement peak=\(self.peakRowDisplacement, privacy: .public)")
      peakRowDisplacement = 0
    }
  #endif
}

private struct TabletLyricLineAppearance<Content: View>: View {
  let row: TabletLyricRowMotionState.Row
  let target: TabletLyricRowAppearance
  @ViewBuilder let content: (TabletLyricRowAppearance, Bool) -> Content

  var body: some View {
    let blend = row.appearanceBlend
    content(blend?.appearance(toward: target) ?? target, blend != nil)
  }
}

private struct TabletLyricMovingRow<Content: View>: View {
  @Bindable var row: TabletLyricRowMotionState.Row
  @ViewBuilder let content: () -> Content

  var body: some View {
    content().offset(y: row.displacement)
      .animation(nil, value: row.displacement)
  }
}

private struct TabletLyricMeasuredRow: Equatable {
  let index: Int
  let frame: CGRect
  let viewportWidth: CGFloat
}

private struct TabletLyricFirstRowSize: Equatable {
  let id: UUID
  let width: CGFloat
  let height: CGFloat
}

@MainActor @Observable private final class TabletLyricRowGeometry {
  private struct Recenter {
    let from: CGFloat
    let to: CGFloat?
    let duration: CFTimeInterval
    let handoff: TabletLyricHandoff?
    var elapsed: CFTimeInterval = 0
    var lastFrame: CFTimeInterval?

    var velocity: CGFloat {
      handoff?.velocity(at: elapsed) ?? 0
    }
  }

  @ObservationIgnored var frames: [UUID: TabletLyricMeasuredRow] = [:]
  @ObservationIgnored var viewportSize: CGSize = .zero
  @ObservationIgnored weak var scrollView: UIScrollView?
  let rowMotion = TabletLyricRowMotionState()
  @ObservationIgnored private var motion: Recenter?
  @ObservationIgnored private var completion: (() -> Void)?
  private(set) var hasActiveTransition = false
  var isFollowingLyrics: Bool { motion?.handoff != nil }
  var isWritingScrollOffset: Bool { motion?.to != nil }

  func travel(to row: UUID, anchor: CGFloat) -> Double? {
    guard let scrollView, let offset = targetOffset(for: row, anchor: anchor, in: scrollView) else { return nil }
    return abs(offset - scrollView.contentOffset.y)
  }

  private func targetOffset(for row: UUID, anchor: CGFloat, in scrollView: UIScrollView) -> CGFloat? {
    guard let measurement = frames[row], viewportSize.height > 0,
      abs(measurement.viewportWidth - viewportSize.width) < 1 else { return nil }
    let frame = measurement.frame
    let inset = scrollView.adjustedContentInset
    let destination = frame.minY - (viewportSize.height - frame.height) * anchor - inset.top
    let maximum = max(-inset.top, scrollView.contentSize.height - scrollView.bounds.height + inset.bottom)
    return min(maximum, max(-inset.top, destination))
  }

  func recenter(row: UUID, anchor: CGFloat, duration: CFTimeInterval, focusIndex: Int? = nil,
    phraseTimed: Bool = false, appearance: (Int) -> TabletLyricRowMotionState.AppearanceChange? = { _ in nil },
    completion: (() -> Void)? = nil) -> Bool {
    guard let scrollView, let targetY = targetOffset(for: row, anchor: anchor, in: scrollView), scrollView.window != nil,
      !scrollView.isTracking, !scrollView.isDecelerating, duration > 0 else { return false }
    let travel = abs(targetY - scrollView.contentOffset.y)
    guard travel <= scrollView.bounds.height * 4 else { return false }
    if travel <= 1, focusIndex == nil {
      stopRecentering()
      completion?()
      return true
    }
    beginTransition(in: scrollView, to: targetY, duration: duration, focusIndex: focusIndex,
      phraseTimed: phraseTimed, appearance: appearance, completion: completion)
    return true
  }

  func animateAppearance(focus: Int, duration: Double, phraseTimed: Bool,
    appearance: (Int) -> TabletLyricRowMotionState.AppearanceChange?) {
    guard let scrollView, scrollView.window != nil, !scrollView.isTracking, !scrollView.isDecelerating else {
      stopRecentering()
      return
    }
    beginTransition(in: scrollView, to: nil, duration: duration, focusIndex: focus,
      phraseTimed: phraseTimed, appearance: appearance, completion: nil)
  }

  private func beginTransition(in scrollView: UIScrollView, to targetY: CGFloat?, duration: CFTimeInterval,
    focusIndex: Int?, phraseTimed: Bool, appearance: (Int) -> TabletLyricRowMotionState.AppearanceChange?,
    completion: (() -> Void)?) {
    let initialY = scrollView.contentOffset.y
    let destination = targetY ?? initialY
    let previousVelocity = motion?.velocity ?? 0
    let previousOffsets = rowMotion.offsets
    let handoff = focusIndex.map {
      TabletLyricHandoff(focus: $0, duration: duration, travel: destination - initialY, phraseTimed: phraseTimed,
        initialVelocity: previousVelocity, previousOffsets: previousOffsets)
    }
    if handoff != nil {
      let margin = viewportSize.height * 0.22
      let visibleTravel = (min(initialY, destination) - margin)...(max(initialY, destination) + viewportSize.height + margin)
      rowMotion.prepare(Set(frames.values.lazy.filter {
        abs($0.viewportWidth - self.viewportSize.width) < 1 &&
          $0.frame.maxY >= visibleTravel.lowerBound && $0.frame.minY <= visibleTravel.upperBound
      }.map(\.index)), appearance: appearance)
    } else {
      rowMotion.clear()
    }
    motion = Recenter(from: initialY, to: targetY, duration: duration, handoff: handoff)
    self.completion = completion
    if !hasActiveTransition { hasActiveTransition = true }
  }

  func stopRecentering(clearingRows: Bool = true) {
    motion = nil
    completion = nil
    if hasActiveTransition { hasActiveTransition = false }
    if clearingRows { rowMotion.clear() }
  }

  func advanceRecentering(frameTime: CFTimeInterval, frameInterval: CFTimeInterval) {
    guard var motion else { return }
    guard let scrollView, scrollView.window != nil, !scrollView.isTracking,
      !scrollView.isDragging, !scrollView.isDecelerating else {
      stopRecentering()
      return
    }
    let interval = min(1.0 / 30, max(1.0 / 120, frameInterval))
    let step = motion.lastFrame.map { max(0, frameTime - $0) } ?? interval
    motion.elapsed += motion.handoff != nil ? step : min(interval * 1.3, step)
    motion.lastFrame = frameTime
    self.motion = motion
    let progress = min(1, motion.elapsed / motion.duration)
    if let handoff = motion.handoff, progress < 1 {
      rowMotion.apply(handoff.offsets(at: motion.elapsed)) { index in
        handoff.appearanceProgress(at: motion.elapsed, row: index)
      }
    }
    if let destination = motion.to {
      let eased = motion.handoff?.progress(at: motion.elapsed) ?? progress * progress * (3 - 2 * progress)
      let offset = motion.from + (destination - motion.from) * eased
      if offset != scrollView.contentOffset.y {
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: offset), animated: false)
      }
    }
    if progress == 1 {
      let completed = completion
      stopRecentering()
      completed?()
    }
  }
}

private struct TabletLyricScrollConnection: UIViewRepresentable {
  let geometry: TabletLyricRowGeometry

  func makeUIView(context: Context) -> Connection {
    let view = Connection()
    view.geometry = geometry
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: Connection, context: Context) {
    view.geometry = geometry
    view.connect()
  }

  final class Connection: UIView {
    weak var geometry: TabletLyricRowGeometry?
    weak var attachedScrollView: UIScrollView?

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil, let attachedScrollView, geometry?.scrollView === attachedScrollView {
        geometry?.stopRecentering()
        geometry?.scrollView = nil
      }
      connect()
    }

    func connect() {
      guard window != nil else { return }
      var ancestor = superview
      while let view = ancestor, !(view is UIScrollView) {
        ancestor = view.superview
      }
      attachedScrollView = ancestor as? UIScrollView
      geometry?.scrollView = attachedScrollView
    }
  }
}

#if DEBUG
  private final class TabletLyricScrollAudit {
    let enabled = ProcessInfo.processInfo.arguments.contains("--ui-test-audit-tablet-scroll")
    private let logger = Logger(subsystem: "app.amber.Amber", category: "TabletLyricMotion")
    private var transition: (index: Int, start: CFTimeInterval, duration: Double)?
    private var previousOffset: CGFloat?
    private var previousTime: CFTimeInterval?
    private var sampleCount = 0
    private var largestStep: CGFloat = 0
    private var largestStepInterval: CFTimeInterval = 0
    private var displacement: CGFloat = 0
    private var displayedPrevious: CGFloat?
    private var displayedPreviousTime: CFTimeInterval?
    private var displayedSamples = 0
    private var displayedLargestStep: CGFloat = 0
    private var displayedLargestStepInterval: CFTimeInterval = 0
    let rows = NSMapTable<NSNumber, UIView>.strongToWeakObjects()
    private var lineSeparation: ClosedRange<CGFloat>?

    func begin(index: Int, duration: Double?) {
      guard enabled else { return }
      end(reason: "newTarget")
      guard let duration else { return }
      let start = CACurrentMediaTime()
      transition = (index, start, duration)
      previousTime = start
      sampleCount = 0
      largestStep = 0
      largestStepInterval = 0
      displacement = 0
      displayedSamples = 0
      displayedLargestStep = 0
      displayedLargestStepInterval = 0
      lineSeparation = separation(at: index).map { $0...$0 }
    }

    func sample(offset: CGFloat) {
      guard enabled else { return }
      let now = CACurrentMediaTime()
      defer {
        previousOffset = offset
        previousTime = now
      }
      guard let transition, let previousOffset, let previousTime else { return }
      if now - transition.start > transition.duration + 0.3 {
        end(reason: "expired")
        return
      }
      let step = abs(offset - previousOffset)
      guard step > 0.1 else { return }
      sampleCount += 1
      displacement += step
      if step > largestStep {
        largestStep = step
        largestStepInterval = now - previousTime
      }
    }

    func sampleDisplayed(offset: CGFloat, timestamp: CFTimeInterval) {
      defer {
        displayedPrevious = offset
        displayedPreviousTime = timestamp
      }
      guard let transition, let displayedPrevious, let displayedPreviousTime else { return }
      if let distance = separation(at: transition.index) {
        let range = lineSeparation ?? distance...distance
        lineSeparation = min(distance, range.lowerBound)...max(distance, range.upperBound)
      }
      let step = abs(offset - displayedPrevious)
      guard step > 0.1 else { return }
      displayedSamples += 1
      if step > displayedLargestStep {
        displayedLargestStep = step
        displayedLargestStepInterval = timestamp - displayedPreviousTime
      }
    }

    private func separation(at index: Int) -> CGFloat? {
      guard let current = rows.object(forKey: NSNumber(value: index))?.layer.presentation(),
        let next = rows.object(forKey: NSNumber(value: index + 1))?.layer.presentation(),
        current.superlayer != nil, next.superlayer != nil else { return nil }
      return next.convert(.zero, to: nil).y - current.convert(.zero, to: nil).y
    }

    func recordOccludedReturn() {
      guard enabled else { return }
      logger.notice("lyricScroll positioned during the return fade")
    }

    func recordFollowDriver(index: Int, direct: Bool, rows: Int) {
      guard enabled else { return }
      logger.notice("lyricFollow target=\(index, privacy: .public) direct=\(direct, privacy: .public) rows=\(rows, privacy: .public)")
    }

    func end(reason: String) {
      defer { transition = nil }
      guard let transition, sampleCount > 0 else { return }
      logger.notice("lyricScroll target=\(transition.index, privacy: .public) samples=\(self.sampleCount, privacy: .public) travel=\(self.displacement, privacy: .public) maxStep=\(self.largestStep, privacy: .public) maxStepMs=\(self.largestStepInterval * 1000, privacy: .public) durationMs=\(transition.duration * 1000, privacy: .public) displayedSamples=\(self.displayedSamples, privacy: .public) displayedLargestStep=\(self.displayedLargestStep, privacy: .public) displayedStepMs=\(self.displayedLargestStepInterval * 1000, privacy: .public) reason=\(reason, privacy: .public)")
      if let lineSeparation {
        logger.notice("lyricRowMotion target=\(transition.index, privacy: .public) minSeparation=\(lineSeparation.lowerBound, privacy: .public) maxSeparation=\(lineSeparation.upperBound, privacy: .public)")
      }
    }
  }

  private struct TabletLyricRowProbe: UIViewRepresentable {
    let index: Int
    let audit: TabletLyricScrollAudit

    func makeUIView(context: Context) -> UIView {
      let view = UIView()
      view.isUserInteractionEnabled = false
      return view
    }

    func updateUIView(_ view: UIView, context: Context) {
      audit.rows.setObject(view, forKey: NSNumber(value: index))
    }
  }

  private struct TabletLyricDisplayProbe: UIViewRepresentable {
    let audit: TabletLyricScrollAudit

    func makeUIView(context: Context) -> DisplayView {
      let view = DisplayView()
      view.audit = audit
      view.isUserInteractionEnabled = false
      return view
    }

    func updateUIView(_ view: DisplayView, context: Context) {
      view.audit = audit
    }

    static func dismantleUIView(_ view: DisplayView, coordinator: ()) {
      view.stop()
    }

    final class DisplayView: UIView {
      weak var audit: TabletLyricScrollAudit?
      private weak var contentScroll: UIScrollView?
      private var link: CADisplayLink?

      override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { stop(); return }
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(observeFrame(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
      }

      func stop() {
        link?.invalidate()
        link = nil
        contentScroll = nil
      }

      @objc private func observeFrame(_ link: CADisplayLink) {
        if contentScroll == nil {
          var ancestor = superview
          while let candidate = ancestor, !(candidate is UIScrollView) {
            ancestor = candidate.superview
          }
          contentScroll = ancestor as? UIScrollView
        }
        guard let contentScroll else { return }
        let displayed = contentScroll.layer.presentation()?.bounds.origin.y ?? contentScroll.contentOffset.y
        audit?.sampleDisplayed(offset: displayed, timestamp: link.timestamp)
      }
    }
  }
#endif

private struct TabletLyricCue: TextAttribute {
  let index: Int
}

@MainActor private final class TabletLyricTextCache {
  struct Row {
    let synced: Bool
    let width: CGFloat
    let size: CGFloat
    let compactSpacing: Bool
    let primary: TabletLyricText
    let background: TabletLyricText?
  }

  var rows: [UUID: Row] = [:]

  func content(for line: LyricLine, synced: Bool, width: CGFloat, size: CGFloat) -> Row {
    if let row = rows[line.id], row.synced == synced, row.width == width, row.size == size { return row }
    var compact = false
    if synced, line.isPhraseTimed, !line.isGap, size > 44, width > 64 {
      let font = UIFont.systemFont(ofSize: size, weight: .bold)
      let measured = (line.text as NSString).boundingRect(
        with: CGSize(width: width - 64, height: .greatestFiniteMagnitude),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: font, .kern: (size - 44) * 0.13], context: nil)
      compact = measured.height < font.lineHeight * 2.5
    }
    let row = Row(synced: synced, width: width, size: size, compactSpacing: compact,
      primary: .init(line.text, words: synced ? line.words : []),
      background: line.background.map { .init($0.presentationText, words: synced ? $0.presentationWords : []) })
    rows[line.id] = row
    return row
  }
}

private struct TabletLyricSeekButtonStyle: ButtonStyle {
  let alignedEnd: Bool
  let motion: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label.overlay(alignment: alignedEnd ? .trailing : .leading) {
      Capsule()
        .fill(.white)
        .frame(width: 3)
        .padding(.vertical, 9)
        .offset(x: alignedEnd ? 9 : -9)
        .animation(motion ? .easeOut(duration: 0.16) : nil) { marker in
          marker.opacity(configuration.isPressed ? 0.72 : 0)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

private struct TabletInstrumentalCue: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player

  let start: Double
  let end: Double
  let active: Bool
  let motion: Bool
  static let height: CGFloat = 42

  var body: some View {
    LyricsTimeline(paused: !active || !player.isPlaying) { frame in
      let position = app.settings.tabletLyricsPosition(frame.position)
      let progress = TabletInstrumentalProgress(start: start, end: end,
        position: position, motion: motion)
      ZStack {
        ForEach(0..<3) { dot in
          Circle()
            .fill(.white)
            .frame(width: 14.5, height: 14.5)
            .scaleEffect(progress.scale)
            .offset(x: Double(dot - 1) * progress.pitch)
            .opacity(progress.intensity(of: dot))
        }
      }
      .frame(width: 61, height: Self.height)
      .opacity(active ? progress.opacity : 0)
    }
    .frame(height: Self.height, alignment: .leading)
    .accessibilityHidden(!active)
  }
}

private struct TabletLyricVocal: View {
  @Environment(AppModel.self) private var app
  @Environment(PlayerModel.self) private var player
  @Environment(\.lyricFrameClock) private var clock
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.lyricRenderingEnabled) private var renderingEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let source: TabletLyricText
  let compactSpacing: Bool
  let size: CGFloat
  let emphasized: Bool
  let fadesAtEnd: Bool
  let carriesHalo: Bool
  let idleOpacity: Double
  let vocalEmphasis: Double
  let haloEmphasis: Double

  @ViewBuilder var body: some View {
    let motionAllowed = !app.settings.reduceAnimation && !reduceMotion
    let glowAllowed = source.hasSustainedCue && !app.settings.reduceBlur && motionAllowed
    let position = highlightPosition(includesHalo: carriesHalo && glowAllowed)
    let emphasis = if let position, let finalCue = source.end, fadesAtEnd {
      vocalEmphasis * LyricTiming.tabletVocalRelease(at: position, after: finalCue)
    } else {
      vocalEmphasis
    }
    let expandedPhrase = source.words.isEmpty && size > 44 && !compactSpacing
    let text = source.text
      .font(.amber(size: size, weight: .bold))
      .foregroundStyle(.white)
      .tracking(max(0, size - 44) * 0.13)
      .lineSpacing(compactSpacing ? 0 : size * (expandedPhrase ? 0.42 : 0.36))
      .fixedSize(horizontal: false, vertical: true)
    if source.words.isEmpty {
      text.opacity(idleOpacity + (1 - idleOpacity) * vocalEmphasis)
    } else {
      text.textRenderer(TabletLyricWordRenderer(words: source.words, position: position,
        feather: size * 0.51, idleOpacity: idleOpacity, emphasis: emphasis, haloEmphasis: haloEmphasis,
        glowRadius: glowAllowed ? min(5, size * 0.13) : 0,
        liftsSyllables: motionAllowed && source.hasLiftableCue, glowSpans: source.glowSpans))
    }
  }

  private func highlightPosition(includesHalo: Bool) -> Double? {
    guard !source.words.isEmpty, emphasized || vocalEmphasis > 0 || includesHalo else { return nil }
    if player.isPlaying, (!renderingEnabled || scenePhase != .active),
      clock?.matches(player) == true, let position = clock?.position {
      return app.settings.tabletLyricsPosition(position)
    }
    let frame = player.isPlaying && renderingEnabled && scenePhase == .active && clock?.matches(player) == true
      ? clock?.frame : nil
    return app.settings.tabletLyricsPosition(frame?.position ?? player.presentationPosition(at: .now))
  }
}

struct TabletLyricText {
  let text: Text
  let words: [LyricWord]
  let glowSpans: [TabletLyricGlowSpan?]
  let hasSustainedCue: Bool
  let hasLiftableCue: Bool
  let end: Double?

  init(_ text: String, words: [LyricWord]) {
    guard !words.isEmpty else {
      self.text = Text(verbatim: text)
      self.words = []
      glowSpans = []
      hasSustainedCue = false
      hasLiftableCue = false
      end = nil
      return
    }
    var result = Text(verbatim: "")
    var timings: [LyricWord] = []
    var glows: [TabletLyricGlowSpan?] = []
    var cursor = text.startIndex
    for word in words where !word.text.isEmpty {
      guard let match = text.range(of: word.text, options: [.caseInsensitive, .diacriticInsensitive],
        range: cursor..<text.endIndex) else { continue }
      if cursor < match.lowerBound {
        let prefix = Text(verbatim: String(text[cursor..<match.lowerBound]))
        result = Text("\(result)\(prefix)")
      }
      let displayedText = String(text[match])
      let segments = LyricTiming.tabletDisplaySegments(of: word, displayedText: displayedText)
      let glowSpan = TabletLyricGlowSpan(segments: segments)
      for segment in segments {
        let text = Text(verbatim: segments.count == 1 ? displayedText : segment.text)
          .customAttribute(TabletLyricCue(index: timings.count))
        timings.append(segment)
        glows.append(segment.end - segment.start > LyricTiming.tabletGlowMinimumDuration ? glowSpan : nil)
        result = Text("\(result)\(text)")
      }
      cursor = match.upperBound
    }
    let suffix = Text(verbatim: String(text[cursor...]))
    self.text = Text("\(result)\(suffix)")
    self.words = timings
    glowSpans = glows
    hasSustainedCue = glows.contains { $0 != nil }
    hasLiftableCue = timings.contains { $0.end - $0.start > LyricTiming.tabletLiftMinimumDuration }
    end = timings.lazy.map(\.end).filter(\.isFinite).max()
  }
}

extension Settings {
  func tabletLyricsPosition(_ playbackPosition: Double) -> Double {
    playbackPosition - Double(lyricsOffsetMs ?? 0) / 1000
  }

  func tabletLyricsSeekTarget(_ lineTime: Double) -> Double {
    let target = lyricsSeekTarget(lineTime)
    let audioTimeRoundingAllowance = 0.001
    return target > 0 ? target + audioTimeRoundingAllowance : target
  }
}

struct TabletLyricWordRenderer: TextRenderer {
  private struct Sweep {
    let edge: CGFloat
    let feather: CGFloat
  }

  private struct SweepMask {
    let bounds: CGRect
    let brightEnd: CGFloat
    let dimStart: CGFloat
    let start: CGPoint
    let end: CGPoint

    init(_ sweep: Sweep, for run: Text.Layout.Run) {
      let glyph = run.typographicBounds.rect
      let direction: CGFloat = run.layoutDirection == .rightToLeft ? -1 : 1
      let origin = direction < 0 ? glyph.maxX : glyph.minX
      let padding = sweep.feather + 2
      bounds = glyph.insetBy(dx: -padding, dy: -6)
      brightEnd = (sweep.edge - sweep.feather + padding) / bounds.width
      dimStart = (sweep.edge + padding) / bounds.width
      start = CGPoint(x: origin - direction * padding, y: glyph.midY)
      end = CGPoint(x: origin + direction * (glyph.width + padding), y: glyph.midY)
    }

    func clip(_ context: inout GraphicsContext, bright: Double, dim: Double) {
      context.clipToLayer { mask in
        let gradient = Gradient(stops: [
          .init(color: .white.opacity(bright), location: 0),
          .init(color: .white.opacity(bright), location: brightEnd),
          .init(color: .white.opacity(dim), location: dimStart),
          .init(color: .white.opacity(dim), location: 1),
        ])
        mask.fill(Path(bounds), with: .linearGradient(gradient, startPoint: start, endPoint: end))
      }
    }
  }

  private struct PaintedRun {
    let run: Text.Layout.Run
    let lift: CGFloat
    var glyphOffsets: [Double]?
    let mask: SweepMask?
    let highlighted: Bool
    let halo: TabletLyricGlowSpan?

    func paint(in context: GraphicsContext) {
      if let glyphOffsets {
        for (glyph, offset) in zip(run, glyphOffsets) {
          var letter = context
          letter.translateBy(x: 0, y: -offset)
          letter.draw(glyph, options: .disablesSubpixelQuantization)
        }
      } else {
        var ink = context
        ink.translateBy(x: 0, y: -lift)
        ink.draw(run)
      }
    }
  }

  let words: [LyricWord]
  let position: Double?
  let feather: Double
  var idleOpacity: Double
  var emphasis: Double
  var haloEmphasis: Double
  let glowRadius: Double
  let liftsSyllables: Bool
  let glowSpans: [TabletLyricGlowSpan?]

  var displayPadding: EdgeInsets {
    let inset = glowRadius * 2
    return EdgeInsets(top: inset + (liftsSyllables ? 6 : 0), leading: inset, bottom: inset, trailing: inset)
  }

  var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
    get { .init(.init(idleOpacity, emphasis), haloEmphasis) }
    set {
      idleOpacity = newValue.first.first
      emphasis = newValue.first.second
      haloEmphasis = newValue.second
    }
  }

  func draw(layout: Text.Layout, in context: inout GraphicsContext) {
    let dimLevel = min(1, max(0, idleOpacity))
    let brightLevel = dimLevel + (1 - dimLevel) * min(1, max(0, emphasis))
    let progress = position.map { time in words.map { LyricTiming.tabletSweepProgress($0, at: time) } } ?? []
    let haloVisibility = min(1, max(0, haloEmphasis))
    let fragments = fragmentSweeps(in: layout, progress: progress)
    for line in layout {
      let rowSweeps = lineSweeps(in: line, progress: progress, fragments: fragments)
      var runs = line.enumerated().map { index, run -> PaintedRun in
        let rowSweep = rowSweeps?[index]
        let cueIndex = run[TabletLyricCue.self]?.index
        let cueProgress = cueIndex.flatMap { progress.indices.contains($0) ? progress[$0] : nil }
        guard rowSweep != nil || cueProgress != nil else {
          return .init(run: run, lift: 0, mask: nil, highlighted: true, halo: nil)
        }
        let bounds = run.typographicBounds.rect
        let sweep = rowSweep.map { Sweep(edge: $0.edge - bounds.minX, feather: $0.feather) }
          ?? run.characterIndices.min().flatMap { fragments[$0] }
        let whole = (rowSweep == nil && cueProgress == 1)
          || (sweep.map { $0.edge - $0.feather >= bounds.width } ?? false)
        let mask = sweep.flatMap { !whole && $0.edge > 0 ? SweepMask($0, for: run) : nil }
        let lift = if liftsSyllables, let cueIndex, let position, cueProgress != nil {
          LyricTiming.tabletSyllableLift(words[cueIndex], at: position)
        } else {
          0.0
        }
        let halo: TabletLyricGlowSpan? = if glowRadius > 0, whole || mask != nil,
          let cueIndex, glowSpans.indices.contains(cueIndex) { glowSpans[cueIndex] } else { nil }
        return .init(run: run, lift: lift, mask: mask, highlighted: whole, halo: halo)
      }
      if let position, liftsSyllables {
        applyGlyphMotion(to: &runs, at: position)
      }
      if let position, glowRadius > 0 {
        drawHalos(runs, at: position, visibility: haloVisibility, in: context)
      }
      for painted in runs {
        var ink = context
        if let mask = painted.mask {
          mask.clip(&ink, bright: brightLevel, dim: dimLevel)
        } else {
          ink.opacity *= painted.highlighted ? brightLevel : dimLevel
        }
        painted.paint(in: ink)
      }
    }
  }

  private func applyGlyphMotion(to runs: inout [PaintedRun], at position: Double) {
    var ranges: [TabletLyricGlowSpan: CGRect] = [:]
    for painted in runs {
      guard let cue = painted.run[TabletLyricCue.self], glowSpans.indices.contains(cue.index),
        let span = glowSpans[cue.index], position > span.start, position < span.end + span.releaseDuration else { continue }
      let rect = painted.run.typographicBounds.rect
      ranges[span] = ranges[span]?.union(rect) ?? rect
    }
    guard !ranges.isEmpty else { return }
    for index in runs.indices {
      let run = runs[index].run
      guard let cue = run[TabletLyricCue.self], glowSpans.indices.contains(cue.index),
        let span = glowSpans[cue.index], let bounds = ranges[span], bounds.width > 0,
        run.layoutDirection == .leftToRight else { continue }
      let offsets = run.map { glyph in
        let fraction = (glyph.typographicBounds.rect.midX - bounds.minX) / bounds.width
        return LyricTiming.tabletGlyphLift(span: span, at: position, fraction: fraction)
      }
      runs[index].glyphOffsets = offsets
    }
  }

  private func drawHalos(_ runs: [PaintedRun], at position: Double, visibility: Double,
    in context: GraphicsContext) {
    let byWord = Dictionary(grouping: runs.compactMap { run in run.halo.map { ($0, run) } }, by: \.0)
    for (span, group) in byWord {
      let strength = span.renderedOpacity(at: position, lineEnd: words.last?.end ?? span.end) * visibility
      guard strength > 0.006 else { continue }
      var halo = context
      halo.addFilter(.shadow(color: .white.opacity(strength * 1.38), radius: glowRadius, options: .shadowOnly))
      halo.drawLayer { silhouette in
        for (_, painted) in group {
          var part = silhouette
          painted.mask?.clip(&part, bright: 1, dim: 0)
          painted.paint(in: part)
        }
      }
    }
  }

  private func lineSweeps(in line: Text.Layout.Line, progress: [Double],
    fragments: [Text.Layout.CharacterIndex: Sweep]) -> [Sweep]? {
    guard !progress.isEmpty, line.allSatisfy({ $0.layoutDirection == .leftToRight }) else { return nil }
    let runs = Array(line)
    let cues = runs.enumerated().compactMap { index, run -> (run: Int, cue: Int)? in
      guard let cue = run[TabletLyricCue.self], progress.indices.contains(cue.index) else { return nil }
      return (index, cue.index)
    }
    guard !cues.isEmpty, Set(cues.map(\.cue)).count == cues.count else { return nil }
    let bounds = line.typographicBounds.rect
    var sweeps: [Sweep] = []
    sweeps.reserveCapacity(runs.count)
    var first = 0
    for next in 1...cues.count {
      if next < cues.count, LyricTiming.tabletSweepJoins(words[cues[next - 1].cue], words[cues[next].cue]) {
        continue
      }
      let startRun = sweeps.count
      let endRun = next < cues.count ? cues[next].run : runs.count
      let left = first == 0 ? bounds.minX : runs[startRun].typographicBounds.rect.minX
      let right = endRun == runs.count ? bounds.maxX : runs[endRun - 1].typographicBounds.rect.maxX
      var edge = left
      for index in first..<next {
        let cue = cues[index]
        let run = runs[cue.run]
        let width = run.typographicBounds.rect.width
        let target = index + 1 == next ? right + feather
          : runs[cues[index + 1].run].typographicBounds.rect.minX
        let fragment = run.characterIndices.min().flatMap { fragments[$0] }
        let fraction = fragment.map { min(1, max(0, $0.edge / (width + $0.feather))) } ?? progress[cue.cue]
        edge += (max(edge, target) - edge) * fraction
        if fraction < 1 { break }
      }
      let softness = first == 0 && next > 1
        ? LyricTiming.tabletEntranceFeather(
          width: runs[cues[1].run].typographicBounds.rect.minX - left,
          travel: edge - left, maximum: feather)
        : feather
      sweeps.append(contentsOf: repeatElement(Sweep(edge: edge, feather: softness), count: endRun - startRun))
      first = next
    }
    return sweeps
  }

  private func fragmentSweeps(in layout: Text.Layout, progress: [Double]) -> [Text.Layout.CharacterIndex: Sweep] {
    let partial = Set(progress.indices.filter { progress[$0] > 0 && progress[$0] < 1 })
    guard !partial.isEmpty else { return [:] }
    var fragments: [Int: [(index: Text.Layout.CharacterIndex, width: CGFloat)]] = [:]
    for line in layout {
      for run in line {
        guard let cue = run[TabletLyricCue.self], partial.contains(cue.index),
          let index = run.characterIndices.min() else { continue }
        fragments[cue.index, default: []].append((index, run.typographicBounds.width))
      }
    }

    var sweeps: [Text.Layout.CharacterIndex: Sweep] = [:]
    for (word, fragments) in fragments {
      let width = fragments.reduce(0) { $0 + $1.width }
      let feather = min(self.feather, width * 0.7)
      guard feather > 0 else { continue }
      var edge = (width + feather) * progress[word]
      for fragment in fragments.sorted(by: { $0.index < $1.index }) {
        sweeps[fragment.index] = Sweep(edge: edge, feather: feather)
        edge -= fragment.width
      }
    }
    return sweeps
  }
}
