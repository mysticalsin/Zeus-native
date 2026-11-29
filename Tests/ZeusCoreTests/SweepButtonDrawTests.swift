import Testing
@testable import ZeusCore

struct SweepButtonDrawTests {
    private func cards(_ plan: SweepButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheClearClipboardButtonSays() {
        let open = SweepButtonDraw.plan(see: "Here", chip: "Links")
        #expect(cards(open) == ["Sweep", "See: Here", "Chip: Links"])
        #expect(SweepButtonAsk.line(see: "Away", chip: "Away") == "The clipboard page is not up, so Clear is hidden.")
        #expect(SweepButtonAsk.line(see: "Empty", chip: "Hidden") == "The clipboard is empty, so Clear is hidden.")
        #expect(SweepButtonAsk.line(see: "Here", chip: "All") == "The button says Clear clipboard, and the All chip is selected.")
        #expect(SweepButtonAsk.line(see: "Here", chip: "Text") == "The button says Clear clipboard, and the Text chip is selected.")
        #expect(SweepButtonAsk.line(see: "Here", chip: "Links") == "The button says Clear clipboard, and the Links chip is selected.")
        #expect(SweepButtonAsk.line(see: "Here", chip: "Images") == "The button says Clear clipboard, and the Images chip is selected.")
        #expect(SweepButtonAsk.line(see: "Here", chip: "Files") == "The button says Clear clipboard, and the Files chip is selected.")
        #expect(open.boltCaption(at: 0) == "Sweep")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Chip: Links")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(SweepButtonDraw.plan(see: "Away", chip: "All")) == ["Sweep", "Can't"])
        #expect(SweepButtonAsk.line(see: "Here", chip: "Hidden") == "I can't read the clear clipboard button.")
        #expect(SweepButtonAsk.line(see: "Empty", chip: "Text") == "I can't read the clear clipboard button.")
    }

    @Test func theFilterSearchAndShelfStayOffThisAsk() {
        #expect(SweepButtonAsk.matches("what does the clear clipboard button say"))
        #expect(SweepButtonAsk.matches("Hey Zeus, does the clear clipboard button say clear?"))
        #expect(SweepButtonAsk.matches("how's the clear clipboard button set"))
        #expect(SweepButtonAsk.matches("is the clear clipboard button hidden"))
        #expect(SweepButtonAsk.matches("is the links chip beside clear"))
        #expect(!SweepButtonAsk.matches("which clips are showing"))
        #expect(!SweepButtonAsk.matches("which clipboard chip"))
        #expect(!SweepButtonAsk.matches("is the clipboard showing links"))
        #expect(!SweepButtonAsk.matches("how is the clipboard filter set"))
        #expect(!SweepButtonAsk.matches("is the clipboard search empty"))
        #expect(!SweepButtonAsk.matches("what does the shelf remove button say"))
        #expect(!SweepButtonAsk.matches("does the clipboard pin say unpin"))
    }
}
