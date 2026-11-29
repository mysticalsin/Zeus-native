import Testing
@testable import ZeusCore

struct MarkButtonDrawTests {
    private func cards(_ plan: MarkButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheUpdateButtonSays() {
        let both = MarkButtonDraw.plan(now: "Now", mark: "Page")
        #expect(cards(both) == ["Mark", "Now: Now", "Mark: Page"])
        #expect(MarkButtonAsk.line(now: "Hidden", mark: "Hidden") == "Check now is hidden, and the update button is hidden.")
        #expect(MarkButtonAsk.line(now: "Hidden", mark: "Bar") == "Check now is hidden, and the update button is on the menu bar.")
        #expect(MarkButtonAsk.line(now: "Hidden", mark: "Page") == "Check now is hidden, and Dismiss is beside the update button.")
        #expect(MarkButtonAsk.line(now: "Now", mark: "Hidden") == "The button says Check now, and the update button is hidden.")
        #expect(MarkButtonAsk.line(now: "Now", mark: "Page") == "The button says Check now, and Dismiss is beside the update button.")
        #expect(both.boltCaption(at: 0) == "Mark")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Mark: Page")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(MarkButtonDraw.plan(now: "Now", mark: "Bar")) == ["Mark", "Can't"])
        #expect(MarkButtonAsk.line(now: "Now", mark: "Gone") == "I can't read the update button.")
    }

    @Test func automaticUpdatesAndTheLicenseCardStayOffThisAsk() {
        #expect(MarkButtonAsk.matches("what does the update button say"))
        #expect(MarkButtonAsk.matches("Hey Zeus, does the button say check now on about?"))
        #expect(MarkButtonAsk.matches("how's the update button set"))
        #expect(MarkButtonAsk.matches("is dismiss beside the update button"))
        #expect(MarkButtonAsk.matches("is the update button on the menu bar"))
        #expect(!MarkButtonAsk.matches("are automatic updates on"))
        #expect(!MarkButtonAsk.matches("how are updates set"))
        #expect(!MarkButtonAsk.matches("update settings"))
        #expect(!MarkButtonAsk.matches("does zeus check for updates"))
        #expect(!MarkButtonAsk.matches("what does the license card button say"))
        #expect(!MarkButtonAsk.matches("what does the undo button say"))
    }
}
