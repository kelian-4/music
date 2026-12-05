import Foundation
import UserNotifications
#if os(iOS)
import UIKit
#endif

@MainActor
enum DownloadNotifier {
    private static var saved = 0
    private static var askedThisLaunch = false

    static func requestAuthorizationIfNeeded() {
        guard !askedThisLaunch else { return }
        askedThisLaunch = true
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert])
        }
    }

    static func songSaved() {
        saved += 1
    }

    static func queueDrained() {
        let count = saved
        saved = 0
        guard count > 0 else { return }
        #if os(iOS)
        guard UIApplication.shared.applicationState != .active else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = count == 1 ? "Download complete" : "\(count) downloads complete"
            content.body = "Ready to play offline in Amber."
            content.interruptionLevel = .passive
            let request = UNNotificationRequest(identifier: "app.amber.downloads.finished", content: content, trigger: nil)
            try? await center.add(request)
        }
        #endif
    }
}
