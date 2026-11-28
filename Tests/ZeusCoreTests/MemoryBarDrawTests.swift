import Testing
@testable import ZeusCore

struct MemoryBarDrawTests {
    private func cards(_ plan: MemoryBarDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryBarButtonSays() {
        let open = MemoryBarDraw.plan(find: "Ready", fresh: "Dim")
        #expect(cards(open) == ["Bar", "Find: Ready", "Fresh: Dim"])
        #expect(MemoryBarAsk.line(find: "Away", fresh: "Away") == "The memory bar buttons are hidden.")
        #expect(MemoryBarAsk.line(find: "Dim", fresh: "Dim") == "The button says Send to vault\u{2026}. Clear search is dim, and Update from meetings is dim.")
        #expect(MemoryBarAsk.line(find: "Ready", fresh: "Dim") == "The button says Send to vault\u{2026}. The button says Clear search, and Update from meetings is dim.")
        #expect(MemoryBarAsk.line(find: "Dim", fresh: "Ready") == "The button says Send to vault\u{2026}. Clear search is dim, and the button says Update from meetings.")
        #expect(MemoryBarAsk.line(find: "Ready", fresh: "Ready") == "The button says Send to vault\u{2026}. The button says Clear search, and the button says Update from meetings.")
        #expect(open.boltCaption(at: 0) == "Bar")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Fresh: Dim")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MemoryBarDraw.plan(find: "Away", fresh: "Ready")) == ["Bar", "Can't"])
        #expect(MemoryBarAsk.line(find: "Ready", fresh: "Away") == "I can't read the memory bar button.")
    }

    @Test func theMemoryPageAndTheScribeWindowStayOffThisAsk() {
        #expect(MemoryBarAsk.matches("what does the memory bar button say"))
        #expect(MemoryBarAsk.matches("Hey Zeus, is update from meetings dim?"))
        #expect(MemoryBarAsk.matches("how's the memory bar button set"))
        #expect(MemoryBarAsk.matches("does the memory bar button say send to vault"))
        #expect(MemoryBarAsk.matches("is clear search dim on memory"))
        #expect(!MemoryBarAsk.matches("what does the memory page button say"))
        #expect(!MemoryBarAsk.matches("what does the memory window button say"))
        #expect(!MemoryBarAsk.matches("is clear search on the memory window"))
        #expect(!MemoryBarAsk.matches("what does the recordly notice button say"))
    }
}
