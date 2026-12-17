import Foundation
import Testing
@testable import ZeusCore

/// Review findings: when unsure the reader returns no time (the words fall through) and never guesses a wrong one.
struct ReminderReviewTests {
    private func parse(_ text: String, now: String = "2026-12-16 10:00", zone: String = "America/Toronto") -> ReminderParse.Result? {
        let tz = ReminderClock.zone(zone)
        return ReminderParse.parse(text, now: ReminderClock.date(now, tz), locale: Locale(identifier: "en_US"), timeZone: tz)
    }

    private func local(_ result: ReminderParse.Result?, _ zone: String = "America/Toronto") -> String? {
        result?.due.map { ReminderClock.local($0, ReminderClock.zone(zone)) }
    }

    /// Both the reader and the plan must agree: no time means today's untimed to-do, or nothing at all.
    private func noTime(_ text: String, now: String = "2026-12-16 10:00", sourceLocation: SourceLocation = #_sourceLocation) {
        let result = parse(text, now: now)
        #expect(result?.due == nil, "\"\(text)\" must carry no time, got \(String(describing: local(result)))", sourceLocation: sourceLocation)
        let tz = ReminderClock.zone("America/Toronto")
        let plan = ReminderPlan.make(text, now: ReminderClock.date(now, tz), locale: Locale(identifier: "en_US"), timeZone: tz)
        if case .timedReminder? = plan?.action { Issue.record("\"\(text)\" must not become a timed reminder", sourceLocation: sourceLocation) }
        if case .timer? = plan?.action { Issue.record("\"\(text)\" must not become a timer", sourceLocation: sourceLocation) }
    }

    // 1. A bare "at N" is a time only at the end, after the lead, beside a day or part of the day, or before to/that/de/pour.
    @Test func aNumberAfterAtInsideTheTaskIsNotAClockTime() {
        noTime("remind me to look at 3 options")
        noTime("rappelle-moi que Marie a 3 enfants")
        noTime("rappelle-moi de regarder a 3 reprises le film")
        noTime("remind me to read chapter 2 at 5 minutes a time")
    }

    @Test func aBareNumberStillCountsAtTheEdgesOfTheSentence() {
        #expect(local(parse("remind me to call Mom at 7")) == "2026-12-16 19:00:00")
        #expect(local(parse("remind me to call Mom at 7 please")) == "2026-12-16 19:00:00")
        #expect(local(parse("remind me at 7 to call Mom")) == "2026-12-16 19:00:00")
        #expect(local(parse("remind me to call Mom at 9 tomorrow")) == "2026-12-17 09:00:00")
        #expect(local(parse("remind me to call Mom at 7 in the evening")) == "2026-12-16 19:00:00")
        #expect(local(parse("remind me to call Mom at 7 that she asked")) == "2026-12-16 19:00:00")
    }

    // 2. h-forms need a marker or a day beside them.
    @Test func anHFormInsideATitleIsNotAClockTime() {
        noTime("remind me to watch the 2h documentary")
        noTime("rappelle-moi de regarder le documentaire de 2h sur la mer")
        noTime("remind me to watch the 7pm news and tell Sam")
    }

    @Test func anHFormWithAMarkerOrADayStillCounts() {
        #expect(local(parse("remind me to leave at 19h")) == "2026-12-16 19:00:00")
        #expect(local(parse("rappelle-moi demain 9h d'envoyer le dossier")) == "2026-12-17 09:00:00")
        #expect(local(parse("rappelle-moi pour 19h d'appeler maman")) == "2026-12-16 19:00:00")
    }

    // 3. Evening and night readings of a bare hour.
    @Test func tonightAtTwelveIsMidnightAndTonightAtTwoFallsThrough() {
        #expect(local(parse("remind me tonight at 12 to lock up")) == "2026-12-17 00:00:00")
        noTime("remind me tonight at 2 to lock up")
        noTime("remind me tonight at 5 to lock up")
        #expect(local(parse("remind me tonight at 9 to lock up")) == "2026-12-16 21:00:00")
        noTime("rappelle-moi ce soir a 2 de fermer", now: "2026-12-16 10:00")
    }

    // 4. An explicit today that is already past does not roll to tomorrow.
    @Test func anExplicitTodayAlreadyPastFallsThrough() {
        noTime("remind me today at 9am to file", now: "2026-12-16 10:00")
        noTime("remind me tonight to lock up", now: "2026-12-16 21:00")
        noTime("remind me this morning to stretch", now: "2026-12-16 14:00")
        noTime("remind me this afternoon at 2pm to call", now: "2026-12-16 15:00")
        noTime("rappelle-moi ce soir de sortir le chien", now: "2026-12-16 20:00")
        #expect(local(parse("remind me to file at 9am", now: "2026-12-16 10:00")) == "2026-12-17 09:00:00")
    }

