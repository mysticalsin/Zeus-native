import Testing
@testable import ZeusCore

struct AddButtonDrawTests {
    private func cards(_ plan: AddButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAddModeButtonSays() {
        let both = AddButtonDraw.plan(add: "Ready", drop: "Ready")
        #expect(cards(both) == ["Add", "Add: Ready", "Drop: Ready"])
        #expect(AddButtonAsk.line(add: "Ready", drop: "Hidden") == "The button says Add a mode, and Remove is hidden.")
        #expect(AddButtonAsk.line(add: "Ready", drop: "Ready") == "The button says Add a mode, and a custom mode says Remove.")
        #expect(AddButtonAsk.line(add: "Dim", drop: "Hidden") == "The button says Add a mode, and it is dim. Remove is hidden.")
        #expect(both.boltCaption(at: 0) == "Add")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Ready")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AddButtonDraw.plan(add: "Dim", drop: "Ready")) == ["Add", "Can't"])
        #expect(AddButtonAsk.line(add: "Ready", drop: "Dim") == "I can't read the add mode button.")
    }

    @Test func theModeEditorAndThePanelStayOffThisAsk() {
        #expect(AddButtonAsk.matches("what does the add mode button say"))
        #expect(AddButtonAsk.matches("Hey Zeus, is add a mode dim?"))
        #expect(AddButtonAsk.matches("how's the add mode button set"))
        #expect(AddButtonAsk.matches("is remove on a custom dictation mode"))
        #expect(AddButtonAsk.matches("does a custom dictation mode say remove"))
        #expect(!AddButtonAsk.matches("what does the dictation mode button say"))
        #expect(!AddButtonAsk.matches("how many extra dictation modes"))
        #expect(!AddButtonAsk.matches("which dictation mode"))
        #expect(!AddButtonAsk.matches("what does the panel chrome button say"))
        #expect(!AddButtonAsk.matches("what does the microphone allow button say"))
    }
}
