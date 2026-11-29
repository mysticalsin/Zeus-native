import Testing
@testable import ZeusCore

struct PanelButtonDrawTests {
    private func cards(_ plan: PanelButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePanelChromeButtonSays() {
        let both = PanelButtonDraw.plan(setup: "Shown", chrome: "Both")
        #expect(cards(both) == ["Panel", "Setup: Shown", "Chrome: Both"])
        #expect(PanelButtonAsk.line(setup: "Hidden", chrome: "Connect") == "Finish Setup is hidden, and the other says Connect Chrome.")
        #expect(PanelButtonAsk.line(setup: "Shown", chrome: "Connect") == "The button says Finish Setup, and the other says Connect Chrome.")
        #expect(PanelButtonAsk.line(setup: "Hidden", chrome: "Disconnect") == "Finish Setup is hidden, and the other says Disconnect.")
        #expect(PanelButtonAsk.line(setup: "Shown", chrome: "Disconnect") == "The button says Finish Setup, and the other says Disconnect.")
        #expect(PanelButtonAsk.line(setup: "Hidden", chrome: "Both") == "Finish Setup is hidden, and the other says Disconnect, and Show Extension is beside it.")
        #expect(PanelButtonAsk.line(setup: "Shown", chrome: "Both") == "The button says Finish Setup, and the other says Disconnect, and Show Extension is beside it.")
        #expect(both.boltCaption(at: 0) == "Panel")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Chrome: Both")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PanelButtonDraw.plan(setup: "Open", chrome: "Connect")) == ["Panel", "Can't"])
        #expect(PanelButtonAsk.line(setup: "Shown", chrome: "Off") == "I can't read the panel chrome button.")
    }

    @Test func theChromeConnectionAndTheMicrophoneButtonStayOffThisAsk() {
        #expect(PanelButtonAsk.matches("what does the panel chrome button say"))
        #expect(PanelButtonAsk.matches("Hey Zeus, does the panel say finish setup?"))
        #expect(PanelButtonAsk.matches("how's the panel chrome button set"))
        #expect(PanelButtonAsk.matches("does the panel say show extension"))
        #expect(PanelButtonAsk.matches("is finish setup on the panel"))
        #expect(!PanelButtonAsk.matches("is chrome connected"))
        #expect(!PanelButtonAsk.matches("how is the chrome bridge set"))
        #expect(!PanelButtonAsk.matches("chrome connection settings"))
        #expect(!PanelButtonAsk.matches("what does the microphone allow button say"))
        #expect(!PanelButtonAsk.matches("what does the connection button say"))
    }
}
