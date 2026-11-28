import Testing
@testable import ZeusCore

struct UndoButtonDrawTests {
    private func cards(_ plan: UndoButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheUndoButtonSays() {
        let mixed = UndoButtonDraw.plan(undo: "Ready", redo: "Dim")
        #expect(cards(mixed) == ["Undo", "Undo: Ready", "Redo: Dim"])
        #expect(UndoButtonAsk.line(undo: "Hidden", redo: "Hidden") == "The visual explanation is not up, so Undo and Redo are hidden.")
        #expect(UndoButtonAsk.line(undo: "Ready", redo: "Dim") == "Undo is ready, and Redo is dim.")
        #expect(UndoButtonAsk.line(undo: "Dim", redo: "Ready") == "Undo is dim, and Redo is ready.")
        #expect(UndoButtonAsk.line(undo: "Ready", redo: "Ready") == "Undo is ready, and Redo is ready.")
        #expect(UndoButtonAsk.line(undo: "Dim", redo: "Dim") == "Undo is dim, and Redo is dim.")
        #expect(mixed.boltCaption(at: 0) == "Undo")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Redo: Dim")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(UndoButtonDraw.plan(undo: "Hidden", redo: "Ready")) == ["Undo", "Can't"])
        #expect(UndoButtonAsk.line(undo: "Ready", redo: "Gone") == "I can't read the undo button.")
    }

    @Test func playbackAndTheFreezeAppStayOffThisAsk() {
        #expect(UndoButtonAsk.matches("what does the undo button say"))
        #expect(UndoButtonAsk.matches("Hey Zeus, is undo ready?"))
        #expect(UndoButtonAsk.matches("how's the undo button set"))
        #expect(UndoButtonAsk.matches("is redo dim on the visual explanation"))
        #expect(UndoButtonAsk.matches("is the redo button dim"))
        #expect(!UndoButtonAsk.matches("what does the explanation playback button say"))
        #expect(!UndoButtonAsk.matches("what does the explanation retry button say"))
        #expect(!UndoButtonAsk.matches("are the conversation buttons on the chat"))
        #expect(!UndoButtonAsk.matches("what does the freeze app button say"))
        #expect(!UndoButtonAsk.matches("what does the alert allow button say"))
    }
}
