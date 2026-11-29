import Testing
@testable import ZeusCore

struct DirectButtonDrawTests {
    private func cards(_ plan: DirectButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDirectConnectionButtonSays() {
        let open = DirectButtonDraw.plan(save: "Ready", drop: "Shown")
        #expect(cards(open) == ["Direct", "Save: Ready", "Drop: Shown"])
        #expect(DirectButtonAsk.line(save: "Away", drop: "Away") == "The direct connection buttons are hidden.")
        #expect(DirectButtonAsk.line(save: "None", drop: "None") == "This page has no key button.")
        #expect(DirectButtonAsk.line(save: "Dim", drop: "Hidden") == "The button says Save key, and it is dim. Remove is hidden.")
        #expect(DirectButtonAsk.line(save: "Ready", drop: "Shown") == "The button says Save key. The button says Remove.")
        #expect(DirectButtonAsk.line(save: "Mixed", drop: "Some") == "Save key is ready on one row and dim on another. Remove is on some rows.")
        #expect(open.boltCaption(at: 0) == "Direct")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DirectButtonDraw.plan(save: "Away", drop: "Shown")) == ["Direct", "Can't"])
        #expect(DirectButtonAsk.line(save: "Ready", drop: "Away") == "I can't read the direct connection button.")
    }

    @Test func theElevenLabsKeyAndTheExtraAgentStayOffThisAsk() {
        #expect(DirectButtonAsk.matches("what does the direct connection button say"))
        #expect(DirectButtonAsk.matches("Hey Zeus, is the direct connection save button dim?"))
        #expect(DirectButtonAsk.matches("how's the direct connection button set"))
        #expect(DirectButtonAsk.matches("is remove on the direct connection card"))
        #expect(DirectButtonAsk.matches("does the direct connection button say save key"))
        #expect(!DirectButtonAsk.matches("what does the elevenlabs key button say"))
        #expect(!DirectButtonAsk.matches("what does the any llm button say"))
        #expect(!DirectButtonAsk.matches("what does the extra agent button say"))
        #expect(!DirectButtonAsk.matches("what does the hotspot button say"))
    }
}
