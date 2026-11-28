import Testing
@testable import ZeusCore

struct LicenseButtonDrawTests {
    private func cards(_ plan: LicenseButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheLicenseButtonSays() {
        let dim = LicenseButtonDraw.plan(key: "Dim", seat: "Press")
        #expect(cards(dim) == ["Activate", "Key: Dim", "Seat: Press"])
        #expect(LicenseButtonAsk.line(key: "Dim", seat: "Hidden") == "The license button says Activate, and it is dim, and Deactivate is hidden.")
        #expect(LicenseButtonAsk.line(key: "Check", seat: "Again") == "The license button says Checking, and the other button says Try again.")
        #expect(LicenseButtonAsk.line(key: "Ready", seat: "Off") == "The license button says Activate, and the other button says Deactivate.")
        #expect(dim.boltCaption(at: 0) == "Activate")
        #expect(dim.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Seat: Press")
        #expect(dim.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(LicenseButtonDraw.plan(key: "Ready", seat: "Gone")) == ["Activate", "Can't"])
        #expect(LicenseButtonAsk.line(key: "Busy", seat: "Off") == "I can't read the license buttons.")
    }

    @Test func theLicenseTitleAndTheAdminRuleStayOffThisAsk() {
        #expect(LicenseButtonAsk.matches("what does the license button say"))
        #expect(LicenseButtonAsk.matches("Hey Zeus, does the license button say checking?"))
        #expect(LicenseButtonAsk.matches("how's the license button set"))
        #expect(LicenseButtonAsk.matches("is deactivate on the license page"))
        #expect(!LicenseButtonAsk.matches("how is the license"))
        #expect(!LicenseButtonAsk.matches("is zeus licensed"))
        #expect(!LicenseButtonAsk.matches("how is the trial"))
        #expect(!LicenseButtonAsk.matches("license status"))
        #expect(!LicenseButtonAsk.matches("what does the admin rule button say"))
    }
}
