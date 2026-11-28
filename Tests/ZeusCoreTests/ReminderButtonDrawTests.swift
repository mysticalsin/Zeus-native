import Testing
@testable import ZeusCore

struct ReminderButtonDrawTests {
    private func cards(_ plan: ReminderButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRemindersButtonSays() {
        let mixed = ReminderButtonDraw.plan(gate: "Open", flag: "Mixed")
        #expect(cards(mixed) == ["Remind", "Gate: Open", "Flag: Mixed"])
        #expect(ReminderButtonAsk.line(gate: "Ask", flag: "Hidden") == "The button says Allow Reminders.")
        #expect(ReminderButtonAsk.line(gate: "Settings", flag: "Hidden") == "The button says Open Settings.")
        #expect(ReminderButtonAsk.line(gate: "Open", flag: "Hidden") == "Reminders are open, and Flag and Complete are hidden.")
        #expect(ReminderButtonAsk.line(gate: "Open", flag: "Flag") == "Every reminder says Flag, and Complete is on each reminder.")
        #expect(ReminderButtonAsk.line(gate: "Open", flag: "Unflag") == "Every reminder says Unflag, and Complete is on each reminder.")
        #expect(ReminderButtonAsk.line(gate: "Open", flag: "Mixed") == "Flag and Unflag are both on the list, and Complete is on each reminder.")
        #expect(mixed.boltCaption(at: 0) == "Remind")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Flag: Mixed")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ReminderButtonDraw.plan(gate: "Ask", flag: "Flag")) == ["Remind", "Can't"])
        #expect(ReminderButtonAsk.line(gate: "Open", flag: "Gone") == "I can't read the reminder buttons.")
    }

    @Test func theOpenCountAndTheNewLineStayOffThisAsk() {
        #expect(ReminderButtonAsk.matches("what does the reminders button say"))
        #expect(ReminderButtonAsk.matches("Hey Zeus, is allow reminders on the page?"))
        #expect(ReminderButtonAsk.matches("how's the reminders button set"))
        #expect(ReminderButtonAsk.matches("is complete on each reminder"))
        #expect(!ReminderButtonAsk.matches("how many reminders are showing"))
        #expect(!ReminderButtonAsk.matches("how many reminders are flagged"))
        #expect(!ReminderButtonAsk.matches("is a new reminder typed"))
        #expect(!ReminderButtonAsk.matches("is the reminder list empty"))
        #expect(!ReminderButtonAsk.matches("what does the fling strip button say"))
        #expect(!ReminderButtonAsk.matches("is the scribe microphone being recorded"))
    }
}
