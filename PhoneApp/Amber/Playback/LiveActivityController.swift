import ActivityKit
import UIKit

private struct ActivityHandle<A: ActivityAttributes>: @unchecked Sendable where A.ContentState: Sendable {
  let activity: Activity<A>

  func update(_ state: A.ContentState) async {
    await activity.update(ActivityContent(state: state, staleDate: nil))
  }

  func end(_ state: A.ContentState?, dismissAfter: Date?) async {
    let content = state.map { ActivityContent(state: $0, staleDate: nil) }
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
  private var pausedSince: Date?
  private var requestedLyrics: String?
  private var downloads: Activity<DownloadsActivityAttributes>?
  private var downloadsState: DownloadsActivityAttributes.ContentState?
  private var downloadsFailedAt = Date.distantPast
  private var batch = Set<String>()

  func run(app: AppModel, player: PlayerModel) async {
    lyrics = Activity<LyricsActivityAttributes>.activities.first
    downloads = Activity<DownloadsActivityAttributes>.activities.first
    while !Task.isCancelled {
      refreshLyrics(app: app, player: player)
      refreshDownloads(app: app)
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
    if let activity = lyrics, activity.activityState != .active {
      lyrics = nil
      lyricsState = nil
      lyricsSuppressed = true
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
    if let activity = lyrics {
      let handle = ActivityHandle(activity: activity)
      Task { await handle.update(state) }
    } else if foreground, Date().timeIntervalSince(lyricsFailedAt) > 5 {
      do {
        lyrics = try Activity.request(
          attributes: LyricsActivityAttributes(name: "lyrics"),
          content: ActivityContent(state: state, staleDate: nil), pushType: nil)
      } catch {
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
    if app.settings.syncedLyrics, lines.contains(where: { $0.time > 0 }) {
      let elapsed = player.isPlaying ? min(Date.now.timeIntervalSince(player.positionSampledAt), 1.5) : 0
      let position = app.settings.adjustedLyricsPosition(player.position + elapsed)
      if let index = LyricTiming.activeRows(lines, position: position).last {
        line = lines[index].text
        next = lines[(index + 1)...].first(where: { !$0.isGap })?.text ?? ""
      } else {
        next = lines.first(where: { !$0.isGap })?.text ?? ""
      }
    }
    return LyricsActivityAttributes.ContentState(
      title: song.title, artist: song.artist, line: line, nextLine: next, isPlaying: player.isPlaying)
  }

  private func endLyrics() {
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
    downloadsState = state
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
        Task { await handle.update(state) }
      }
    } else if finished {
      batch = []
      downloadsState = nil
    } else if foreground, Date().timeIntervalSince(downloadsFailedAt) > 5 {
      do {
        downloads = try Activity.request(
          attributes: DownloadsActivityAttributes(name: "downloads"),
          content: ActivityContent(state: state, staleDate: nil), pushType: nil)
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
