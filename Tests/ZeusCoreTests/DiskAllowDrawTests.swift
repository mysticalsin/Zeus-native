import Testing
@testable import ZeusCore

struct DiskAllowDrawTests {
    private func cards(_ plan: DiskAllowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheDiskAllowButtonSays() {
        let open = DiskAllowDraw.plan(disk: "Allow", key: "Shown")
        #expect(cards(open) == ["Disk", "Disk: Allow", "Keys: Shown"])
        #expect(DiskAllowAsk.line(disk: "Away", key: "Away") == "The disk allow buttons are hidden.")
        #expect(DiskAllowAsk.line(disk: "Hidden", key: "Hidden") == "Full Disk Access is allowed, and Allow Input Monitoring is hidden.")
        #expect(DiskAllowAsk.line(disk: "Allow", key: "Hidden") == "The button says Allow for Full Disk Access, and Allow Input Monitoring is hidden.")
        #expect(DiskAllowAsk.line(disk: "Hidden", key: "Shown") == "Full Disk Access is allowed, and the button says Allow Input Monitoring.")
        #expect(DiskAllowAsk.line(disk: "Allow", key: "Shown") == "The button says Allow for Full Disk Access, and the button says Allow Input Monitoring.")
        #expect(open.boltCaption(at: 0) == "Disk")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Keys: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DiskAllowDraw.plan(disk: "Away", key: "Shown")) == ["Disk", "Can't"])
        #expect(DiskAllowAsk.line(disk: "Allow", key: "Away") == "I can't read the disk allow button.")
    }

    @Test func theDiskStatusAndTheCuePlayStayOffThisAsk() {
        #expect(DiskAllowAsk.matches("what does the disk allow button say"))
        #expect(DiskAllowAsk.matches("Hey Zeus, does the disk allow button say allow?"))
        #expect(DiskAllowAsk.matches("how's the disk allow button set"))
        #expect(DiskAllowAsk.matches("does the key allow button say allow input monitoring"))
        #expect(DiskAllowAsk.matches("is the disk allow button hidden"))
        #expect(!DiskAllowAsk.matches("is full disk access on"))
        #expect(!DiskAllowAsk.matches("which key access"))
        #expect(!DiskAllowAsk.matches("what does the cue play button say"))
        #expect(!DiskAllowAsk.matches("what does the calendar allow button say"))
    }
}
