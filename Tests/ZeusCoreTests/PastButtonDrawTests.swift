import Testing
@testable import ZeusCore

struct PastButtonDrawTests {
    private func cards(_ plan: PastButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheOpenHistoryButtonSays() {
        let open = PastButtonDraw.plan(open: "Ready", copy: "Shown")
        #expect(cards(open) == ["Past", "Open: Ready", "Copy: Shown"])
        #expect(PastButtonAsk.line(open: "Away", copy: "Away") == "The open history button is hidden.")
        #expect(PastButtonAsk.line(open: "Dim", copy: "Hidden") == "Open history is dim. Copy is hidden.")
        #expect(PastButtonAsk.line(open: "Ready", copy: "Hidden") == "The button says Open history. Copy is hidden.")
        #expect(PastButtonAsk.line(open: "Ready", copy: "Shown") == "The button says Open history. Copy is beside it.")
        #expect(open.boltCaption(at: 0) == "Past")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Copy: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PastButtonDraw.plan(open: "Dim", copy: "Shown")) == ["Past", "Can't"])
        #expect(PastButtonAsk.line(open: "Ready", copy: "Away") == "I can't read the open history button.")
    }

    @Test func theHistoryWindowAndThePolyglotPinStayOffThisAsk() {
        #expect(PastButtonAsk.matches("what does the open history button say"))
        #expect(PastButtonAsk.matches("Hey Zeus, does the open history button say open history?"))
        #expect(PastButtonAsk.matches("how's the open history button set"))
        #expect(PastButtonAsk.matches("is the open history button dim"))
        #expect(PastButtonAsk.matches("is copy beside open history"))
        #expect(!PastButtonAsk.matches("what does the dictation history button say"))
        #expect(!PastButtonAsk.matches("what does the vocabulary button say"))
        #expect(!PastButtonAsk.matches("is copy on a recent dictation"))
        #expect(!PastButtonAsk.matches("is save correction dim"))
        #expect(!PastButtonAsk.matches("what does the polyglot pin button say"))
    }
}
