import Testing
@testable import ZeusCore

struct BellButtonDrawTests {
    private func cards(_ plan: BellButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAlertAllowButtonSays() {
        let both = BellButtonDraw.plan(note: "Allow", pane: "Settings")
        #expect(cards(both) == ["Bell", "Note: Allow", "Pane: Settings"])
        #expect(BellButtonAsk.line(note: "Hidden", pane: "Hidden") == "The Notifications button is hidden, and Open System Settings is hidden.")
        #expect(BellButtonAsk.line(note: "Allow", pane: "Hidden") == "The Notifications button says Allow, and Open System Settings is hidden.")
        #expect(BellButtonAsk.line(note: "Allow", pane: "Settings") == "The Notifications button says Allow, and the banner button says Open System Settings.")
        #expect(BellButtonAsk.line(note: "Hidden", pane: "Settings") == "The Notifications button is hidden, and the banner button says Open System Settings.")
        #expect(both.boltCaption(at: 0) == "Bell")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Pane: Settings")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(BellButtonDraw.plan(note: "Ask", pane: "Hidden")) == ["Bell", "Can't"])
        #expect(BellButtonAsk.line(note: "Allow", pane: "Open") == "I can't read the alert allow button.")
    }

    @Test func theAlertsListAndTheBeamerCardStayOffThisAsk() {
        #expect(BellButtonAsk.matches("what does the alert allow button say"))
        #expect(BellButtonAsk.matches("Hey Zeus, does the notifications row say allow?"))
        #expect(BellButtonAsk.matches("how's the alert allow button set"))
        #expect(BellButtonAsk.matches("does the banner row say open system settings"))
        #expect(BellButtonAsk.matches("is the alert allow button hidden"))
        #expect(!BellButtonAsk.matches("what does the notifications button say"))
        #expect(!BellButtonAsk.matches("how are system notifications set"))
        #expect(!BellButtonAsk.matches("system notification settings"))
        #expect(!BellButtonAsk.matches("what does the beamer card button say"))
        #expect(!BellButtonAsk.matches("what does the airdrop button say"))
    }
}
