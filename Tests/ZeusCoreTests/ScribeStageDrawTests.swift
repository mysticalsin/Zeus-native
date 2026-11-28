import Testing
@testable import ZeusCore

struct ScribeStageDrawTests {
    private func cards(_ plan: ScribeStageDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatStageScribeIsOn() {
        let writing = ScribeStageDraw.plan(stage: "Writing", clock: "On")
        #expect(cards(writing) == ["Stage", "Stage: Writing", "Clock: On"])
        #expect(ScribeStageAsk.line(stage: "Ready", clock: "Hidden") == "Scribe is ready, and the clock is hidden.")
        #expect(ScribeStageAsk.line(stage: "Connecting", clock: "Hidden") == "Scribe is connecting, and the clock is hidden.")
        #expect(ScribeStageAsk.line(stage: "Recording", clock: "On") == "Scribe is recording, and the clock is running.")
        #expect(ScribeStageAsk.line(stage: "Recording", clock: "Hidden") == "Scribe is recording, and it is asking before a discard.")
        #expect(ScribeStageAsk.line(stage: "Ending", clock: "On") == "Scribe is ending the meeting, and the clock is running.")
        #expect(ScribeStageAsk.line(stage: "Writing", clock: "On") == "Scribe is writing notes, and the clock is running.")
        #expect(ScribeStageAsk.line(stage: "Notes", clock: "Hidden") == "Scribe notes are on screen, and the clock is hidden.")
        #expect(ScribeStageAsk.line(stage: "Failed", clock: "Hidden") == "Scribe needs attention, and the clock is hidden.")
        #expect(writing.boltCaption(at: 0) == "Stage")
        #expect(writing.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Clock: On")
        #expect(writing.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ScribeStageDraw.plan(stage: "Ready", clock: "On")) == ["Stage", "Can't"])
        #expect(cards(ScribeStageDraw.plan(stage: "Writing", clock: "Hidden")) == ["Stage", "Can't"])
        #expect(ScribeStageAsk.line(stage: "Paused", clock: "Hidden") == "I can't read the Scribe stage.")
    }

    @Test func aLiveRecordingCountStaysOffThisAsk() {
        #expect(ScribeStageAsk.matches("what stage is scribe on"))
        #expect(ScribeStageAsk.matches("Hey Zeus, is scribe writing notes?"))
        #expect(ScribeStageAsk.matches("how's the scribe stage set"))
        #expect(ScribeStageAsk.matches("is the scribe discard question up"))
        #expect(!ScribeStageAsk.matches("is scribe recording"))
        #expect(!ScribeStageAsk.matches("is scribe asking to end the meeting"))
        #expect(!ScribeStageAsk.matches("is scribe asking before a discard"))
        #expect(!ScribeStageAsk.matches("does scribe have a storage notice"))
        #expect(!ScribeStageAsk.matches("is there a to-do warning"))
        #expect(!ScribeStageAsk.matches("is a world clock city a day ahead"))
    }
}
