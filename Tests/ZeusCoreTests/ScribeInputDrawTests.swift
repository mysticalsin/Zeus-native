import Testing
@testable import ZeusCore

struct ScribeInputDrawTests {
    private func cards(_ plan: ScribeInputDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheScribeMicrophoneIsBeingRecorded() {
        let live = ScribeInputDraw.plan(see: "Here", mic: "Muted", sound: "Receiving")
        #expect(cards(live) == ["Input", "See: Here", "Mic: Muted", "Sound: Receiving"])
        #expect(ScribeInputAsk.line(see: "Away", mic: "Hidden", sound: "Hidden") == "Scribe is not recording, so the microphone and meeting audio lines are hidden.")
        #expect(ScribeInputAsk.line(see: "Here", mic: "On", sound: "Waiting") == "The microphone is being recorded, and meeting audio is waiting.")
        #expect(ScribeInputAsk.line(see: "Here", mic: "On", sound: "Receiving") == "The microphone is being recorded, and meeting audio is arriving.")
        #expect(ScribeInputAsk.line(see: "Here", mic: "Muted", sound: "Waiting") == "The microphone is muted, so it is not recorded, and meeting audio is waiting.")
        #expect(ScribeInputAsk.line(see: "Here", mic: "Unknown", sound: "Receiving") == "The microphone status is unknown, so it is not recorded, and meeting audio is arriving.")
        #expect(live.boltCaption(at: 0) == "Input")
        #expect(live.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Sound: Receiving")
        #expect(live.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(ScribeInputDraw.plan(see: "Away", mic: "On", sound: "Hidden")) == ["Input", "Can't"])
        #expect(cards(ScribeInputDraw.plan(see: "Here", mic: "Hidden", sound: "Waiting")) == ["Input", "Can't"])
        #expect(ScribeInputAsk.line(see: "Here", mic: "On", sound: "Hidden") == "I can't read the Scribe input.")
    }

    @Test func theWarningLinesAndTheStageStayOffThisAsk() {
        #expect(ScribeInputAsk.matches("is the scribe microphone being recorded"))
        #expect(ScribeInputAsk.matches("Hey Zeus, is meeting audio arriving?"))
        #expect(ScribeInputAsk.matches("how's the scribe input set"))
        #expect(ScribeInputAsk.matches("is the scribe microphone muted"))
        #expect(!ScribeInputAsk.matches("is the scribe microphone line clear"))
        #expect(!ScribeInputAsk.matches("has the scribe system sound stalled"))
        #expect(!ScribeInputAsk.matches("is scribe recording"))
        #expect(!ScribeInputAsk.matches("what stage is scribe on"))
        #expect(!ScribeInputAsk.matches("what does the fling strip button say"))
        #expect(!ScribeInputAsk.matches("what does the saved meeting delete button say"))
    }
}
