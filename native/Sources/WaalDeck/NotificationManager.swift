import Foundation
import UserNotifications
import WaalDeckCore

enum NotificationManager {
    private static var hasBundleIdentifier: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    static func requestAuthorizationIfBundled() {
        guard hasBundleIdentifier else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notifyCrash(event: ServerCrashEvent) {
        let title = "WaalDeck — \(event.serverName)"
        let body: String
        if event.crashLoopPaused {
            body = "Auto-restart dijeda karena crash berulang (exit \(event.exitCode))."
        } else if event.autoRestart {
            body = "Berhenti dengan kode \(event.exitCode). Menjalankan auto-restart..."
        } else {
            body = "Berhenti tiba-tiba (exit code \(event.exitCode))."
        }

        if hasBundleIdentifier {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            let req = UNNotificationRequest(
                identifier: "waaldeck-crash-\(event.serverId)-\(Date().timeIntervalSince1970)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(req)
            return
        }

        // Unbundled `swift run` fallback via osascript so UNUserNotificationCenter never crashes
        let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "display notification \"\(escapedBody)\" with title \"\(escapedTitle)\""

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}
