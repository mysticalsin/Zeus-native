import Testing
@testable import ZeusCore

struct ScribeEndDrawTests {
    private func cards(_ plan: ScribeEndDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherScribeIsAskingToEnd() {
        let counting = ScribeEndDraw.plan(see: "Counting", why: "Closed", left: "4")
        #expect(cards(counting) == ["End", "See: Counting", "Why: Closed", "Left: 4"])
        #expect(ScribeEndAsk.line(see: "Hidden", why: "Hidden", left: "Hidden") == "Scribe is not asking to end the meeting.")
        #expect(ScribeEndAsk.line(see: "Counting", why: "Asked", left: "9") == "Scribe is counting down from 9 seconds, because you asked to stop.")
        #expect(ScribeEndAsk.line(see: "Counting", why: "Asked", left: "1") == "Scribe is counting down from 1 second, because you asked to stop.")
        #expect(ScribeEndAsk.line(see: "Counting", why: "Closed", left: "4") == "Scribe is counting down from 4 seconds, because the call app closed.")
        #expect(ScribeEndAsk.line(see: "Finishing", why: "Asked", left: "Hidden") == "Scribe is finishing the recording, after you asked to stop.")
        #expect(ScribeEndAsk.line(see: "Finishing", why: "Closed", left: "Hidden") == "Scribe is finishing the recording, after the call app closed.")
        #expect(counting.boltCaption(at: 0) == "End")
        #expect(counting.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Left: 4")
        #expect(counting.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ScribeEndDraw.plan(see: "Hidden", why: "Asked", left: "9")) == ["End", "Can't"])
        #expect(cards(ScribeEndDraw.plan(see: "Counting", why: "Asked", left: "Hidden")) == ["End", "Can't"])
        #expect(cards(ScribeEndDraw.plan(see: "Finishing", why: "Closed", left: "2")) == ["End", "Can't"])
        #expect(ScribeEndAsk.line(see: "Counting", why: "Asked", left: "10") == "I can't read the Scribe end screen.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(ScribeEndAsk.matches("is scribe asking to end the meeting"))
        #expect(ScribeEndAsk.matches("Hey Zeus, is the meeting ending countdown on?"))
        #expect(ScribeEndAsk.matches("how's the scribe end set"))
        #expect(ScribeEndAsk.matches("did the call app close the meeting"))
        #expect(!ScribeEndAsk.matches("is scribe recording"))
        #expect(!ScribeEndAsk.matches("does scribe have a storage notice"))
        #expect(!ScribeEndAsk.matches("is a meeting waiting on scribe"))
        #expect(!ScribeEndAsk.matches("what does the recordly clock say"))
        #expect(!ScribeEndAsk.matches("is recordly saving the recording"))
        #expect(!ScribeEndAsk.matches("is the next event card on home"))
    }
}
