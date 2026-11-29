import Testing
@testable import ZeusCore

struct HookButtonDrawTests {
    private func cards(_ plan: HookButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAgentConnectButtonSays() {
        let open = HookButtonDraw.plan(claude: "Install", codex: "Connect")
        #expect(cards(open) == ["Hook", "Claude: Install", "Codex: Connect"])
        #expect(HookButtonAsk.line(claude: "Away", codex: "Away") == "The agent connect buttons are hidden.")
        #expect(HookButtonAsk.line(claude: "Install", codex: "Connect") == "The Claude button says Install, and the Codex button says Connect. Check again is beside each.")
        #expect(HookButtonAsk.line(claude: "Busy", codex: "Repair") == "The Claude button is working, and the Codex button says Repair. Check again is beside each.")
        #expect(HookButtonAsk.line(claude: "Sign", codex: "Busy") == "The Claude button says Sign in, and the Codex button is working. Check again is beside each.")
        #expect(open.boltCaption(at: 0) == "Hook")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Codex: Connect")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HookButtonDraw.plan(claude: "Away", codex: "Repair")) == ["Hook", "Can't"])
        #expect(HookButtonAsk.line(claude: "Install", codex: "Away") == "I can't read the agent connect button.")
    }

    @Test func theInstallRowAndOfferedAgentsStayOffThisAsk() {
        #expect(HookButtonAsk.matches("what does the agent connect button say"))
        #expect(HookButtonAsk.matches("Hey Zeus, does the claude agent button say install?"))
        #expect(HookButtonAsk.matches("how's the agent connect button set"))
        #expect(HookButtonAsk.matches("does the codex agent button say sign in"))
        #expect(HookButtonAsk.matches("is the agent connect button working"))
        #expect(!HookButtonAsk.matches("what does the connection button say"))
        #expect(!HookButtonAsk.matches("what does the install row button say"))
        #expect(!HookButtonAsk.matches("which agents are offered"))
        #expect(!HookButtonAsk.matches("what does the forget meeting button say"))
    }
}
