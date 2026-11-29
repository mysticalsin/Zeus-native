import Testing
@testable import ZeusCore

struct MemoryButtonDrawTests {
    private func cards(_ plan: MemoryButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMemoryWindowButtonSays() {
        let both = MemoryButtonDraw.plan(clear: "Shown", with: "Shown")
        #expect(cards(both) == ["Memory", "Clear: Shown", "With: Shown"])
        #expect(MemoryButtonAsk.line(clear: "Away", with: "Away") == "The memory window is closed, so Clear search and With are hidden.")
        #expect(MemoryButtonAsk.line(clear: "Hidden", with: "Hidden") == "The button says What Zeus learned, and Clear search and With are hidden.")
        #expect(MemoryButtonAsk.line(clear: "Shown", with: "Hidden") == "The button says What Zeus learned, and Clear search is on the page. With is hidden.")
        #expect(MemoryButtonAsk.line(clear: "Hidden", with: "Shown") == "The button says What Zeus learned, and Clear search is hidden. The menu says With.")
        #expect(MemoryButtonAsk.line(clear: "Shown", with: "Shown") == "The button says What Zeus learned, and Clear search is on the page. The menu says With.")
        #expect(both.boltCaption(at: 0) == "Memory")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "With: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MemoryButtonDraw.plan(clear: "Away", with: "Shown")) == ["Memory", "Can't"])
        #expect(MemoryButtonAsk.line(clear: "Shown", with: "Away") == "I can't read the memory window button.")
    }

    @Test func theSavedPagesAndTheCaptureDisplayStayOffThisAsk() {
        #expect(MemoryButtonAsk.matches("what does the memory window button say"))
        #expect(MemoryButtonAsk.matches("Hey Zeus, is clear search on the memory window?"))
        #expect(MemoryButtonAsk.matches("how's the memory window button set"))
        #expect(MemoryButtonAsk.matches("is with on the memory window"))
        #expect(MemoryButtonAsk.matches("is the memory window button hidden"))
        #expect(!MemoryButtonAsk.matches("how many memory pages"))
        #expect(!MemoryButtonAsk.matches("is reset on the memory page"))
        #expect(!MemoryButtonAsk.matches("what does the capture display button say"))
        #expect(!MemoryButtonAsk.matches("what does the take notes button say"))
        #expect(!MemoryButtonAsk.matches("what does the meeting card button say"))
    }
}
