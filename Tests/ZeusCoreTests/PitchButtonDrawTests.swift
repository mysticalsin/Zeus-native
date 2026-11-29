import Testing
@testable import ZeusCore

struct PitchButtonDrawTests {
    private func cards(_ plan: PitchButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheSystemAudioButtonSays() {
        let open = PitchButtonDraw.plan(face: "Settings", style: "Wave")
        #expect(cards(open) == ["Pitch", "Face: Settings", "Style: Wave"])
        #expect(PitchButtonAsk.line(face: "Away", style: "Away") == "The system audio button is not on this page.")
        #expect(PitchButtonAsk.line(face: "Allow", style: "Bars") == "The button says Allow. The waves are Bars.")
        #expect(PitchButtonAsk.line(face: "Settings", style: "Wave") == "The button says Open System Settings. The waves are Wave.")
        #expect(PitchButtonAsk.line(face: "Hidden", style: "Mirror") == "System audio is allowed, so the button is hidden. The waves are Mirror.")
        #expect(open.boltCaption(at: 0) == "Pitch")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Style: Wave")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PitchButtonDraw.plan(face: "Allow", style: "Away")) == ["Pitch", "Can't"])
        #expect(PitchButtonAsk.line(face: "Hidden", style: "Ripple") == "I can't read the system audio button.")
    }

    @Test func theWavesSetupAndTheDictationCopyStayOffThisAsk() {
        #expect(PitchButtonAsk.matches("what does the system audio button say"))
        #expect(PitchButtonAsk.matches("Hey Zeus, does the system audio button say allow?"))
        #expect(PitchButtonAsk.matches("how's the system audio button set"))
        #expect(PitchButtonAsk.matches("does the system audio button say open system settings"))
        #expect(PitchButtonAsk.matches("is the system audio button hidden"))
        #expect(!PitchButtonAsk.matches("how is the waves set"))
        #expect(!PitchButtonAsk.matches("is system audio allowed"))
        #expect(!PitchButtonAsk.matches("which waves style"))
        #expect(!PitchButtonAsk.matches("is the waves allow button on"))
        #expect(!PitchButtonAsk.matches("what does the dictation copy button say"))
    }
}
