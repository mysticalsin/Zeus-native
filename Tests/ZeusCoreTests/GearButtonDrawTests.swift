import Testing
@testable import ZeusCore

struct GearButtonDrawTests {
    private func cards(_ plan: GearButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheShortcutMenuButtonSays() {
        let open = GearButtonDraw.plan(off: "Shown", reset: "Shown")
        #expect(cards(open) == ["Gear", "Off: Shown", "Reset: Shown"])
        #expect(GearButtonAsk.line(off: "Away", reset: "Away") == "The shortcut menus are hidden.")
        #expect(GearButtonAsk.line(off: "Hidden", reset: "Hidden") == "Turn off is hidden. Reset is hidden.")
        #expect(GearButtonAsk.line(off: "Shown", reset: "Hidden") == "A shortcut menu says Turn off. Reset is hidden.")
        #expect(GearButtonAsk.line(off: "Hidden", reset: "Shown") == "Turn off is hidden. A shortcut menu says Reset.")
        #expect(GearButtonAsk.line(off: "Shown", reset: "Shown") == "A shortcut menu says Turn off. A shortcut menu says Reset.")
        #expect(open.boltCaption(at: 0) == "Gear")
        #expect(open.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Reset: Shown")
        #expect(open.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(GearButtonDraw.plan(off: "Away", reset: "Shown")) == ["Gear", "Can't"])
        #expect(GearButtonAsk.line(off: "Shown", reset: "Away") == "I can't read the shortcut menu button.")
    }

    @Test func theChatShortcutAndTheKokoroButtonStayOffThisAsk() {
        #expect(GearButtonAsk.matches("what does the shortcut menu button say"))
        #expect(GearButtonAsk.matches("Hey Zeus, does the shortcut menu button say turn off?"))
        #expect(GearButtonAsk.matches("how's the shortcut menu button set"))
        #expect(GearButtonAsk.matches("does the shortcut menu button say reset"))
        #expect(GearButtonAsk.matches("is turn off hidden on the shortcut menu"))
        #expect(!GearButtonAsk.matches("what does the chat shortcut button say"))
        #expect(!GearButtonAsk.matches("how is the chat shortcut button set"))
        #expect(!GearButtonAsk.matches("does the chat shortcut button say turn chat off"))
        #expect(!GearButtonAsk.matches("what does the kokoro button say"))
        #expect(!GearButtonAsk.matches("is set up kokoro hidden"))
    }
}
