import Testing
@testable import ZeusCore

struct AllowRowDrawTests {
    private func cards(_ plan: AllowRowDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAccessAllowButtonSays() {
        let open = AllowRowDraw.plan(access: "Allow", place: "Hidden")
        #expect(cards(open) == ["Allow", "Access: Allow", "Place: Hidden"])
        #expect(AllowRowAsk.line(access: "Away", place: "Away") == "The access allow buttons are hidden.")
        #expect(AllowRowAsk.line(access: "Hidden", place: "Hidden") == "Accessibility is allowed, and Location is allowed.")
        #expect(AllowRowAsk.line(access: "Allow", place: "Hidden") == "The button says Allow for Accessibility, and Location is allowed.")
        #expect(AllowRowAsk.line(access: "Hidden", place: "Allow") == "Accessibility is allowed, and the button says Allow for Location.")
        #expect(AllowRowAsk.line(access: "Allow", place: "Allow") == "The button says Allow for Accessibility, and the button says Allow for Location.")
        #expect(open.boltCaption(at: 0) == "Allow")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Place: Hidden")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(AllowRowDraw.plan(access: "Away", place: "Allow")) == ["Allow", "Can't"])
        #expect(AllowRowAsk.line(access: "Allow", place: "Away") == "I can't read the access allow button.")
    }

    @Test func theSweepAndTheMicrophoneStayOffThisAsk() {
        #expect(AllowRowAsk.matches("what does the access allow button say"))
        #expect(AllowRowAsk.matches("Hey Zeus, does the access allow button say allow?"))
        #expect(AllowRowAsk.matches("how's the access allow button set"))
        #expect(AllowRowAsk.matches("does the location allow button say allow"))
        #expect(AllowRowAsk.matches("is the accessibility allow button hidden"))
        #expect(!AllowRowAsk.matches("what does the permission button say"))
        #expect(!AllowRowAsk.matches("what does the microphone allow button say"))
        #expect(!AllowRowAsk.matches("what does the camera allow button say"))
        #expect(!AllowRowAsk.matches("what does the vault export button say"))
    }
}
