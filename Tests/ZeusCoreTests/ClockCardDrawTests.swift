import Testing
@testable import ZeusCore

struct ClockCardDrawTests {
    private func cards(_ plan: ClockCardDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichClockFaceIsOnHome() {
        let elastic = ClockCardDraw.plan(see: "On", face: "Elastic", seconds: "On")
        #expect(cards(elastic) == ["Clock", "See: On", "Face: Elastic", "Seconds: On"])
        #expect(ClockCardAsk.line(see: "Off", face: "Hidden", seconds: "Hidden") == "The clock card is not on Home.")
        #expect(ClockCardAsk.line(see: "On", face: "Analog", seconds: "Off") == "The clock card is analog, and it leaves the seconds off.")
        #expect(ClockCardAsk.line(see: "On", face: "Digital", seconds: "Off") == "The clock card is digital, and it leaves the seconds off.")
        #expect(ClockCardAsk.line(see: "On", face: "Elastic", seconds: "On") == "The clock card is elastic, and it prints the seconds.")
        #expect(ClockCardAsk.line(see: "On", face: "Halo", seconds: "Off") == "The clock card is a blue halo, and it leaves the seconds off.")
        #expect(elastic.boltCaption(at: 0) == "Clock")
        #expect(elastic.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Seconds: On")
        #expect(elastic.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ClockCardDraw.plan(see: "On", face: "Analog", seconds: "On")) == ["Clock", "Can't"])
        #expect(cards(ClockCardDraw.plan(see: "On", face: "Elastic", seconds: "Off")) == ["Clock", "Can't"])
        #expect(cards(ClockCardDraw.plan(see: "Off", face: "Digital", seconds: "Off")) == ["Clock", "Can't"])
        #expect(ClockCardAsk.line(see: "On", face: "Round", seconds: "Off") == "I can't read the clock card.")
    }

    @Test func theTimeOfDayStaysOffThisAsk() {
        #expect(ClockCardAsk.matches("which clock face is on home"))
        #expect(ClockCardAsk.matches("Hey Zeus, is the clock card on home?"))
        #expect(ClockCardAsk.matches("how's the clock card set"))
        #expect(ClockCardAsk.matches("does the home clock print seconds"))
        #expect(!ClockCardAsk.matches("what time is it"))
        #expect(!ClockCardAsk.matches("what is the clock style"))
        #expect(!ClockCardAsk.matches("how is home styled"))
        #expect(!ClockCardAsk.matches("how many world clock cities"))
        #expect(!ClockCardAsk.matches("how is the wind card set"))
        #expect(!ClockCardAsk.matches("how is the focus clock set"))
    }
}
