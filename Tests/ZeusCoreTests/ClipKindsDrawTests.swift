import Testing
@testable import ZeusCore

struct ClipKindsDrawTests {
    private func cards(_ plan: ClipKindsDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyClipboardImagesAndLinks() {
        let empty = ClipKindsDraw.plan(images: "0", links: "0")
        #expect(cards(empty) == ["Kinds", "Images: 0", "Links: 0"])
        #expect(ClipKindsAsk.line(images: "0", links: "0") == "The clipboard has no images and no links.")
        #expect(empty.boltCaption(at: 0) == "Kinds")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Links: 0")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ClipKindsAsk.line(images: "1", links: "0") == "The clipboard has 1 image and no links.")
        #expect(ClipKindsAsk.line(images: "0", links: "1") == "The clipboard has no images and 1 link.")
        #expect(ClipKindsAsk.line(images: "3", links: "2") == "The clipboard has 3 images and 2 links.")
        #expect(ClipKindsAsk.line(images: "1", links: "1") == "The clipboard has 1 image and 1 link.")
        #expect(ClipKindsAsk.line(images: "100", links: "0") == "I can't read the clipboard kinds.")
    }

    @Test func theWholeClipboardStaysOffThisAsk() {
        #expect(ClipKindsAsk.matches("how many clipboard images"))
        #expect(ClipKindsAsk.matches("Hey Zeus, are there any clipboard links?"))
        #expect(ClipKindsAsk.matches("how many clipboard links"))
        #expect(!ClipKindsAsk.matches("how many clips"))
        #expect(!ClipKindsAsk.matches("which clips are showing"))
        #expect(!ClipKindsAsk.matches("how many clips are pinned"))
        #expect(!ClipKindsAsk.matches("is the clipboard search empty"))
        #expect(!ClipKindsAsk.matches("how many routines have run"))
    }
}
