import Testing
@testable import ZeusCore

struct RecordlyButtonDrawTests {
    private func cards(_ plan: RecordlyButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyButtonSays() {
        let ready = RecordlyButtonDraw.plan(place: "Shown", word: "Record", left: "None")
        #expect(cards(ready) == ["Button", "Place: Shown", "Word: Record", "Left: None"])
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Record", left: "None") == "The Recordly button says Record.")
        #expect(ready.boltCaption(at: 0) == "Button")
        #expect(ready.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Left: None")
        #expect(ready.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Countdown", left: "3") == "The Recordly button says Starting in 3.")
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Countdown", left: "1") == "The Recordly button says Starting in 1.")
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Starting", left: "None") == "The Recordly button says Starting.")
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Stop", left: "None") == "The Recordly button says Stop.")
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Saving", left: "None") == "The Recordly button says Saving.")
        #expect(RecordlyButtonAsk.line(place: "Hidden", word: "Hidden", left: "Hidden") == "The Recordly button is hidden while the editor is open.")
        #expect(cards(RecordlyButtonDraw.plan(place: "Shown", word: "Record", left: "2")) == ["Button", "Can't"])
        #expect(cards(RecordlyButtonDraw.plan(place: "Shown", word: "Countdown", left: "None")) == ["Button", "Can't"])
        #expect(RecordlyButtonAsk.line(place: "Shown", word: "Countdown", left: "4") == "I can't read the Recordly button.")
    }

    @Test func aLiveRecordingStaysOffThisAsk() {
        #expect(RecordlyButtonAsk.matches("what does the recordly button say"))
        #expect(RecordlyButtonAsk.matches("Hey Zeus, is recordly counting down?"))
        #expect(RecordlyButtonAsk.matches("is the recordly button ready"))
        #expect(!RecordlyButtonAsk.matches("is recordly recording"))
        #expect(!RecordlyButtonAsk.matches("which recordly screen is open"))
        #expect(!RecordlyButtonAsk.matches("what does recordly capture"))
        #expect(!RecordlyButtonAsk.matches("how is recordly export set"))
        #expect(!RecordlyButtonAsk.matches("how many memory pages"))
    }
}
