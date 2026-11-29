import Testing
@testable import ZeusCore

struct ResetButtonDrawTests {
    private func cards(_ plan: ResetButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryResetButtonSays() {
        let open = ResetButtonDraw.plan(reset: "Shown", ask: "Shown")
        #expect(cards(open) == ["Reset", "Reset: Shown", "Ask: Shown"])
        #expect(ResetButtonAsk.line(reset: "Away", ask: "Away") == "The memory reset buttons are hidden.")
        #expect(ResetButtonAsk.line(reset: "Hidden", ask: "Hidden") == "Reset settings\u{2026} is hidden. Reset and resume learning is hidden.")
        #expect(ResetButtonAsk.line(reset: "Shown", ask: "Hidden") == "The button says Reset settings\u{2026}. Reset and resume learning is hidden.")
        #expect(ResetButtonAsk.line(reset: "Hidden", ask: "Shown") == "Reset settings\u{2026} is hidden. The button says Reset and resume learning, and Cancel is beside it.")
        #expect(ResetButtonAsk.line(reset: "Shown", ask: "Shown") == "The button says Reset settings\u{2026}. The button says Reset and resume learning, and Cancel is beside it.")
        #expect(open.boltCaption(at: 0) == "Reset")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Ask: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ResetButtonDraw.plan(reset: "Away", ask: "Shown")) == ["Reset", "Can't"])
        #expect(ResetButtonAsk.line(reset: "Shown", ask: "Away") == "I can't read the memory reset button.")
    }

    @Test func theMemoryBannerAndTheOrbitStayOffThisAsk() {
        #expect(ResetButtonAsk.matches("what does the memory reset button say"))
        #expect(ResetButtonAsk.matches("Hey Zeus, does the memory reset button say reset settings?"))
        #expect(ResetButtonAsk.matches("how's the memory reset button set"))
        #expect(ResetButtonAsk.matches("does the memory reset button say reset and resume learning"))
        #expect(ResetButtonAsk.matches("is reset and resume learning hidden"))
        #expect(!ResetButtonAsk.matches("is reset on the memory page"))
        #expect(!ResetButtonAsk.matches("how is the memory banner set"))
        #expect(!ResetButtonAsk.matches("what does the memory page button say"))
        #expect(!ResetButtonAsk.matches("what does the related pages button say"))
        #expect(!ResetButtonAsk.matches("what does the orbit button say"))
    }
}
