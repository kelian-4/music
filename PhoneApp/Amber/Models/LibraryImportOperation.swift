import Foundation
import Observation
import UIKit
@preconcurrency import BackgroundTasks

@MainActor @Observable final class LibraryImportOperation {
  enum Status: Equatable { case idle, queued, running, finished, cancelled, failed }
  private(set) var status = Status.idle
  private(set) var completed = 0
  private(set) var total = 1
  private(set) var error: String?
  private(set) var unresolved: [LibraryImportMatch] = []
  private(set) var systemProgressAvailable = false
  private var worker: Task<Void, Never>?
  private var systemTask: BGTask?
  private var requestID: String?
  private var pending: Data?
  var active: Bool { status == .running || status == .queued || worker != nil }
  var fraction: Double { min(1, Double(completed) / Double(max(1, total))) }
  var percentage: Int { Int(fraction * 100) }

  func start(data: Data, app: AppModel, useSystemTask: Bool = true,
    search: @escaping @Sendable (String) async throws -> [Song] = {
      try await MusicRepository.shared.search($0, filter: .songs).compactMap(\.track)
    }) throws {
    guard !active else { throw LibraryTransferError.alreadyRunning }
    guard data.count <= LibraryTransferArchive.maximumBytes else { throw LibraryTransferError.tooLarge }
    pending = data
    completed = 0
    total = 1
    error = nil
    unresolved = []
    status = .queued
    systemProgressAvailable = false
    #if !targetEnvironment(simulator)
    if useSystemTask, #available(iOS 26.0, *),
      requestBackgroundTask(app: app, search: search) { return }
    #endif
    run(app: app, search: search)
  }

  @available(iOS 26.0, *)
  private func requestBackgroundTask(app: AppModel,
    search: @escaping @Sendable (String) async throws -> [Song]) -> Bool {
    guard ProcessInfo.processInfo.environment["LC_HOME_PATH"] == nil,
      let bundleID = Bundle.main.bundleIdentifier else { return false }
    let prefix = bundleID + ".library-import."
    let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    guard permitted.contains(prefix + "*") else { return false }
    let identifier = prefix + UUID().uuidString
    let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self, weak app] task in
      MainActor.assumeIsolated {
        guard let self, let app, self.active, self.requestID == identifier else {
          task.setTaskCompleted(success: false); return
        }
        self.systemTask = task
        self.systemProgressAvailable = true
        task.expirationHandler = { [weak self] in Task { @MainActor in self?.cancel() } }
        self.run(app: app, search: search)
      }
    }
    guard registered else { return false }
    let request = BGContinuedProcessingTaskRequest(identifier: identifier,
      title: String(localized: "Importing library"), subtitle: "0 %")
    request.strategy = .queue
    do {
      requestID = identifier
      try BGTaskScheduler.shared.submit(request)
      return true
    } catch {
      requestID = nil
      return false
    }
  }

  private func run(app: AppModel, search: @escaping @Sendable (String) async throws -> [Song]) {
    guard let data = pending, worker == nil else { return }
    status = .running
    updateProgress()
    worker = Task { @MainActor in
      defer {
        systemTask?.setTaskCompleted(success: status == .finished)
        systemTask = nil
        worker = nil
        requestID = nil
        pending = nil
      }
      do {
        let plan = try await LibraryImportPlan.prepare(data, search: search, fallbackSearch: {
          try await MusicRepository.shared.search($0, filter: .videos).compactMap(\.track)
        }, progress: { [weak self] done, count in
          guard let self else { return }
          self.total = max(1, count + 1)
          self.completed = done
          self.updateProgress()
        })
        try Task.checkCancellation()
        try await app.importLibraryInBackground(plan)
        unresolved = plan.unmatched
        completed = total
        status = .finished
        updateProgress()
        app.libraryNotice = LibraryNotice(message: "Library imported")
      } catch is CancellationError { status = .cancelled }
      catch { self.error = error.localizedDescription; status = .failed }
    }
  }

  private func updateProgress() {
    if #available(iOS 26.0, *), let task = systemTask as? BGContinuedProcessingTask {
      task.progress.totalUnitCount = Int64(total)
      task.progress.completedUnitCount = Int64(completed)
      task.updateTitle(String(localized: "Importing library"), subtitle: "\(percentage) %")
    }
  }

  func cancel() {
    if let requestID { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: requestID) }
    status = .cancelled
    worker?.cancel()
    if worker == nil { pending = nil }
  }
  func waitForCompletion() async { await worker?.value }
}


