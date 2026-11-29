import Testing
@testable import ZeusCore

struct ScribeLineDrawTests {
    private func cards(_ plan: ScribeLineDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheScribeLinesAreClear() {
        let stacked = ScribeLineDraw.plan(see: "Live", hear: "Shared", sound: "Stalled", write: "Problem")
        #expect(cards(stacked) == ["Lines", "See: Live", "Hear: Shared", "Sound: Stalled", "Write: Problem"])
        #expect(ScribeLineAsk.line(see: "Away", hear: "Hidden", sound: "Hidden", write: "Hidden") == "Scribe is not on the recording page, so those lines are hidden.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Clear", sound: "Clear", write: "Clear") == "Scribe is recording, and those lines are clear.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Unknown", sound: "Clear", write: "Clear") == "Scribe is recording, and the microphone line says mute is unknown.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Shared", sound: "Clear", write: "Clear") == "Scribe is recording, and the microphone line says another app is using it.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Clear", sound: "Stalled", write: "Clear") == "Scribe is recording, and the system sound has stalled.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Clear", sound: "Clear", write: "Problem") == "Scribe is recording, and the transcript line has a problem.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Unknown", sound: "Stalled", write: "Clear") == "Scribe is recording, the microphone line says mute is unknown, and the system sound has stalled.")
        #expect(ScribeLineAsk.line(see: "Live", hear: "Shared", sound: "Stalled", write: "Problem") == "Scribe is recording, the microphone line says another app is using it, the system sound has stalled, and the transcript line has a problem.")
        #expect(stacked.boltCaption(at: 0) == "Lines")
        #expect(stacked.boltCaption(at: ExplainBeatSchedule.gap * 4 + 0.001) == "Write: Problem")
        #expect(stacked.guideBolt(at: ExplainBeatSchedule.gap * 4 + 0.001) == TalkDraw.Point(x: 920, y: 390))
        #expect(cards(ScribeLineDraw.plan(see: "Away", hear: "Clear", sound: "Hidden", write: "Hidden")) == ["Lines", "Can't"])
        #expect(cards(ScribeLineDraw.plan(see: "Live", hear: "Hidden", sound: "Clear", write: "Clear")) == ["Lines", "Can't"])
        #expect(ScribeLineAsk.line(see: "Live", hear: "Missing", sound: "Clear", write: "Clear") == "I can't read the Scribe lines.")
    }

    @Test func theStageAndTheStorageNoticesStayOffThisAsk() {
        #expect(ScribeLineAsk.matches("is the scribe microphone line clear"))
        #expect(ScribeLineAsk.matches("Hey Zeus, has the scribe system sound stalled?"))
        #expect(ScribeLineAsk.matches("how's the scribe live line set"))
        #expect(ScribeLineAsk.matches("is scribe on the recording page"))
        #expect(!ScribeLineAsk.matches("is scribe recording"))
        #expect(!ScribeLineAsk.matches("what stage is scribe on"))
        #expect(!ScribeLineAsk.matches("does scribe have a storage notice"))
        #expect(!ScribeLineAsk.matches("is scribe asking before a discard"))
        #expect(!ScribeLineAsk.matches("is accessibility on for tiling"))
        #expect(!ScribeLineAsk.matches("does this chat have a visual explanation"))
    }
}
