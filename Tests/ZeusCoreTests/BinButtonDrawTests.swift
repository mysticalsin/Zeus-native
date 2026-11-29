import Testing
@testable import ZeusCore

struct BinButtonDrawTests {
    private func cards(_ plan: BinButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheShelfRemoveButtonSays() {
        let open = BinButtonDraw.plan(see: "Files", spot: "Shown")
        #expect(cards(open) == ["Bin", "See: Files", "Spot: Shown"])
        #expect(BinButtonAsk.line(see: "Away", spot: "Away") == "The shelf page is not up, so Remove is hidden.")
        #expect(BinButtonAsk.line(see: "Empty", spot: "Hidden") == "The shelf is empty, so Remove is hidden.")
        #expect(BinButtonAsk.line(see: "Stacks", spot: "Hidden") == "The shelf is only stacks, so Remove is not on a file.")
        #expect(BinButtonAsk.line(see: "Ribbon", spot: "Hidden") == "A stack is open, so Remove is not on a file.")
        #expect(BinButtonAsk.line(see: "Files", spot: "Hidden") == "Each file says Remove, and it is hidden until the pointer is over one.")
        #expect(BinButtonAsk.line(see: "Files", spot: "Shown") == "The file under the pointer says Remove.")
        #expect(open.boltCaption(at: 0) == "Bin")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Spot: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BinButtonDraw.plan(see: "Away", spot: "Shown")) == ["Bin", "Can't"])
        #expect(BinButtonAsk.line(see: "Files", spot: "Away") == "I can't read the shelf remove button.")
        #expect(BinButtonAsk.line(see: "Ribbon", spot: "Shown") == "I can't read the shelf remove button.")
    }

    @Test func theShelfSendAndStackMenuStayOffThisAsk() {
        #expect(BinButtonAsk.matches("what does the shelf remove button say"))
        #expect(BinButtonAsk.matches("Hey Zeus, does the shelf remove button say remove?"))
        #expect(BinButtonAsk.matches("how's the shelf remove button set"))
        #expect(BinButtonAsk.matches("is remove on a shelf file"))
        #expect(BinButtonAsk.matches("is the shelf remove button hidden"))
        #expect(!BinButtonAsk.matches("is airdrop on the shelf"))
        #expect(!BinButtonAsk.matches("is transcribe on a shelf file"))
        #expect(!BinButtonAsk.matches("what does the shelf file menu say"))
        #expect(!BinButtonAsk.matches("what does a shelf stack say"))
        #expect(!BinButtonAsk.matches("what does the dictation pill button say"))
        #expect(!BinButtonAsk.matches("is remove on the voice provider row"))
    }
}
