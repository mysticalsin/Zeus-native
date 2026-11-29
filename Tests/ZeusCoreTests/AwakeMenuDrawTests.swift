import Testing
@testable import ZeusCore

struct AwakeMenuDrawTests {
    private func cards(_ plan: AwakeMenuDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whichKeepAwakeChipIsOn() {
        let hour = AwakeMenuDraw.plan(see: "Menu", form: "For", pick: "Hour")
        #expect(cards(hour) == ["Menu", "See: Menu", "Form: For", "Pick: Hour"])
        #expect(AwakeMenuAsk.line(see: "Live", form: "Hidden", pick: "Hidden") == "The keep awake menu is hidden while a session is running.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Half") == "The keep awake menu is for a length, and the 30 minute chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Hour") == "The keep awake menu is for a length, and the 1 hour chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Two") == "The keep awake menu is for a length, and the 2 hour chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Four") == "The keep awake menu is for a length, and the 4 hour chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Eight") == "The keep awake menu is for a length, and the 8 hour chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Open") == "The keep awake menu is for a length, and the open ended chip is on.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Custom") == "The keep awake menu is for a length, and the time is typed by hand.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "Until", pick: "Clock") == "The keep awake menu is until a clock time.")
        #expect(AwakeMenuAsk.line(see: "Menu", form: "Until", pick: "Blank") == "The keep awake menu is until a clock time, and that time still needs a clock.")
        #expect(hour.boltCaption(at: 0) == "Menu")
        #expect(hour.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Pick: Hour")
        #expect(hour.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(AwakeMenuDraw.plan(see: "Menu", form: "Until", pick: "Hour")) == ["Menu", "Can't"])
        #expect(cards(AwakeMenuDraw.plan(see: "Live", form: "For", pick: "Hidden")) == ["Menu", "Can't"])
        #expect(AwakeMenuAsk.line(see: "Menu", form: "For", pick: "Clock") == "I can't read the keep awake menu.")
    }

    @Test func aRunningSessionStaysOffThisAsk() {
        #expect(AwakeMenuAsk.matches("which keep awake chip is on"))
        #expect(AwakeMenuAsk.matches("Hey Zeus, is the keep awake menu hidden?"))
        #expect(AwakeMenuAsk.matches("how's the keep awake menu set"))
        #expect(AwakeMenuAsk.matches("is the keep awake length a chip"))
        #expect(!AwakeMenuAsk.matches("is keep awake running"))
        #expect(!AwakeMenuAsk.matches("will keep awake stop on its own"))
        #expect(!AwakeMenuAsk.matches("is an until time typed"))
        #expect(!AwakeMenuAsk.matches("does a session keep the display awake"))
        #expect(!AwakeMenuAsk.matches("how is insomnia set"))
        #expect(!AwakeMenuAsk.matches("does polyglot need a language pack"))
    }
}
