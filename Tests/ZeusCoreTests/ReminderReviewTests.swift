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
        #expect(local(parse("rappelle-moi d'appeler maman à 7h", now: "2026-12-16 06:00")) == "2026-12-16 07:00:00")
        #expect(local(parse("rappelle-moi d'appeler maman à 7 heures", now: "2026-12-16 06:00")) == "2026-12-16 07:00:00")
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

    // Re-review 1: an h-form with a part of the day goes through the part table.
    @Test func anHFormWithAPartOfTheDayUsesThePartTable() {
        #expect(local(parse("rappelle-moi demain soir à 8h de sortir le chien")) == "2026-12-17 20:00:00")
        #expect(local(parse("rappelle-moi d'appeler maman à 7h du soir")) == "2026-12-16 19:00:00")
        #expect(local(parse("rappelle-moi ce soir à 8h de fermer")) == "2026-12-16 20:00:00")
        #expect(local(parse("rappelle-moi demain à 8h de courir")) == "2026-12-17 08:00:00")
        noTime("rappelle-moi demain soir à 3h de dormir")
        noTime("rappelle-moi ce soir à 12h de fermer")
        noTime("rappelle-moi demain soir à 12h de fermer")
    }

    // Re-review 2: "pour" marks only a 12-23 h-form or one with minutes.
    @Test func pourOnlyMarksALongHFormOrOneWithMinutes() {
        noTime("rappelle-moi de réserver une table pour 4")
        noTime("rappelle-moi de réserver une table pour 4 personnes")
        noTime("rappelle-moi de mettre le plat au four pour 2h")
        noTime("rappelle-moi de sortir pour 7h")
        noTime("rappelle-moi de sortir le plat du four pour 1h30", now: "2026-12-16 00:10")
        noTime("rappelle-moi de sortir le plat du four pour 4h30", now: "2026-12-16 00:10")
        #expect(local(parse("rappelle-moi pour 7h30 d'appeler maman", now: "2026-12-16 06:00")) == "2026-12-16 07:30:00")
        #expect(local(parse("rappelle-moi pour 19h d'appeler maman")) == "2026-12-16 19:00:00")
    }

    // Re-review 3: a morning h-form with no day that is already past is colloquially the evening, so: no time.
    @Test func aMorningHFormAlreadyPastTodayGivesNoTime() {
        noTime("rappelle-moi d'appeler maman à 7h")
        noTime("rappelle-moi d'appeler maman à 7 heures")
        #expect(local(parse("rappelle-moi d'appeler maman à 19h")) == "2026-12-16 19:00:00")
        #expect(local(parse("rappelle-moi demain à 7h de courir")) == "2026-12-17 07:00:00")
    }

    // Re-review 7 and 8.
    @Test func aNumberBeforeToAndMoreQuestionWordsGiveNoTime() {
        noTime("remind me to look at 3 to 5 options")
        noTime("remind me whats on my calendar at 7")
        noTime("rappelle-moi est-ce que le train part à 19h")
        noTime("rappelle-moi qu'est-ce qu'on mange à 19h")
        #expect(local(parse("remind me at 7 to call Mom")) == "2026-12-16 19:00:00")
    }
}
