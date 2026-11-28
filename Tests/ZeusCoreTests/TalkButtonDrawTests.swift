import Testing
@testable import ZeusCore

struct TalkButtonDrawTests {
    private func cards(_ plan: TalkButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheExplanationTalkButtonSays() {
        let open = TalkButtonDraw.plan(speak: "Ready", talk: "Stop")
        #expect(cards(open) == ["Talk", "Speak: Ready", "Talk: Stop"])
        #expect(TalkButtonAsk.line(speak: "Away", talk: "Away") == "The explanation talk buttons are hidden.")
        #expect(TalkButtonAsk.line(speak: "Dim", talk: "Soft") == "Speak is dim, and Hold to talk is dim.")
        #expect(TalkButtonAsk.line(speak: "Ready", talk: "Hold") == "The button says Speak, and the button says Hold to talk.")
        #expect(TalkButtonAsk.line(speak: "Ready", talk: "Soft") == "The button says Speak, and Hold to talk is dim.")
        #expect(TalkButtonAsk.line(speak: "Ready", talk: "Stop") == "The button says Speak, and the button says Stop listening.")
        #expect(TalkButtonAsk.line(speak: "Dim", talk: "Stop") == "Speak is dim, and the button says Stop listening.")
        #expect(open.boltCaption(at: 0) == "Talk")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Talk: Stop")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TalkButtonDraw.plan(speak: "Dim", talk: "Hold")) == ["Talk", "Can't"])
        #expect(TalkButtonAsk.line(speak: "Ready", talk: "Away") == "I can't read the explanation talk button.")
    }

    @Test func playbackAndTheMemoryBarStayOffThisAsk() {
        #expect(TalkButtonAsk.matches("what does the explanation talk button say"))
        #expect(TalkButtonAsk.matches("Hey Zeus, does the explanation talk button say hold to talk?"))
        #expect(TalkButtonAsk.matches("how's the explanation talk button set"))
        #expect(TalkButtonAsk.matches("does the explanation talk button say stop listening"))
        #expect(TalkButtonAsk.matches("is the explanation talk button hidden"))
        #expect(!TalkButtonAsk.matches("what does the explanation playback button say"))
        #expect(!TalkButtonAsk.matches("what does the explanation prompt button say"))
        #expect(!TalkButtonAsk.matches("what does the memory bar button say"))
        #expect(!TalkButtonAsk.matches("what does the recordly notice button say"))
    }
}
