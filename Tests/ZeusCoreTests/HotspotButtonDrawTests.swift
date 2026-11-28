import Testing
@testable import ZeusCore

struct HotspotButtonDrawTests {
    private func cards(_ plan: HotspotButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheHotspotButtonSays() {
        let dim = HotspotButtonDraw.plan(face: "Dim", drop: "Shown")
        #expect(cards(dim) == ["Save", "Face: Dim", "Drop: Shown"])
        #expect(HotspotButtonAsk.line(face: "Dim", drop: "Hidden") == "The hotspot button says Save, and it is dim. Remove is hidden.")
        #expect(HotspotButtonAsk.line(face: "Ready", drop: "Shown") == "The hotspot button says Save. Remove is on the page.")
        #expect(HotspotButtonAsk.line(face: "Dim", drop: "Shown") == "The hotspot button says Save, and it is dim. Remove is on the page.")
        #expect(dim.boltCaption(at: 0) == "Save")
        #expect(dim.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Drop: Shown")
        #expect(dim.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(HotspotButtonDraw.plan(face: "Gone", drop: "Hidden")) == ["Save", "Can't"])
        #expect(HotspotButtonAsk.line(face: "Ready", drop: "Missing") == "I can't read the hotspot buttons.")
    }

    @Test func theSavedPasswordAndTheAccountButtonStayOffThisAsk() {
        #expect(HotspotButtonAsk.matches("what does the hotspot button say"))
        #expect(HotspotButtonAsk.matches("Hey Zeus, is the hotspot save button dim?"))
        #expect(HotspotButtonAsk.matches("how's the hotspot button set"))
        #expect(HotspotButtonAsk.matches("is remove on the hotspot password"))
        #expect(!HotspotButtonAsk.matches("how is the hotspot set"))
        #expect(!HotspotButtonAsk.matches("is a hotspot password saved"))
        #expect(!HotspotButtonAsk.matches("hotspot settings"))
        #expect(!HotspotButtonAsk.matches("what does the account button say"))
        #expect(!HotspotButtonAsk.matches("what does the separate browser button say"))
    }
}
