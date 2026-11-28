import Testing
@testable import ZeusCore

struct CamButtonDrawTests {
    private func cards(_ plan: CamButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCameraAllowButtonSays() {
        let both = CamButtonDraw.plan(camera: "Allow", screen: "Settings")
        #expect(cards(both) == ["Camera", "Camera: Allow", "Screen: Settings"])
        #expect(CamButtonAsk.line(camera: "Hidden", screen: "Hidden") == "The camera button is hidden, and the screen recording button is hidden.")
        #expect(CamButtonAsk.line(camera: "Allow", screen: "Hidden") == "The camera button says Allow, and the screen recording button is hidden.")
        #expect(CamButtonAsk.line(camera: "Settings", screen: "Allow") == "The camera button says Open System Settings, and the screen recording button says Allow.")
        #expect(CamButtonAsk.line(camera: "Settings", screen: "Settings") == "The camera button says Open System Settings, and the screen recording button says Open System Settings.")
        #expect(both.boltCaption(at: 0) == "Camera")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Screen: Settings")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(CamButtonDraw.plan(camera: "Open", screen: "Allow")) == ["Camera", "Can't"])
        #expect(CamButtonAsk.line(camera: "Allow", screen: "Off") == "I can't read the camera allow button.")
    }

    @Test func theMicrophoneButtonAndScreenRecordingStayOffThisAsk() {
        #expect(CamButtonAsk.matches("what does the camera allow button say"))
        #expect(CamButtonAsk.matches("Hey Zeus, does the camera allow button say allow?"))
        #expect(CamButtonAsk.matches("how's the camera allow button set"))
        #expect(CamButtonAsk.matches("does the screen recording button say open system settings"))
        #expect(CamButtonAsk.matches("is the camera allow button hidden"))
        #expect(!CamButtonAsk.matches("what does the microphone allow button say"))
        #expect(!CamButtonAsk.matches("is the camera allowed"))
        #expect(!CamButtonAsk.matches("is screen recording allowed"))
        #expect(!CamButtonAsk.matches("screen recording"))
        #expect(!CamButtonAsk.matches("what does the transcript block button say"))
    }
}
