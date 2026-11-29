import Testing
@testable import ZeusCore

struct AddRoutineDrawTests {
    private func cards(_ plan: AddRoutineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAddRoutineButtonSays() {
        let saved = AddRoutineDraw.plan(add: "Ready", drop: "Shown")
        #expect(cards(saved) == ["Add", "Add: Ready", "Drop: Shown"])
        #expect(AddRoutineAsk.line(add: "Away", drop: "Away") == "The add routine buttons are hidden.")
        #expect(AddRoutineAsk.line(add: "Ready", drop: "Hidden") == "The button says Add Routine, and Delete is hidden.")
        #expect(AddRoutineAsk.line(add: "Ready", drop: "Shown") == "The buttons say Add Routine and Delete.")
        #expect(saved.boltCaption(at: 0) == "Add")
        #expect(saved.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(saved.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AddRoutineDraw.plan(add: "Ready", drop: "Away")) == ["Add", "Can't"])
        #expect(AddRoutineAsk.line(add: "Away", drop: "Shown") == "I can't read the add routine button.")
    }

    @Test func theRunButtonAndTheChimeButtonStayOffThisAsk() {
        #expect(AddRoutineAsk.matches("what does the add routine button say"))
        #expect(AddRoutineAsk.matches("Hey Zeus, does the add routine button say add routine?"))
        #expect(AddRoutineAsk.matches("how's the add routine button set"))
        #expect(AddRoutineAsk.matches("does the add routine button say delete"))
        #expect(AddRoutineAsk.matches("is the add routine button hidden"))
        #expect(!AddRoutineAsk.matches("what does the routine button say"))
        #expect(!AddRoutineAsk.matches("is run now dim"))
        #expect(!AddRoutineAsk.matches("is copy on the routine card"))
        #expect(!AddRoutineAsk.matches("what does the chime button say"))
    }
}
