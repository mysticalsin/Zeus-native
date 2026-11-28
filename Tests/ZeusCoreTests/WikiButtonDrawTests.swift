import Testing
@testable import ZeusCore

struct WikiButtonDrawTests {
    private func cards(_ plan: WikiButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryPageButtonSays() {
        let open = WikiButtonDraw.plan(pin: "Unpin", hand: "Lift")
        #expect(cards(open) == ["Page", "Pin: Unpin", "Hand: Lift"])
        #expect(WikiButtonAsk.line(pin: "Away", hand: "Away") == "The memory page buttons are hidden.")
        #expect(WikiButtonAsk.line(pin: "Pin", hand: "Own") == "The button says Pin, the button says Make personal, and the button says Export\u{2026}. Delete is on the page.")
        #expect(WikiButtonAsk.line(pin: "Unpin", hand: "Lift") == "The button says Unpin, the button says Promote to global\u{2026}, and the button says Export\u{2026}. Delete is on the page.")
        #expect(WikiButtonAsk.line(pin: "Pin", hand: "Hold") == "The button says Pin, Promote to global\u{2026} is dim, and Export\u{2026} is dim. The button says I've reviewed this. Delete is on the page.")
        #expect(WikiButtonAsk.line(pin: "Unpin", hand: "Send") == "The button says Unpin, Promote to global\u{2026} is dim, and the button says Export\u{2026}. The button says Promote with these acknowledged, and Cancel is beside it. Delete is on the page.")
        #expect(open.boltCaption(at: 0) == "Page")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Hand: Lift")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(WikiButtonDraw.plan(pin: "Pin", hand: "Away")) == ["Page", "Can't"])
        #expect(WikiButtonAsk.line(pin: "Away", hand: "Lift") == "I can't read the memory page button.")
    }

    @Test func theMemoryWindowAndTheEngineStayOffThisAsk() {
        #expect(WikiButtonAsk.matches("what does the memory page button say"))
        #expect(WikiButtonAsk.matches("Hey Zeus, does the memory page button say unpin?"))
        #expect(WikiButtonAsk.matches("how's the memory page button set"))
        #expect(WikiButtonAsk.matches("does the memory page button say export"))
        #expect(WikiButtonAsk.matches("is the memory page button hidden"))
        #expect(!WikiButtonAsk.matches("what does the memory window button say"))
        #expect(!WikiButtonAsk.matches("is clear search on the memory window"))
        #expect(!WikiButtonAsk.matches("what does the engine button say"))
        #expect(!WikiButtonAsk.matches("what does the about page button say"))
    }
}
