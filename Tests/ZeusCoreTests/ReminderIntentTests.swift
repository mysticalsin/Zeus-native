import Foundation
import Testing
@testable import ZeusCore

/// The local-rules stage: the timed forms route to the reminder plan, the untimed forms stay today's to-do rule.
struct ReminderIntentTests {
    private let zone = ReminderClock.zone("America/Toronto")
    private var now: Date { ReminderClock.date("2026-12-16 10:00", zone) }

    private func parse(_ text: String) -> FastIntent? { FastIntent.parse(text, now: now, timeZone: zone) }

    @Test func timedEnglishRequestsRouteToTheReminderPlan() {
        #expect(parse("remind me to call Mom at 7") == .timedReminder("remind me to call Mom at 7"))
        #expect(parse("remind me in 20 minutes to check the oven") == .timedReminder("remind me in 20 minutes to check the oven"))
        #expect(parse("remind me tomorrow at 9 to send the deck") == .timedReminder("remind me tomorrow at 9 to send the deck"))
        #expect(parse("Hey Zeus, remind me to call Mom at 7pm please") == .timedReminder("remind me to call Mom at 7pm"))
    }

    @Test func timedFrenchRequestsRouteToTheReminderPlan() {
        #expect(parse("rappelle-moi d'appeler maman à 19h") == .timedReminder("rappelle-moi d'appeler maman à 19h"))
        #expect(parse("rappelle-moi dans 20 minutes de vérifier le four") == .timedReminder("rappelle-moi dans 20 minutes de vérifier le four"))
        #expect(parse("rappelle-moi demain à 9h d'envoyer la présentation") == .timedReminder("rappelle-moi demain à 9h d'envoyer la présentation"))
    }

    @Test func theUntimedFormsAreUnchanged() {
        #expect(parse("remind me to call Mom") == .addTodos(["call Mom"]))
        #expect(parse("remind me to call Mom on Friday") == .addTodos(["call Mom on Friday"]))
        #expect(parse("rappelle-moi d'appeler maman") == .addTodos(["appeler maman"]))
        #expect(parse("add buy milk tomorrow to my to-do") == .addTodos(["buy milk tomorrow"]))
        #expect(parse("remind me to buy 20 minutes of parking") == .addTodos(["buy 20 minutes of parking"]))
    }

    @Test func timerPhrasesGiveATimer() {
        #expect(parse("set a timer for 10 minutes") == .timer(seconds: 600))
        #expect(parse("minuteur 10 minutes") == .timer(seconds: 600))
        #expect(parse("mets un minuteur de 5 minutes") == .timer(seconds: 300))
        #expect(parse("timer 90 seconds") == .timer(seconds: 90))
    }

    @Test func theReminderHasItsOwnIntentLabelAndStaysOutOfTheEngineLabels() {
        #expect(FastIntent.timedReminder("remind me to call Mom at 7").intentLabel == "reminder.timed")
        #expect(!FastIntent.actionableLabels.contains("reminder.timed"))
    }

    @Test func anEngineThatCallsATimedReminderATodoStillGetsTheTimedReminder() {
        let said = "remind me to call Mom at 7"
        #expect(FastIntent.fromEngine(label: "todo.add", utterance: said) == .timedReminder(said))
        #expect(FastIntent.fromEngine(label: "todo.add", utterance: "remind me to call Mom") == .addTodos(["call Mom"]))
    }

    /// Review finding 9: a question after the lead is not a reminder or a timer.
    @Test func aQuestionAfterTheLeadStaysOutOfTheReminderIntent() {
        let tz = ReminderClock.zone("America/Toronto")
        #expect(FastIntent.parse("remind me what's in 10 minutes on my calendar", now: ReminderClock.date("2026-12-16 10:00", tz), timeZone: tz) == nil)
    }

    /// Review finding 15: the locale is injected, not read from the machine.
    @Test func theIntentTakesItsLocaleFromTheCaller() {
        let tz = ReminderClock.zone("America/Toronto")
        let intent = FastIntent.parse("remind me to call Mom at 7", now: ReminderClock.date("2026-12-16 10:00", tz), timeZone: tz,
                                      locale: Locale(identifier: "en_US_POSIX"))
        #expect(intent == .timedReminder("remind me to call Mom at 7"))
    }
}
