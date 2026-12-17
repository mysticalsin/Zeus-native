import Foundation
import Testing
@testable import ZeusCore

/// 7 and 8: the timer's notification follows the notch timer from one place and never reports a problem.
struct TimerRingTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func timer(_ seconds: TimeInterval) -> FocusTimer {
        var timer = FocusTimer()
        timer.startTimer(seconds: seconds, at: t0)
        return timer
    }

    @Test func aNewPlainTimerSchedulesOneRingAtItsEnd() {
        var sync = TimerRingSync()
        let running = timer(600)
        #expect(sync.next(for: running, now: t0) == .schedule(after: 600, endsAt: t0.addingTimeInterval(600), length: 600))
        #expect(sync.next(for: running, now: t0.addingTimeInterval(1)) == nil)
    }

    @Test func plusFiveMinutesMovesTheRing() {
        var sync = TimerRingSync()
        var running = timer(600)
        _ = sync.next(for: running, now: t0)
        running.extend(at: t0.addingTimeInterval(60))
        #expect(sync.next(for: running, now: t0.addingTimeInterval(60)) == .schedule(after: 840, endsAt: t0.addingTimeInterval(900), length: 900))
    }

    @Test func pauseCancelsAndResumeSchedulesTheRemainingTime() {
        var sync = TimerRingSync()
        var running = timer(600)
        _ = sync.next(for: running, now: t0)
        running.pause(at: t0.addingTimeInterval(100))
        #expect(sync.next(for: running, now: t0.addingTimeInterval(100)) == .cancel)
        running.resume(at: t0.addingTimeInterval(400))
        #expect(sync.next(for: running, now: t0.addingTimeInterval(400)) == .schedule(after: 500, endsAt: t0.addingTimeInterval(900), length: 600))
    }

    @Test func stopCancels() {
        var sync = TimerRingSync()
        var running = timer(600)
        _ = sync.next(for: running, now: t0)
        running.stop()
        #expect(sync.next(for: running, now: t0.addingTimeInterval(5)) == .cancel)
        #expect(sync.next(for: running, now: t0.addingTimeInterval(6)) == nil)
    }

    @Test func startingAFocusRoundOverATimerCancelsTheRing() {
        var sync = TimerRingSync()
        var running = timer(600)
        _ = sync.next(for: running, now: t0)
        // beginFocus: a plain timer is stopped, then a focus round starts.
        running.stop()
        running.start(.focus, at: t0.addingTimeInterval(10))
        #expect(sync.next(for: running, now: t0.addingTimeInterval(10)) == .cancel)
    }

    @Test func aFocusRoundOrAnIdleTimerNeverRings() {
        var sync = TimerRingSync()
        var focus = FocusTimer()
        #expect(sync.next(for: focus, now: t0) == nil)
        focus.start(.focus, at: t0)
        #expect(sync.next(for: focus, now: t0) == nil)
    }

    @Test func theControllerFollowsTheTimerThroughPlusFivePauseAndStop() async {
        let notifier = FakeTimerNotifier()
        let ring = TimerRingController(notifier: notifier)
        var running = timer(600)
        ring.apply(running, now: t0)
        running.extend(at: t0.addingTimeInterval(60))
        ring.apply(running, now: t0.addingTimeInterval(60))
        running.pause(at: t0.addingTimeInterval(100))
        ring.apply(running, now: t0.addingTimeInterval(100))
        running.stop()
        ring.apply(running, now: t0.addingTimeInterval(120))
        await ring.idle()
        #expect(notifier.scheduled.map(\.seconds) == [600, 840])
        #expect(notifier.scheduled.allSatisfy { $0.id == ReminderRunner.timerNotificationID })
        #expect(notifier.scheduled.first?.body.contains("10 minutes") == true)
        // Pause cancels; the stop that follows finds nothing pending, so it does not cancel again.
        #expect(notifier.cancelled == [ReminderRunner.timerNotificationID])
    }

    @Test func deniedNotificationsScheduleNothingAndSayNothing() async {
        let notifier = FakeTimerNotifier(allowed: false)
        let ring = TimerRingController(notifier: notifier)
        ring.apply(timer(600), now: t0)
        await ring.idle()
        #expect(notifier.authCalls == 1)
        #expect(notifier.scheduled.isEmpty)
    }

    @Test func aNotifierThatThrowsDoesNotStopLaterChanges() async {
        let notifier = FakeTimerNotifier(throwing: true)
        let ring = TimerRingController(notifier: notifier)
        var running = timer(600)
        ring.apply(running, now: t0)
        running.stop()
        ring.apply(running, now: t0.addingTimeInterval(5))
        await ring.idle()
        #expect(notifier.scheduled.isEmpty)
        #expect(notifier.cancelled == [ReminderRunner.timerNotificationID])
    }

    @Test func theTimerPlanItselfNeverReportsANotificationProblem() async {
        let tz = ReminderClock.zone("America/Toronto")
        let plan = ReminderPlan.make("set a timer for 10 minutes", now: ReminderClock.date("2026-12-16 10:00", tz), locale: Locale(identifier: "en_US"), timeZone: tz)!
        let problem = await ReminderRunner.perform(plan, store: FakeReminderStore())
        #expect(problem == nil)
        #expect(plan.spoken == "Timer set for 10 minutes.")
    }

    // Re-review 5: the timer is not saved, so a notification left from a previous run is cancelled once at launch.
    @Test func clearingStaleDropsTheLeftoverNotificationWithoutAnyTimer() async {
        let notifier = FakeTimerNotifier()
        let ring = TimerRingController(notifier: notifier)
        ring.clearStale()
        await ring.idle()
        #expect(notifier.cancelled == [ReminderRunner.timerNotificationID])
        #expect(notifier.scheduled.isEmpty)
    }

    // Final check: after the launch cancel nothing is pending, so the same running timer is scheduled again.
    @Test func clearingStaleForgetsWhatWasScheduled() async {
        let notifier = FakeTimerNotifier()
        let ring = TimerRingController(notifier: notifier)
        let running = timer(600)
        ring.apply(running, now: t0)
        ring.clearStale()
        ring.apply(running, now: t0.addingTimeInterval(1))
        await ring.idle()
        #expect(notifier.scheduled.count == 2)
        #expect(notifier.cancelled == [ReminderRunner.timerNotificationID])
    }
}
