import Testing
@testable import ZeusCore

struct ClipTextDrawTests {
    private func cards(_ plan: ClipTextDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyClipboardTextItemsAndFiles() {
        let mixed = ClipTextDraw.plan(text: "3", files: "2")
        #expect(cards(mixed) == ["Held", "Text: 3", "Files: 2"])
        #expect(ClipTextAsk.line(text: "3", files: "2") == "The clipboard has 3 text items and 2 files.")
        #expect(mixed.boltCaption(at: 0) == "Held")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Files: 2")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ClipTextAsk.line(text: "0", files: "0") == "The clipboard has no text items and no files.")
        #expect(ClipTextAsk.line(text: "1", files: "0") == "The clipboard has 1 text item and no files.")
        #expect(ClipTextAsk.line(text: "0", files: "1") == "The clipboard has no text items and 1 file.")
        #expect(ClipTextAsk.line(text: "1", files: "1") == "The clipboard has 1 text item and 1 file.")
        #expect(cards(ClipTextDraw.plan(text: "100", files: "0")) == ["Held", "Can't"])
        #expect(ClipTextAsk.line(text: "100", files: "1") == "I can't read the clipboard text and files.")
    }

    @Test func imagesAndLinksStayOffThisAsk() {
        #expect(ClipTextAsk.matches("how many clipboard text items"))
        #expect(ClipTextAsk.matches("Hey Zeus, how many clipboard files?"))
        #expect(ClipTextAsk.matches("how's clipboard text and files set"))
        #expect(ClipTextAsk.matches("are there any clipboard files"))
        #expect(!ClipTextAsk.matches("how many clipboard images"))
        #expect(!ClipTextAsk.matches("how many clipboard links"))
        #expect(!ClipTextAsk.matches("how many clips"))
        #expect(!ClipTextAsk.matches("which clips are showing"))
        #expect(!ClipTextAsk.matches("is the clipboard search empty"))
        #expect(!ClipTextAsk.matches("how many brain tasks are showing"))
    }
}
