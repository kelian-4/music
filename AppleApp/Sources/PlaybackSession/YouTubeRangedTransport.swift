import Foundation
import CryptoKit

final class YouTubeRangedTransport: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = YouTubeRangedTransport()
    static let sessionIdentifier = "app.amber.youtube-ranges.v1"
    static let maximumBytes: Int64 = 200 * 1024 * 1024

    struct Plan: Codable, Equatable {
        var length: Int64
        var chunk: Int64
        var ext: String
        var count: Int { Int((length + chunk - 1) / chunk) }
        func start(of index: Int) -> Int64 { Int64(index) * chunk }
        func size(of index: Int) -> Int64 { min(length, Int64(index + 1) * chunk) - Int64(index) * chunk }
    }

    struct Refused: LocalizedError {
        let status: Int
        var errorDescription: String? { "YouTube refused the audio range (HTTP \(status))." }
    }

    private struct Flight {
        var plan: Plan
        var written: [Int: Int64]
        var inflight: [Int: Int64] = [:]
        var lastReport: TimeInterval = 0
        var received: Int64 {
            written.values.reduce(0, +) + inflight.filter { written[$0.key] == nil }.values.reduce(0, +)
        }
    }

    private struct Request {
        let url: URL
        let headers: [String: String]
        let allowsCellular: Bool
        let plan: Plan
    }

    private let root: URL
    private let lock = NSLock()
    private var session: URLSession!
    private var waiters: [String: CheckedContinuation<String, Error>] = [:]
    private var progressHandlers: [String: DownloadProgressHandler] = [:]
    private var flights: [String: Flight] = [:]
    private var stopping: Set<String> = []
    private var backgroundCompletion: (() -> Void)?

    override init() {
        root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Amber/Downloads/YouTubeRanges", isDirectory: true)
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 24 * 60 * 60
        configuration.waitsForConnectivity = true
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        super.init()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        DiskCache.allowLockedPlayback(root)
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
    }

    static func plan(for url: URL) -> Plan? {
        guard let host = url.host?.lowercased(), host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard let length = value("clen").flatMap({ Int64($0) }), length > 0, length <= maximumBytes else { return nil }
        let client = value("c")?.uppercased() ?? ""
        let narrow = client == "ANDROID_VR" || client.hasPrefix("TVHTML5_SIMPLY")
        let chunk: Int64 = narrow ? 512 * 1024 : 1024 * 1024
        let address = url.absoluteString
        let isVideo = address.range(of: "mime=video", options: .caseInsensitive) != nil || address.contains("itag=18")
        return Plan(length: length, chunk: chunk, ext: isVideo ? "mp4" : "m4a")
    }

    private static func parse(_ description: String?) -> (id: String, index: Int)? {
        guard let description, let separator = description.lastIndex(of: "#"),
              let index = Int(description[description.index(after: separator)...]) else { return nil }
        return (String(description[..<separator]), index)
    }

    private func directory(_ id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(key, isDirectory: true)
    }

    private func part(_ id: String, _ index: Int) -> URL {
        directory(id).appendingPathComponent("part-\(index)")
    }

    private func planFile(_ id: String) -> URL {
        directory(id).appendingPathComponent("plan.json")
    }

    private func output(_ id: String, _ plan: Plan) -> URL {
        directory(id).appendingPathComponent("audio").appendingPathExtension(plan.ext)
    }

    private func readPlan(_ id: String) -> Plan? {
        guard let data = try? Data(contentsOf: planFile(id)) else { return nil }
        return try? JSONDecoder().decode(Plan.self, from: data)
    }

    private func partSize(_ id: String, _ index: Int) -> Int64? {
        ((try? FileManager.default.attributesOfItem(atPath: part(id, index).path))?[.size] as? NSNumber)?.int64Value
    }

    func hasCompleted(id: String) -> Bool {
        guard let plan = readPlan(id) else { return false }
        return FileManager.default.fileExists(atPath: output(id, plan).path)
    }

    func restore(id: String, progress: @escaping DownloadProgressHandler) async throws -> String? {
        try await attach(id: id, request: nil, progress: progress)
    }

    func download(id: String, url: URL, headers: [String: String], allowsCellular: Bool,
                  progress: @escaping DownloadProgressHandler) async throws -> String {
        guard let plan = Self.plan(for: url) else { throw URLError(.unsupportedURL) }
        let request = Request(url: url, headers: headers, allowsCellular: allowsCellular, plan: plan)
        guard let path = try await attach(id: id, request: request, progress: progress) else { throw URLError(.unknown) }
        return path
    }

    private func makeTask(id: String, index: Int, request: Request) -> URLSessionDownloadTask {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.allHTTPHeaderFields = request.headers
        let start = request.plan.start(of: index)
        urlRequest.setValue("bytes=\(start)-\(start + request.plan.size(of: index) - 1)", forHTTPHeaderField: "Range")
        urlRequest.allowsCellularAccess = request.allowsCellular
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        let task = session.downloadTask(with: urlRequest)
        task.taskDescription = "\(id)#\(index)"
        return task
    }

    private func attach(id: String, request: Request?, progress: @escaping DownloadProgressHandler) async throws -> String? {
        while lock.withLock({ stopping.contains(id) }) { try await Task.sleep(for: .milliseconds(50)) }
        let tasks = await session.allTasks
        try Task.checkCancellation()
        var running = Set<Int>()
        for task in tasks where task.state == .running || task.state == .suspended {
            if let parsed = Self.parse(task.taskDescription), parsed.id == id { running.insert(parsed.index) }
        }
        if let stored = readPlan(id), FileManager.default.fileExists(atPath: output(id, stored).path) {
            return output(id, stored).path
        }
        let plan: Plan
        if let request { plan = request.plan }
        else if let stored = readPlan(id) { plan = stored }
        else { return nil }
        if let stored = readPlan(id), stored != plan { try? FileManager.default.removeItem(at: directory(id)) }
        try? FileManager.default.createDirectory(at: directory(id), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(plan) { try? data.write(to: planFile(id), options: .atomic) }
        var written: [Int: Int64] = [:]
        var missing: [Int] = []
        for index in 0..<plan.count {
            if partSize(id, index) == plan.size(of: index) { written[index] = plan.size(of: index) }
            else if !running.contains(index) { missing.append(index) }
        }
        if request == nil && !missing.isEmpty { return nil }
        let completedBytes = written.values.reduce(0, +)
        let pending = missing
        let alreadyRunning = !running.isEmpty
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                guard waiters[id] == nil else {
                    lock.unlock(); continuation.resume(throwing: URLError(.requestBodyStreamExhausted)); return
                }
                guard !Task.isCancelled else {
                    lock.unlock(); continuation.resume(throwing: CancellationError()); return
                }
                stopping.remove(id)
                waiters[id] = continuation
                progressHandlers[id] = progress
                flights[id] = Flight(plan: plan, written: written)
                lock.unlock()
                var created: [URLSessionDownloadTask] = []
                if let request {
                    for index in pending { created.append(makeTask(id: id, index: index, request: request)) }
                }
                for task in created { task.resume() }
                progress(completedBytes, plan.length)
                if created.isEmpty && !alreadyRunning { finishIfComplete(id: id) }
                if Task.isCancelled { pause(id: id) }
            }
        } onCancel: { self.pause(id: id) }
    }

    func pause(id: String) { stop(id: id, discard: false) }

    func cancel(id: String) { stop(id: id, discard: true) }

    private func stop(id: String, discard: Bool) {
        lock.withLock { _ = stopping.insert(id) }
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            progressHandlers[id] = nil
            flights[id] = nil
            return waiters.removeValue(forKey: id)
        }
        waiter?.resume(throwing: CancellationError())
        Task {
            let tasks = await session.allTasks
            for task in tasks where Self.parse(task.taskDescription)?.id == id { task.cancel() }
            lock.withLock { _ = stopping.remove(id) }
            if discard { finish(id: id) }
        }
    }

    func finish(id: String) {
        try? FileManager.default.removeItem(at: directory(id))
    }

    private func fail(id: String, error: Error) {
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            progressHandlers[id] = nil
            flights[id] = nil
            return waiters.removeValue(forKey: id)
        }
        Task {
            let tasks = await session.allTasks
            for task in tasks where Self.parse(task.taskDescription)?.id == id { task.cancel() }
        }
        waiter?.resume(throwing: error)
    }

    private func finishIfComplete(id: String) {
        guard let plan = lock.withLock({ flights[id]?.plan }) ?? readPlan(id) else { return }
        for index in 0..<plan.count where partSize(id, index) != plan.size(of: index) { return }
        let destination = output(id, plan)
        let temporary = directory(id).appendingPathComponent("assembling")
        do {
            try? FileManager.default.removeItem(at: temporary)
            guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw URLError(.cannotCreateFile) }
            let handle = try FileHandle(forWritingTo: temporary)
            do {
                for index in 0..<plan.count {
                    let data = try Data(contentsOf: part(id, index), options: .mappedIfSafe)
                    try handle.write(contentsOf: data)
                }
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            for index in 0..<plan.count { try? FileManager.default.removeItem(at: part(id, index)) }
            DiskCache.allowLockedPlayback(destination)
        } catch {
            fail(id: id, error: error)
            return
        }
        let waiter = lock.withLock { () -> CheckedContinuation<String, Error>? in
            progressHandlers[id] = nil
            flights[id] = nil
            return waiters.removeValue(forKey: id)
        }
        waiter?.resume(returning: destination.path)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let parsed = Self.parse(downloadTask.taskDescription) else { return }
        let id = parsed.id
        let index = parsed.index
        guard let plan = lock.withLock({ flights[id]?.plan }) ?? readPlan(id) else { return }
        do {
            guard let response = downloadTask.response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if [403, 404, 410].contains(response.statusCode) { throw Refused(status: response.statusCode) }
            let expected = plan.size(of: index)
            let isWhole = plan.count == 1
            guard response.statusCode == 206 || (response.statusCode == 200 && isWhole) else { throw URLError(.badServerResponse) }
            if let kind = response.mimeType?.lowercased(), kind.hasPrefix("text/") || kind.contains("json") {
                throw URLError(.cannotParseResponse)
            }
            if response.statusCode == 206 {
                let header = response.value(forHTTPHeaderField: "Content-Range") ?? ""
                let pieces = header.replacingOccurrences(of: "bytes ", with: "").split(whereSeparator: { $0 == "-" || $0 == "/" })
                guard pieces.count == 3, let first = Int64(pieces[0]), let last = Int64(pieces[1]), let total = Int64(pieces[2]),
                      first == plan.start(of: index), last - first + 1 == expected, total == plan.length else {
                    throw URLError(.badServerResponse)
                }
            }
            let bytes = ((try FileManager.default.attributesOfItem(atPath: location.path))[.size] as? NSNumber)?.int64Value ?? 0
            guard bytes == expected else { throw URLError(.networkConnectionLost) }
            let destination = part(id, index)
            try FileManager.default.createDirectory(at: directory(id), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            fail(id: id, error: error)
            return
        }
        lock.withLock {
            if var flight = flights[id] {
                flight.written[index] = plan.size(of: index)
                flight.inflight[index] = nil
                flights[id] = flight
            }
        }
        finishIfComplete(id: id)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let parsed = Self.parse(task.taskDescription) else { return }
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled { return }
        fail(id: parsed.id, error: error)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let parsed = Self.parse(downloadTask.taskDescription) else { return }
        let report = lock.withLock { () -> (DownloadProgressHandler, Int64, Int64)? in
            guard var flight = flights[parsed.id] else { return nil }
            flight.inflight[parsed.index] = totalBytesWritten
            let now = ProcessInfo.processInfo.systemUptime
            guard now - flight.lastReport >= 0.25 else {
                flights[parsed.id] = flight
                return nil
            }
            flight.lastReport = now
            flights[parsed.id] = flight
            guard let handler = progressHandlers[parsed.id] else { return nil }
            return (handler, flight.received, flight.plan.length)
        }
        if let report { report.0(report.1, report.2) }
    }

    func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
        guard identifier == Self.sessionIdentifier else { completion(); return }
        lock.withLock { backgroundCompletion = completion }
        _ = session
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = lock.withLock { () -> (() -> Void)? in
            defer { backgroundCompletion = nil }
            return backgroundCompletion
        }
        Task { @MainActor in
            await DownloadStore.shared.waitUntilReady()
            DownloadStore.shared.networkPolicyChanged()
            completion?()
        }
    }
}
