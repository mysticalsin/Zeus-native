import Testing
@testable import ZeusCore

struct TilingKeyDrawTests {
    private func cards(_ plan: TilingKeyDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichTilingKeyButtonIsChecked() {
        let up = TilingKeyDraw.plan(pair: "Both", card: "Up")
        #expect(cards(up) == ["Keys", "Pair: Both", "Card: Up"])
        #expect(TilingKeyAsk.line(pair: "Control", card: "Hidden") == "The checked button says Control Option, and the key card is hidden.")
        #expect(TilingKeyAsk.line(pair: "Option", card: "Up") == "The checked button says Option Command, and the key card is up.")
        #expect(TilingKeyAsk.line(pair: "Both", card: "Hidden") == "The checked button says Control Option Command, and the key card is hidden.")
        #expect(up.boltCaption(at: 0) == "Keys")
        #expect(up.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Card: Up")
        #expect(up.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(TilingKeyDraw.plan(pair: "Gone", card: "Up")) == ["Keys", "Can't"])
        #expect(TilingKeyAsk.line(pair: "Control", card: "Gone") == "I can't read the tiling key buttons.")
    }

    @Test func theGapsAndTheAccessRowStayOffThisAsk() {
        #expect(TilingKeyAsk.matches("which tiling key button is checked"))
        #expect(TilingKeyAsk.matches("Hey Zeus, is the option command button checked?"))
        #expect(TilingKeyAsk.matches("how's the tiling key button set"))
        #expect(TilingKeyAsk.matches("is the tiling key card up"))
        #expect(!TilingKeyAsk.matches("how are the tiling gaps"))
        #expect(!TilingKeyAsk.matches("what is the tiling gap"))
        #expect(!TilingKeyAsk.matches("is accessibility on for tiling"))
        #expect(!TilingKeyAsk.matches("does tiling have a key note"))
        #expect(!TilingKeyAsk.matches("what does the tiling pause button say"))
        #expect(!TilingKeyAsk.matches("does an event this day say join"))
    }
}
