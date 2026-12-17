import Foundation

public enum ReminderAccess: Equatable, Sendable {
    case granted
    case denied
    case restricted
}

public enum ReminderStoreError: Error, Equatable, Sendable {
    case noDefaultList
    case saveFailed(String)
}

/// A reminder ready for the store: the alarm fires at `alarmAt`, which is the due time.
public struct TimedReminder: Equatable, Sendable {
    public let title: String
    public let due: Date
    public let alarmAt: Date

    public init(title: String, due: Date) {
        self.title = title
        self.due = due
        alarmAt = due
    }
}

/// The Reminders list. The EventKit implementation lives in the app; tests use a fake that never touches a real store.
public protocol ReminderStoring: Sendable {
    /// True once the user has already allowed Reminders. Reads the status only; never prompts.
    var hasAccess: Bool { get }
    /// Asks the OS for access. The first call shows the system consent sheet; later calls return the stored answer.
    func requestAccess() async -> ReminderAccess
    /// Saves into the default list with an alarm at `alarmAt`.
    func add(_ reminder: TimedReminder) async throws
}

/// Local notifications for timers. The UserNotifications implementation lives in the app.
public protocol TimerNotifying: Sendable {
    func requestAuthorization() async -> Bool
    func schedule(id: String, title: String, body: String, after seconds: TimeInterval) async throws
    func cancel(id: String)
}

/// Carries out a `ReminderPlan` against a store. Returns a problem to say, or nil when it worked.
/// Access is requested only here, when a timed reminder is about to be made: never at launch, never for a to-do or a timer.
/// A timer's notification is not made here: `TimerRingController` keeps it in step with the notch timer.
public enum ReminderRunner {
    /// One timer at a time, as in the notch: a new timer replaces the pending notification.
    public static let timerNotificationID = "zeus.timer"

    public static func perform(_ plan: ReminderPlan, store: any ReminderStoring) async -> String? {
        let french = plan.isFrench
        switch plan.action {
        case .todo:
            return nil
        case .timer:
            // The notification follows the notch timer (`TimerRingController`), so a plan has nothing to report.
            return nil
        case .timedReminder(let title, let due):
            let access = store.hasAccess ? ReminderAccess.granted : await store.requestAccess()
            switch access {
            case .granted: break
            case .denied:
                return french ? "L'accès aux Rappels est désactivé. Autorise-le dans Réglages Système, Confidentialité et sécurité."
                              : "Reminders access is off. Allow it in System Settings, Privacy and Security."
            case .restricted:
                return french ? "L'accès aux Rappels est restreint sur ce Mac." : "Reminders access is restricted on this Mac."
            }
            do {
                try await store.add(TimedReminder(title: title, due: due))
            } catch ReminderStoreError.noDefaultList {
                return french ? "Je n'ai trouvé aucune liste dans Rappels." : "I couldn't find a Reminders list to save it in."
            } catch {
                return french ? "Je n'ai pas pu enregistrer ce rappel." : "I couldn't save that reminder."
            }
            return nil
        }
    }
}
