import Foundation
import Testing
@testable import ZeusCore

/// Fake-clock table for the reminder time reader. Every row names its own "now" and time zone, so nothing here
/// reads the real clock. Today in the table is Wednesday 16 December 2026 unless a row says otherwise.
enum ReminderClock {
    static func zone(_ id: String) -> TimeZone { TimeZone(identifier: id)! }

    private static func formatter(_ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }

    /// "2026-12-16 10:00" or "2026-12-16 10:00:30", read in `zone`.
    static func date(_ local: String, _ zone: TimeZone) -> Date {
        let full = local.count == 16 ? local + ":00" : local
        return formatter(zone).date(from: full)!
    }

    static func local(_ date: Date, _ zone: TimeZone) -> String { formatter(zone).string(from: date) }
}

struct ReminderRow: Sendable {
    let text: String
    let task: String
    /// Local due time in the row's zone, or nil when the words carry no time.
    let due: String?
    var now = "2026-12-16 10:00"
    var zone = "America/Toronto"
    var hasClock = true
}

struct ReminderParseTests {
    private func run(_ row: ReminderRow) -> ReminderParse.Result? {
        let tz = ReminderClock.zone(row.zone)
        return ReminderParse.parse(row.text, now: ReminderClock.date(row.now, tz),
                                   locale: Locale(identifier: row.text.lowercased().contains("rappelle") ? "fr_FR" : "en_US"), timeZone: tz)
    }

    private func check(_ rows: [ReminderRow], _ label: String) {
        for row in rows {
            guard let result = run(row) else {
                Issue.record("\(label): nothing parsed for \"\(row.text)\"")
                continue
            }
            let tz = ReminderClock.zone(row.zone)
            let expected = row.due.map { $0.count == 16 ? $0 + ":00" : $0 }
            #expect(result.task == row.task, "\(label) task for \"\(row.text)\"")
            #expect(result.due.map { ReminderClock.local($0, tz) } == expected, "\(label) due for \"\(row.text)\"")
            #expect(result.hasClock == (row.due == nil ? false : row.hasClock), "\(label) clock flag for \"\(row.text)\"")
        }
    }

    // MARK: English

