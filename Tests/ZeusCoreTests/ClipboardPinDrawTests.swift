import Testing
@testable import ZeusCore

struct ClipboardPinDrawTests {
    private func cards(_ plan: ClipboardPinDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheClipboardPinSays() {
        let mixed = ClipboardPinDraw.plan(hold: "Full", word: "Mixed", face: "Row")
        #expect(cards(mixed) == ["Pin", "Hold: Full", "Word: Mixed", "Face: Row"])
        #expect(ClipboardPinAsk.line(hold: "Empty", word: "Hidden", face: "Hidden") == "The clipboard is empty, so Pin and Remove are hidden.")
        #expect(ClipboardPinAsk.line(hold: "Full", word: "Pin", face: "Menu") == "Every clip says Pin, and the pin button is in the menu.")
        #expect(ClipboardPinAsk.line(hold: "Full", word: "Pin", face: "Row") == "Every clip says Pin, and the pin button is on the row.")
        #expect(ClipboardPinAsk.line(hold: "Full", word: "Mixed", face: "Menu") == "Pin and Unpin are both on the clipboard, and the pin button is in the menu.")
        #expect(ClipboardPinAsk.line(hold: "Full", word: "Unpin", face: "Row") == "Every clip says Unpin, and the pin button is on the row.")
        #expect(mixed.boltCaption(at: 0) == "Pin")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Face: Row")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ClipboardPinDraw.plan(hold: "Empty", word: "Pin", face: "Hidden")) == ["Pin", "Can't"])
        #expect(cards(ClipboardPinDraw.plan(hold: "Full", word: "Hidden", face: "Menu")) == ["Pin", "Can't"])
        #expect(ClipboardPinAsk.line(hold: "Full", word: "Pin", face: "Hidden") == "I can't read the clipboard pin.")
    }

    @Test func thePinCountAndClearStayOffThisAsk() {
        #expect(ClipboardPinAsk.matches("does the clipboard pin say unpin"))
        #expect(ClipboardPinAsk.matches("Hey Zeus, is the clipboard pin on the row?"))
        #expect(ClipboardPinAsk.matches("how's the clipboard pin set"))
        #expect(ClipboardPinAsk.matches("is the clipboard pin in the menu"))
        #expect(!ClipboardPinAsk.matches("how many clips are pinned"))
        #expect(!ClipboardPinAsk.matches("is the clipboard page holding clips"))
        #expect(!ClipboardPinAsk.matches("which clips are showing"))
        #expect(!ClipboardPinAsk.matches("is the clear clipboard button on the page"))
        #expect(!ClipboardPinAsk.matches("is airdrop on the shelf"))
        #expect(!ClipboardPinAsk.matches("what does the open music button say"))
    }
}
