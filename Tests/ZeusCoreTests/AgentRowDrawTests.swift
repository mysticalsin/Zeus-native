import Testing
@testable import ZeusCore

struct AgentRowDrawTests {
    private func cards(_ plan: AgentRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAgentRowButtonSays() {
        let open = AgentRowDraw.plan(stop: "Shown", jump: "Shown")
        #expect(cards(open) == ["Row", "Stop: Shown", "Jump: Shown"])
        #expect(AgentRowAsk.line(stop: "Away", jump: "Away") == "The agent row buttons are hidden.")
        #expect(AgentRowAsk.line(stop: "Hidden", jump: "Hidden") == "Stop is hidden, and Open terminal is hidden.")
        #expect(AgentRowAsk.line(stop: "Shown", jump: "Hidden") == "The button says Stop, and Open terminal is hidden.")
        #expect(AgentRowAsk.line(stop: "Hidden", jump: "Shown") == "Stop is hidden, and the button says Open terminal.")
        #expect(AgentRowAsk.line(stop: "Shown", jump: "Shown") == "The button says Stop, and the button says Open terminal.")
        #expect(open.boltCaption(at: 0) == "Row")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Jump: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AgentRowDraw.plan(stop: "Shown", jump: "Away")) == ["Row", "Can't"])
        #expect(AgentRowAsk.line(stop: "Away", jump: "Shown") == "I can't read the agent row button.")
    }

    @Test func stopAllAndTheHomeCardStayOffThisAsk() {
        #expect(AgentRowAsk.matches("what does the agent row button say"))
        #expect(AgentRowAsk.matches("Hey Zeus, does the agent row button say stop?"))
        #expect(AgentRowAsk.matches("how's the agent row button set"))
        #expect(AgentRowAsk.matches("does the agent row button say open terminal"))
        #expect(AgentRowAsk.matches("is the agent row button hidden"))
        #expect(!AgentRowAsk.matches("is stop all showing"))
        #expect(!AgentRowAsk.matches("how many agents are listed"))
        #expect(!AgentRowAsk.matches("what does the home card button say"))
        #expect(!AgentRowAsk.matches("what does the approval button say"))
    }
}
