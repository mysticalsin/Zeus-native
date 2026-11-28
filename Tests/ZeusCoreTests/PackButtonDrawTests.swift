import Testing
@testable import ZeusCore

struct PackButtonDrawTests {
    private func cards(_ plan: PackButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLanguagePackButtonSays() {
        let mixed = PackButtonDraw.plan(foot: "Now", row: "Mixed")
        #expect(cards(mixed) == ["Buttons", "Foot: Now", "Row: Mixed"])
        #expect(PackButtonAsk.line(foot: "Dim", row: "Quiet") == "The button says Install all four, and it is dim, no pack has its own button, and Open System Settings stays on the card.")
        #expect(PackButtonAsk.line(foot: "All", row: "Remove") == "The button says Install all four, the pack buttons say Remove, and Open System Settings stays on the card.")
        #expect(PackButtonAsk.line(foot: "Stop", row: "Again") == "The button says Cancel, the pack buttons say Try again, and Open System Settings stays on the card.")
        #expect(mixed.boltCaption(at: 0) == "Buttons")
        #expect(mixed.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Row: Mixed")
        #expect(mixed.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PackButtonDraw.plan(foot: "Dim", row: "Remove")) == ["Buttons", "Can't"])
        #expect(PackButtonAsk.line(foot: "All", row: "Gone") == "I can't read the language pack buttons.")
    }

    @Test func thePackListAndTheHomeBarStayOffThisAsk() {
        #expect(PackButtonAsk.matches("what does the language pack button say"))
        #expect(PackButtonAsk.matches("Hey Zeus, does the language pack button say cancel?"))
        #expect(PackButtonAsk.matches("how's the language pack button set"))
        #expect(PackButtonAsk.matches("is install all four dim"))
        #expect(!PackButtonAsk.matches("which language packs"))
        #expect(!PackButtonAsk.matches("how are the language packs"))
        #expect(!PackButtonAsk.matches("language pack settings"))
        #expect(!PackButtonAsk.matches("what does the home customize bar say"))
        #expect(!PackButtonAsk.matches("what does the polyglot start button say"))
    }
}
