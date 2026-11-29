import Testing
@testable import ZeusCore

struct PermButtonDrawTests {
    private func cards(_ plan: PermButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatThePermissionButtonSays() {
        let both = PermButtonDraw.plan(sweep: "Restart", auto: "More")
        #expect(cards(both) == ["Perm", "Sweep: Restart", "Auto: More"])
        #expect(PermButtonAsk.line(sweep: "Hidden", auto: "Hidden") == "Allow all is hidden, and the automation button is hidden.")
        #expect(PermButtonAsk.line(sweep: "Allow", auto: "Allow") == "The button says Allow all, and the automation button says Allow.")
        #expect(PermButtonAsk.line(sweep: "Stop", auto: "Check") == "The button says Stop, and Automation is checking.")
        #expect(PermButtonAsk.line(sweep: "Restart", auto: "Wait") == "The button says Restart Zeus now, and Automation is waiting for macOS.")
        #expect(PermButtonAsk.line(sweep: "Allow", auto: "More") == "The button says Allow all, and the automation button says Allow more.")
        #expect(both.boltCaption(at: 0) == "Perm")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Auto: More")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(PermButtonDraw.plan(sweep: "Gone", auto: "Allow")) == ["Perm", "Can't"])
        #expect(PermButtonAsk.line(sweep: "Allow", auto: "Off") == "I can't read the permission buttons.")
    }

    @Test func scriptedAppsAndFlingStayOffThisAsk() {
        #expect(PermButtonAsk.matches("what does the permission button say"))
        #expect(PermButtonAsk.matches("Hey Zeus, does the permission button say allow all?"))
        #expect(PermButtonAsk.matches("how's the permission button set"))
        #expect(PermButtonAsk.matches("is allow more on the automation row"))
        #expect(!PermButtonAsk.matches("how is automation set"))
        #expect(!PermButtonAsk.matches("which apps can zeus script"))
        #expect(!PermButtonAsk.matches("which other permissions"))
        #expect(!PermButtonAsk.matches("what does the fling settings button say"))
        #expect(!PermButtonAsk.matches("what does the dictation test button say"))
    }
}
