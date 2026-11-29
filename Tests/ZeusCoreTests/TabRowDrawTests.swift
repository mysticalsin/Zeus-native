import Testing
@testable import ZeusCore

struct TabRowDrawTests {
    private func cards(_ plan: TabRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheTabRowFits() {
        let full = TabRowDraw.plan(count: "16", fit: "Some")
        #expect(cards(full) == ["Tabs", "Count: 16", "Fit: Some"])
        #expect(TabRowAsk.line(count: "0", fit: "None") == "No tabs are switched on.")
        #expect(TabRowAsk.line(count: "1", fit: "All") == "1 tab is switched on, and the row has it.")
        #expect(TabRowAsk.line(count: "8", fit: "All") == "8 tabs are switched on, and the row has all of them.")
        #expect(TabRowAsk.line(count: "14", fit: "All") == "14 tabs are switched on, and the row has all of them.")
        #expect(TabRowAsk.line(count: "16", fit: "Some") == "16 tabs are switched on, and the row fits 14 of them.")
        #expect(full.boltCaption(at: 0) == "Tabs")
        #expect(full.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Fit: Some")
        #expect(full.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TabRowDraw.plan(count: "8", fit: "Some")) == ["Tabs", "Can't"])
        #expect(cards(TabRowDraw.plan(count: "16", fit: "All")) == ["Tabs", "Can't"])
        #expect(TabRowAsk.line(count: "100", fit: "Some") == "I can't read the tab row.")
    }

    @Test func theOpenPageStaysOffThisAsk() {
        #expect(TabRowAsk.matches("does the tab row fit"))
        #expect(TabRowAsk.matches("Hey Zeus, how many tabs are in the row?"))
        #expect(TabRowAsk.matches("how's the tab row set"))
        #expect(TabRowAsk.matches("are any tabs left out of the row"))
        #expect(!TabRowAsk.matches("which tab is open"))
        #expect(!TabRowAsk.matches("what page is open"))
        #expect(!TabRowAsk.matches("is tab editing on"))
        #expect(!TabRowAsk.matches("what are the closed wings showing"))
        #expect(!TabRowAsk.matches("is the chat line empty"))
        #expect(!TabRowAsk.matches("is a file over the shelf"))
    }
}
