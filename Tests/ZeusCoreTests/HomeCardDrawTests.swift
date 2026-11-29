import Testing
@testable import ZeusCore

struct HomeCardDrawTests {
    private func cards(_ plan: HomeCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheHomeCardButtonSays() {
        let open = HomeCardDraw.plan(focus: "Stop", agents: "Shown")
        #expect(cards(open) == ["Cards", "Focus: Stop", "Agents: Shown"])
        #expect(HomeCardAsk.line(focus: "Away", agents: "Away") == "The home card buttons are hidden.")
        #expect(HomeCardAsk.line(focus: "Hidden", agents: "Hidden") == "Start focus is hidden, and Open Agents is hidden.")
        #expect(HomeCardAsk.line(focus: "Start", agents: "Hidden") == "The button says Start focus, and Open Agents is hidden.")
        #expect(HomeCardAsk.line(focus: "Stop", agents: "Shown") == "The button says Stop focus, and the button says Open Agents.")
        #expect(HomeCardAsk.line(focus: "Hidden", agents: "Shown") == "Start focus is hidden, and the button says Open Agents.")
        #expect(open.boltCaption(at: 0) == "Cards")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Agents: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HomeCardDraw.plan(focus: "Start", agents: "Away")) == ["Cards", "Can't"])
        #expect(HomeCardAsk.line(focus: "Stop", agents: "Away") == "I can't read the home card button.")
    }

    @Test func theFocusPageAndTheHomeStripStayOffThisAsk() {
        #expect(HomeCardAsk.matches("what does the home card button say"))
        #expect(HomeCardAsk.matches("Hey Zeus, does the home card button say start focus?"))
        #expect(HomeCardAsk.matches("how's the home card button set"))
        #expect(HomeCardAsk.matches("does the home card button say open agents"))
        #expect(HomeCardAsk.matches("is the home card button hidden"))
        #expect(!HomeCardAsk.matches("what does the focus button say"))
        #expect(!HomeCardAsk.matches("does the focus button say start"))
        #expect(!HomeCardAsk.matches("what does the home strip button say"))
        #expect(!HomeCardAsk.matches("what does the approval button say"))
    }
}
