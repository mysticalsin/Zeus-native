import Foundation
import UserNotifications
import ZeusCore

/// Rings a timer as a local notification (`UNTimeIntervalNotificationTrigger`), so it still sounds when the notch is closed.
/// Like the rest of the app's notification code it does nothing outside a real `.app` bundle (`swift test`, snapshots).
final class UserNotificationTimer: TimerNotifying, @unchecked Sendable {
    private var isBundled: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    func requestAuthorization() async -> Bool {
        guard isBundled else { return false }
        let center = UNUserNotificationCenter.current()
        switch await center.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        @unknown default:
            return false
        }
    }

    func schedule(id: String, title: String, body: String, after seconds: TimeInterval) async throws {
        guard isBundled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // No sound: while Zeus runs, the notch cue rings. A banner alone is enough for a background app.
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        // The same id replaces the earlier timer's notification: one timer at a time, as in the notch.
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(id: String) {
        guard isBundled else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }
}
