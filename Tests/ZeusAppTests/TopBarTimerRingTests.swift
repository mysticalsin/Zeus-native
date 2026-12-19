import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Records what the timer ring asks of the OS; never touches a real notification centre.
private final class AppFakeTimerNotifier: TimerNotifying, @unchecked Sendable {
    private let lock = NSLock()
    private var _scheduled: [TimeInterval] = []
    private var _cancelled = 0

    var scheduled: [TimeInterval] { lock.withLock { _scheduled } }
    var cancelled: Int { lock.withLock { _cancelled } }

    func requestAuthorization() async -> Bool { true }
    func schedule(id: String, title: String, body: String, after seconds: TimeInterval) async throws {
        lock.withLock { _scheduled.append(seconds) }
    }
    func cancel(id: String) { lock.withLock { _cancelled += 1 } }
}

/// Re-review 4: changing the notch timer is what moves the notification, so the wiring itself is tested.
@MainActor
struct TopBarTimerRingTests {
    private func model(_ notifier: AppFakeTimerNotifier) -> (TopBarModel, TimerRingController) {
        let ring = TimerRingController(notifier: notifier)
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "zeus.timer-ring.\(UUID().uuidString)")!
        return (TopBarModel(defaults: defaults, timerRing: ring), ring)
    }

    @Test func theNotchTimerMovesTheNotificationThroughItsInjectedController() async {
        let notifier = AppFakeTimerNotifier()
        let (topBar, ring) = model(notifier)
        topBar.focus.startTimer(seconds: 600)
        await ring.idle()
        #expect(notifier.scheduled.count == 1)
        topBar.focus.extend()
        await ring.idle()
        #expect(notifier.scheduled.count == 2)
        topBar.focus.stop()
        await ring.idle()
        #expect(notifier.cancelled == 1)
    }
}
