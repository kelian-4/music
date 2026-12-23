import Foundation
import Darwin
import os
import SwiftUI
import UIKit
import MetricKit

private final class WatchState: @unchecked Sendable {
    var stalledSince: CFAbsoluteTime?
    var samples = 0
}

nonisolated(unsafe) private var crashFileDescriptor: Int32 = -1
nonisolated(unsafe) private var crashFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 96)

private func writeLiteral(_ fd: Int32, _ text: StaticString) {
    _ = write(fd, text.utf8Start, text.utf8CodeUnitCount)
}

nonisolated(unsafe) private var stallFileDescriptor: Int32 = -1
nonisolated(unsafe) private var stallFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 96)
nonisolated(unsafe) private var mainThreadHandle: pthread_t?
nonisolated(unsafe) private var lastMainTick: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
nonisolated(unsafe) private var appInForeground = false

private func handleStallSignal(_ signalNumber: Int32) {
    let fd = stallFileDescriptor
    guard fd >= 0 else { return }
    writeLiteral(fd, "\n--- main thread stack while stalled ---\n")
    let count = backtrace(stallFrames, 96)
    backtrace_symbols_fd(stallFrames, count, fd)
}

private func handleFatalSignal(_ signalNumber: Int32) {
    let fd = crashFileDescriptor
    if fd >= 0 {
        writeLiteral(fd, "\n--- fatal signal ---\n")
        switch signalNumber {
        case SIGABRT: writeLiteral(fd, "SIGABRT (abort, uncaught error or failed assertion)\n")
        case SIGSEGV: writeLiteral(fd, "SIGSEGV (invalid memory access)\n")
        case SIGBUS: writeLiteral(fd, "SIGBUS (invalid memory access)\n")
        case SIGILL: writeLiteral(fd, "SIGILL (Swift runtime trap)\n")
        case SIGTRAP: writeLiteral(fd, "SIGTRAP (Swift runtime trap)\n")
        default: writeLiteral(fd, "SIGFPE (arithmetic error)\n")
        }
        let count = backtrace(crashFrames, 96)
        backtrace_symbols_fd(crashFrames, count, fd)
        fsync(fd)
    }
    signal(signalNumber, SIG_DFL)
    raise(signalNumber)
}

