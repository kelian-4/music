@preconcurrency import BackgroundTasks
import Foundation

@MainActor
final class SystemLyricsCard {
  static let key = "systemStyleLyrics"
  static var selected: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

  private var task: BGTask?
  private var requestID: String?
  private var failedAt = Date.distantPast
  private var pausedSince: Date?
  private var stopped = false
  private var pausedAfterStop = false
  private var heartbeat: Int64 = 0
  private var shown = ""

  var active: Bool { requestID != nil }

  func update(title: String, subtitle: String, position: Double, duration: Double, playing: Bool, foreground: Bool) {
    if stopped {
      if !playing { pausedAfterStop = true }
      guard playing, pausedAfterStop, foreground else { return }
      stopped = false
    }
    if playing { pausedSince = nil } else if pausedSince == nil { pausedSince = Date() }
    if let pausedSince, Date().timeIntervalSince(pausedSince) > 300 {
      end()
      return
    }
    if requestID == nil {
      if playing, foreground, Date().timeIntervalSince(failedAt) > 30 { submit(title: title, subtitle: subtitle) }
      return
    }
    guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
    heartbeat += 1
    let total = duration > 0 ? Int64(duration * 1000) + 100_000 : 1_000_000
    task.progress.totalUnitCount = total
    task.progress.completedUnitCount = min(total - 1, Int64(max(0, position) * 1000) + heartbeat)
    let text = title + "\n" + subtitle
    if text != shown {
      shown = text
      task.updateTitle(title, subtitle: subtitle)
    }
  }

  func end() {
    if let task {
      task.setTaskCompleted(success: true)
    } else if let requestID {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: requestID)
    }
    reset()
  }

  private func reset() {
    task = nil
    requestID = nil
    pausedSince = nil
    heartbeat = 0
    shown = ""
  }

  private func expired(_ identifier: String) {
    guard requestID == identifier else { return }
    CrashDiagnostics.shared.note("system lyrics: stopped by the system or the user")
    task?.setTaskCompleted(success: false)
    reset()
    stopped = true
    pausedAfterStop = false
  }

  private func submit(title: String, subtitle: String) {
    #if !targetEnvironment(simulator)
    guard #available(iOS 26.0, *), ProcessInfo.processInfo.environment["LC_HOME_PATH"] == nil,
      let bundleID = Bundle.main.bundleIdentifier else { return }
    failedAt = Date()
    let prefix = bundleID + ".lyrics."
    let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    guard permitted.contains(prefix + "*") else {
      CrashDiagnostics.shared.note("system lyrics: \(prefix)* is not permitted, the system allows \(permitted)")
      return
    }
    let identifier = prefix + UUID().uuidString
    let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
      MainActor.assumeIsolated {
        guard let self, self.requestID == identifier else {
          task.setTaskCompleted(success: false)
          return
        }
        self.task = task
        task.expirationHandler = { [weak self] in Task { @MainActor in self?.expired(identifier) } }
      }
    }
    guard registered else {
      CrashDiagnostics.shared.note("system lyrics: registration refused for \(identifier)")
      return
    }
    let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
    request.strategy = .queue
    do {
      requestID = identifier
      try BGTaskScheduler.shared.submit(request)
    } catch {
      requestID = nil
      CrashDiagnostics.shared.note("system lyrics: submit failed, \(error.localizedDescription)")
    }
    #endif
  }
}