@MainActor @Observable final class LibraryDownloadOperation {
  enum Status: Equatable { case idle, queued, running, finished, cancelled }
  private(set) var status = Status.idle
  private(set) var total = 0
  private(set) var completed = 0
  struct Failure: Identifiable {
    var id: String { song.id }
    let song: Song
    let message: String
  }
  private(set) var failures: [Failure] = []
  var failed: Int { failures.count }
  private(set) var fraction = 0.0
  private(set) var systemProgressAvailable = false
  var percentage: Int { Int(fraction * 100) }
  var active: Bool { worker != nil || status == .queued || status == .running }
  @ObservationIgnored private var worker: Task<Void, Never>?
  @ObservationIgnored private var systemTask: BGTask?
  @ObservationIgnored private var requestID: String?
  @ObservationIgnored private var registeredID: String?
  @ObservationIgnored private var ownedIDs = Set<String>()
  @ObservationIgnored private weak var app: AppModel?
  @ObservationIgnored private var groups: [[Song]] = []


  nonisolated static func prepare(_ groups: [[Song]]) -> [Song] {
    var seen = Set<String>()
    return groups.flatMap { $0 }.compactMap { original in
      var song = original
      if song.localFile?.hasPrefix("Downloads/") == true { song.localFile = nil }
      guard !song.isLocal, seen.insert(song.id).inserted else { return nil }
      return song
    }
  }

  @discardableResult func start(app: AppModel, useSystemTask: Bool = true) -> Bool {
    start(app: app, groups: [app.browsingMusicLibrary.songs.map(\.song)] + app.playlists.map(\.songs), useSystemTask: useSystemTask)
  }
  @discardableResult func retryFailed(app: AppModel, useSystemTask: Bool = true) -> Bool {
    guard !failures.isEmpty else { return false }
    return start(app: app, groups: [failures.map(\.song)], useSystemTask: useSystemTask)
  }
  private func start(app: AppModel, groups: [[Song]], useSystemTask: Bool) -> Bool {
    guard !active else { return false }
    self.app = app
    self.groups = groups
    completed = 0; failures = []; total = 0; fraction = 0
    ownedIDs = []
    systemProgressAvailable = false
    status = .queued
    #if !targetEnvironment(simulator)
    if useSystemTask, #available(iOS 26.0, *), requestBackgroundTask() { return true }
    #endif
    run()
    return true
  }

