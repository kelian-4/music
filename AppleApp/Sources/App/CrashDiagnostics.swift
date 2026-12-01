import Foundation
import Darwin
import os
import SwiftUI
#if os(iOS)
import UIKit
import MetricKit
#endif

nonisolated(unsafe) private var crashFileDescriptor: Int32 = -1
nonisolated(unsafe) private var crashFrames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 96)

private func writeLiteral(_ fd: Int32, _ text: StaticString) {
    _ = write(fd, text.utf8Start, text.utf8CodeUnitCount)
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

#if os(iOS)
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
        }
        installHandlers()
        MXMetricManager.shared.add(self)
        note("launch \(appVersion())")
    }

    func setForeground(_ active: Bool) {
        defaults.set(active, forKey: foregroundKey)
        note(active ? "foreground" : "background")
        heartbeat?.invalidate()
        heartbeat = nil
        if active {
            heartbeat = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                self?.note("alive, memory \(Self.footprintMB()) MB, available \(Self.availableMB()) MB")
            }
        }
    }

    func note(_ text: String) {
        let line = "\(stamp(Date())) \(text)\n"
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

    private func installHandlers() {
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
            signal(number, handleFatalSignal)
        }
    }

    private func archivePreviousCrash() {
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
            out += String((try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8))?.prefix(60_000) ?? "")
            out += "\n"
        }
        out += "\n== Last breadcrumbs ==\n"
        let crumbs = ((try? String(contentsOf: breadcrumbURL, encoding: .utf8)) ?? "").split(separator: "\n").suffix(250)
        out += crumbs.joined(separator: "\n")
        out += "\n"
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
                ShareLink(item: url) {
                    SettingsLine(
                        glyph: .export,
                        title: "Crash Report",
                        subtitle: "Share the log of the last unexpected closes"
                    ) {
                        EmptyView()
                    }
                }
                .buttonStyle(.plain)
            } else {
                SettingsLine(glyph: .export, title: "Crash Report", subtitle: "Preparing") {
                    EmptyView()
                }
            }
        }
        .task { url = CrashDiagnostics.shared.reportURL() }
    }
}
#else
final class CrashDiagnostics: @unchecked Sendable {
    static let shared = CrashDiagnostics()
    func start() {}
    func setForeground(_ active: Bool) {}
    func note(_ text: String) {}
}

struct DiagnosticsShareRow: View {
    var body: some View { EmptyView() }
}
#endif
