import Testing
@testable import ZeusCore

struct TilingAccessDrawTests {
    private func cards(_ plan: TilingAccessDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherAccessibilityIsOnForTiling() {
        let clash = TilingAccessDraw.plan(permit: "Off", note: "Clash", door: "Shown")
        #expect(cards(clash) == ["Access", "Permit: Off", "Note: Clash", "Door: Shown"])
        #expect(TilingAccessAsk.line(permit: "On", note: "None", door: "Hidden") == "Accessibility is on for tiling, and there is no key note.")
        #expect(TilingAccessAsk.line(permit: "On", note: "Clash", door: "Hidden") == "Accessibility is on for tiling, and a key note is on the page.")
        #expect(TilingAccessAsk.line(permit: "Off", note: "None", door: "Shown") == "Accessibility is off for tiling, and Open Permissions is on the page.")
        #expect(TilingAccessAsk.line(permit: "Off", note: "Clash", door: "Shown") == "Accessibility is off for tiling, Open Permissions is on the page, and a key note is waiting.")
        #expect(clash.boltCaption(at: 0) == "Access")
        #expect(clash.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Door: Shown")
        #expect(clash.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(TilingAccessDraw.plan(permit: "On", note: "None", door: "Shown")) == ["Access", "Can't"])
        #expect(cards(TilingAccessDraw.plan(permit: "Off", note: "Clash", door: "Hidden")) == ["Access", "Can't"])
        #expect(TilingAccessAsk.line(permit: "On", note: "None", door: "Open") == "I can't read tiling access.")
    }

    @Test func theTilingStatusWordStaysOffThisAsk() {
        #expect(TilingAccessAsk.matches("is accessibility on for tiling"))
        #expect(TilingAccessAsk.matches("Hey Zeus, does tiling have a key note?"))
        #expect(TilingAccessAsk.matches("how's tiling access set"))
        #expect(TilingAccessAsk.matches("is open permissions on the tiling page"))
        #expect(!TilingAccessAsk.matches("is tiling on"))
        #expect(!TilingAccessAsk.matches("how is tiling set"))
        #expect(!TilingAccessAsk.matches("tiling settings"))
        #expect(!TilingAccessAsk.matches("how are the tiling gaps"))
        #expect(!TilingAccessAsk.matches("which apps does tiling leave out"))
        #expect(!TilingAccessAsk.matches("does this chat have a visual explanation"))
    }
}