final class CrashDiagnostics: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = CrashDiagnostics()

    private let directory: URL
    private let queue = DispatchQueue(label: "amber.diagnostics", qos: .utility)
    private let defaults = UserDefaults.standard
    private let foregroundKey = "diagnostics.foreground"
    private let launchKey = "diagnostics.lastLaunch"
    private var heartbeat: Timer?
    private let startedAt = Date()

    private override init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("Diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        super.init()
    }

    private var breadcrumbURL: URL { directory.appendingPathComponent("breadcrumbs.log") }
    private var crashURL: URL { directory.appendingPathComponent("crash-current.txt") }
    private var stallURL: URL { directory.appendingPathComponent("stall-current.txt") }
    private var historyURL: URL { directory.appendingPathComponent("history.txt") }

    func start() {
        queue.sync {
            trimBreadcrumbs()
            archivePreviousCrash()
            if defaults.bool(forKey: foregroundKey) {
                let last = defaults.object(forKey: launchKey) as? Date
                let line = "\(stamp(Date())) previous run ended while the app was in the foreground (started \(last.map(stamp) ?? "?")): crash, memory kill or force quit\n"
                append(line, to: historyURL)
            }
            defaults.set(Date(), forKey: launchKey)
            FileManager.default.createFile(atPath: crashURL.path, contents: nil)
            crashFileDescriptor = open(crashURL.path, O_WRONLY | O_APPEND)
            FileManager.default.createFile(atPath: stallURL.path, contents: nil)
            stallFileDescriptor = open(stallURL.path, O_WRONLY | O_APPEND)
        }
        mainThreadHandle = pthread_self()
        installHandlers()
        startWatchdog()
        MXMetricManager.shared.add(self)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.note("MEMORY WARNING, memory \(Self.footprintMB()) MB, available \(Self.availableMB()) MB")
        }
        note("launch \(appVersion())")
    }

    func setForeground(_ active: Bool) {
        appInForeground = active
        lastMainTick = CFAbsoluteTimeGetCurrent()
        defaults.set(active, forKey: foregroundKey)
        note(active ? "foreground" : "background")
        heartbeat?.invalidate()
        heartbeat = nil
        if active {
            heartbeat = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                self?.note("alive, memory \(Self.footprintMB()) MB, available \(Self.availableMB()) MB")
            }
        }
    }

    func note(_ text: String) {
        let suffix = text.contains("memory") ? "" : " [\(Self.footprintMB()) MB]"
        let line = "\(stamp(Date())) \(text)\(suffix)\n"
        queue.async { [self] in append(line, to: breadcrumbURL) }
    }

    func reportURL() -> URL {
        let text = queue.sync { buildReport() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Amber-diagnostics.txt")
        try? text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        queue.async { [self] in
            for payload in payloads {
                let json = String(data: payload.jsonRepresentation(), encoding: .utf8) ?? ""
                let name = "metrickit-\(Int(Date().timeIntervalSince1970)).json"
                try? json.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
        }
    }

    private var watchdog: DispatchSourceTimer?

    private func startWatchdog() {
        let tick = Timer(timeInterval: 0.5, repeats: true) { _ in lastMainTick = CFAbsoluteTimeGetCurrent() }
        RunLoop.main.add(tick, forMode: .common)
        let source = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "amber.watchdog", qos: .userInteractive))
        let state = WatchState()
        source.schedule(deadline: .now() + 2, repeating: 1)
        source.setEventHandler { [weak self] in
            let now = CFAbsoluteTimeGetCurrent()
            guard appInForeground else { state.stalledSince = nil; state.samples = 0; return }
            let idle = now - lastMainTick
            if idle > 2 {
                if state.stalledSince == nil {
                    state.stalledSince = now - idle
                    self?.note("main thread stalled for \(Int(idle)) s")
                }
                if state.samples < 4, let handle = mainThreadHandle {
                    state.samples += 1
                    pthread_kill(handle, SIGUSR1)
                }
            } else if let began = state.stalledSince {
                self?.note("main thread recovered after \(Int(now - began)) s")
                state.stalledSince = nil
                state.samples = 0
            }
        }
        source.resume()
        watchdog = source
    }

    private func installHandlers() {
        let altSize = 128 * 1024
        var altStack = stack_t()
        altStack.ss_sp = UnsafeMutableRawPointer.allocate(byteCount: altSize, alignment: 16)
        altStack.ss_size = altSize
        altStack.ss_flags = 0
        sigaltstack(&altStack, nil)
        signal(SIGUSR1, handleStallSignal)
        NSSetUncaughtExceptionHandler { exception in
            let text = "\n--- uncaught exception ---\n\(exception.name.rawValue): \(exception.reason ?? "")\n\(exception.callStackSymbols.joined(separator: "\n"))\n"
            let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let url = base.appendingPathComponent("Diagnostics/crash-current.txt")
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(text.utf8))
                try? handle.close()
            }
        }
        for number in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE] {
            var action = sigaction()
            action.__sigaction_u.__sa_handler = handleFatalSignal
            action.sa_flags = SA_ONSTACK
            sigemptyset(&action.sa_mask)
            sigaction(number, &action, nil)
        }
    }

    private func archivePreviousCrash() {
        if let stall = try? String(contentsOf: stallURL, encoding: .utf8), stall.contains("main thread stack") {
            append("\(stamp(Date())) main thread stalls recorded by the previous run:\n\(stall)\n", to: historyURL)
        }
        guard let data = try? Data(contentsOf: crashURL), !data.isEmpty,
              let text = String(data: data, encoding: .utf8) else { return }
        append("\(stamp(Date())) crash recorded by the previous run:\n\(text)\n", to: historyURL)
        try? FileManager.default.removeItem(at: crashURL)
    }

    private func trimBreadcrumbs() {
        guard let data = try? Data(contentsOf: breadcrumbURL), data.count > 80_000 else { return }
        try? data.suffix(40_000).write(to: breadcrumbURL)
    }

    private func append(_ text: String, to url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        handle.seekToEndOfFile()
        handle.write(Data(text.utf8))
        try? handle.close()
    }

    private func buildReport() -> String {
        var out = "Amber diagnostics\n\(appVersion())\n"
        out += "iOS \(UIDevice.current.systemVersion), \(UIDevice.current.model)\n"
        out += "Memory now: \(Self.footprintMB()) MB, available \(Self.availableMB()) MB\n\n"
        out += "== Previous runs ==\n"
        out += (try? String(contentsOf: historyURL, encoding: .utf8)) ?? "none recorded\n"
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in files.sorted() where name.hasPrefix("metrickit-") {
            out += "\n== \(name) ==\n"
            out += Self.summary(of: directory.appendingPathComponent(name))
            out += "\n"
        }
        if let stall = try? String(contentsOf: stallURL, encoding: .utf8), stall.contains("main thread stack") {
            out += "\n== Main thread stalls in this run ==\n\(stall)\n"
        }
        out += "\n== Last breadcrumbs ==\n"
        let crumbs = ((try? String(contentsOf: breadcrumbURL, encoding: .utf8)) ?? "").split(separator: "\n").suffix(250)
        out += crumbs.joined(separator: "\n")
        out += "\n"
        return out
    }

    private static func summary(of url: URL) -> String {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String((try? String(contentsOf: url, encoding: .utf8))?.prefix(20_000) ?? "")
        }
        var out = "\(root["timeStampBegin"] as? String ?? "?") -> \(root["timeStampEnd"] as? String ?? "?")\n"
        for (kind, value) in root {
            guard let entries = value as? [[String: Any]] else { continue }
            for entry in entries.prefix(5) {
                out += "\n[\(kind)]\n"
                let meta = entry["diagnosticMetaData"] as? [String: Any] ?? [:]
                for key in meta.keys.sorted() {
                    out += "\(key): \(meta[key] ?? "")\n"
                }
                let tree = entry["callStackTree"] as? [String: Any]
                let stacks = tree?["callStacks"] as? [[String: Any]] ?? []
                let attributed = stacks.filter { $0["threadAttributed"] as? Bool == true }
                for stack in (attributed.isEmpty ? Array(stacks.prefix(1)) : attributed) {
                    var frame = (stack["callStackRootFrames"] as? [[String: Any]])?.first
                    var depth = 0
                    while let current = frame, depth < 120 {
                        let binary = current["binaryName"] as? String ?? current["binaryUUID"] as? String ?? "?"
                        out += "\(depth) \(binary) + \(current["offsetIntoBinaryTextSegment"] ?? "?")\n"
                        let children = current["subFrames"] as? [[String: Any]] ?? []
                        frame = children.max { ($0["sampleCount"] as? Int ?? 0) < ($1["sampleCount"] as? Int ?? 0) }
                        depth += 1
                    }
                }
            }
        }
        return out
    }

    private func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private func appVersion() -> String {
        let info = Bundle.main.infoDictionary
        return "Amber \(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }

    private static func footprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    private static func availableMB() -> Int {
        Int(os_proc_available_memory() / 1_048_576)
    }
}

struct DiagnosticsShareRow: View {
    @State private var url: URL?

    var body: some View {
        Group {
            if let url {
                ShareLink(item: url) { Label("Share Diagnostic Report", systemImage: "square.and.arrow.up") }
            } else {
                Label("Preparing", systemImage: "square.and.arrow.up").foregroundStyle(.secondary)
            }
        }
        .task { url = CrashDiagnostics.shared.reportURL() }
    }
}
