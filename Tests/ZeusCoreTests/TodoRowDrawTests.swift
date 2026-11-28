import Testing
@testable import ZeusCore

struct TodoRowDrawTests {
    private func cards(_ plan: TodoRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheToDoRowButtonSays() {
        let tucked = TodoRowDraw.plan(face: "Row", chip: "Tucked")
        #expect(cards(tucked) == ["Row", "Face: Row", "Chip: Tucked"])
        #expect(TodoRowAsk.line(face: "Away", chip: "Hidden") == "No to-do is on the list, so Move up, Move down, Change due date, and Delete are hidden.")
        #expect(TodoRowAsk.line(face: "Menu", chip: "Some") == "The to-do actions are in the menu, and a due chip is on the list.")
        #expect(TodoRowAsk.line(face: "Row", chip: "None") == "Move up, Move down, Change due date, and Delete are on the row, and no due chip is on the list.")
        #expect(TodoRowAsk.line(face: "Row", chip: "Tucked") == "Move up, Move down, Change due date, and Delete are on the row, and that due chip is tucked away.")
        #expect(tucked.boltCaption(at: 0) == "Row")
        #expect(tucked.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Chip: Tucked")
        #expect(tucked.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TodoRowDraw.plan(face: "Menu", chip: "Tucked")) == ["Row", "Can't"])
        #expect(TodoRowAsk.line(face: "Row", chip: "Gone") == "I can't read the to-do row buttons.")
    }

    @Test func theDoneButtonsAndTheTypedLineStayOffThisAsk() {
        #expect(TodoRowAsk.matches("what does the to-do row button say"))
        #expect(TodoRowAsk.matches("Hey Zeus, is move up on the to-do row?"))
        #expect(TodoRowAsk.matches("how's the to-do row button set"))
        #expect(TodoRowAsk.matches("is the due chip tucked under the to-do buttons"))
        #expect(!TodoRowAsk.matches("what does the done to-do button say"))
        #expect(!TodoRowAsk.matches("is clear done on the to-do page"))
        #expect(!TodoRowAsk.matches("is the to-do line empty"))
        #expect(!TodoRowAsk.matches("how many to-dos"))
        #expect(!TodoRowAsk.matches("is the to-do mic on"))
        #expect(!TodoRowAsk.matches("what does the action receipt button say"))
    }
}
