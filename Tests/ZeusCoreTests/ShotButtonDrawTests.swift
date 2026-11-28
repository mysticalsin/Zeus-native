import Testing
@testable import ZeusCore

struct ShotButtonDrawTests {
    private func cards(_ plan: ShotButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheCaptureDisplayButtonSays() {
        let both = ShotButtonDraw.plan(shot: "Ready", copy: "Ready")
        #expect(cards(both) == ["Capture", "Face: Ready", "Copy: Ready"])
        #expect(ShotButtonAsk.line(shot: "Hidden", copy: "Hidden") == "Capture selected display is hidden, and Copy measurements is hidden.")
        #expect(ShotButtonAsk.line(shot: "Ready", copy: "Hidden") == "The button says Capture selected display, and Copy measurements is hidden.")
        #expect(ShotButtonAsk.line(shot: "Dim", copy: "Hidden") == "Capture selected display is dim, and Copy measurements is hidden.")
        #expect(ShotButtonAsk.line(shot: "Ready", copy: "Dim") == "The button says Capture selected display, and Copy measurements is dim.")
        #expect(ShotButtonAsk.line(shot: "Dim", copy: "Dim") == "Capture selected display is dim, and Copy measurements is dim.")
        #expect(ShotButtonAsk.line(shot: "Dim", copy: "Ready") == "Capture selected display is dim, and the button says Copy measurements.")
        #expect(ShotButtonAsk.line(shot: "Ready", copy: "Ready") == "The button says Capture selected display, and the button says Copy measurements.")
        #expect(both.boltCaption(at: 0) == "Capture")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Copy: Ready")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ShotButtonDraw.plan(shot: "Hidden", copy: "Ready")) == ["Capture", "Can't"])
        #expect(ShotButtonAsk.line(shot: "Hidden", copy: "Dim") == "I can't read the capture display button.")
    }

    @Test func theSceneSendAndRecordlyCaptureStayOffThisAsk() {
        #expect(ShotButtonAsk.matches("what does the capture display button say"))
        #expect(ShotButtonAsk.matches("Hey Zeus, is capture selected display dim?"))
        #expect(ShotButtonAsk.matches("how's the capture display button set"))
        #expect(ShotButtonAsk.matches("is copy measurements dim"))
        #expect(ShotButtonAsk.matches("is the capture display button hidden"))
        #expect(!ShotButtonAsk.matches("what does the scene send button say"))
        #expect(!ShotButtonAsk.matches("what does the explanation retry button say"))
        #expect(!ShotButtonAsk.matches("what does recordly capture"))
        #expect(!ShotButtonAsk.matches("what does the recordly page button say"))
        #expect(!ShotButtonAsk.matches("what does the undo button say"))
    }
}
