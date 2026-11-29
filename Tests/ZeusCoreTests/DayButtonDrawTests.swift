import Testing
@testable import ZeusCore

struct DayButtonDrawTests {
    private func cards(_ plan: DayButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheTodayButtonSays() {
        let due = DayButtonDraw.plan(mark: "Shown", gate: "Hidden")
        #expect(cards(due) == ["Today", "Mark: Shown", "Gate: Hidden"])
        #expect(DayButtonAsk.line(mark: "Away", gate: "Away") == "The today buttons are hidden.")
        #expect(DayButtonAsk.line(mark: "Hidden", gate: "Hidden") == "Mark done is hidden, and Open Permissions is hidden.")
        #expect(DayButtonAsk.line(mark: "Shown", gate: "Hidden") == "The button says Mark done, and Open Permissions is hidden.")
        #expect(DayButtonAsk.line(mark: "Hidden", gate: "Shown") == "Mark done is hidden, and the button says Open Permissions.")
        #expect(due.boltCaption(at: 0) == "Today")
        #expect(due.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Gate: Hidden")
        #expect(due.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DayButtonDraw.plan(mark: "Shown", gate: "Shown")) == ["Today", "Can't"])
        #expect(DayButtonAsk.line(mark: "Shown", gate: "Shown") == "I can't read the today button.")
    }

    @Test func theTodayListAndTheDiagnosticsLogStayOffThisAsk() {
        #expect(DayButtonAsk.matches("what does the today button say"))
        #expect(DayButtonAsk.matches("Hey Zeus, is mark done on today?"))
        #expect(DayButtonAsk.matches("how's the today button set"))
        #expect(DayButtonAsk.matches("is open permissions on today"))
        #expect(DayButtonAsk.matches("is the today button hidden"))
        #expect(!DayButtonAsk.matches("how many events are on today"))
        #expect(!DayButtonAsk.matches("today list settings"))
        #expect(!DayButtonAsk.matches("how is the today list set"))
        #expect(!DayButtonAsk.matches("what does the diagnostics log button say"))
        #expect(!DayButtonAsk.matches("what does the to do row button say"))
    }
}
