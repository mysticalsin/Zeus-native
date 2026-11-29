import Testing
@testable import ZeusCore

struct ProbeButtonDrawTests {
    private func cards(_ plan: ProbeButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheEndpointTestButtonSays() {
        let open = ProbeButtonDraw.plan(press: "Ready", mark: "Passed")
        #expect(cards(open) == ["Probe", "Press: Ready", "Mark: Passed"])
        #expect(ProbeButtonAsk.line(press: "Away", mark: "Away") == "The endpoint test button is hidden.")
        #expect(ProbeButtonAsk.line(press: "Dim", mark: "Idle") == "The button says Test, and it is dim. The endpoint has not been tested.")
        #expect(ProbeButtonAsk.line(press: "Dim", mark: "Failed") == "The button says Test, and it is dim. The endpoint is not connected.")
        #expect(ProbeButtonAsk.line(press: "Ready", mark: "Idle") == "The button says Test. The endpoint has not been tested.")
        #expect(ProbeButtonAsk.line(press: "Ready", mark: "Run") == "The button says Test. The test is running.")
        #expect(ProbeButtonAsk.line(press: "Ready", mark: "Passed") == "The button says Test. The endpoint is connected.")
        #expect(ProbeButtonAsk.line(press: "Ready", mark: "Failed") == "The button says Test. The endpoint is not connected.")
        #expect(open.boltCaption(at: 0) == "Probe")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Mark: Passed")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(ProbeButtonDraw.plan(press: "Dim", mark: "Run")) == ["Probe", "Can't"])
        #expect(ProbeButtonAsk.line(press: "Ready", mark: "Away") == "I can't read the endpoint test button.")
    }

    @Test func theAnyLlmKeyAndTheMemoryDismissStayOffThisAsk() {
        #expect(ProbeButtonAsk.matches("what does the endpoint test button say"))
        #expect(ProbeButtonAsk.matches("Hey Zeus, does the endpoint test button say test?"))
        #expect(ProbeButtonAsk.matches("how's the endpoint test button set"))
        #expect(ProbeButtonAsk.matches("is the endpoint test button dim"))
        #expect(ProbeButtonAsk.matches("is the endpoint test running"))
        #expect(!ProbeButtonAsk.matches("what does the any llm button say"))
        #expect(!ProbeButtonAsk.matches("how is any llm set"))
        #expect(!ProbeButtonAsk.matches("is an endpoint set"))
        #expect(!ProbeButtonAsk.matches("what does the memory dismiss button say"))
        #expect(!ProbeButtonAsk.matches("is the any llm save button dim"))
    }
}
