import Testing
@testable import ZeusCore

struct VaultButtonDrawTests {
    private func cards(_ plan: VaultButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheVaultButtonSays() {
        let linked = VaultButtonDraw.plan(pick: "Ready", drop: "Shown")
        #expect(cards(linked) == ["Vault", "Pick: Ready", "Drop: Shown"])
        #expect(VaultButtonAsk.line(pick: "Away", drop: "Away") == "The vault buttons are hidden.")
        #expect(VaultButtonAsk.line(pick: "Ready", drop: "Hidden") == "The button says Choose\u{2026}, and Disconnect is hidden.")
        #expect(VaultButtonAsk.line(pick: "Ready", drop: "Shown") == "The buttons say Choose\u{2026} and Disconnect.")
        #expect(linked.boltCaption(at: 0) == "Vault")
        #expect(linked.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(linked.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(VaultButtonDraw.plan(pick: "Ready", drop: "Away")) == ["Vault", "Can't"])
        #expect(VaultButtonAsk.line(pick: "Away", drop: "Shown") == "I can't read the vault button.")
    }

    @Test func theSecondBrainAndTheJevKeyStayOffThisAsk() {
        #expect(VaultButtonAsk.matches("what does the vault button say"))
        #expect(VaultButtonAsk.matches("Hey Zeus, does the vault button say choose?"))
        #expect(VaultButtonAsk.matches("how's the vault button set"))
        #expect(VaultButtonAsk.matches("does the vault button say disconnect"))
        #expect(VaultButtonAsk.matches("is the vault button hidden"))
        #expect(!VaultButtonAsk.matches("how is the second brain set"))
        #expect(!VaultButtonAsk.matches("is a vault connected"))
        #expect(!VaultButtonAsk.matches("which vault access"))
        #expect(!VaultButtonAsk.matches("is the vault read only"))
        #expect(!VaultButtonAsk.matches("what does the jev key button say"))
    }
}
