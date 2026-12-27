import ActivityKit
import UIKit

private struct ActivityHandle<A: ActivityAttributes>: @unchecked Sendable where A.ContentState: Sendable {
  let activity: Activity<A>

  func update(_ state: A.ContentState, relevance: Double) async {
    await activity.update(ActivityContent(state: state, staleDate: nil, relevanceScore: relevance))
  }

  func end(_ state: A.ContentState?, dismissAfter: Date?) async {
    let content = state.map { ActivityContent(state: $0, staleDate: nil, relevanceScore: 0) }
    if let dismissAfter {
      await activity.end(content, dismissalPolicy: .after(dismissAfter))
    } else {
      await activity.end(content, dismissalPolicy: .immediate)
    }
  }
}

@MainActor
final class LiveActivityController {
  private var lyrics: Activity<LyricsActivityAttributes>?
  private var lyricsState: LyricsActivityAttributes.ContentState?
  private var lyricsFailedAt = Date.distantPast
  private var lyricsSuppressed = false
  private var wasForeground = true
  private var pausedSince: Date?
  private var requestedLyrics: String?
  private var lyricsWorker: Task<Void, Never>?
  private var lyricsWorkerStarted = Date.distantPast
  private var lyricsWorkerGeneration = 0
  private var pendingLyrics: LyricsActivityAttributes.ContentState?
  private var progressAnchor: Date?
  private var downloads: Activity<DownloadsActivityAttributes>?
  private var downloadsState: DownloadsActivityAttributes.ContentState?
  private var downloadsFailedAt = Date.distantPast
  private var downloadsSentAt = Date.distantPast
  private var batch = Set<String>()
  private let keepAlive = BackgroundKeepAlive()

  func run(app: AppModel, player: PlayerModel) async {
    lyrics = Activity<LyricsActivityAttributes>.activities.first
    downloads = Activity<DownloadsActivityAttributes>.activities.first
    while !Task.isCancelled {
      refreshLyrics(app: app, player: player)
      refreshDownloads(app: app)
      keepAlive.update(needed: lyrics != nil || !batch.isEmpty)
      try? await Task.sleep(for: .milliseconds(700))
    }
  }

