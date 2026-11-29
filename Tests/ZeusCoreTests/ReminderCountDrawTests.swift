import Testing
@testable import ZeusCore

struct ReminderCountDrawTests {
    private func cards(_ plan: ReminderCountDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyRemindersAreShowingAndHowManyAreFlagged() {
        let empty = ReminderCountDraw.plan(see: "Ready", shown: "0", mark: "Clear")
        #expect(cards(empty) == ["Reminders", "See: Ready", "Shown: 0", "Mark: Clear"])
        #expect(ReminderCountAsk.line(see: "Ready", shown: "0", mark: "Clear") == "No reminders are open.")
        #expect(empty.boltCaption(at: 0) == "Reminders")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Mark: Clear")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(ReminderCountAsk.line(see: "Ready", shown: "0", mark: "Narrow") == "Nothing is in this reminder list.")
        #expect(ReminderCountAsk.line(see: "Off", shown: "Hidden", mark: "Hidden") == "Reminders access is off, so the list is hidden.")
        #expect(ReminderCountAsk.line(see: "Loading", shown: "Hidden", mark: "Hidden") == "Reminders are still loading.")
        #expect(ReminderCountAsk.line(see: "Ready", shown: "1", mark: "0") == "1 reminder is showing, and it is not flagged.")
        #expect(ReminderCountAsk.line(see: "Ready", shown: "1", mark: "1") == "1 reminder is showing, and it is flagged.")
        #expect(ReminderCountAsk.line(see: "Ready", shown: "4", mark: "0") == "4 reminders are showing, and none are flagged.")
        #expect(ReminderCountAsk.line(see: "Ready", shown: "4", mark: "1") == "4 reminders are showing, and 1 is flagged.")
        #expect(ReminderCountAsk.line(see: "Ready", shown: "4", mark: "4") == "4 reminders are showing, and all are flagged.")
        #expect(cards(ReminderCountDraw.plan(see: "Off", shown: "2", mark: "1")) == ["Reminders", "Can't"])
        #expect(cards(ReminderCountDraw.plan(see: "Ready", shown: "1", mark: "2")) == ["Reminders", "Can't"])
        #expect(ReminderCountAsk.line(see: "Ready", shown: "100", mark: "0") == "I can't read the open reminders.")
    }

    @Test func theFilterChipStaysOffThisAsk() {
        #expect(ReminderCountAsk.matches("how many reminders are showing"))
        #expect(ReminderCountAsk.matches("Hey Zeus, are any reminders flagged?"))
        #expect(ReminderCountAsk.matches("is the reminder list empty"))
        #expect(!ReminderCountAsk.matches("which reminders are showing"))
        #expect(!ReminderCountAsk.matches("next reminder"))
        #expect(!ReminderCountAsk.matches("how many events are on this day"))
        #expect(!ReminderCountAsk.matches("is keep awake running"))
        #expect(!ReminderCountAsk.matches("how many to dos"))
    }
}
