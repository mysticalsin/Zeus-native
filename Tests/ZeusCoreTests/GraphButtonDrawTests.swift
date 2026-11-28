import Testing
@testable import ZeusCore

struct GraphButtonDrawTests {
    private func cards(_ plan: GraphButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheGraphViewButtonSays() {
        let open = GraphButtonDraw.plan(view: "Graph", more: "Shown")
        #expect(cards(open) == ["Map", "View: Graph", "More: Shown"])
        #expect(GraphButtonAsk.line(view: "Away", more: "Away") == "The graph view buttons are hidden.")
        #expect(GraphButtonAsk.line(view: "Graph", more: "Hidden") == "The button says Graph, and more in List is hidden.")
        #expect(GraphButtonAsk.line(view: "Graph", more: "Shown") == "The button says Graph, and the button says more in List.")
        #expect(GraphButtonAsk.line(view: "List", more: "Hidden") == "The button says List, and more in List is hidden.")
        #expect(open.boltCaption(at: 0) == "Map")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "More: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(GraphButtonDraw.plan(view: "List", more: "Shown")) == ["Map", "Can't"])
        #expect(GraphButtonAsk.line(view: "List", more: "Shown") == "I can't read the graph view button.")
    }

    @Test func resetFiltersAndTheAwakeRunStayOffThisAsk() {
        #expect(GraphButtonAsk.matches("what does the graph view button say"))
        #expect(GraphButtonAsk.matches("Hey Zeus, does the graph view button say list?"))
        #expect(GraphButtonAsk.matches("how's the graph view button set"))
        #expect(GraphButtonAsk.matches("does the graph view button say more"))
        #expect(GraphButtonAsk.matches("is the more in list button hidden"))
        #expect(!GraphButtonAsk.matches("what does the connection button say"))
        #expect(!GraphButtonAsk.matches("is reset filters dim"))
        #expect(!GraphButtonAsk.matches("what does the awake run button say"))
        #expect(!GraphButtonAsk.matches("what does the memory page button say"))
    }
}
