import Testing
@testable import ZeusCore

struct AgentListDrawTests {
    private func cards(_ plan: AgentListDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyAgentsAreListedAndWhetherStopAllIsShowing() {
        let open = AgentListDraw.plan(count: "4", stop: "Shown", pick: "Open")
        #expect(cards(open) == ["List", "Count: 4", "Stop: Shown", "Pick: Open"])
        #expect(AgentListAsk.line(count: "4", stop: "Shown", pick: "Open") == "4 agents are listed. Stop all is showing, and the agent picker is open.")
        #expect(open.boltCaption(at: 0) == "List")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Pick: Open")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(AgentListAsk.line(count: "0", stop: "Hidden", pick: "Closed") == "No agents are listed. Stop all is hidden, and the agent picker is closed.")
        #expect(AgentListAsk.line(count: "1", stop: "Shown", pick: "Closed") == "1 agent is listed. Stop all is showing, and the agent picker is closed.")
        #expect(AgentListAsk.line(count: "1", stop: "Hidden", pick: "Open") == "1 agent is listed. Stop all is hidden, and the agent picker is open.")
        #expect(AgentListAsk.line(count: "4", stop: "Hidden", pick: "Closed") == "4 agents are listed. Stop all is hidden, and the agent picker is closed.")
        #expect(cards(AgentListDraw.plan(count: "100", stop: "Hidden", pick: "Closed")) == ["List", "Can't"])
        #expect(AgentListAsk.line(count: "2", stop: "Maybe", pick: "Open") == "I can't read the agent list.")
    }

    @Test func whoIsWorkingStaysOffThisAsk() {
        #expect(AgentListAsk.matches("how many agents are listed"))
        #expect(AgentListAsk.matches("Hey Zeus, is stop all showing?"))
        #expect(AgentListAsk.matches("how's the agent list set"))
        #expect(AgentListAsk.matches("is the agent picker open"))
        #expect(!AgentListAsk.matches("how many agents are working"))
        #expect(!AgentListAsk.matches("how many agents need me"))
        #expect(!AgentListAsk.matches("what is the agent picker shortcut"))
        #expect(!AgentListAsk.matches("how is the agent picker set"))
        #expect(!AgentListAsk.matches("what is the humidity"))
        #expect(!AgentListAsk.matches("is the notch open"))
    }
}
