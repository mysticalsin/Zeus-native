import Testing
@testable import ZeusCore

struct MicTestDrawTests {
    private func cards(_ plan: MicTestDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDictationTestButtonSays() {
        let stop = MicTestDraw.plan(test: "Stop", play: "Dim")
        #expect(cards(stop) == ["Hear", "Test: Stop", "Play: Dim"])
        #expect(MicTestAsk.line(test: "Idle", play: "Ready") == "The button says Test microphone, and Play is ready.")
        #expect(MicTestAsk.line(test: "Idle", play: "Dim") == "The button says Test microphone, and Play is dim.")
        #expect(MicTestAsk.line(test: "Stop", play: "Ready") == "The button says Stop, and Play is ready.")
        #expect(stop.boltCaption(at: 0) == "Hear")
        #expect(stop.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Play: Dim")
        #expect(stop.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MicTestDraw.plan(test: "Gone", play: "Ready")) == ["Hear", "Can't"])
        #expect(MicTestAsk.line(test: "Idle", play: "Off") == "I can't read the dictation test button.")
    }

    @Test func theMicrophoneAndTheVocabularyStayOffThisAsk() {
        #expect(MicTestAsk.matches("what does the dictation test button say"))
        #expect(MicTestAsk.matches("Hey Zeus, does the dictation test button say stop?"))
        #expect(MicTestAsk.matches("how's the dictation test button set"))
        #expect(MicTestAsk.matches("is the dictation preview button dim"))
        #expect(!MicTestAsk.matches("which dictation microphone"))
        #expect(!MicTestAsk.matches("what is the dictation sound"))
        #expect(!MicTestAsk.matches("how loud is the dictation cue"))
        #expect(!MicTestAsk.matches("what does the vocabulary button say"))
        #expect(!MicTestAsk.matches("what does the elevenlabs key button say"))
    }
}
