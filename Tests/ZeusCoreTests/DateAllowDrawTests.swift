import Testing
@testable import ZeusCore

struct DateAllowDrawTests {
    private func cards(_ plan: DateAllowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCalendarAllowButtonSays() {
        let open = DateAllowDraw.plan(day: "Allow", task: "Hidden")
        #expect(cards(open) == ["Dates", "Day: Allow", "Task: Hidden"])
        #expect(DateAllowAsk.line(day: "Away", task: "Away") == "The calendar allow buttons are hidden.")
        #expect(DateAllowAsk.line(day: "Hidden", task: "Hidden") == "Calendar is allowed, and Reminders is allowed.")
        #expect(DateAllowAsk.line(day: "Allow", task: "Hidden") == "The button says Allow for Calendar, and Reminders is allowed.")
        #expect(DateAllowAsk.line(day: "Hidden", task: "Allow") == "Calendar is allowed, and the button says Allow for Reminders.")
        #expect(DateAllowAsk.line(day: "Allow", task: "Allow") == "The button says Allow for Calendar, and the button says Allow for Reminders.")
        #expect(open.boltCaption(at: 0) == "Dates")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Task: Hidden")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DateAllowDraw.plan(day: "Away", task: "Allow")) == ["Dates", "Can't"])
        #expect(DateAllowAsk.line(day: "Allow", task: "Away") == "I can't read the calendar allow button.")
    }

    @Test func theAccessAllowAndTheCalendarStatusStayOffThisAsk() {
        #expect(DateAllowAsk.matches("what does the calendar allow button say"))
        #expect(DateAllowAsk.matches("Hey Zeus, does the calendar allow button say allow?"))
        #expect(DateAllowAsk.matches("how's the calendar allow button set"))
        #expect(DateAllowAsk.matches("does the reminders allow button say allow"))
        #expect(DateAllowAsk.matches("is the reminders allow button hidden"))
        #expect(!DateAllowAsk.matches("is the calendar allowed"))
        #expect(!DateAllowAsk.matches("are reminders allowed"))
        #expect(!DateAllowAsk.matches("what does the access allow button say"))
        #expect(!DateAllowAsk.matches("what does the appearance button say"))
    }
}
