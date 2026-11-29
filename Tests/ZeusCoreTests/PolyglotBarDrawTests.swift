import Testing
@testable import ZeusCore

struct PolyglotBarDrawTests {
    private func cards(_ plan: PolyglotBarDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func thePinAndTheFloatingCaptions() {
        let usual = PolyglotBarDraw.plan(pin: "Off", float: "Closed")
        #expect(cards(usual) == ["Bar", "Pin: Off", "Float: Closed"])
        #expect(PolyglotBarAsk.line(pin: "Off", float: "Closed") == "The Polyglot bar is not pinned, and the floating captions are closed.")
        #expect(usual.boltCaption(at: 0) == "Bar")
        #expect(usual.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Float: Closed")
        #expect(usual.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(PolyglotBarAsk.line(pin: "On", float: "Closed") == "The Polyglot bar is pinned, and the floating captions are closed.")
        #expect(PolyglotBarAsk.line(pin: "Off", float: "Open") == "The Polyglot bar is not pinned, and the floating captions are open.")
        #expect(cards(PolyglotBarDraw.plan(pin: "Maybe", float: "Open")) == ["Bar", "Can't"])
        #expect(PolyglotBarAsk.line(pin: "On", float: "Maybe") == "I can't read the Polyglot bar.")
    }

    @Test func liveTranslationStaysOffThisAsk() {
        #expect(PolyglotBarAsk.matches("is the polyglot bar pinned"))
        #expect(PolyglotBarAsk.matches("Hey Zeus, are the floating captions open?"))
        #expect(PolyglotBarAsk.matches("how are the floating captions set"))
        #expect(!PolyglotBarAsk.matches("is polyglot on"))
        #expect(!PolyglotBarAsk.matches("how is polyglot set"))
        #expect(!PolyglotBarAsk.matches("what is the caption size"))
        #expect(!PolyglotBarAsk.matches("how is the usage meter set"))
    }
}
