import Testing
@testable import ZeusCore

struct ClipSearchDrawTests {
    private func cards(_ plan: ClipSearchDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theFieldAndWhatItKeeps() {
        let empty = ClipSearchDraw.plan(field: "Empty", reach: "All")
        #expect(cards(empty) == ["Search", "Field: Empty", "Reach: All"])
        #expect(ClipSearchAsk.line(field: "Empty", reach: "All") == "The clipboard search is empty, and it is not narrowing the list.")
        #expect(empty.boltCaption(at: 0) == "Search")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reach: All")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(ClipSearchAsk.line(field: "Typed", reach: "All") == "A clipboard search is typed, and every clip still matches.")
        #expect(ClipSearchAsk.line(field: "Typed", reach: "Some") == "A clipboard search is typed, and only some clips match.")
        #expect(ClipSearchAsk.line(field: "Typed", reach: "None") == "A clipboard search is typed, and nothing matches.")
        #expect(cards(ClipSearchDraw.plan(field: "Empty", reach: "Some")) == ["Search", "Can't"])
        #expect(ClipSearchAsk.line(field: "Typed", reach: "Maybe") == "I can't read the clipboard search.")
    }

    @Test func theKindChipsStayOffThisAsk() {
        #expect(ClipSearchAsk.matches("is the clipboard search empty"))
        #expect(ClipSearchAsk.matches("Hey Zeus, is a clipboard search typed?"))
        #expect(ClipSearchAsk.matches("does the clipboard search narrow the list"))
        #expect(!ClipSearchAsk.matches("which clips are showing"))
        #expect(!ClipSearchAsk.matches("how many clips"))
        #expect(!ClipSearchAsk.matches("how loud are the lock chimes"))
        #expect(!ClipSearchAsk.matches("are notch alerts on"))
    }
}
