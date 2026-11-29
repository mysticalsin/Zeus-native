import Testing
@testable import ZeusCore

struct ShelfBrainDrawTests {
    private func cards(_ plan: ShelfBrainDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheShelfFileMenuSays() {
        let some = ShelfBrainDraw.plan(face: "Files", stick: "Some")
        #expect(cards(some) == ["Brain", "Face: Files", "Stick: Some"])
        #expect(ShelfBrainAsk.line(face: "Empty", stick: "Hidden") == "There is no loose file, so Save to Brain and Make Sticky are hidden.")
        #expect(ShelfBrainAsk.line(face: "Files", stick: "None") == "Each file says Save to Brain, and Make Sticky is hidden.")
        #expect(ShelfBrainAsk.line(face: "Files", stick: "All") == "Each file says Save to Brain and Make Sticky.")
        #expect(some.boltCaption(at: 0) == "Brain")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Stick: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ShelfBrainDraw.plan(face: "Empty", stick: "Some")) == ["Brain", "Can't"])
        #expect(ShelfBrainAsk.line(face: "Files", stick: "Gone") == "I can't read the shelf file menu.")
    }

    @Test func airDropAndAStackStayOffThisAsk() {
        #expect(ShelfBrainAsk.matches("what does the shelf file menu say"))
        #expect(ShelfBrainAsk.matches("Hey Zeus, is make sticky on a shelf file?"))
        #expect(ShelfBrainAsk.matches("how's the shelf file menu set"))
        #expect(ShelfBrainAsk.matches("is save to brain on a shelf file"))
        #expect(!ShelfBrainAsk.matches("is airdrop on the shelf"))
        #expect(!ShelfBrainAsk.matches("is fling to on the shelf"))
        #expect(!ShelfBrainAsk.matches("what does a shelf stack say"))
        #expect(!ShelfBrainAsk.matches("is transcribe on a shelf file"))
        #expect(!ShelfBrainAsk.matches("what does the recordly export button say"))
    }
}
