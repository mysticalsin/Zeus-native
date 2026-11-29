import Testing
@testable import ZeusCore

struct LearnUndoDrawTests {
    private func cards(_ plan: LearnUndoDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLearnedUndoButtonSays() {
        let open = LearnUndoDraw.plan(undo: "Shown", today: "Yes")
        #expect(cards(open) == ["Step", "Undo: Shown", "Today: Yes"])
        #expect(LearnUndoAsk.line(undo: "Away", today: "Away") == "The learned undo button is hidden.")
        #expect(LearnUndoAsk.line(undo: "Hidden", today: "No") == "No learned shortcut is saved, so Undo is hidden.")
        #expect(LearnUndoAsk.line(undo: "Shown", today: "No") == "Every saved shortcut says Undo. None were saved today.")
        #expect(LearnUndoAsk.line(undo: "Shown", today: "Yes") == "Every saved shortcut says Undo. At least one was saved today.")
        #expect(open.boltCaption(at: 0) == "Step")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Today: Yes")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LearnUndoDraw.plan(undo: "Hidden", today: "Yes")) == ["Step", "Can't"])
        #expect(LearnUndoAsk.line(undo: "Shown", today: "Away") == "I can't read the learned undo button.")
    }

    @Test func theSavedCountAndTheKeywordResetStayOffThisAsk() {
        #expect(LearnUndoAsk.matches("what does the learned undo button say"))
        #expect(LearnUndoAsk.matches("Hey Zeus, does the learned undo button say undo?"))
        #expect(LearnUndoAsk.matches("how's the learned undo button set"))
        #expect(LearnUndoAsk.matches("is the learned undo button hidden"))
        #expect(LearnUndoAsk.matches("was a learned shortcut saved today"))
        #expect(!LearnUndoAsk.matches("how many learned shortcuts are saved"))
        #expect(!LearnUndoAsk.matches("was a shortcut learned today"))
        #expect(!LearnUndoAsk.matches("what does the keyword reset button say"))
        #expect(!LearnUndoAsk.matches("what does the shortcut menu button say"))
        #expect(!LearnUndoAsk.matches("can a speaker change be undone"))
    }
}
