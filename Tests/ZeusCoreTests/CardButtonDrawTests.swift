import Testing
@testable import ZeusCore

struct CardButtonDrawTests {
    private func cards(_ plan: CardButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMeetingCardButtonSays() {
        let both = CardButtonDraw.plan(face: "Join", more: "Shown")
        #expect(cards(both) == ["Card", "Face: Join", "More: Shown"])
        #expect(CardButtonAsk.line(face: "Empty", more: "Hidden") == "The meeting card button is hidden.")
        #expect(CardButtonAsk.line(face: "Join", more: "Hidden") == "The meeting card button says Join.")
        #expect(CardButtonAsk.line(face: "Join", more: "Shown") == "The meeting card button says Join, and another app is on the menu.")
        #expect(CardButtonAsk.line(face: "Record", more: "Hidden") == "The meeting card button says Record.")
        #expect(CardButtonAsk.line(face: "Allow", more: "Hidden") == "The meeting card button says Allow.")
        #expect(CardButtonAsk.line(face: "Again", more: "Hidden") == "The meeting card button says Try again.")
        #expect(CardButtonAsk.line(face: "Switch", more: "Hidden") == "The meeting card button says Switch.")
        #expect(CardButtonAsk.line(face: "Cancel", more: "Hidden") == "The meeting card button says Cancel.")
        #expect(both.boltCaption(at: 0) == "Card")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "More: Shown")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CardButtonDraw.plan(face: "Record", more: "Shown")) == ["Card", "Can't"])
        #expect(CardButtonAsk.line(face: "Join", more: "Off") == "I can't read the meeting card button.")
    }

    @Test func theDayListAndTheAddModeButtonStayOffThisAsk() {
        #expect(CardButtonAsk.matches("what does the meeting card button say"))
        #expect(CardButtonAsk.matches("Hey Zeus, does the meeting card say record?"))
        #expect(CardButtonAsk.matches("how's the meeting card button set"))
        #expect(CardButtonAsk.matches("does the meeting card say join"))
        #expect(CardButtonAsk.matches("is another app on the meeting card"))
        #expect(!CardButtonAsk.matches("does an event this day say join"))
        #expect(!CardButtonAsk.matches("is join hidden on this day"))
        #expect(!CardButtonAsk.matches("what does the add mode button say"))
        #expect(!CardButtonAsk.matches("what does the panel chrome button say"))
        #expect(!CardButtonAsk.matches("what does the meeting end button say"))
    }
}
