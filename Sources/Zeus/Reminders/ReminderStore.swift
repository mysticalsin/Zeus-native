import EventKit
import ZeusCore

/// Saves timed reminders into the default Reminders list with an alarm at the due time (EventKit).
/// Nothing here runs at launch: the `EKEventStore` is built and access asked for only when a timed reminder is about to be saved,
/// through the normal macOS consent sheet. The `ReminderStoring` protocol keeps tests off the real store.
final class EventKitReminderStore: ReminderStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var cached: EKEventStore?

    private var store: EKEventStore {
        lock.withLock {
            if let cached { return cached }
            let made = EKEventStore()
            cached = made
            return made
        }
    }

    /// Reads the status only; a notDetermined status builds no store and shows no sheet.
    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func requestAccess() async -> ReminderAccess {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        if status == .fullAccess { return .granted }
        if status == .denied { return .denied }
        if status == .restricted { return .restricted }
        // Not decided yet: this is the one place the system consent sheet can appear.
        let granted = (try? await store.requestFullAccessToReminders()) ?? false
        if granted {
            store.reset()
            return .granted
        }
        return EKEventStore.authorizationStatus(for: .reminder) == .restricted ? .restricted : .denied
    }

    func add(_ reminder: TimedReminder) async throws {
        let store = store
        guard let list = store.defaultCalendarForNewReminders() else { throw ReminderStoreError.noDefaultList }
        let item = EKReminder(eventStore: store)
        item.title = reminder.title
        item.calendar = list
        // Gregorian with only the fields a due date needs: the machine's calendar (Buddhist, Japanese) would store a wrong year.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var due = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.due)
        due.calendar = calendar
        due.timeZone = calendar.timeZone
        item.dueDateComponents = due
        item.addAlarm(EKAlarm(absoluteDate: reminder.alarmAt))
        do {
            try store.save(item, commit: true)
        } catch {
            throw ReminderStoreError.saveFailed(error.localizedDescription)
        }
    }
}
