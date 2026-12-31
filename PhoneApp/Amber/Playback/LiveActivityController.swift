import ActivityKit
@preconcurrency import BackgroundTasks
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
  private var downloadTask: BGTask?
  private var downloadRequestID: String?
  private var downloadRequestFailedAt = Date.distantPast
  private var batch = Set<String>()
  private let keepAlive = BackgroundKeepAlive()
  private let systemLyrics = SystemLyricsCard()

  func run(app: AppModel, player: PlayerModel) async {
    lyrics = Activity<LyricsActivityAttributes>.activities.first
    while !Task.isCancelled {
      if SystemLyricsCard.selected {
        endLyrics()
        refreshSystemLyrics(app: app, player: player)
      } else {
        systemLyrics.end()
        refreshLyrics(app: app, player: player)
      }
      refreshDownloads(app: app)
      keepAlive.update(needed: lyrics != nil || systemLyrics.active || !batch.isEmpty)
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
    loadLyricsIfNeeded(app: app, song: song)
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

  private func loadLyricsIfNeeded(app: AppModel, song: Song) {
    guard !app.lyricsBelong(to: song), requestedLyrics != song.id, !app.lyricsLoading else { return }
    requestedLyrics = song.id
    Task { await app.loadLyrics(for: song) }
  }

  private func refreshSystemLyrics(app: AppModel, player: PlayerModel) {
    guard let song = player.current else {
      systemLyrics.end()
      return
    }
    if player.isPlaying { loadLyricsIfNeeded(app: app, song: song) }
    let state = lyricsState(app: app, player: player, song: song)
    systemLyrics.update(title: state.line.isEmpty ? song.title : state.line,
      subtitle: state.line.isEmpty ? song.artist : song.title + " · " + song.artist,
      position: player.position, duration: player.duration, playing: player.isPlaying, foreground: foreground)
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
    if app.libraryDownload.active && app.libraryDownload.systemProgressAvailable {
      batch = []
      finishDownloadTask(success: true)
      return
    }
    var active = Set<String>()
    for (id, status) in app.downloadStates where isLive(status) { active.insert(id) }
    batch.formUnion(active)
    batch = batch.filter { isCounted(app.downloadStates[$0]) }
    if batch.isEmpty {
      finishDownloadTask(success: true)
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
        progress += 1
      case .some(.downloading(let value)):
        progress += value.isFinite ? min(1, max(0, value)) : 0
        if current.isEmpty { current = app.downloadSongs[id]?.title ?? "" }
      case .some(.queued):
        if current.isEmpty { current = app.downloadSongs[id]?.title ?? "" }
      default:
        break
      }
    }
    let count = String(localized: "\(done) of \(batch.count)")
    updateDownloadTask(fraction: progress / Double(batch.count),
      subtitle: current.isEmpty ? count : count + " · " + current)
    if active.isEmpty {
      batch = []
      finishDownloadTask(success: failed == 0)
    } else if downloadRequestID == nil, foreground, Date().timeIntervalSince(downloadRequestFailedAt) > 30 {
      requestDownloadTask(app: app, subtitle: count)
    }
  }

  private func requestDownloadTask(app: AppModel, subtitle: String) {
    #if !targetEnvironment(simulator)
    guard ProcessInfo.processInfo.environment["LC_HOME_PATH"] == nil,
      let bundleID = Bundle.main.bundleIdentifier else { return }
    downloadRequestFailedAt = Date()
    let prefix = bundleID + ".downloads."
    let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    guard permitted.contains(prefix + "*") else {
      CrashDiagnostics.shared.note("background download: \(prefix)* is not permitted, the system allows \(permitted)")
      return
    }
    let identifier = prefix + UUID().uuidString
    let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self, weak app] task in
      MainActor.assumeIsolated {
        guard let self, let app, self.downloadRequestID == identifier else {
          task.setTaskCompleted(success: false)
          return
        }
        self.downloadTask = task
        task.expirationHandler = { [weak self, weak app] in
          Task { @MainActor in
            guard let self, let app, self.downloadRequestID == identifier else { return }
            for id in self.batch { app.cancelDownload(id) }
            self.batch = []
            self.finishDownloadTask(success: false)
          }
        }
      }
    }
    guard registered else {
      CrashDiagnostics.shared.note("background download: registration refused for \(identifier)")
      return
    }
    let request = BGContinuedProcessingTaskRequest(identifier: identifier,
      title: String(localized: "Downloading"), subtitle: subtitle)
    request.strategy = .queue
    do {
      downloadRequestID = identifier
      try BGTaskScheduler.shared.submit(request)
    } catch {
      downloadRequestID = nil
      CrashDiagnostics.shared.note("background download: submit failed, \(error.localizedDescription)")
    }
    #endif
  }

  private func updateDownloadTask(fraction: Double, subtitle: String) {
    guard let task = downloadTask as? BGContinuedProcessingTask else { return }
    task.progress.totalUnitCount = 10_000
    task.progress.completedUnitCount = Int64(min(1, max(0, fraction)) * 10_000)
    task.updateTitle(String(localized: "Downloading"), subtitle: subtitle)
  }

  private func finishDownloadTask(success: Bool) {
    if let downloadTask {
      downloadTask.setTaskCompleted(success: success)
    } else if let downloadRequestID {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: downloadRequestID)
    }
    downloadTask = nil
    downloadRequestID = nil
    downloadRequestFailedAt = .distantPast
  }
}
