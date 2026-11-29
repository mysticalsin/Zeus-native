import Testing
@testable import ZeusCore

struct AgendaCardDrawTests {
    private func cards(_ plan: AgendaCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheAgendaCardFitsTheComingEvents() {
        let some = AgendaCardDraw.plan(see: "Ready", count: "5", list: "Some")
        #expect(cards(some) == ["Coming", "See: Ready", "Count: 5", "List: Some"])
        #expect(AgendaCardAsk.line(see: "Ready", count: "5", list: "Some") == "5 events are coming up, and the card has the first 2.")
        #expect(some.boltCaption(at: 0) == "Coming")
        #expect(some.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "List: Some")
        #expect(some.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(AgendaCardAsk.line(see: "Off", count: "Hidden", list: "Hidden") == "The agenda list is not on Home.")
        #expect(AgendaCardAsk.line(see: "Clear", count: "0", list: "None") == "Nothing is coming up on the agenda.")
        #expect(AgendaCardAsk.line(see: "Ready", count: "1", list: "All") == "1 event is coming up, and the card has it.")
        #expect(AgendaCardAsk.line(see: "Ready", count: "2", list: "All") == "2 events are coming up, and the card has both.")
        #expect(cards(AgendaCardDraw.plan(see: "Ready", count: "2", list: "Some")) == ["Coming", "Can't"])
        #expect(cards(AgendaCardDraw.plan(see: "Ready", count: "5", list: "All")) == ["Coming", "Can't"])
        #expect(cards(AgendaCardDraw.plan(see: "Off", count: "1", list: "All")) == ["Coming", "Can't"])
        #expect(AgendaCardAsk.line(see: "Ready", count: "100", list: "Some") == "I can't read the agenda card.")
    }

    @Test func theNextEventNameStaysOffThisAsk() {
        #expect(AgendaCardAsk.matches("how many events are coming up"))
        #expect(AgendaCardAsk.matches("Hey Zeus, does the agenda card fit?"))
        #expect(AgendaCardAsk.matches("how's the agenda card set"))
        #expect(AgendaCardAsk.matches("is the agenda list cut off"))
        #expect(!AgendaCardAsk.matches("what is the agenda"))
        #expect(!AgendaCardAsk.matches("what is coming up"))
        #expect(!AgendaCardAsk.matches("how many events left"))
        #expect(!AgendaCardAsk.matches("how many events are on today"))
        #expect(!AgendaCardAsk.matches("how many blocks are in the script"))
        #expect(!AgendaCardAsk.matches("how is home styled"))
    }
}
