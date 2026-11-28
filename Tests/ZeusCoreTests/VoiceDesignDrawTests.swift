import Testing
@testable import ZeusCore

struct VoiceDesignDrawTests {
    private func cards(_ plan: VoiceDesignDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheVoiceDesignButtonSays() {
        let again = VoiceDesignDraw.plan(face: "Again", hear: "Stop")
        #expect(cards(again) == ["Design", "Face: Again", "Hear: Stop"])
        #expect(VoiceDesignAsk.line(face: "Away", hear: "Hidden") == "The voice design button is hidden.")
        #expect(VoiceDesignAsk.line(face: "Create", hear: "Hidden") == "The voice design button says Create Zeus voice.")
        #expect(VoiceDesignAsk.line(face: "Busy", hear: "Play") == "The voice design button is working, and Play is on a preview.")
        #expect(again.boltCaption(at: 0) == "Design")
        #expect(again.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hear: Stop")
        #expect(again.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VoiceDesignDraw.plan(face: "Create", hear: "Play")) == ["Design", "Can't"])
        #expect(VoiceDesignAsk.line(face: "Again", hear: "Gone") == "I can't read the voice design button.")
    }

    @Test func theSavedKeysAndTheChatButtonStayOffThisAsk() {
        #expect(VoiceDesignAsk.matches("what does the voice design button say"))
        #expect(VoiceDesignAsk.matches("Hey Zeus, does the voice design button say again?"))
        #expect(VoiceDesignAsk.matches("how's the voice design button set"))
        #expect(VoiceDesignAsk.matches("is play on a voice preview"))
        #expect(!VoiceDesignAsk.matches("which voice"))
        #expect(!VoiceDesignAsk.matches("is the elevenlabs key saved"))
        #expect(!VoiceDesignAsk.matches("which voice keys are saved"))
        #expect(!VoiceDesignAsk.matches("what does the chat shortcut button say"))
        #expect(!VoiceDesignAsk.matches("what does the equaliser stop button say"))
    }
}
