import Testing
@testable import ZeusCore

struct DropButtonDrawTests {
    private func cards(_ plan: DropButtonDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whatTheAirDropButtonSays() {
        let both = DropButtonDraw.plan(air: "Allow", shot: "Settings")
        #expect(cards(both) == ["Drop", "Air: Allow", "Shot: Settings"])
        #expect(DropButtonAsk.line(air: "Hidden", shot: "Hidden") == "The AirDrop button is hidden, and the screenshot button is hidden.")
        #expect(DropButtonAsk.line(air: "Allow", shot: "Hidden") == "The AirDrop button says Allow, and the screenshot button is hidden.")
        #expect(DropButtonAsk.line(air: "Settings", shot: "Allow") == "The AirDrop button says Open System Settings, and the screenshot button says Allow.")
        #expect(DropButtonAsk.line(air: "Settings", shot: "Settings") == "The AirDrop button says Open System Settings, and the screenshot button says Open System Settings.")
        #expect(both.boltCaption(at: 0) == "Drop")
        #expect(both.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Shot: Settings")
        #expect(both.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(cards(DropButtonDraw.plan(air: "Gone", shot: "Allow")) == ["Drop", "Can't"])
        #expect(DropButtonAsk.line(air: "Allow", shot: "Off") == "I can't read the AirDrop button.")
    }

    @Test func folderAccessAndTheSavedClipStayOffThisAsk() {
        #expect(DropButtonAsk.matches("what does the airdrop button say"))
        #expect(DropButtonAsk.matches("Hey Zeus, does the airdrop button say allow?"))
        #expect(DropButtonAsk.matches("how's the airdrop button set"))
        #expect(DropButtonAsk.matches("is the airdrop button hidden"))
        #expect(!DropButtonAsk.matches("is downloads access allowed"))
        #expect(!DropButtonAsk.matches("how is downloads and desktop access set"))
        #expect(!DropButtonAsk.matches("can zeus see the desktop"))
        #expect(!DropButtonAsk.matches("what does the saved clip button say"))
        #expect(!DropButtonAsk.matches("what does the recordly source button say"))
    }
}