    // 5. A day span with a clock is combined, or nothing.
    @Test func inTwoDaysAtNineKeepsTheClock() {
        #expect(local(parse("remind me in 2 days at 9am to file")) == "2026-12-18 09:00:00")
        #expect(local(parse("rappelle-moi dans 2 jours à 9h de payer")) == "2026-12-18 09:00:00")
        noTime("remind me in 5 minutes tomorrow to stretch")
        noTime("remind me in 3 hours at 9am to stretch")
    }

    // 6. "1 h 30" is one hour thirty.
    @Test func aTrailingMinuteCountAfterAnHourIsTaken() {
        #expect(local(parse("rappelle-moi dans 1 h 30 de ranger")) == "2026-12-16 11:30:00")
        #expect(parse("rappelle-moi dans 1 h 30 de ranger")?.task == "ranger")
        #expect(local(parse("rappelle-moi dans 1 heure 30 de ranger")) == "2026-12-16 11:30:00")
        #expect(parse("rappelle-moi dans 1 heure 30 de ranger")?.task == "ranger")
        #expect(local(parse("remind me in 1 hour 30 to stand up")) == "2026-12-16 11:30:00")
        #expect(parse("remind me in 1 hour 30 to stand up")?.task == "stand up")
        #expect(local(parse("remind me in 2 hours 15 minutes to stand up")) == "2026-12-16 12:15:00")
    }

    // 9. Questions are not reminders.
    @Test func aQuestionAfterTheLeadIsNotAReminder() {
        for text in ["remind me what's in 10 minutes on my calendar", "remind me when the build finishes at 5", "remind me how long 20 minutes is",
                     "remind me why I set this for 7pm", "remind me who is coming at 7", "remind me if it rains tomorrow at 9",
                     "rappelle-moi quand le train part à 19h", "rappelle-moi pourquoi j'ai noté 7h", "rappelle-moi qui vient demain à 9h"] {
            #expect(parse(text) == nil, "\(text)")
        }
        let tz = ReminderClock.zone("America/Toronto")
        #expect(FastIntent.parse("remind me what's in 10 minutes on my calendar", now: ReminderClock.date("2026-12-16 10:00", tz), timeZone: tz) == nil)
    }

    // 10. Hours that are a guess on a later day fall through; French h-forms are 24-hour.
    @Test func aBareHourOnALaterDayFallsThroughUnlessItIsAMorningHour() {
        noTime("remind me tomorrow at 6 to run")
        noTime("remind me on friday at 8 to run")
        noTime("remind me tomorrow at 3 to run")
        #expect(local(parse("remind me tomorrow at 9 to send the deck")) == "2026-12-17 09:00:00")
        #expect(local(parse("remind me tomorrow at 6pm to run")) == "2026-12-17 18:00:00")
        #expect(local(parse("remind me on friday at 8am to run")) == "2026-12-18 08:00:00")
    }

    @Test func frenchHFormsAreTwentyFourHour() {
        #expect(local(parse("rappelle-moi d'appeler maman à 7h")) == "2026-12-17 07:00:00")
        #expect(local(parse("rappelle-moi d'appeler maman à 7 heures")) == "2026-12-17 07:00:00")
        #expect(local(parse("rappelle-moi demain à 6h de courir")) == "2026-12-17 06:00:00")
        #expect(local(parse("rappelle-moi lundi à 8h de rendre le rapport")) == "2026-12-21 08:00:00")
        #expect(local(parse("rappelle-moi d'appeler maman à 12h")) == "2026-12-16 12:00:00")
    }

    // 14. "next <weekday>" later in the same week is ambiguous.
    @Test func nextFridayWhenFridayIsStillThisWeekFallsThrough() {
        noTime("remind me next friday at 3pm to call", now: "2026-12-17 10:00")
        noTime("remind me next friday at 3pm to call", now: "2026-12-16 10:00")
        #expect(local(parse("remind me next monday at 9 to plan", now: "2026-12-16 10:00")) == "2026-12-21 09:00:00")
        #expect(local(parse("remind me friday at 3pm to call", now: "2026-12-17 10:00")) == "2026-12-18 15:00:00")
    }

    // 15. The locale is injected, not read from the machine.
    @Test func theIntentTakesItsLocaleFromTheCaller() {
        let tz = ReminderClock.zone("America/Toronto")
        let intent = FastIntent.parse("remind me to call Mom at 7", now: ReminderClock.date("2026-12-16 10:00", tz), timeZone: tz,
                                      locale: Locale(identifier: "en_US_POSIX"))
        #expect(intent == .timedReminder("remind me to call Mom at 7"))
    }
}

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
        #expect(notifier.cancelled == [ReminderRunner.timerNotificationID, ReminderRunner.timerNotificationID])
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
        let problem = await ReminderRunner.perform(plan, store: FakeReminderStore(), timers: FakeTimerNotifier(allowed: false))
        #expect(problem == nil)
        #expect(plan.spoken == "Timer set for 10 minutes.")
    }
}
