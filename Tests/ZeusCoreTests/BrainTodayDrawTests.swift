import Testing
@testable import ZeusCore

struct BrainTodayDrawTests {
    private func cards(_ plan: BrainTodayDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyBrainTasksAreShowingAndHowManyAreForToday() {
        let ready = BrainTodayDraw.plan(see: "Ready", shown: "4", today: "1")
        #expect(cards(ready) == ["Brain", "See: Ready", "Shown: 4", "Today: 1"])
        #expect(BrainTodayAsk.line(see: "Ready", shown: "4", today: "1") == "4 brain tasks are showing, and 1 is for today.")
        #expect(ready.boltCaption(at: 0) == "Brain")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Today: 1")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(BrainTodayAsk.line(see: "Reading", shown: "Hidden", today: "Hidden") == "Today's brain list is still being read.")
        #expect(BrainTodayAsk.line(see: "Missing", shown: "Hidden", today: "Hidden") == "No brain folder is open, so today's tasks are hidden.")
        #expect(BrainTodayAsk.line(see: "Clear", shown: "0", today: "None") == "Nothing is open in the brain for today.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "1", today: "0") == "1 brain task is showing, and it is not for today.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "1", today: "1") == "1 brain task is showing, and it is for today.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "4", today: "0") == "4 brain tasks are showing, and none are for today.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "4", today: "2") == "4 brain tasks are showing, and 2 are for today.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "4", today: "4") == "4 brain tasks are showing, and all are for today.")
        #expect(cards(BrainTodayDraw.plan(see: "Ready", shown: "0", today: "0")) == ["Brain", "Can't"])
        #expect(cards(BrainTodayDraw.plan(see: "Clear", shown: "0", today: "0")) == ["Brain", "Can't"])
        #expect(cards(BrainTodayDraw.plan(see: "Reading", shown: "1", today: "Hidden")) == ["Brain", "Can't"])
        #expect(BrainTodayAsk.line(see: "Ready", shown: "4", today: "5") == "I can't read today's brain list.")
        #expect(BrainTodayAsk.line(see: "Ready", shown: "100", today: "0") == "I can't read today's brain list.")
    }

    @Test func theSecondBrainSetupStaysOffThisAsk() {
        #expect(BrainTodayAsk.matches("how many brain tasks are showing"))
        #expect(BrainTodayAsk.matches("Hey Zeus, are any brain tasks for today?"))
        #expect(BrainTodayAsk.matches("how's the brain today list set"))
        #expect(BrainTodayAsk.matches("is today's brain list still loading"))
        #expect(!BrainTodayAsk.matches("how is the second brain set"))
        #expect(!BrainTodayAsk.matches("is a vault connected"))
        #expect(!BrainTodayAsk.matches("how many memory pages"))
        #expect(!BrainTodayAsk.matches("how many to-dos"))
        #expect(!BrainTodayAsk.matches("is the notch open"))
        #expect(!BrainTodayAsk.matches("how many world clock cities"))
    }
}