    @Test func englishClockTimesPickTheNextOccurrenceStillAhead() {
        check([
            ReminderRow(text: "remind me to call Mom at 7", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to call Mom at 7pm", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to call Mom at 7 pm", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to call Mom at 19h", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to call Mom at 19:30", task: "call Mom", due: "2026-12-16 19:30"),
            ReminderRow(text: "remind me to call Mom at 7:30", task: "call Mom", due: "2026-12-16 19:30"),
            ReminderRow(text: "remind me at 7 to call Mom", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "Remind me to call Mom AT 7PM.", task: "call Mom", due: "2026-12-16 19:00"),
            ReminderRow(text: "set a reminder for 5pm to email Sam", task: "email Sam", due: "2026-12-16 17:00"),
            ReminderRow(text: "remind me to take the pills at 6", task: "take the pills", due: "2026-12-16 18:00"),
            ReminderRow(text: "remind me to take the pills at 6", task: "take the pills", due: "2026-12-16 06:00", now: "2026-12-16 05:00"),
            ReminderRow(text: "remind me to buy milk at noon", task: "buy milk", due: "2026-12-16 12:00"),
            ReminderRow(text: "remind me to stretch at 7 in the evening", task: "stretch", due: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to call Mom at 7 in the morning", task: "call Mom", due: "2026-12-17 07:00"),
        ], "clock")
    }

    @Test func aPastTimeTodayRollsToTheNextOccurrence() {
        check([
            ReminderRow(text: "remind me to pay rent at 9am", task: "pay rent", due: "2026-12-17 09:00"),
            ReminderRow(text: "remind me to pay rent at 9:00", task: "pay rent", due: "2026-12-16 21:00"),
            ReminderRow(text: "remind me to call Mom at 7", task: "call Mom", due: "2026-12-17 07:00", now: "2026-12-16 20:00"),
            ReminderRow(text: "remind me to call Mom at 7pm", task: "call Mom", due: "2026-12-17 19:00", now: "2026-12-16 20:00"),
            ReminderRow(text: "remind me to leave at 19h", task: "leave", due: "2026-12-17 19:00", now: "2026-12-16 19:00"),
            ReminderRow(text: "remind me to leave at 11:55 pm", task: "leave", due: "2026-12-16 23:55", now: "2026-12-16 23:50"),
            ReminderRow(text: "remind me to leave at 11:55 pm", task: "leave", due: "2026-12-17 23:55", now: "2026-12-16 23:56"),
            ReminderRow(text: "remind me to leave on wednesday at 3pm", task: "leave", due: "2026-12-16 15:00"),
            ReminderRow(text: "remind me to leave on wednesday at 3pm", task: "leave", due: "2026-12-23 15:00", now: "2026-12-16 16:00"),
        ], "roll")
    }

    @Test func relativeTimesCountFromNow() {
        check([
            ReminderRow(text: "remind me in 20 minutes to check the oven", task: "check the oven", due: "2026-12-16 10:20"),
            ReminderRow(text: "remind me in an hour to take the pizza out", task: "take the pizza out", due: "2026-12-16 11:00"),
            ReminderRow(text: "remind me in half an hour to stretch", task: "stretch", due: "2026-12-16 10:30"),
            ReminderRow(text: "remind me in 2 hours and 15 minutes to check email", task: "check email", due: "2026-12-16 12:15"),
            ReminderRow(text: "remind me to check the oven in 90 seconds", task: "check the oven", due: "2026-12-16 10:01:30"),
            ReminderRow(text: "remind me in 3 days to renew the passport", task: "renew the passport", due: "2026-12-19 10:00"),
            ReminderRow(text: "remind me in twenty minutes to stir", task: "stir", due: "2026-12-16 10:20"),
        ], "relative")
    }

    @Test func daysAndDayPartsGetTheirOwnDefaultHour() {
        check([
            ReminderRow(text: "remind me tomorrow at 9 to send the deck", task: "send the deck", due: "2026-12-17 09:00"),
            ReminderRow(text: "remind me to send the deck tomorrow at 9am", task: "send the deck", due: "2026-12-17 09:00"),
            ReminderRow(text: "remind me to water the plants tonight", task: "water the plants", due: "2026-12-16 20:00"),
            ReminderRow(text: "remind me tomorrow morning to run", task: "run", due: "2026-12-17 09:00"),
            ReminderRow(text: "remind me to call Ana on Friday at 3pm", task: "call Ana", due: "2026-12-18 15:00"),
            ReminderRow(text: "remind me to call Ana friday at 3", task: "call Ana friday at 3", due: nil),
            ReminderRow(text: "remind me on monday at 8 to submit the timesheet", task: "on monday at 8 to submit the timesheet", due: nil),
            ReminderRow(text: "remind me next monday at 9 to plan the week", task: "plan the week", due: "2026-12-21 09:00"),
            ReminderRow(text: "remind me today at 5pm to leave", task: "leave", due: "2026-12-16 17:00"),
        ], "days")
    }

    @Test func midnightAndTheCalendarEdges() {
        check([
            ReminderRow(text: "remind me to stretch at midnight", task: "stretch", due: "2026-12-17 00:00"),
            ReminderRow(text: "remind me to stretch at 12am", task: "stretch", due: "2026-12-17 00:00", now: "2026-12-16 23:50"),
            ReminderRow(text: "remind me in 2 minutes to stand up", task: "stand up", due: "2026-12-17 00:01", now: "2026-12-16 23:59"),
            ReminderRow(text: "remind me in 1 hour to stand up", task: "stand up", due: "2027-01-01 00:30", now: "2026-12-31 23:30"),
            ReminderRow(text: "remind me tomorrow at 9 to file", task: "file", due: "2027-01-01 09:00", now: "2026-12-31 22:00"),
            ReminderRow(text: "remind me tomorrow at 9 to file", task: "file", due: "2028-02-29 09:00", now: "2028-02-28 12:00"),
        ], "edges")
    }

    @Test func daylightSavingDaysKeepWallClockForDaysAndElapsedTimeForHours() {
        check([
            // Toronto springs forward on 14 March 2027 and falls back on 7 November 2027.
            ReminderRow(text: "remind me tomorrow at 9 to file", task: "file", due: "2027-03-14 09:00", now: "2027-03-13 22:00"),
            ReminderRow(text: "remind me in 8 hours to file", task: "file", due: "2027-03-14 07:00", now: "2027-03-13 22:00"),
            ReminderRow(text: "remind me in 1 day to file", task: "file", due: "2027-03-14 22:00", now: "2027-03-13 22:00"),
            ReminderRow(text: "remind me tomorrow at 9 to file", task: "file", due: "2027-11-07 09:00", now: "2027-11-06 22:00"),
            ReminderRow(text: "remind me in 24 hours to file", task: "file", due: "2027-11-07 21:00", now: "2027-11-06 22:00"),
            ReminderRow(text: "remind me in 1 day to file", task: "file", due: "2027-11-07 22:00", now: "2027-11-06 22:00"),
        ], "dst")
    }

    @Test func aTimeInTheSkippedSpringHourStillLandsAheadOnTheRightDay() throws {
        let tz = ReminderClock.zone("America/Toronto")
        let now = ReminderClock.date("2027-03-13 22:00", tz)
        let result = try #require(ReminderParse.parse("remind me tomorrow at 2:30 am to file", now: now, locale: Locale(identifier: "en_US"), timeZone: tz))
        let due = try #require(result.due)
        #expect(due > now)
        #expect(ReminderClock.local(due, tz).hasPrefix("2027-03-14 0"))
    }

    @Test func theTimeZoneDecidesWhatSevenMeans() throws {
        let instant = ReminderClock.date("2026-12-16 10:00", ReminderClock.zone("America/Toronto"))
        let toronto = try #require(ReminderParse.parse("remind me to call Mom at 7", now: instant, locale: Locale(identifier: "en_US"), timeZone: ReminderClock.zone("America/Toronto")))
        let paris = try #require(ReminderParse.parse("remind me to call Mom at 7", now: instant, locale: Locale(identifier: "en_US"), timeZone: ReminderClock.zone("Europe/Paris")))
        #expect(ReminderClock.local(try #require(toronto.due), ReminderClock.zone("America/Toronto")) == "2026-12-16 19:00:00")
        // 10:00 in Toronto is 16:00 in Paris, so the next 7 there is 19:00 Paris time.
        #expect(ReminderClock.local(try #require(paris.due), ReminderClock.zone("Europe/Paris")) == "2026-12-16 19:00:00")
        #expect(toronto.due != paris.due)
        check([
            ReminderRow(text: "remind me to call Mom at 7", task: "call Mom", due: "2026-12-17 07:00", now: "2026-12-16 20:00", zone: "Europe/Paris"),
            ReminderRow(text: "remind me to call Mom at 7", task: "call Mom", due: "2026-12-17 07:00", now: "2026-12-17 00:00", zone: "Asia/Tokyo"),
            ReminderRow(text: "remind me tomorrow at 9 to ship it", task: "ship it", due: "2026-12-17 09:00", now: "2026-12-16 12:00", zone: "America/Sao_Paulo"),
        ], "zones")
    }

    // MARK: French

    @Test func frenchPhrasesGiveTheSameAnswers() {
        check([
            ReminderRow(text: "rappelle-moi d'appeler maman à 19h", task: "appeler maman", due: "2026-12-16 19:00"),
            ReminderRow(text: "rappelle-moi d'appeler maman à 19h30", task: "appeler maman", due: "2026-12-16 19:30"),
            ReminderRow(text: "rappelle-moi d'appeler Léa à 7h", task: "appeler Léa", due: "2026-12-16 07:00", now: "2026-12-16 06:00"),
            ReminderRow(text: "rappelle-moi d'appeler le médecin à 7 heures", task: "appeler le médecin", due: "2026-12-16 07:00", now: "2026-12-16 06:00"),
            ReminderRow(text: "rappelle-moi dans 20 minutes de vérifier le four", task: "vérifier le four", due: "2026-12-16 10:20"),
            ReminderRow(text: "rappelle-moi dans une heure d'appeler Paul", task: "appeler Paul", due: "2026-12-16 11:00"),
            ReminderRow(text: "rappelle-moi dans une demi-heure de ranger", task: "ranger", due: "2026-12-16 10:30"),
            ReminderRow(text: "rappelle-moi dans 2 heures et demie de relire", task: "relire", due: "2026-12-16 12:30"),
            ReminderRow(text: "rappelle-moi demain à 9h d'envoyer la présentation", task: "envoyer la présentation", due: "2026-12-17 09:00"),
            ReminderRow(text: "rappelle-moi d'envoyer la présentation demain à 9h", task: "envoyer la présentation", due: "2026-12-17 09:00"),
            ReminderRow(text: "rappelle moi de sortir le chien ce soir", task: "sortir le chien", due: "2026-12-16 19:00"),
            ReminderRow(text: "rappelle-moi d'acheter du pain à midi", task: "acheter du pain", due: "2026-12-16 12:00"),
            ReminderRow(text: "rappelle-moi lundi à 8h de rendre le rapport", task: "rendre le rapport", due: "2026-12-21 08:00"),
            ReminderRow(text: "rappelle-moi demain matin de courir", task: "courir", due: "2026-12-17 09:00"),
            ReminderRow(text: "rappelle-moi après-demain à 10h de payer la facture", task: "payer la facture", due: "2026-12-18 10:00"),
            ReminderRow(text: "rappelle-moi à minuit de fermer le portail", task: "fermer le portail", due: "2026-12-17 00:00"),
            ReminderRow(text: "rappelle-moi d'appeler maman à 19h", task: "appeler maman", due: "2026-12-16 19:00", now: "2026-12-16 13:00", zone: "Europe/Paris"),
        ], "french")
    }

    // MARK: No time, and the day alone

    @Test func wordsWithoutATimeComeBackWithoutADueDate() {
        check([
            ReminderRow(text: "remind me to call Mom", task: "call Mom", due: nil),
            ReminderRow(text: "remind me to call Mom at 25", task: "call Mom at 25", due: nil),
            ReminderRow(text: "remind me to buy 20 minutes of parking", task: "buy 20 minutes of parking", due: nil),
            ReminderRow(text: "remind me to check the oven in the kitchen", task: "check the oven in the kitchen", due: nil),
            ReminderRow(text: "remind me to prep the morning report", task: "prep the morning report", due: nil),
            ReminderRow(text: "rappelle-moi d'appeler maman", task: "appeler maman", due: nil),
        ], "untimed")
    }

    @Test func aDayWithoutAClockIsADateNotATimedReminder() throws {
        check([
            ReminderRow(text: "remind me to call Mom on Friday", task: "call Mom", due: "2026-12-18 09:00", hasClock: false),
            ReminderRow(text: "rappelle-moi d'appeler maman vendredi", task: "appeler maman", due: "2026-12-18 09:00", hasClock: false),
            ReminderRow(text: "remind me to send the deck tomorrow", task: "send the deck", due: "2026-12-17 09:00", hasClock: false),
        ], "day only")
        let tz = ReminderClock.zone("America/Toronto")
        let result = try #require(ReminderParse.parse("remind me to call Mom on Friday", now: ReminderClock.date("2026-12-16 10:00", tz), locale: Locale(identifier: "en_US"), timeZone: tz))
        #expect(result.text == "call Mom on Friday")
    }

    @Test func notAReminderOrNoTaskIsNil() {
        let tz = ReminderClock.zone("America/Toronto")
        let now = ReminderClock.date("2026-12-16 10:00", tz)
        for text in ["open Spotify", "what time is it", "call Mom at 7", "remind me", "remind me at 7", "rappelle-moi", "set the volume to 7"] {
            #expect(ReminderParse.parse(text, now: now, locale: Locale(identifier: "en_US"), timeZone: tz) == nil, "\(text)")
        }
    }

    @Test func aDateTheReaderCannotReadGivesNoTimeInsteadOfTodayOrTomorrow() {
        let tz = ReminderClock.zone("America/Toronto")
        let now = ReminderClock.date("2026-12-16 10:00", tz)
        for text in [
            "remind me to call Mom on January 5 at 3pm", "remind me on the 5th of January at 3pm to call Mom",
            "remind me to call Mom Jan 5th at 15:00", "remind me on the 21st at 9am to pay rent",
            "remind me next week at 10am to call the bank", "remind me to call the bank on Friday next week at 10am",
            "remind me next month at 9am to renew", "remind me this weekend at 10am to water the plants",
            "remind me at the end of the month at 5pm to file", "remind me on 1/5 at 3pm to call Mom",
            "rappelle-moi le 5 janvier à 15h d'appeler maman", "rappelle-moi la semaine prochaine à 10h d'appeler la banque",
            "rappelle-moi le 1er à 9h de payer le loyer", "rappelle-moi le mois prochain à 9h de renouveler",
        ] {
            let result = ReminderParse.parse(text, now: now, locale: Locale(identifier: "en_US"), timeZone: tz)
            #expect(result != nil, "\(text)")
            #expect(result?.due == nil, "\(text)")
        }
    }

    @Test func monthAndOrdinalWordsThatAreNotADateStillKeepTheTime() {
        check([
            ReminderRow(text: "remind me at 3pm that I may be late", task: "I may be late", due: "2026-12-16 15:00"),
            ReminderRow(text: "remind me at 3pm to march the dog", task: "march the dog", due: "2026-12-16 15:00"),
            ReminderRow(text: "remind me at 3pm to water the 2nd floor plants", task: "water the 2nd floor plants", due: "2026-12-16 15:00"),
            ReminderRow(text: "remind me in 2 weeks to renew", task: "renew", due: "2026-12-30 10:00"),
            ReminderRow(text: "remind me tomorrow at 9am to review the January 5 notes", task: "review the January 5 notes", due: "2026-12-17 09:00"),
            ReminderRow(text: "remind me in 20 minutes to email next week's plan", task: "email next week's plan", due: "2026-12-16 10:20"),
        ], "not a date")
    }
}
