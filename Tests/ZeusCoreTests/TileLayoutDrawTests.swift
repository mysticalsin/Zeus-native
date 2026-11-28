import Testing
@testable import ZeusCore

struct TileLayoutDrawTests {
    private func cards(_ plan: TileLayoutDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func howManyWindowsAreTiledAndOnHowManyScreens() {
        let empty = TileLayoutDraw.plan(windows: "0", screens: "None")
        #expect(cards(empty) == ["Layout", "Windows: 0", "Screens: None"])
        #expect(TileLayoutAsk.line(windows: "0", screens: "None") == "No windows are tiled.")
        #expect(empty.boltCaption(at: 0) == "Layout")
        #expect(empty.boltCaption(at: ExplainBeatSchedule.gap * 2 + 0.001) == "Screens: None")
        #expect(empty.guideBolt(at: ExplainBeatSchedule.gap * 2 + 0.001) == TalkDraw.Point(x: 920, y: 250))
        #expect(TileLayoutAsk.line(windows: "1", screens: "1") == "1 window is tiled on 1 screen.")
        #expect(TileLayoutAsk.line(windows: "3", screens: "1") == "3 windows are tiled on 1 screen.")
        #expect(TileLayoutAsk.line(windows: "3", screens: "2") == "3 windows are tiled on 2 screens.")
        #expect(TileLayoutAsk.line(windows: "1", screens: "2") == "1 window is tiled on 2 screens.")
        #expect(cards(TileLayoutDraw.plan(windows: "0", screens: "1")) == ["Layout", "Can't"])
        #expect(cards(TileLayoutDraw.plan(windows: "2", screens: "None")) == ["Layout", "Can't"])
        #expect(TileLayoutAsk.line(windows: "100", screens: "1") == "I can't read the tiling layout.")
    }

    @Test func turningTilingOnStaysOffThisAsk() {
        #expect(TileLayoutAsk.matches("how many windows are tiled"))
        #expect(TileLayoutAsk.matches("Hey Zeus, are any windows tiled?"))
        #expect(TileLayoutAsk.matches("how many screens are tiled"))
        #expect(!TileLayoutAsk.matches("is tiling on"))
        #expect(!TileLayoutAsk.matches("how is the tiling layout"))
        #expect(!TileLayoutAsk.matches("how are the tiling gaps"))
        #expect(!TileLayoutAsk.matches("how many apps does tiling leave out"))
        #expect(!TileLayoutAsk.matches("how many meetings are saved"))
    }
}
