import Foundation
import Testing
@testable import ZeusCore

struct ReminderPlanTests {
    private let zone = ReminderClock.zone("America/Toronto")
    private var now: Date { ReminderClock.date("2026-12-16 10:00", zone) }

    private func plan(_ text: String) -> ReminderPlan? {
        ReminderPlan.make(text, now: now, locale: Locale(identifier: "en_US"), timeZone: zone)
    }

    private func due(_ local: String) -> Date { ReminderClock.date(local, zone) }

    // MARK: Which action

    @Test func aTimedRequestBecomesATimedReminder() {
        #expect(plan("remind me to call Mom at 7")?.action == .timedReminder(title: "call Mom", due: due("2026-12-16 19:00")))
        #expect(plan("remind me in 20 minutes to check the oven")?.action == .timedReminder(title: "check the oven", due: due("2026-12-16 10:20")))
        #expect(plan("remind me tomorrow at 9 to send the deck")?.action == .timedReminder(title: "send the deck", due: due("2026-12-17 09:00")))
        #expect(plan("rappelle-moi d'appeler maman à 19h")?.action == .timedReminder(title: "appeler maman", due: due("2026-12-16 19:00")))
        #expect(plan("rappelle-moi dans 20 minutes de vérifier le four")?.action == .timedReminder(title: "vérifier le four", due: due("2026-12-16 10:20")))
    }

    @Test func aTimerRequestBecomesATimer() {
        #expect(plan("set a timer for 10 minutes")?.action == .timer(seconds: 600))
        #expect(plan("minuteur 10 minutes")?.action == .timer(seconds: 600))
        #expect(plan("mets un minuteur de 5 minutes")?.action == .timer(seconds: 300))
        #expect(plan("timer 90 seconds")?.action == .timer(seconds: 90))
        #expect(plan("a 25 minute timer")?.action == .timer(seconds: 1500))
        #expect(plan("start a timer for an hour")?.action == .timer(seconds: 3600))
        #expect(plan("set a timer for 2 hours 30 minutes")?.action == .timer(seconds: 9000))
        #expect(plan("lance un minuteur de 20 minutes")?.action == .timer(seconds: 1200))
    }

    @Test func noTimeKeepsTodaysTodoBehaviour() {
        #expect(plan("remind me to call Mom")?.action == .todo("call Mom"))
        #expect(plan("rappelle-moi d'appeler maman")?.action == .todo("appeler maman"))
        // A day with no clock keeps the day in the words, exactly as the to-do rule does today.
        #expect(plan("remind me to call Mom on Friday")?.action == .todo("call Mom on Friday"))
        #expect(plan("remind me to call Mom at 25")?.action == .todo("call Mom at 25"))
    }

    @Test func nothingElseIsOurs() {
        for text in ["open Spotify", "what is the timer", "set a timer", "set a timer for 0 minutes", "timer for 2 days", "cancel the timer",
                     "how long is a 10 minute timer", "remind me", "remind me at 7"] {
            #expect(plan(text) == nil, "\(text)")
        }
    }

    // MARK: What is said back

    @Test func theConfirmationNamesTheTaskAndTheTime() {
        #expect(plan("remind me to call Mom at 7")?.spoken == "Reminder set for 7 PM today: call Mom.")
        #expect(plan("remind me to call Mom at 7:30")?.spoken == "Reminder set for 7:30 PM today: call Mom.")
        #expect(plan("remind me tomorrow at 9 to send the deck")?.spoken == "Reminder set for 9 AM tomorrow: send the deck.")
        #expect(plan("remind me to call Ana on Friday at 3pm")?.spoken == "Reminder set for 3 PM Friday: call Ana.")
        #expect(plan("remind me in 20 minutes to check the oven")?.spoken == "Reminder set in 20 minutes: check the oven.")
        #expect(plan("remind me in an hour to take the pizza out")?.spoken == "Reminder set in 1 hour: take the pizza out.")
        #expect(plan("remind me in 3 days to renew")?.spoken == "Reminder set in 3 days: renew.")
    }

    @Test func theFrenchConfirmationIsFrench() {
        #expect(plan("rappelle-moi d'appeler maman à 19h30")?.spoken == "Rappel programmé à 19 h 30 aujourd'hui : appeler maman.")
        #expect(plan("rappelle-moi demain à 9h d'envoyer la présentation")?.spoken == "Rappel programmé à 9 h demain : envoyer la présentation.")
        #expect(plan("rappelle-moi dans 20 minutes de vérifier le four")?.spoken == "Rappel programmé dans 20 minutes : vérifier le four.")
        #expect(plan("rappelle-moi lundi à 8h de rendre le rapport")?.spoken == "Rappel programmé à 8 h lundi : rendre le rapport.")
        #expect(plan("minuteur 10 minutes")?.spoken == "Minuteur réglé sur 10 minutes.")
        #expect(plan("rappelle-moi d'appeler maman")?.isFrench == true)
        #expect(plan("remind me to call Mom")?.isFrench == false)
    }

    @Test func theTimerConfirmationSaysTheLength() {
        #expect(plan("set a timer for 10 minutes")?.spoken == "Timer set for 10 minutes.")
        #expect(plan("timer 90 seconds")?.spoken == "Timer set for 1 minute 30 seconds.")
        #expect(plan("start a timer for an hour")?.spoken == "Timer set for 1 hour.")
    }
}
