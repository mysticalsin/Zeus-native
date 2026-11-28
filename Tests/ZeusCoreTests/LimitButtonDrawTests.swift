import Testing
@testable import ZeusCore

struct LimitButtonDrawTests {
    private func cards(_ plan: LimitButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLimitButtonSays() {
        let typed = LimitButtonDraw.plan(set: "Ready", drop: "Shown")
        #expect(cards(typed) == ["Limit", "Set: Ready", "Drop: Shown"])
        #expect(LimitButtonAsk.line(set: "Away", drop: "Away") == "The limit buttons are hidden.")
        #expect(LimitButtonAsk.line(set: "Dim", drop: "Hidden") == "Set limit is dim, and Remove is hidden.")
        #expect(LimitButtonAsk.line(set: "Ready", drop: "Hidden") == "The button says Set limit, and Remove is hidden.")
        #expect(LimitButtonAsk.line(set: "Dim", drop: "Shown") == "Set limit is dim, and the button says Remove.")
        #expect(LimitButtonAsk.line(set: "Ready", drop: "Shown") == "The buttons say Set limit and Remove.")
        #expect(typed.boltCaption(at: 0) == "Limit")
        #expect(typed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(typed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LimitButtonDraw.plan(set: "Away", drop: "Shown")) == ["Limit", "Can't"])
        #expect(LimitButtonAsk.line(set: "Ready", drop: "Away") == "I can't read the limit button.")
    }

    @Test func theMonthlyLimitAndTheVaultButtonStayOffThisAsk() {
        #expect(LimitButtonAsk.matches("what does the limit button say"))
        #expect(LimitButtonAsk.matches("Hey Zeus, does the limit button say set limit?"))
        #expect(LimitButtonAsk.matches("how's the limit button set"))
        #expect(LimitButtonAsk.matches("does the limit button say remove"))
        #expect(LimitButtonAsk.matches("is the limit button hidden"))
        #expect(!LimitButtonAsk.matches("how is the monthly limit set"))
        #expect(!LimitButtonAsk.matches("how is jev set"))
        #expect(!LimitButtonAsk.matches("what does the jev key button say"))
        #expect(!LimitButtonAsk.matches("what does the jev button say"))
        #expect(!LimitButtonAsk.matches("what does the vault button say"))
    }
}
