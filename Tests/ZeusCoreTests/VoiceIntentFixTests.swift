import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice intent fixes")
struct VoiceIntentFixTests {
    private let zone = TimeZone(secondsFromGMT: 0)!
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func aQuestionThatMentionsTimeOrDayReachesTheModel() {
        for phrase in [
            "what time is my meeting?", "what day is my dentist appointment?", "what time is it in Tokyo",
            "what day is the launch", "what's the date of the offsite", "tell me the time of my flight",
        ] {
            #expect(InstantTable.spokenAnswer(for: phrase, now: now, timeZone: zone) == nil, "\(phrase)")
        }
    }

    @Test func thePlainTimeAndDateQuestionsStillAnswerAtOnce() {
        for phrase in ["what time is it", "Hey Zeus, what time is it right now?", "what's the time", "can you tell me the time please", "current time"] {
            #expect(InstantTable.spokenAnswer(for: phrase, now: now, timeZone: zone) == "10:13 PM.", "\(phrase)")
        }
        for phrase in ["what day is it", "what day is it today?", "what's the date", "what's today's date", "what day is today"] {
            #expect(InstantTable.spokenAnswer(for: phrase, now: now, timeZone: zone) == "Tuesday, 14 November 2023.", "\(phrase)")
        }
    }

    @Test func aRoutineIsNeverAnsweredAheadByTheModel() {
        #expect(!AheadBrain.canStart("every weekday at 8, summarize my calendar"))
        #expect(AheadBrain.canStart("give me everything you know about Rust"))
    }

    @Test func theSavedCardSpeaksTheMinutes() {
        #expect(RoutineSavedDraw.whenLine(daily: true, hour: 8, minute: 30) == "Every day at 8:30 AM")
        #expect(RoutineSavedDraw.whenLine(daily: false, hour: 17, minute: 5) == "Weekdays at 5:05 PM")
    }

    // MARK: Routines (CORE-2, CORE-3)

    @Test func wordsThatOnlyContainEveryOrDailyAreNotARoutine() {
        for phrase in [
            "give me everything you know about Rust", "does everyone like jazz",
            "give me a daily briefing", "what should I eat every day", "why does it rain every day at noon",
            "I check the news every now and then", "explain weekday traffic",
        ] {
            #expect(RoutineVoiceParse.parse(phrase) == nil, "\(phrase)")
        }
    }

    @Test func aScheduleFormStillSavesARoutine() throws {
        let weekday = try #require(RoutineVoiceParse.parse("every weekday at 8, summarize my calendar"))
        #expect(weekday.schedule == RoutineSchedule(days: .weekdays, hour: 8, minute: 0))
        #expect(weekday.prompt == "summarize my calendar")
        let daily = try #require(RoutineVoiceParse.parse("daily at 9 summarize my inbox"))
        #expect(daily.schedule == RoutineSchedule(days: .daily, hour: 9, minute: 0))
        #expect(daily.prompt == "summarize my inbox")
        #expect(RoutineVoiceParse.parse("every day summarize my mail")?.schedule.hour == 8)
    }

    @Test func amPmAndMinutesAreReadAndTheScheduleLeavesThePrompt() throws {
        let cases: [(String, Int, Int, String)] = [
            ("every day at 5 pm summarize mail", 17, 0, "summarize mail"),
            ("every day at 5pm summarize mail", 17, 0, "summarize mail"),
            ("every day at 5 p.m. summarize mail", 17, 0, "summarize mail"),
            ("every weekday at 8:30 summarize my calendar", 8, 30, "summarize my calendar"),
            ("every day at 12 am back up notes", 0, 0, "back up notes"),
            ("every day at noon check the weather", 12, 0, "check the weather"),
            ("summarize Slack, Mail and Teams every day at 6 in the evening", 18, 0, "summarize Slack, Mail and Teams"),
            ("every evening at 7 review my day", 19, 0, "review my day"),
        ]
        for (phrase, hour, minute, prompt) in cases {
            let parsed = try #require(RoutineVoiceParse.parse(phrase), "\(phrase)")
            #expect(parsed.schedule.hour == hour, "\(phrase)")
            #expect(parsed.schedule.minute == minute, "\(phrase)")
            #expect(parsed.prompt == prompt, "\(phrase)")
        }
    }

    // MARK: Wake word while Zeus itself is recording (VOICE-8)

    @Test func theWakeWordPausesForEveryCaptureZeusRuns() {
        func capturing(_ flags: [Bool]) -> Bool {
            WakeGate.capturing(dictation: flags[0], todo: flags[1], prompter: flags[2], scribe: flags[3], polyglot: flags[4])
        }
        #expect(!capturing([false, false, false, false, false]))
        for index in 0..<5 {
            var flags = [false, false, false, false, false]
            flags[index] = true
            #expect(capturing(flags), "capture \(index)")
        }
    }
}