  private var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }
  private var foreground: Bool { UIApplication.shared.applicationState == .active }

  private func refreshLyrics(app: AppModel, player: PlayerModel) {
    guard enabled, let song = player.current else {
      lyricsSuppressed = false
      pausedSince = nil
      endLyrics()
      return
    }
    if let activity = lyrics, activity.activityState == .ended || activity.activityState == .dismissed {
      lyrics = nil
      lyricsState = nil
      lyricsSuppressed = true
      CrashDiagnostics.shared.note("live activity: ended or dismissed by the system or the user")
    }
    if lyricsSuppressed { return }
    if player.isPlaying { pausedSince = nil } else if pausedSince == nil { pausedSince = Date() }
    if let since = pausedSince, Date().timeIntervalSince(since) > 300 {
      endLyrics()
      return
    }
    if lyrics == nil && !player.isPlaying { return }
    if !app.lyricsBelong(to: song), requestedLyrics != song.id, !app.lyricsLoading {
      requestedLyrics = song.id
      Task { await app.loadLyrics(for: song) }
    }
    let state = lyricsState(app: app, player: player, song: song)
    guard state != lyricsState else { return }
    lyricsState = state
    if foreground != wasForeground {
      wasForeground = foreground
      CrashDiagnostics.shared.note("live activity: app \(foreground ? "foreground" : "background"), activity \(lyrics == nil ? "none" : "present")")
    }
    if let activity = lyrics {
      queueLyricsUpdate(activity, state)
    } else if foreground, Date().timeIntervalSince(lyricsFailedAt) > 5 {
      do {
        lyrics = try Activity.request(
          attributes: LyricsActivityAttributes(name: "lyrics"),
          content: ActivityContent(state: state, staleDate: nil, relevanceScore: 50), pushType: nil)
      } catch {
        CrashDiagnostics.shared.note("live activity: request failed, \(error)")
        lyricsFailedAt = Date()
        lyricsState = nil
      }
    } else {
      lyricsState = nil
    }
  }

  private func lyricsState(app: AppModel, player: PlayerModel, song: Song) -> LyricsActivityAttributes.ContentState {
    let lines = app.lyricsBelong(to: song) ? app.playerLyrics : []
    var line = ""
    var next = ""
    var previous = ""
    var later = ""
    if app.settings.syncedLyrics, lines.contains(where: { $0.time > 0 }) {
      let elapsed = player.isPlaying ? min(Date.now.timeIntervalSince(player.positionSampledAt), 1.5) : 0
      let position = app.settings.adjustedLyricsPosition(player.position + elapsed)
      if let index = LyricTiming.activeRows(lines, position: position).last {
        line = lines[index].text
        previous = lines[..<index].last(where: { !$0.isGap })?.text ?? ""
        let upcoming: [String] = lines[(index + 1)...].filter { !$0.isGap }.prefix(2).map(\.text)
        next = upcoming.first ?? ""
        later = upcoming.count > 1 ? upcoming[1] : ""
      } else {
        let upcoming: [String] = lines.filter { !$0.isGap }.prefix(2).map(\.text)
        next = upcoming.first ?? ""
        later = upcoming.count > 1 ? upcoming[1] : ""
      }
    }
    var start: Date?
    var end: Date?
    if player.isPlaying, player.duration > 0 {
      let wanted = Date.now.addingTimeInterval(-player.position)
      if let anchor = progressAnchor, abs(anchor.timeIntervalSince(wanted)) < 2.5 {
        start = anchor
      } else {
        start = wanted
        progressAnchor = wanted
      }
      end = start?.addingTimeInterval(player.duration)
    } else {
      progressAnchor = nil
    }
    return LyricsActivityAttributes.ContentState(
      title: song.title, artist: song.artist, line: line, nextLine: next, previousLine: previous, laterLine: later,
      isPlaying: player.isPlaying, progressStart: start, progressEnd: end)
  }

  private func takePendingLyrics() -> LyricsActivityAttributes.ContentState? {
    defer { pendingLyrics = nil }
    return pendingLyrics
  }

  private func queueLyricsUpdate(_ activity: Activity<LyricsActivityAttributes>, _ state: LyricsActivityAttributes.ContentState) {
    pendingLyrics = state
    if lyricsWorker != nil {
      guard Date().timeIntervalSince(lyricsWorkerStarted) > 6 else { return }
      lyricsWorker?.cancel()
      lyricsWorker = nil
    }
    lyricsWorkerGeneration += 1
    let generation = lyricsWorkerGeneration
    lyricsWorkerStarted = Date()
    let handle = ActivityHandle(activity: activity)
    lyricsWorker = Task { [weak self] in
      while let self, let next = self.takePendingLyrics() {
        self.lyricsWorkerStarted = Date()
        let background = UIApplication.shared.beginBackgroundTask(withName: "amber.liveactivity")
        await handle.update(next, relevance: 50)
        if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
      }
      if let self, self.lyricsWorkerGeneration == generation { self.lyricsWorker = nil }
    }
  }

  private func endLyrics() {
    pendingLyrics = nil
    lyricsWorker?.cancel()
    lyricsWorker = nil
    guard let activity = lyrics else { return }
    lyrics = nil
    lyricsState = nil
    let handle = ActivityHandle(activity: activity)
    Task { await handle.end(nil, dismissAfter: nil) }
  }

  private func isLive(_ status: DownloadStatus?) -> Bool {
    switch status {
    case .some(.queued), .some(.downloading): return true
    default: return false
    }
  }

  private func isCounted(_ status: DownloadStatus?) -> Bool {
    switch status {
    case .some(.cancelled), .none: return false
    default: return true
    }
  }

  private func refreshDownloads(app: AppModel) {
    guard enabled else { return }
    if app.libraryDownload.active && app.libraryDownload.systemProgressAvailable {
      batch = []
      endDownloads()
      return
    }
    var active = Set<String>()
    for (id, status) in app.downloadStates where isLive(status) { active.insert(id) }
    batch.formUnion(active)
    batch = batch.filter { isCounted(app.downloadStates[$0]) }
    if batch.isEmpty {
      endDownloads()
      return
    }
    var done = 0
    var failed = 0
    var progress = 0.0
    var current = ""
    for id in batch {
      switch app.downloadStates[id] {
      case .some(.complete):
        done += 1
        progress += 1
      case .some(.failed):
        failed += 1
      case .some(.downloading(let value)):
        progress += value.isFinite ? min(1, max(0, value)) : 0
        if current.isEmpty { current = app.downloadSongs[id]?.title ?? "" }
      case .some(.queued):
        if current.isEmpty { current = app.downloadSongs[id]?.title ?? "" }
      default:
        break
      }
    }
    let finished = active.isEmpty
    let fraction = (progress / Double(batch.count) * 100).rounded() / 100
    let state = DownloadsActivityAttributes.ContentState(
      completed: done, total: batch.count, fraction: fraction, current: current, failed: failed, finished: finished)
    guard state != downloadsState else { return }
    if downloads != nil, let previous = downloadsState, !finished, state.completed == previous.completed,
      state.total == previous.total, state.failed == previous.failed, state.current == previous.current,
      Date().timeIntervalSince(downloadsSentAt) < 3 { return }
    downloadsState = state
    downloadsSentAt = Date()
    if let activity = downloads {
      if finished {
        batch = []
        downloads = nil
        downloadsState = nil
        let handle = ActivityHandle(activity: activity)
        let dismissAt = Date().addingTimeInterval(8)
        Task { await handle.end(state, dismissAfter: dismissAt) }
      } else {
        let handle = ActivityHandle(activity: activity)
        Task { await handle.update(state, relevance: 100) }
      }
    } else if finished {
      batch = []
      downloadsState = nil
    } else if foreground, Date().timeIntervalSince(downloadsFailedAt) > 5 {
      do {
        downloads = try Activity.request(
          attributes: DownloadsActivityAttributes(name: "downloads"),
          content: ActivityContent(state: state, staleDate: nil, relevanceScore: 100), pushType: nil)
      } catch {
        downloadsFailedAt = Date()
        downloadsState = nil
      }
    } else {
      downloadsState = nil
    }
  }

  private func endDownloads() {
    guard let activity = downloads else {
      downloadsState = nil
      return
    }
    downloads = nil
    downloadsState = nil
    let handle = ActivityHandle(activity: activity)
    Task { await handle.end(nil, dismissAfter: nil) }
  }
}
