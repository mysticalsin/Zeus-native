import Testing
@testable import ZeusCore

struct AppsButtonDrawTests {
    private func cards(_ plan: AppsButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheFreezeAppButtonSays() {
        let both = AppsButtonDraw.plan(drop: "Remove", add: "Add")
        #expect(cards(both) == ["Apps", "Drop: Remove", "Add: Add"])
        #expect(AppsButtonAsk.line(drop: "Hidden", add: "Hidden") == "No frozen app says Remove, and Add is hidden.")
        #expect(AppsButtonAsk.line(drop: "Remove", add: "Hidden") == "Every frozen app says Remove, and Add is hidden.")
        #expect(AppsButtonAsk.line(drop: "Hidden", add: "Add") == "No frozen app says Remove, and Add is on the picker.")
        #expect(AppsButtonAsk.line(drop: "Remove", add: "Add") == "Every frozen app says Remove, and Add is on the picker.")
        #expect(both.boltCaption(at: 0) == "Apps")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Add: Add")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AppsButtonDraw.plan(drop: "Done", add: "Add")) == ["Apps", "Can't"])
        #expect(AppsButtonAsk.line(drop: "Remove", add: "Off") == "I can't read the freeze app button.")
    }

    @Test func theAdminRuleAndTheAlertAllowStayOffThisAsk() {
        #expect(AppsButtonAsk.matches("what does the freeze app button say"))
        #expect(AppsButtonAsk.matches("Hey Zeus, does a frozen app say remove?"))
        #expect(AppsButtonAsk.matches("how's the freeze app button set"))
        #expect(AppsButtonAsk.matches("is add on the freeze picker"))
        #expect(AppsButtonAsk.matches("is remove hidden on the freeze list"))
        #expect(!AppsButtonAsk.matches("what does the admin rule button say"))
        #expect(!AppsButtonAsk.matches("does the freeze list say done"))
        #expect(!AppsButtonAsk.matches("how is the admin rule set"))
        #expect(!AppsButtonAsk.matches("how many apps freeze"))
        #expect(!AppsButtonAsk.matches("what does the alert allow button say"))
        #expect(!AppsButtonAsk.matches("what does the beamer card button say"))
    }
}
