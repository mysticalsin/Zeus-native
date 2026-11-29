import Testing
@testable import ZeusCore

struct AgentCardDrawTests {
    private func cards(_ plan: AgentCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAgentsCardSays() {
        let mixed = AgentCardDraw.plan(see: "On", listed: "4", work: "2")
        #expect(cards(mixed) == ["Crew", "See: On", "Listed: 4", "Work: 2"])
        #expect(AgentCardAsk.line(see: "Off", listed: "Hidden", work: "Hidden") == "The agents card is not on Home.")
        #expect(AgentCardAsk.line(see: "On", listed: "0", work: "0") == "The agents card says no agents are running.")
        #expect(AgentCardAsk.line(see: "On", listed: "1", work: "0") == "The agents card says 1 agent, and none are working.")
        #expect(AgentCardAsk.line(see: "On", listed: "1", work: "1") == "The agents card says 1 agent, and that one is working.")
        #expect(AgentCardAsk.line(see: "On", listed: "4", work: "1") == "The agents card says 4 agents, and 1 is working.")
        #expect(AgentCardAsk.line(see: "On", listed: "4", work: "2") == "The agents card says 4 agents, and 2 are working.")
        #expect(AgentCardAsk.line(see: "On", listed: "4", work: "4") == "The agents card says 4 agents, and all of them are working.")
        #expect(mixed.boltCaption(at: 0) == "Crew")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Work: 2")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(AgentCardDraw.plan(see: "On", listed: "1", work: "2")) == ["Crew", "Can't"])
        #expect(cards(AgentCardDraw.plan(see: "Off", listed: "1", work: "0")) == ["Crew", "Can't"])
        #expect(AgentCardAsk.line(see: "On", listed: "100", work: "0") == "I can't read the agents card.")
    }

    @Test func theAgentListStaysOffThisAsk() {
        #expect(AgentCardAsk.matches("what does the agents card say"))
        #expect(AgentCardAsk.matches("Hey Zeus, is the agents card on home?"))
        #expect(AgentCardAsk.matches("how's the agents card set"))
        #expect(AgentCardAsk.matches("does the agents card say nobody is running"))
        #expect(!AgentCardAsk.matches("how many agents are listed"))
        #expect(!AgentCardAsk.matches("how many agents are working"))
        #expect(!AgentCardAsk.matches("is stop all showing"))
        #expect(!AgentCardAsk.matches("how many agents need me"))
        #expect(!AgentCardAsk.matches("what does the countdown card say"))
        #expect(!AgentCardAsk.matches("what does the battery card say"))
    }
}
