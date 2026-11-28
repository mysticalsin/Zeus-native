import Testing
@testable import ZeusCore

struct ClipboardPageDrawTests {
    private func cards(_ plan: ClipboardPageDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheClipboardPageIsEmpty() {
        let narrow = ClipboardPageDraw.plan(store: "Holding", list: "Narrow", clear: "Shown")
        #expect(cards(narrow) == ["Page", "Store: Holding", "List: Narrow", "Clear: Shown"])
        #expect(ClipboardPageAsk.line(store: "Empty", list: "Hidden", clear: "Hidden") == "The clipboard page says it is empty, and Clear is hidden.")
        #expect(ClipboardPageAsk.line(store: "Holding", list: "Full", clear: "Shown") == "The clipboard page is showing clips, and Clear is on the page.")
        #expect(ClipboardPageAsk.line(store: "Holding", list: "Narrow", clear: "Shown") == "Clips are kept, the visible list is empty, and Clear is on the page.")
        #expect(narrow.boltCaption(at: 0) == "Page")
        #expect(narrow.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Clear: Shown")
        #expect(narrow.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ClipboardPageDraw.plan(store: "Empty", list: "Full", clear: "Shown")) == ["Page", "Can't"])
        #expect(cards(ClipboardPageDraw.plan(store: "Holding", list: "Hidden", clear: "Shown")) == ["Page", "Can't"])
        #expect(ClipboardPageAsk.line(store: "Empty", list: "Hidden", clear: "Shown") == "I can't read the clipboard page.")
    }

    @Test func theCountTheChipAndTheSearchStayOffThisAsk() {
        #expect(ClipboardPageAsk.matches("is the clear clipboard button on the page"))
        #expect(ClipboardPageAsk.matches("Hey Zeus, does the clipboard page say it is empty?"))
        #expect(ClipboardPageAsk.matches("how's the clipboard page set"))
        #expect(ClipboardPageAsk.matches("is the clipboard list empty while clips are kept"))
        #expect(!ClipboardPageAsk.matches("how many clips"))
        #expect(!ClipboardPageAsk.matches("which clips are showing"))
        #expect(!ClipboardPageAsk.matches("is the clipboard search empty"))
        #expect(!ClipboardPageAsk.matches("how many clipboard images"))
        #expect(!ClipboardPageAsk.matches("how many zoom regions are on the saved clip"))
        #expect(!ClipboardPageAsk.matches("what does the continuity button say"))
    }
}
