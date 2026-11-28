import Testing
@testable import ZeusCore

struct JoinButtonDrawTests {
    private func cards(_ plan: JoinButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheConnectionButtonSays() {
        let mixed = JoinButtonDraw.plan(claude: "Repair", codex: "Connect")
        #expect(cards(mixed) == ["Join", "Claude: Repair", "Codex: Connect"])
        #expect(JoinButtonAsk.line(claude: "Connect", codex: "Connect") == "The Claude button says Connect, and the Codex button says Connect. Check again is beside each.")
        #expect(JoinButtonAsk.line(claude: "Repair", codex: "Connect") == "The Claude button says Repair, and the Codex button says Connect. Check again is beside each.")
        #expect(JoinButtonAsk.line(claude: "Connect", codex: "Repair") == "The Claude button says Connect, and the Codex button says Repair. Check again is beside each.")
        #expect(JoinButtonAsk.line(claude: "Repair", codex: "Repair") == "The Claude button says Repair, and the Codex button says Repair. Check again is beside each.")
        #expect(mixed.boltCaption(at: 0) == "Join")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Codex: Connect")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(JoinButtonDraw.plan(claude: "Open", codex: "Connect")) == ["Join", "Can't"])
        #expect(JoinButtonAsk.line(claude: "Repair", codex: "Off") == "I can't read the connection button.")
    }

    @Test func offeredAgentsAndTheExtensionsButtonStayOffThisAsk() {
        #expect(JoinButtonAsk.matches("what does the connection button say"))
        #expect(JoinButtonAsk.matches("Hey Zeus, does the claude connection say repair?"))
        #expect(JoinButtonAsk.matches("how's the connection button set"))
        #expect(JoinButtonAsk.matches("does the codex connection say connect"))
        #expect(JoinButtonAsk.matches("is check again beside the connection"))
        #expect(!JoinButtonAsk.matches("which agents are offered"))
        #expect(!JoinButtonAsk.matches("which agents are connected"))
        #expect(!JoinButtonAsk.matches("is claude offered"))
        #expect(!JoinButtonAsk.matches("how is new chat set"))
        #expect(!JoinButtonAsk.matches("what does the extensions button say"))
        #expect(!JoinButtonAsk.matches("what does the name button say"))
    }
}
