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
}