  @available(iOS 26.0, *) private func requestBackgroundTask() -> Bool {
    guard ProcessInfo.processInfo.environment["LC_HOME_PATH"] == nil,
      let bundleID = Bundle.main.bundleIdentifier else { return false }
    let identifier = bundleID + ".library-download"
    let permitted = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
    guard permitted.contains(identifier) else {
      CrashDiagnostics.shared.note("background download: \(identifier) is not permitted, the system allows \(permitted)")
      return false
    }
    if registeredID != identifier {
      guard BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main, launchHandler: { [weak self] task in
        MainActor.assumeIsolated {
          guard let self, self.active, self.requestID == identifier else {
            task.setTaskCompleted(success: false); return
          }
          CrashDiagnostics.shared.note("background download: the system started the task")
          self.systemTask = task
          self.systemProgressAvailable = true
          task.expirationHandler = { [weak self] in Task { @MainActor in self?.cancel() } }
          self.run()
        }
      }) else {
        CrashDiagnostics.shared.note("background download: registration refused for \(identifier)")
        return false
      }
      registeredID = identifier
    }
    let request = BGContinuedProcessingTaskRequest(identifier: identifier,
      title: String(localized: "Downloading library"), subtitle: "0 %")
    request.strategy = .queue
    do {
      requestID = identifier
      try BGTaskScheduler.shared.submit(request)
      CrashDiagnostics.shared.note("background download: submitted \(identifier)")
      return true
    } catch {
      CrashDiagnostics.shared.note("background download: submit failed, \(error.localizedDescription)")
      requestID = nil
      return false
    }
  }

  private func run() {
    guard worker == nil, let app else { return }
    status = .running
    let snapshot = groups
    groups = []
    worker = Task { @MainActor in
      defer {
        systemTask?.setTaskCompleted(success: status == .finished && failed == 0)
        systemTask = nil; requestID = nil; worker = nil; ownedIDs = []
      }
      let preparation = Task.detached(priority: .utility) { Self.prepare(snapshot) }
      let songs = await preparation.value
      guard !Task.isCancelled else { return }
      total = songs.count
      let records = app.downloads
      let existing = await Task.detached(priority: .utility) {
        Set(records.filter { $0.offlineLyricsComplete == true && FileManager.default.fileExists(atPath: $0.fileURL.path) }.map(\.id))
      }.value
      var index = 0
      var pending: [String: Song] = [:]
      while !Task.isCancelled {
        var steps = 0
        while index < songs.count && pending.count < 4 {
          let song = songs[index]; index += 1
          if existing.contains(song.id) { completed += 1 }
          else if app.download(song) { ownedIDs.insert(song.id); pending[song.id] = song }
          else {
            switch app.downloadStates[song.id] {
            case .queued, .downloading: pending[song.id] = song
            case .complete:
              if let record = app.downloads.first(where: { $0.id == song.id }),
                FileManager.default.fileExists(atPath: record.fileURL.path) { completed += 1 }
              else { recordFailure(song, app: app) }
            default: recordFailure(song, app: app)
            }
          }
          steps += 1
          if steps == 32 { await Task.yield(); steps = 0 }
          if Task.isCancelled { break }
        }
        var partial = 0.0
        for (id, song) in pending {
          switch app.downloadStates[id] {
          case .complete: completed += 1; pending[id] = nil; ownedIDs.remove(id)
          case .queued: break
          case .downloading(let value): partial += value.isFinite ? min(1, max(0, value)) : 0
          default: recordFailure(song, app: app); pending[id] = nil; ownedIDs.remove(id)
          }
        }
        fraction = total == 0 ? 1 : min(1, (Double(completed + failed) + partial) / Double(total))
        updateProgress()
        if index == songs.count && pending.isEmpty {
          guard !Task.isCancelled else { return }
          status = .finished; fraction = 1; updateProgress(); return
        }
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      }
    }
  }

  private func recordFailure(_ song: Song, app: AppModel) {
    let message: String
    if case .failed(let reason) = app.downloadStates[song.id] { message = reason }
    else { message = String(localized: "Download unavailable") }
    failures.append(Failure(song: song, message: message))
  }

  private func updateProgress() {
    if #available(iOS 26.0, *), let task = systemTask as? BGContinuedProcessingTask {
      task.progress.totalUnitCount = 10_000
      task.progress.completedUnitCount = Int64(fraction * 10_000)
      task.updateTitle(String(localized: "Downloading library"), subtitle: "\(percentage) %")
    }
  }

  func cancel() {
    if let requestID { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: requestID) }
    status = .cancelled
    worker?.cancel()
    for id in ownedIDs { app?.cancelDownload(id) }
    groups = []
  }
  func waitForCompletion() async { await worker?.value }
}
