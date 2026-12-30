import Foundation

/// Decides what the timer's local notification should do each time the notch timer changes.
/// One place owns the notification: a new timer, "+5 min", pause, resume, stop and a focus round all reach it as a change of
/// the `FocusTimer`, so the ring can never be left at a stale time.
public struct TimerRingSync: Sendable {
    public enum Action: Equatable, Sendable {
        case schedule(after: TimeInterval, endsAt: Date, length: TimeInterval)
        case cancel
    }

    /// The end time the pending notification was last scheduled for.
    private var scheduledEnd: Date?

    public init() {}

    /// What to do now, or nil when the pending notification already matches the timer.
    /// Only a running plain timer rings; a focus round, a rest, a pause and an idle timer do not.
    public mutating func next(for timer: FocusTimer, now: Date) -> Action? {
        guard timer.isPlainTimer, timer.isRunning, let end = timer.endsAt else {
            guard scheduledEnd != nil else { return nil }
            scheduledEnd = nil
            return .cancel
        }
        if let scheduledEnd, abs(scheduledEnd.timeIntervalSince(end)) < 0.5 { return nil }
        scheduledEnd = end
        return .schedule(after: max(1, end.timeIntervalSince(now)), endsAt: end, length: timer.phaseLength)
    }
}

/// Applies `TimerRingSync` actions to a notifier, one at a time and in order. Best effort: notifications that are off, an
/// unbundled app or a scheduling error leave the notch timer untouched and say nothing.
public final class TimerRingController: @unchecked Sendable {
    private let notifier: any TimerNotifying
    private let french: Bool
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var sync = TimerRingSync()
    private var tail: Task<Void, Never>?

    public init(notifier: any TimerNotifying, french: Bool = false, now: @escaping @Sendable () -> Date = { Date() }) {
        self.notifier = notifier
        self.french = french
        self.now = now
    }

    /// Call after every change of the timer.
    public func apply(_ timer: FocusTimer, now: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        guard let action = sync.next(for: timer, now: now) else { return }
        enqueue(action)
    }

    /// The timer is not saved across a relaunch, so a notification left from the previous run would still ring with no timer to
    /// cancel it. Call once at launch.
    public func clearStale() {
        lock.lock()
        defer { lock.unlock() }
        sync = TimerRingSync()   // nothing is pending any more, so the same running timer would be scheduled again
        enqueue(.cancel)
    }

    /// Caller holds `lock`.
    private func enqueue(_ action: TimerRingSync.Action) {
        let previous = tail
        let notifier = notifier
        let french = french
        let clock = now
        tail = Task {
            await previous?.value
            switch action {
            case .cancel:
                notifier.cancel(id: ReminderRunner.timerNotificationID)
            case .schedule(let seconds, _, let length):
                let beforeAuth = clock()
                guard await notifier.requestAuthorization() else { return }
                let authDelay = max(0, clock().timeIntervalSince(beforeAuth))
                let remaining = authDelay >= 0.5 ? (seconds - authDelay) : seconds
                guard remaining > 0 else { return }
                let text = ReminderPlan.durationText(Int(length.rounded()), french: french)
                try? await notifier.schedule(id: ReminderRunner.timerNotificationID,
                                             title: french ? "Minuteur terminé" : "Timer done",
                                             body: french ? "Ton minuteur de \(text) est terminé." : "Your timer for \(text) is up.",
                                             after: remaining)
            }
        }
    }

    /// Waits until every change so far has reached the notifier. For tests and shutdown.
    public func idle() async {
        let current = lock.withLock { tail }
        await current?.value
    }
}
