import Testing
@testable import ZeusCore

struct HearButtonDrawTests {
    private func cards(_ plan: HearButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheMicrophoneAllowButtonSays() {
        let both = HearButtonDraw.plan(mic: "Allow", speech: "Settings")
        #expect(cards(both) == ["Hear", "Mic: Allow", "Speech: Settings"])
        #expect(HearButtonAsk.line(mic: "Hidden", speech: "Hidden") == "The microphone button is hidden, and the speech button is hidden.")
        #expect(HearButtonAsk.line(mic: "Allow", speech: "Hidden") == "The microphone button says Allow, and the speech button is hidden.")
        #expect(HearButtonAsk.line(mic: "Settings", speech: "Allow") == "The microphone button says Open System Settings, and the speech button says Allow.")
        #expect(HearButtonAsk.line(mic: "Settings", speech: "Settings") == "The microphone button says Open System Settings, and the speech button says Open System Settings.")
        #expect(both.boltCaption(at: 0) == "Hear")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Speech: Settings")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HearButtonDraw.plan(mic: "Open", speech: "Allow")) == ["Hear", "Can't"])
        #expect(HearButtonAsk.line(mic: "Allow", speech: "Off") == "I can't read the microphone allow button.")
    }

    @Test func voicePermissionAndTheConnectionButtonStayOffThisAsk() {
        #expect(HearButtonAsk.matches("what does the microphone allow button say"))
        #expect(HearButtonAsk.matches("Hey Zeus, does the speech allow button say allow?"))
        #expect(HearButtonAsk.matches("how's the microphone allow button set"))
        #expect(HearButtonAsk.matches("does the speech allow button say open system settings"))
        #expect(HearButtonAsk.matches("is the microphone allow button hidden"))
        #expect(!HearButtonAsk.matches("which voice permissions"))
        #expect(!HearButtonAsk.matches("how is the microphone permission"))
        #expect(!HearButtonAsk.matches("is speech recognition allowed"))
        #expect(!HearButtonAsk.matches("is the camera allowed"))
        #expect(!HearButtonAsk.matches("what does the connection button say"))
        #expect(!HearButtonAsk.matches("what does the dictation test button say"))
    }
}
