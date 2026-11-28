import Testing
@testable import ZeusCore

struct AgentPickDrawTests {
    private func cards(_ plan: AgentPickDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDefaultAgentButtonSays() {
        let open = AgentPickDraw.plan(pick: "Claude", guide: "Shown")
        #expect(cards(open) == ["Pick", "Pick: Claude", "Guide: Shown"])
        #expect(AgentPickAsk.line(pick: "Away", guide: "Away") == "The default agent buttons are hidden.")
        #expect(AgentPickAsk.line(pick: "Codex", guide: "Shown") == "The button says Codex, and it is selected. The button says Claude Code. The button says Open guide.")
        #expect(AgentPickAsk.line(pick: "Claude", guide: "Shown") == "The button says Codex. The button says Claude Code, and it is selected. The button says Open guide.")
        #expect(AgentPickAsk.line(pick: "Other", guide: "Shown") == "The buttons say Codex and Claude Code, and neither is selected. The button says Open guide.")
        #expect(open.boltCaption(at: 0) == "Pick")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Guide: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AgentPickDraw.plan(pick: "Codex", guide: "Away")) == ["Pick", "Can't"])
        #expect(AgentPickAsk.line(pick: "Claude", guide: "Away") == "I can't read the default agent button.")
    }

    @Test func theDefaultAgentStatusAndTheDiskAllowStayOffThisAsk() {
        #expect(AgentPickAsk.matches("what does the default agent button say"))
        #expect(AgentPickAsk.matches("Hey Zeus, is codex the default agent button?"))
        #expect(AgentPickAsk.matches("how's the default agent button set"))
        #expect(AgentPickAsk.matches("does the default agent button say claude code"))
        #expect(AgentPickAsk.matches("is the default agent button hidden"))
        #expect(!AgentPickAsk.matches("what is the default agent"))
        #expect(!AgentPickAsk.matches("how is the default agent set"))
        #expect(!AgentPickAsk.matches("which agents are offered"))
        #expect(!AgentPickAsk.matches("what does the disk allow button say"))
    }
}
