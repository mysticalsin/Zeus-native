import Testing
@testable import ZeusCore

struct ModeRowDrawTests {
    private func cards(_ plan: ModeRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheModeListButtonSays() {
        let open = ModeRowDraw.plan(use: "Some", edit: "Ready")
        #expect(cards(open) == ["List", "Use: Some", "Edit: Ready"])
        #expect(ModeRowAsk.line(use: "Away", edit: "Away") == "The mode list buttons are hidden.")
        #expect(ModeRowAsk.line(use: "Dim", edit: "Dim") == "Every mode says Use, and it is dim. Edit is dim.")
        #expect(ModeRowAsk.line(use: "Dim", edit: "Ready") == "Every mode says Use, and it is dim. The button says Edit.")
        #expect(ModeRowAsk.line(use: "All", edit: "Ready") == "Every mode says Use, and the button says Edit.")
        #expect(ModeRowAsk.line(use: "Some", edit: "Ready") == "A mode says Use, and the button says Edit.")
        #expect(ModeRowAsk.line(use: "Quiet", edit: "Hidden") == "Use and Edit are hidden.")
        #expect(open.boltCaption(at: 0) == "List")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Edit: Ready")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ModeRowDraw.plan(use: "All", edit: "Dim")) == ["List", "Can't"])
        #expect(ModeRowAsk.line(use: "Some", edit: "Dim") == "I can't read the mode list button.")
    }

    @Test func saveModeAndAddAModeStayOffThisAsk() {
        #expect(ModeRowAsk.matches("what does the mode list button say"))
        #expect(ModeRowAsk.matches("Hey Zeus, does the mode list button say use?"))
        #expect(ModeRowAsk.matches("how's the mode list button set"))
        #expect(ModeRowAsk.matches("does the mode list button say edit"))
        #expect(ModeRowAsk.matches("is the mode list button hidden"))
        #expect(!ModeRowAsk.matches("what does the dictation mode button say"))
        #expect(!ModeRowAsk.matches("does the dictation mode button say save mode"))
        #expect(!ModeRowAsk.matches("what does the add mode button say"))
        #expect(!ModeRowAsk.matches("what does the memory page button say"))
    }
}
