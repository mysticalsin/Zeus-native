import Testing
@testable import ZeusCore

struct HomeNoteDrawTests {
    private func cards(_ plan: HomeNoteDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func theSavedNoteAndTheHomeCard() {
        let empty = HomeNoteDraw.plan(saved: "None", card: "Off")
        #expect(cards(empty) == ["Pinned", "Saved: None", "Card: Off"])
        #expect(HomeNoteAsk.line(saved: "None", card: "Off") == "No home note is saved, and the note card is not on Home.")
        #expect(empty.boltCaption(at: 0) == "Pinned")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Card: Off")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(HomeNoteAsk.line(saved: "Set", card: "Off") == "A home note is saved, and the note card is not on Home.")
        #expect(HomeNoteAsk.line(saved: "None", card: "On") == "No home note is saved, and the note card is on Home.")
        #expect(HomeNoteAsk.line(saved: "Set", card: "On") == "A home note is saved, and the note card is on Home.")
        #expect(cards(HomeNoteDraw.plan(saved: "Maybe", card: "Off")) == ["Pinned", "Can't"])
        #expect(HomeNoteAsk.line(saved: "Set", card: "Maybe") == "I can't read the home note.")
    }

    @Test func readingTheWordsStaysOffThisAsk() {
        #expect(HomeNoteAsk.matches("is a home note saved"))
        #expect(HomeNoteAsk.matches("Hey Zeus, does home show the note?"))
        #expect(HomeNoteAsk.matches("is the pinned note empty"))
        #expect(!HomeNoteAsk.matches("what is my note"))
        #expect(!HomeNoteAsk.matches("read my note"))
        #expect(!HomeNoteAsk.matches("what is on home"))
        #expect(!HomeNoteAsk.matches("is the forecast ready"))
    }
}
