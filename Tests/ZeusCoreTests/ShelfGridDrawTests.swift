import Testing
@testable import ZeusCore

struct ShelfGridDrawTests {
    private func cards(_ plan: ShelfGridDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyLooseFilesAndStacksTheShelfGridDraws() {
        let mixed = ShelfGridDraw.plan(files: "3", stacks: "2")
        #expect(cards(mixed) == ["Cells", "Files: 3", "Stacks: 2"])
        #expect(ShelfGridAsk.line(files: "3", stacks: "2") == "The shelf grid has 3 files and 2 stacks.")
        #expect(mixed.boltCaption(at: 0) == "Cells")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Stacks: 2")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ShelfGridAsk.line(files: "0", stacks: "0") == "The shelf grid is empty.")
        #expect(ShelfGridAsk.line(files: "1", stacks: "0") == "The shelf grid has 1 file and no stacks.")
        #expect(ShelfGridAsk.line(files: "0", stacks: "1") == "The shelf grid has no loose files and 1 stack.")
        #expect(ShelfGridAsk.line(files: "1", stacks: "1") == "The shelf grid has 1 file and 1 stack.")
        #expect(cards(ShelfGridDraw.plan(files: "1000", stacks: "0")) == ["Cells", "Can't"])
        #expect(ShelfGridAsk.line(files: "1000", stacks: "1") == "I can't read the shelf grid.")
    }

    @Test func theFileNamesStayOffThisAsk() {
        #expect(ShelfGridAsk.matches("how many loose shelf files"))
        #expect(ShelfGridAsk.matches("Hey Zeus, are there loose files on the shelf?"))
        #expect(ShelfGridAsk.matches("how's the shelf grid set"))
        #expect(ShelfGridAsk.matches("is the shelf a mix of files and stacks"))
        #expect(!ShelfGridAsk.matches("how many shelf stacks are there"))
        #expect(!ShelfGridAsk.matches("how many shelf files are verified"))
        #expect(!ShelfGridAsk.matches("how many files on the shelf"))
        #expect(!ShelfGridAsk.matches("what is on the shelf"))
        #expect(!ShelfGridAsk.matches("how many shelf files are media"))
        #expect(!ShelfGridAsk.matches("is the month card on home"))
    }
}
