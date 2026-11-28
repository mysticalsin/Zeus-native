import Testing
@testable import ZeusCore

struct RuleButtonDrawTests {
    private func cards(_ plan: RuleButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAdminRuleButtonSays() {
        let held = RuleButtonDraw.plan(face: "Held", list: "Add")
        #expect(cards(held) == ["Rule", "Face: Held", "List: Add"])
        #expect(RuleButtonAsk.line(face: "Held", list: "Add") == "The admin rule button says Remove, and it is dim, and the freeze list says Add from running apps.")
        #expect(RuleButtonAsk.line(face: "Wait", list: "Done") == "The admin rule button says Waiting\u{2026}, and the freeze list says Done.")
        #expect(RuleButtonAsk.line(face: "Setup", list: "Add") == "The admin rule button says Set up, and the freeze list says Add from running apps.")
        #expect(held.boltCaption(at: 0) == "Rule")
        #expect(held.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "List: Add")
        #expect(held.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RuleButtonDraw.plan(face: "Remove", list: "Gone")) == ["Rule", "Can't"])
        #expect(RuleButtonAsk.line(face: "Setup", list: "Missing") == "I can't read the admin rule button.")
    }

    @Test func theRuleStatusAndThePrompterNotesStayOffThisAsk() {
        #expect(RuleButtonAsk.matches("what does the admin rule button say"))
        #expect(RuleButtonAsk.matches("Hey Zeus, does the admin rule button say remove?"))
        #expect(RuleButtonAsk.matches("how's the admin rule button set"))
        #expect(RuleButtonAsk.matches("does the freeze list say done"))
        #expect(!RuleButtonAsk.matches("how is the admin rule set"))
        #expect(!RuleButtonAsk.matches("how many apps freeze"))
        #expect(!RuleButtonAsk.matches("how is insomnia set"))
        #expect(!RuleButtonAsk.matches("is the insomnia rule set up"))
        #expect(!RuleButtonAsk.matches("what does the prompter notes button say"))
    }
}
