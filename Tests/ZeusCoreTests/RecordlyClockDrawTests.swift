import Testing
@testable import ZeusCore

struct RecordlyClockDrawTests {
    private func cards(_ plan: RecordlyClockDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyClockSays() {
        let saving = RecordlyClockDraw.plan(word: "Saving", minutes: "1", seconds: "5")
        #expect(cards(saving) == ["Clock", "Word: Saving", "Minutes: 1", "Seconds: 5"])
        #expect(RecordlyClockAsk.line(word: "Hidden", minutes: "Hidden", seconds: "Hidden") == "The Recordly clock is hidden.")
        #expect(RecordlyClockAsk.line(word: "Recording", minutes: "0", seconds: "0") == "Recordly is recording, and the clock says 0 seconds.")
        #expect(RecordlyClockAsk.line(word: "Recording", minutes: "0", seconds: "1") == "Recordly is recording, and the clock says 1 second.")
        #expect(RecordlyClockAsk.line(word: "Recording", minutes: "1", seconds: "0") == "Recordly is recording, and the clock says 1 minute 0 seconds.")
        #expect(RecordlyClockAsk.line(word: "Recording", minutes: "2", seconds: "1") == "Recordly is recording, and the clock says 2 minutes 1 second.")
        #expect(RecordlyClockAsk.line(word: "Saving", minutes: "1", seconds: "5") == "Recordly is saving, and the clock says 1 minute 5 seconds.")
        #expect(saving.boltCaption(at: 0) == "Clock")
        #expect(saving.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Seconds: 5")
        #expect(saving.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(RecordlyClockDraw.plan(word: "Hidden", minutes: "1", seconds: "0")) == ["Clock", "Can't"])
        #expect(cards(RecordlyClockDraw.plan(word: "Recording", minutes: "1", seconds: "60")) == ["Clock", "Can't"])
        #expect(RecordlyClockAsk.line(word: "Recording", minutes: "1000", seconds: "0") == "I can't read the Recordly clock.")
    }

    @Test func aLiveRecordingAskStaysOffThisClock() {
        #expect(RecordlyClockAsk.matches("what does the recordly clock say"))
        #expect(RecordlyClockAsk.matches("Hey Zeus, is the recordly clock hidden?"))
        #expect(RecordlyClockAsk.matches("how's the recordly clock set"))
        #expect(RecordlyClockAsk.matches("how long has the recordly clock run"))
        #expect(!RecordlyClockAsk.matches("is recordly recording"))
        #expect(!RecordlyClockAsk.matches("are you recording"))
        #expect(!RecordlyClockAsk.matches("is recordly saving the recording"))
        #expect(!RecordlyClockAsk.matches("what does the recordly button say"))
        #expect(!RecordlyClockAsk.matches("which recordly screen is open"))
        #expect(!RecordlyClockAsk.matches("is anything waiting on the next card"))
    }
}
