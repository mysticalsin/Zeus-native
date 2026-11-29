import Testing
@testable import ZeusCore

struct MemoryPagesDrawTests {
    private func cards(_ plan: MemoryPagesDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyMemoryPagesAreSavedAndHowManyArePinned() {
        let empty = MemoryPagesDraw.plan(saved: "0", pinned: "0")
        #expect(cards(empty) == ["Pages", "Saved: 0", "Pinned: 0"])
        #expect(MemoryPagesAsk.line(saved: "0", pinned: "0") == "No memory pages are saved.")
        #expect(empty.boltCaption(at: 0) == "Pages")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pinned: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(MemoryPagesAsk.line(saved: "1", pinned: "0") == "1 memory page is saved, and it is not pinned.")
        #expect(MemoryPagesAsk.line(saved: "1", pinned: "1") == "1 memory page is saved, and it is pinned.")
        #expect(MemoryPagesAsk.line(saved: "4", pinned: "0") == "4 memory pages are saved, and none are pinned.")
        #expect(MemoryPagesAsk.line(saved: "4", pinned: "1") == "4 memory pages are saved, and 1 is pinned.")
        #expect(MemoryPagesAsk.line(saved: "4", pinned: "4") == "4 memory pages are saved, and all are pinned.")
        #expect(cards(MemoryPagesDraw.plan(saved: "1", pinned: "2")) == ["Pages", "Can't"])
        #expect(MemoryPagesAsk.line(saved: "1000", pinned: "0") == "I can't read the memory pages.")
    }

    @Test func learningStaysOffThisAsk() {
        #expect(MemoryPagesAsk.matches("how many memory pages"))
        #expect(MemoryPagesAsk.matches("Hey Zeus, are any memory pages pinned?"))
        #expect(MemoryPagesAsk.matches("are there any memory pages"))
        #expect(!MemoryPagesAsk.matches("is memory learning on"))
        #expect(!MemoryPagesAsk.matches("how many meetings are forgotten"))
        #expect(!MemoryPagesAsk.matches("how is the second brain set"))
        #expect(!MemoryPagesAsk.matches("is a home note saved"))
        #expect(!MemoryPagesAsk.matches("how many apps have alerts"))
    }
}
