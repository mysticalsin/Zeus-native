import Testing
@testable import ZeusCore

struct FlatButtonDrawTests {
    private func cards(_ plan: FlatButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheEqualiserRowButtonSays() {
        let both = FlatButtonDraw.plan(row: "Shown", stop: "Both")
        #expect(cards(both) == ["Flat", "Row: Shown", "Stop: Both"])
        #expect(FlatButtonAsk.line(row: "Hidden", stop: "Hidden") == "Reset to flat and Forget this app are hidden, and Try again is hidden.")
        #expect(FlatButtonAsk.line(row: "Shown", stop: "Hidden") == "The buttons say Reset to flat and Forget this app, and Try again is hidden.")
        #expect(FlatButtonAsk.line(row: "Shown", stop: "Again") == "The buttons say Reset to flat and Forget this app, and the button says Try again.")
        #expect(FlatButtonAsk.line(row: "Hidden", stop: "Both") == "Reset to flat and Forget this app are hidden, and Try again is next to Open System Settings.")
        #expect(both.boltCaption(at: 0) == "Flat")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Stop: Both")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(FlatButtonDraw.plan(row: "Gone", stop: "Hidden")) == ["Flat", "Can't"])
        #expect(FlatButtonAsk.line(row: "Shown", stop: "Off") == "I can't read the equaliser row buttons.")
    }

    @Test func theStopButtonAndTheMeetingStayOffThisAsk() {
        #expect(FlatButtonAsk.matches("what does the equaliser row button say"))
        #expect(FlatButtonAsk.matches("Hey Zeus, does the equaliser row button say reset to flat?"))
        #expect(FlatButtonAsk.matches("how's the equaliser row button set"))
        #expect(FlatButtonAsk.matches("is reset to flat on the open equaliser app"))
        #expect(!FlatButtonAsk.matches("what does the equaliser stop button say"))
        #expect(!FlatButtonAsk.matches("how is the equaliser row set"))
        #expect(!FlatButtonAsk.matches("which equaliser preset is saved"))
        #expect(!FlatButtonAsk.matches("what does the meeting end button say"))
        #expect(!FlatButtonAsk.matches("what does the routine button say"))
    }
}
