import Testing
@testable import ZeusCore

struct RunButtonDrawTests {
    private func cards(_ plan: RunButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRoutineButtonSays() {
        let both = RunButtonDraw.plan(run: "Mix", card: "Shown")
        #expect(cards(both) == ["Run", "Run: Mix", "Card: Shown"])
        #expect(RunButtonAsk.line(run: "Away", card: "Hidden") == "Run Now is hidden, and the result card is hidden.")
        #expect(RunButtonAsk.line(run: "Ready", card: "Hidden") == "The button says Run Now, and the result card is hidden.")
        #expect(RunButtonAsk.line(run: "Dim", card: "Shown") == "The button says Run Now, and it is dim, and the result card says Copy and Save to Brain.")
        #expect(RunButtonAsk.line(run: "Busy", card: "Shown") == "The button says Running\u{2026}, and the result card says Copy and Save to Brain.")
        #expect(RunButtonAsk.line(run: "Mix", card: "Hidden") == "Run Now and Running\u{2026} are both on the page, and the result card is hidden.")
        #expect(both.boltCaption(at: 0) == "Run")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Card: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RunButtonDraw.plan(run: "Gone", card: "Hidden")) == ["Run", "Can't"])
        #expect(RunButtonAsk.line(run: "Ready", card: "Off") == "I can't read the routine buttons.")
    }

    @Test func theScheduleAndTheRetryStayOffThisAsk() {
        #expect(RunButtonAsk.matches("what does the routine button say"))
        #expect(RunButtonAsk.matches("Hey Zeus, does the routine button say running?"))
        #expect(RunButtonAsk.matches("how's the routine button set"))
        #expect(RunButtonAsk.matches("is copy on the routine card"))
        #expect(!RunButtonAsk.matches("how are routines set"))
        #expect(!RunButtonAsk.matches("how many routines have run"))
        #expect(!RunButtonAsk.matches("when do routines run"))
        #expect(!RunButtonAsk.matches("what does the explanation retry button say"))
        #expect(!RunButtonAsk.matches("what does the voice preview button say"))
    }
}
