import Testing
@testable import ZeusCore

struct ScribeSpeakerDrawTests {
    private func cards(_ plan: ScribeSpeakerDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherASpeakerNameIsWaiting() {
        let waiting = ScribeSpeakerDraw.plan(see: "Here", wait: "Confirm", undo: "Ready", fold: "Shown")
        #expect(cards(waiting) == ["Speakers", "See: Here", "Wait: Confirm", "Undo: Ready", "Fold: Shown"])
        #expect(ScribeSpeakerAsk.line(see: "Away", wait: "Hidden", undo: "Hidden", fold: "Hidden") == "Scribe is not showing a saved meeting, so the speaker buttons are hidden.")
        #expect(ScribeSpeakerAsk.line(see: "Quiet", wait: "Hidden", undo: "Hidden", fold: "Hidden") == "This saved meeting has no speaker list, so those buttons are hidden.")
        #expect(ScribeSpeakerAsk.line(see: "Here", wait: "Clear", undo: "None", fold: "None") == "No speaker name is waiting to be confirmed, there is no undo, and no small voices are folded.")
        #expect(ScribeSpeakerAsk.line(see: "Here", wait: "Confirm", undo: "None", fold: "None") == "A speaker name is waiting to be confirmed, there is no undo, and no small voices are folded.")
        #expect(ScribeSpeakerAsk.line(see: "Here", wait: "Clear", undo: "Ready", fold: "None") == "No speaker name is waiting to be confirmed, a speaker change can be undone, and no small voices are folded.")
        #expect(ScribeSpeakerAsk.line(see: "Here", wait: "Confirm", undo: "Ready", fold: "Shown") == "A speaker name is waiting to be confirmed, a speaker change can be undone, and Restore small voices is on the page.")
        #expect(waiting.boltCaption(at: 0) == "Speakers")
        #expect(waiting.boltCaption(at: ExplainBeatSchedule.gap * 4 + 0.001) == "Fold: Shown")
        #expect(waiting.guideBolt(at: ExplainBeatSchedule.gap * 4 + 0.001) == TalkDraw.Point(x: 920, y: 390))
        #expect(cards(ScribeSpeakerDraw.plan(see: "Here", wait: "Hidden", undo: "None", fold: "None")) == ["Speakers", "Can't"])
        #expect(cards(ScribeSpeakerDraw.plan(see: "Away", wait: "Confirm", undo: "Hidden", fold: "Hidden")) == ["Speakers", "Can't"])
        #expect(ScribeSpeakerAsk.line(see: "Here", wait: "Clear", undo: "Hidden", fold: "None") == "I can't read the Scribe speaker buttons.")
    }

    @Test func theMeetingCountsAndTheLiveLinesStayOffThisAsk() {
        #expect(ScribeSpeakerAsk.matches("is a speaker name waiting to be confirmed"))
        #expect(ScribeSpeakerAsk.matches("Hey Zeus, can a speaker change be undone?"))
        #expect(ScribeSpeakerAsk.matches("how's the scribe speaker list set"))
        #expect(ScribeSpeakerAsk.matches("is restore small voices on the scribe page"))
        #expect(!ScribeSpeakerAsk.matches("how many meeting decisions"))
        #expect(!ScribeSpeakerAsk.matches("is scribe recording"))
        #expect(!ScribeSpeakerAsk.matches("what stage is scribe on"))
        #expect(!ScribeSpeakerAsk.matches("is scribe asking to end the meeting"))
        #expect(!ScribeSpeakerAsk.matches("is the scribe microphone line clear"))
        #expect(!ScribeSpeakerAsk.matches("what does the recordly new button say"))
    }
}
