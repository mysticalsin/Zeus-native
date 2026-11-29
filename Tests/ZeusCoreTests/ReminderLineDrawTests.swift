import Testing
@testable import ZeusCore

struct ReminderLineDrawTests {
    private func cards(_ plan: ReminderLineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherANewReminderIsTyped() {
        let typed = ReminderLineDraw.plan(see: "Open", draft: "Typed")
        #expect(cards(typed) == ["Draft", "See: Open", "Line: Typed"])
        #expect(ReminderLineAsk.line(see: "Open", draft: "Typed") == "A new reminder is typed.")
        #expect(typed.boltCaption(at: 0) == "Draft")
        #expect(typed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Line: Typed")
        #expect(typed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ReminderLineAsk.line(see: "Off", draft: "Hidden") == "Reminders access is off, so the new reminder line is hidden.")
        #expect(ReminderLineAsk.line(see: "Open", draft: "Empty") == "The new reminder line is empty.")
        #expect(cards(ReminderLineDraw.plan(see: "Off", draft: "Typed")) == ["Draft", "Can't"])
        #expect(cards(ReminderLineDraw.plan(see: "Open", draft: "Hidden")) == ["Draft", "Can't"])
        #expect(ReminderLineAsk.line(see: "Open", draft: "Blank") == "I can't read the new reminder line.")
    }

    @Test func addingAReminderStaysOffThisAsk() {
        #expect(ReminderLineAsk.matches("is a new reminder typed"))
        #expect(ReminderLineAsk.matches("Hey Zeus, is the new reminder line empty?"))
        #expect(ReminderLineAsk.matches("how's the new reminder line set"))
        #expect(ReminderLineAsk.matches("can I type a reminder"))
        #expect(!ReminderLineAsk.matches("new reminder pay rent"))
        #expect(!ReminderLineAsk.matches("which reminders are showing"))
        #expect(!ReminderLineAsk.matches("is a due time waiting"))
        #expect(!ReminderLineAsk.matches("how many reminders are showing"))
        #expect(!ReminderLineAsk.matches("is the to-do microphone on"))
        #expect(!ReminderLineAsk.matches("does the microphone chip need permission"))
    }
}
