import Testing
@testable import ZeusCore

struct ApprovalCardDrawTests {
    private func cards(_ plan: ApprovalCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAnApprovalIsWaiting() {
        let danger = ApprovalCardDraw.plan(wait: "Waiting", risk: "Danger", extra: "Both")
        #expect(cards(danger) == ["Ask", "Wait: Waiting", "Risk: Danger", "Extra: Both"])
        #expect(ApprovalCardAsk.line(wait: "None", risk: "Hidden", extra: "Hidden") == "No approval is waiting.")
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "Plain", extra: "Buttons") == "An approval is waiting, it is not marked danger, and the card has Approve and Deny.")
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "Danger", extra: "Buttons") == "An approval is waiting, it is marked danger, and the card has Approve and Deny.")
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "Plain", extra: "Clock") == "An approval is waiting, it is not marked danger, and the card is counting down.")
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "Plain", extra: "Chat") == "An approval is waiting, it is not marked danger, and the card can allow this whole chat.")
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "Danger", extra: "Both") == "An approval is waiting, it is marked danger, and the card is counting down, and it can allow this whole chat.")
        #expect(danger.boltCaption(at: 0) == "Ask")
        #expect(danger.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Extra: Both")
        #expect(danger.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ApprovalCardDraw.plan(wait: "None", risk: "Danger", extra: "Buttons")) == ["Ask", "Can't"])
        #expect(cards(ApprovalCardDraw.plan(wait: "Waiting", risk: "Hidden", extra: "Buttons")) == ["Ask", "Can't"])
        #expect(ApprovalCardAsk.line(wait: "Waiting", risk: "High", extra: "Buttons") == "I can't read the approval card.")
    }

    @Test func aVerdictStaysOffThisAsk() {
        #expect(ApprovalCardAsk.matches("is an approval waiting"))
        #expect(ApprovalCardAsk.matches("Hey Zeus, is the approval marked danger?"))
        #expect(ApprovalCardAsk.matches("how's the approval card set"))
        #expect(ApprovalCardAsk.matches("can this whole chat be allowed"))
        #expect(!ApprovalCardAsk.matches("approved"))
        #expect(!ApprovalCardAsk.matches("what does the agents card say"))
        #expect(!ApprovalCardAsk.matches("how many agents are listed"))
        #expect(!ApprovalCardAsk.matches("how many agents are working"))
        #expect(!ApprovalCardAsk.matches("what does the countdown card say"))
        #expect(!ApprovalCardAsk.matches("what does the battery card say"))
    }
}
