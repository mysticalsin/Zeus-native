import Testing
@testable import ZeusCore

struct PolyglotButtonDrawTests {
    private func cards(_ plan: PolyglotButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePolyglotStartButtonSays() {
        let stop = PolyglotButtonDraw.plan(run: "Stop", float: "Close")
        #expect(cards(stop) == ["Start", "Run: Stop", "Float: Close"])
        #expect(PolyglotButtonAsk.line(run: "Away", float: "Hidden") == "The Polyglot page is not up, so Start and Pop out are hidden.")
        #expect(PolyglotButtonAsk.line(run: "Start", float: "Pop") == "The button says Start Polyglot, and the other says Pop out floating captions.")
        #expect(PolyglotButtonAsk.line(run: "Stop", float: "Close") == "The button says Stop Polyglot, and the other says Close the floating captions.")
        #expect(stop.boltCaption(at: 0) == "Start")
        #expect(stop.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Float: Close")
        #expect(stop.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PolyglotButtonDraw.plan(run: "Away", float: "Pop")) == ["Start", "Can't"])
        #expect(PolyglotButtonAsk.line(run: "Start", float: "Gone") == "I can't read the Polyglot buttons.")
    }

    @Test func whetherPolyglotIsOnAndTheSessionSendStayOffThisAsk() {
        #expect(PolyglotButtonAsk.matches("what does the polyglot start button say"))
        #expect(PolyglotButtonAsk.matches("Hey Zeus, does the polyglot start button say stop?"))
        #expect(PolyglotButtonAsk.matches("how's the polyglot start button set"))
        #expect(PolyglotButtonAsk.matches("does the polyglot page say pop out floating captions"))
        #expect(!PolyglotButtonAsk.matches("is polyglot on"))
        #expect(!PolyglotButtonAsk.matches("is polyglot listening"))
        #expect(!PolyglotButtonAsk.matches("are the floating captions open"))
        #expect(!PolyglotButtonAsk.matches("is the polyglot bar pinned"))
        #expect(!PolyglotButtonAsk.matches("what does the session send button say"))
        #expect(!PolyglotButtonAsk.matches("what does the meeting copy button say"))
    }
}
