import Testing
@testable import ZeusCore

struct StickyBoardDrawTests {
    private func cards(_ plan: StickyBoardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func savedStickiesAndTheEdge() {
        let empty = StickyBoardDraw.plan(saved: "0", edge: "0")
        #expect(cards(empty) == ["Stickies", "Saved: 0", "Edge: 0"])
        #expect(StickyBoardAsk.line(saved: "0", edge: "0") == "No stickies are saved.")
        #expect(empty.boltCaption(at: 0) == "Stickies")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Edge: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(StickyBoardAsk.line(saved: "1", edge: "0") == "1 sticky is saved, and it is floating.")
        #expect(StickyBoardAsk.line(saved: "1", edge: "1") == "1 sticky is saved, and it is tucked on a screen edge.")
        #expect(StickyBoardAsk.line(saved: "3", edge: "0") == "3 stickies are saved, and all are floating.")
        #expect(StickyBoardAsk.line(saved: "3", edge: "2") == "3 stickies are saved, and 2 are tucked on a screen edge.")
        #expect(cards(StickyBoardDraw.plan(saved: "1", edge: "2")) == ["Stickies", "Can't"])
        #expect(StickyBoardAsk.line(saved: "1000", edge: "0") == "I can't read the stickies.")
    }

    @Test func theShelfStaysOffThisAsk() {
        #expect(StickyBoardAsk.matches("how many stickies are saved"))
        #expect(StickyBoardAsk.matches("Hey Zeus, are any stickies on the edge?"))
        #expect(StickyBoardAsk.matches("how many stickies are floating"))
        #expect(!StickyBoardAsk.matches("what is on the shelf"))
        #expect(!StickyBoardAsk.matches("how many extra dictation modes"))
        #expect(!StickyBoardAsk.matches("how is the second brain set"))
        #expect(!StickyBoardAsk.matches("is the polyglot bar pinned"))
    }
}
