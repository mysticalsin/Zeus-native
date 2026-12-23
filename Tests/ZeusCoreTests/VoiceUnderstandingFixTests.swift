import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice and text understanding fixes")
struct VoiceUnderstandingFixTests {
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

    // MARK: Split UTF-8 (CORE-8)

    @Test func aCharacterSplitAcrossTwoReadsIsKeptWhole() {
        for text in ["é", "café 👍🏽 fin", "日本語"] {
            let bytes = Array(text.utf8)
            for cut in 0...bytes.count {
                let chunks = UTF8Chunks()
                let joined = chunks.feed(Data(bytes[..<cut])) + chunks.feed(Data(bytes[cut...])) + chunks.flush()
                #expect(joined == text, "\(text) cut at \(cut)")
            }
        }
        let broken = UTF8Chunks()
        #expect(broken.feed(Data([0x61, 0xC3])) == "a")
        #expect(broken.flush() == "\u{FFFD}")
    }

    // MARK: End of an OpenAI-compatible stream (CORE-13)

    @Test func onlyTheDoneMarkerOrAFinishReasonEndsAnAnswer() {
        #expect(OpenAICompat.marksEnd("data: [DONE]"))
        #expect(OpenAICompat.marksEnd(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#))
        #expect(!OpenAICompat.marksEnd(#"data: {"choices":[{"delta":{"content":"Hi"},"finish_reason":null}]}"#))
        #expect(!OpenAICompat.marksEnd(""))
        #expect(!OpenAICompat.marksEnd(": keep-alive"))
    }

    // MARK: Fallback field write (VOICE-2)

    private struct Field: Equatable {
        var name: String
        var inTarget = true
        var secure = false
    }

    private func destination(captured: Field?, live: Field?) -> Field? {
        FocusedFieldWrite.destination(captured: captured, live: live,
                                      isSecure: { $0.secure }, belongsToTarget: { $0.inTarget })
    }

    @Test func aFallbackWriteNeverFollowsFocusThatMoved() {
        let started = Field(name: "started"), other = Field(name: "other")
        let spotlight = Field(name: "spotlight", inTarget: false)
        #expect(destination(captured: started, live: other) == started)
        #expect(destination(captured: started, live: spotlight) == started)
        #expect(destination(captured: nil, live: other) == other)
        #expect(destination(captured: nil, live: spotlight) == nil)
        #expect(destination(captured: nil, live: Field(name: "password", secure: true)) == nil)
        #expect(destination(captured: Field(name: "password", secure: true), live: other) == nil)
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
