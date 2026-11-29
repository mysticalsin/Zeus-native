import Testing
@testable import ZeusCore

struct SpeechKeyDrawTests {
    private func cards(_ plan: SpeechKeyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSpeechKeyButtonSays() {
        let open = SpeechKeyDraw.plan(engine: "Open", save: "Ready")
        #expect(cards(open) == ["Speech", "Engine: Open", "Save: Ready"])
        #expect(SpeechKeyAsk.line(engine: "Hidden", save: "Hidden") == "The speech key button is hidden.")
        #expect(SpeechKeyAsk.line(engine: "Eleven", save: "Dim") == "The ElevenLabs key button says Save key, and it is dim. Cancel is beside it.")
        #expect(SpeechKeyAsk.line(engine: "Open", save: "Ready") == "The OpenAI speech key button says Save key. Cancel is beside it.")
        #expect(open.boltCaption(at: 0) == "Speech")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Save: Ready")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SpeechKeyDraw.plan(engine: "Hidden", save: "Ready")) == ["Speech", "Can't"])
        #expect(SpeechKeyAsk.line(engine: "Open", save: "Gone") == "I can't read the speech key button.")
    }

    @Test func theVoiceKeysAndTheCloudKeyStayOffThisAsk() {
        #expect(SpeechKeyAsk.matches("what does the speech key button say"))
        #expect(SpeechKeyAsk.matches("Hey Zeus, is the speech key button dim?"))
        #expect(SpeechKeyAsk.matches("how's the speech key button set"))
        #expect(SpeechKeyAsk.matches("is the elevenlabs speech key open"))
        #expect(!SpeechKeyAsk.matches("what does the openai key button say"))
        #expect(!SpeechKeyAsk.matches("is the openai key button dim"))
        #expect(!SpeechKeyAsk.matches("is the elevenlabs key saved"))
        #expect(!SpeechKeyAsk.matches("is dictation enabled"))
        #expect(!SpeechKeyAsk.matches("what does the test voice button say"))
    }
}
