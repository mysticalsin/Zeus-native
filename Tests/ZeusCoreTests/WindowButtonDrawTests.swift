import Testing
@testable import ZeusCore

struct WindowButtonDrawTests {
    private func cards(_ plan: WindowButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlySourceButtonSays() {
        let both = WindowButtonDraw.plan(pick: "Dim", list: "Load")
        #expect(cards(both) == ["Window", "Pick: Dim", "List: Load"])
        #expect(WindowButtonAsk.line(pick: "Away", list: "Hidden") == "The Recordly source buttons are hidden.")
        #expect(WindowButtonAsk.line(pick: "Ready", list: "Load") == "Display and Window can be pressed, and the button says Load windows.")
        #expect(WindowButtonAsk.line(pick: "Dim", list: "Cancel") == "Display and Window are dim, and the button says Cancel.")
        #expect(WindowButtonAsk.line(pick: "Ready", list: "Check") == "Display and Window can be pressed, and the button says Check again.")
        #expect(WindowButtonAsk.line(pick: "Dim", list: "Dim") == "Display and Window are dim, and Refresh is dim.")
        #expect(both.boltCaption(at: 0) == "Window")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: Load")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WindowButtonDraw.plan(pick: "Ready", list: "Dim")) == ["Window", "Can't"])
        #expect(WindowButtonAsk.line(pick: "Away", list: "Load") == "I can't read the Recordly source buttons.")
    }

    @Test func theCaptureAndTheHistoryStayOffThisAsk() {
        #expect(WindowButtonAsk.matches("what does the recordly source button say"))
        #expect(WindowButtonAsk.matches("Hey Zeus, does the recordly source button say load windows?"))
        #expect(WindowButtonAsk.matches("how's the recordly source button set"))
        #expect(WindowButtonAsk.matches("is the recordly window button dim"))
        #expect(!WindowButtonAsk.matches("what does recordly capture"))
        #expect(!WindowButtonAsk.matches("which recordly source"))
        #expect(!WindowButtonAsk.matches("what does the recordly button say"))
        #expect(!WindowButtonAsk.matches("does recordly have a permission pill"))
        #expect(!WindowButtonAsk.matches("what does the dictation history button say"))
    }
}
