import Testing
@testable import ZeusCore

struct VoiceTryDrawTests {
    private func cards(_ plan: VoiceTryDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTestVoiceButtonSays() {
        let busy = VoiceTryDraw.plan(test: "Busy", hear: "Play")
        #expect(cards(busy) == ["Try", "Test: Busy", "Hear: Play"])
        #expect(VoiceTryAsk.line(test: "Idle", hear: "Ready") == "The test voice button says Test voice, and the answer button says Preview.")
        #expect(VoiceTryAsk.line(test: "Busy", hear: "Ready") == "The test voice button says Speaking, and the answer button says Preview.")
        #expect(VoiceTryAsk.line(test: "Idle", hear: "Play") == "The test voice button says Test voice, and the answer button says Playing.")
        #expect(busy.boltCaption(at: 0) == "Try")
        #expect(busy.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hear: Play")
        #expect(busy.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VoiceTryDraw.plan(test: "Gone", hear: "Ready")) == ["Try", "Can't"])
        #expect(VoiceTryAsk.line(test: "Idle", hear: "Stop") == "I can't read the test voice button.")
    }

    @Test func theDesignButtonAndTheHotspotStayOffThisAsk() {
        #expect(VoiceTryAsk.matches("what does the test voice button say"))
        #expect(VoiceTryAsk.matches("Hey Zeus, is the test voice button saying speaking?"))
        #expect(VoiceTryAsk.matches("how's the test voice button set"))
        #expect(VoiceTryAsk.matches("does the answer voice button say playing"))
        #expect(!VoiceTryAsk.matches("what does the voice design button say"))
        #expect(!VoiceTryAsk.matches("is play on a voice preview"))
        #expect(!VoiceTryAsk.matches("which voice"))
        #expect(!VoiceTryAsk.matches("what does the hotspot button say"))
        #expect(!VoiceTryAsk.matches("what does the account button say"))
    }
}
