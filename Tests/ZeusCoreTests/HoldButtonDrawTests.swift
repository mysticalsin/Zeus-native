import Testing
@testable import ZeusCore

struct HoldButtonDrawTests {
    private func cards(_ plan: HoldButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotPinButtonSays() {
        let open = HoldButtonDraw.plan(pin: "Unpin", into: "Chinese (Simplified)")
        #expect(cards(open) == ["Hold", "Pin: Unpin", "Into: Chinese (Simplified)"])
        #expect(HoldButtonAsk.line(pin: "Away", into: "Away") == "The Polyglot pin button is hidden.")
        #expect(HoldButtonAsk.line(pin: "Pin", into: "English") == "The button says Pin Polyglot bar. The other button says Translate to English.")
        #expect(HoldButtonAsk.line(pin: "Unpin", into: "Chinese (Simplified)") == "The button says Unpin Polyglot bar. The other button says Translate to Chinese (Simplified).")
        #expect(open.boltCaption(at: 0) == "Hold")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Into: Chinese (Simplified)")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HoldButtonDraw.plan(pin: "Pin", into: "Away")) == ["Hold", "Can't"])
        #expect(HoldButtonAsk.line(pin: "Unpin", into: "Klingon") == "I can't read the Polyglot pin button.")
    }

    @Test func theBarStatusAndTheLearnedUndoStayOffThisAsk() {
        #expect(HoldButtonAsk.matches("what does the polyglot pin button say"))
        #expect(HoldButtonAsk.matches("Hey Zeus, does the polyglot pin button say pin polyglot bar?"))
        #expect(HoldButtonAsk.matches("how's the polyglot pin button set"))
        #expect(HoldButtonAsk.matches("does the polyglot pin button say unpin polyglot bar"))
        #expect(HoldButtonAsk.matches("does the polyglot pin button say translate to english"))
        #expect(!HoldButtonAsk.matches("is the polyglot bar pinned"))
        #expect(!HoldButtonAsk.matches("how is the polyglot bar set"))
        #expect(!HoldButtonAsk.matches("which language does polyglot translate to"))
        #expect(!HoldButtonAsk.matches("what does the polyglot source button say"))
        #expect(!HoldButtonAsk.matches("what does the learned undo button say"))
    }
}
