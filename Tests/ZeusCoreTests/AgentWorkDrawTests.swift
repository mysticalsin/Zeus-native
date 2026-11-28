import Testing
@testable import ZeusCore

struct AgentWorkDrawTests {
    private func cards(_ plan: AgentWorkDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whoIsWorkingAndWhoNeedsYou() {
        let idle = AgentWorkDraw.plan(work: "0", need: "0")
        #expect(cards(idle) == ["Queue", "Work: 0", "Need: 0"])
        #expect(AgentWorkAsk.line(work: "0", need: "0") == "No agents are working, and none need you.")
        #expect(idle.boltCaption(at: 0) == "Queue")
        #expect(idle.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Need: 0")
        #expect(idle.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(AgentWorkAsk.line(work: "1", need: "0") == "1 agent is working, and none need you.")
        #expect(AgentWorkAsk.line(work: "0", need: "1") == "No agents are working, and 1 needs you.")
        #expect(AgentWorkAsk.line(work: "2", need: "1") == "2 agents are working, and 1 needs you.")
        #expect(AgentWorkAsk.line(work: "3", need: "2") == "3 agents are working, and 2 need you.")
        #expect(cards(AgentWorkDraw.plan(work: "100", need: "0")) == ["Queue", "Can't"])
        #expect(AgentWorkAsk.line(work: "1", need: "Maybe") == "I can't read the agent queue.")
    }

    @Test func whoIsNamedStaysOffThisAsk() {
        #expect(AgentWorkAsk.matches("how many agents are working"))
        #expect(AgentWorkAsk.matches("Hey Zeus, how many agents need me?"))
        #expect(AgentWorkAsk.matches("are any agents waiting on me"))
        #expect(!AgentWorkAsk.matches("who is working"))
        #expect(!AgentWorkAsk.matches("are any agents running"))
        #expect(!AgentWorkAsk.matches("is a home note saved"))
        #expect(!AgentWorkAsk.matches("is the forecast ready"))
    }
}
