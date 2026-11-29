import Testing
@testable import ZeusCore

struct VaultSendDrawTests {
    private func cards(_ plan: VaultSendDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheVaultExportButtonSays() {
        let open = VaultSendDraw.plan(left: "Close", side: "Review")
        #expect(cards(open) == ["Send", "Left: Close", "Side: Review"])
        #expect(VaultSendAsk.line(left: "Away", side: "Away") == "The vault export buttons are hidden.")
        #expect(VaultSendAsk.line(left: "Stop", side: "None") == "The button says Stop.")
        #expect(VaultSendAsk.line(left: "Close", side: "Pick") == "The button says Close, and Review export is dim.")
        #expect(VaultSendAsk.line(left: "Close", side: "Review") == "The button says Close, and the button says Review export.")
        #expect(VaultSendAsk.line(left: "Close", side: "Wait") == "The button says Close, the button says Back, and Export selected is dim.")
        #expect(VaultSendAsk.line(left: "Close", side: "Retry") == "The button says Close, the button says Abandon recovery\u{2026}, the button says Check result, and the button says Retry same export.")
        #expect(VaultSendAsk.line(left: "Close", side: "Ask") == "The buttons say Abandon recovery and Keep recovery.")
        #expect(open.boltCaption(at: 0) == "Send")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Side: Review")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VaultSendDraw.plan(left: "Stop", side: "Review")) == ["Send", "Can't"])
        #expect(VaultSendAsk.line(left: "Close", side: "Away") == "I can't read the vault export button.")
    }

    @Test func theVaultPageAndRecordlyExportStayOffThisAsk() {
        #expect(VaultSendAsk.matches("what does the vault export button say"))
        #expect(VaultSendAsk.matches("Hey Zeus, does the vault export button say stop?"))
        #expect(VaultSendAsk.matches("how's the vault export button set"))
        #expect(VaultSendAsk.matches("does the vault export button say review export"))
        #expect(VaultSendAsk.matches("is the vault export button hidden"))
        #expect(!VaultSendAsk.matches("what does the vault button say"))
        #expect(!VaultSendAsk.matches("what does the recordly export button say"))
        #expect(!VaultSendAsk.matches("what does the connection button say"))
        #expect(!VaultSendAsk.matches("what does the memory bar button say"))
    }
}
