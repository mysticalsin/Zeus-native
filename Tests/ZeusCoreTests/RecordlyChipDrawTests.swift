import Testing
@testable import ZeusCore

struct RecordlyChipDrawTests {
    private func cards(_ plan: RecordlyChipDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheRecordlyChipsSay() {
        let locked = RecordlyChipDraw.plan(sound: "Locked", zoom: "On")
        #expect(cards(locked) == ["Chips", "Sound: Locked", "Zoom: On"])
        #expect(RecordlyChipAsk.line(sound: "Off", zoom: "Off") == "The system audio chip is off, and cursor zoom is off.")
        #expect(RecordlyChipAsk.line(sound: "On", zoom: "Off") == "The system audio chip is on, and cursor zoom is off.")
        #expect(RecordlyChipAsk.line(sound: "Locked", zoom: "Off") == "The system audio chip needs permission, and cursor zoom is off.")
        #expect(RecordlyChipAsk.line(sound: "Off", zoom: "On") == "The system audio chip is off, and cursor zoom is on.")
        #expect(RecordlyChipAsk.line(sound: "On", zoom: "On") == "The system audio chip is on, and cursor zoom is on.")
        #expect(RecordlyChipAsk.line(sound: "Locked", zoom: "On") == "The system audio chip needs permission, and cursor zoom is on.")
        #expect(locked.boltCaption(at: 0) == "Chips")
        #expect(locked.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Zoom: On")
        #expect(locked.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(RecordlyChipDraw.plan(sound: "Soon", zoom: "Off")) == ["Chips", "Can't"])
        #expect(cards(RecordlyChipDraw.plan(sound: "On", zoom: "Locked")) == ["Chips", "Can't"])
        #expect(RecordlyChipAsk.line(sound: "Missing", zoom: "Off") == "I can't read the Recordly chips.")
    }

    @Test func theCaptureSourceAndTheExportStayOffThisAsk() {
        #expect(RecordlyChipAsk.matches("what does the system audio chip say"))
        #expect(RecordlyChipAsk.matches("Hey Zeus, does the system audio chip need permission?"))
        #expect(RecordlyChipAsk.matches("how's the recordly chip row set"))
        #expect(RecordlyChipAsk.matches("is the cursor zoom chip on"))
        #expect(!RecordlyChipAsk.matches("what does recordly capture"))
        #expect(!RecordlyChipAsk.matches("is recordly system audio on"))
        #expect(!RecordlyChipAsk.matches("does recordly follow the cursor"))
        #expect(!RecordlyChipAsk.matches("does recordly have a notice"))
        #expect(!RecordlyChipAsk.matches("what does the waves page hint say"))
        #expect(!RecordlyChipAsk.matches("is the dictation chip a rewrite"))
    }
}
