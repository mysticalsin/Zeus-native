import Testing
@testable import ZeusCore

struct ShelfDropDrawTests {
    private func cards(_ plan: ShelfDropDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAFileIsOverTheShelf() {
        let hot = ShelfDropDraw.plan(aim: "Hot", hold: "Holding")
        #expect(cards(hot) == ["Drop", "Aim: Hot", "Hold: Holding"])
        #expect(ShelfDropAsk.line(aim: "Rest", hold: "Empty") == "The shelf drop well is quiet, and the shelf is empty.")
        #expect(ShelfDropAsk.line(aim: "Rest", hold: "Holding") == "The shelf drop well is quiet, and the shelf is holding files.")
        #expect(ShelfDropAsk.line(aim: "Hot", hold: "Empty") == "A file is over the shelf, and the shelf is empty.")
        #expect(ShelfDropAsk.line(aim: "Hot", hold: "Holding") == "A file is over the shelf, and the shelf is holding files.")
        #expect(hot.boltCaption(at: 0) == "Drop")
        #expect(hot.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hold: Holding")
        #expect(hot.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ShelfDropDraw.plan(aim: "Warm", hold: "Empty")) == ["Drop", "Can't"])
        #expect(ShelfDropAsk.line(aim: "Hot", hold: "Full") == "I can't read the shelf drop well.")
    }

    @Test func theShelfGridStaysOffThisAsk() {
        #expect(ShelfDropAsk.matches("is a file over the shelf"))
        #expect(ShelfDropAsk.matches("Hey Zeus, is the shelf drop lit?"))
        #expect(ShelfDropAsk.matches("how's the shelf drop set"))
        #expect(ShelfDropAsk.matches("can I drop a file on the shelf"))
        #expect(!ShelfDropAsk.matches("how many loose shelf files"))
        #expect(!ShelfDropAsk.matches("how is the shelf grid set"))
        #expect(!ShelfDropAsk.matches("are there loose files on the shelf"))
        #expect(!ShelfDropAsk.matches("how many shelf cells are stacks"))
        #expect(!ShelfDropAsk.matches("does recordly have a notice"))
        #expect(!ShelfDropAsk.matches("what are the closed wings showing"))
    }
}
