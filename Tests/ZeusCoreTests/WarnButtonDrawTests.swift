import Testing
@testable import ZeusCore

struct WarnButtonDrawTests {
    private func cards(_ plan: WarnButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryDismissButtonSays() {
        let open = WarnButtonDraw.plan(issue: "Shown", note: "Shown")
        #expect(cards(open) == ["Warn", "Issue: Shown", "Note: Shown"])
        #expect(WarnButtonAsk.line(issue: "Away", note: "Away") == "The memory dismiss buttons are hidden.")
        #expect(WarnButtonAsk.line(issue: "Hidden", note: "Hidden") == "The page warning dismiss is hidden. The notice dismiss is hidden.")
        #expect(WarnButtonAsk.line(issue: "Shown", note: "Hidden") == "The page warning button says Dismiss. The notice dismiss is hidden.")
        #expect(WarnButtonAsk.line(issue: "Hidden", note: "Shown") == "The page warning dismiss is hidden. The notice button says Dismiss.")
        #expect(WarnButtonAsk.line(issue: "Shown", note: "Shown") == "The page warning button says Dismiss. The notice button says Dismiss.")
        #expect(open.boltCaption(at: 0) == "Warn")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Note: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WarnButtonDraw.plan(issue: "Away", note: "Shown")) == ["Warn", "Can't"])
        #expect(WarnButtonAsk.line(issue: "Shown", note: "Away") == "I can't read the memory dismiss button.")
    }

    @Test func theResetAndThePolyglotSourceStayOffThisAsk() {
        #expect(WarnButtonAsk.matches("what does the memory dismiss button say"))
        #expect(WarnButtonAsk.matches("Hey Zeus, does the memory dismiss button say dismiss?"))
        #expect(WarnButtonAsk.matches("how's the memory dismiss button set"))
        #expect(WarnButtonAsk.matches("is the page warning dismiss hidden"))
        #expect(WarnButtonAsk.matches("is the notice dismiss hidden"))
        #expect(!WarnButtonAsk.matches("does the connection button say dismiss"))
        #expect(!WarnButtonAsk.matches("what does the memory reset button say"))
        #expect(!WarnButtonAsk.matches("is a memory page warning waiting"))
        #expect(!WarnButtonAsk.matches("how is the memory banner set"))
        #expect(!WarnButtonAsk.matches("what does the polyglot source button say"))
    }
}
