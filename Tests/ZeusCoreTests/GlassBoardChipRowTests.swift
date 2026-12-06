import Testing
import ZeusCore

@Suite("Glass board tool chips")
struct GlassBoardChipRowTests {
    private let wide = GlassBoardRect(x: 0, y: 0, width: 1440, height: 900)

    private func laid(screen: GlassBoardRect = GlassBoardRect(x: 0, y: 0, width: 1440, height: 900), menuBar: Double = 25, edge: GlassBoardChipRow.DockEdge = .bottom, thickness: Double = 70, reserved: Double = 0, selected: String = "select") -> GlassBoardChipRow.Layout {
        let layout = GlassBoardChipRow.layout(screen: screen, menuBar: menuBar, dockEdge: edge, dockThickness: thickness, dockReserved: reserved, selected: selected)
        #expect(layout != nil)
        return layout!
    }

    private func chip(_ layout: GlassBoardChipRow.Layout, _ id: String) -> GlassBoardChip {
        let found = layout.chips.first { $0.id == id }
        #expect(found != nil)
        return found!
    }

    @Test func theChipRowSitsAboveABottomDock() {
        let layout = laid()
        let band = GlassBoardChipRow.dockBand(screen: wide, dockEdge: .bottom, dockThickness: 70, dockReserved: 0)
        #expect(band != nil)
        #expect(layout.panelLevel == 25)
        #expect(GlassBoardChipRow.clearsDock(layout, band: band!))
        let done = chip(layout, "done")
        let select = chip(layout, "select")
        #expect(done.frame.minY >= 70 + GlassBoardChipRow.dockGap)
        #expect(done.frame.minY == select.frame.minY)
        #expect(layout.board.minY >= 70 + GlassBoardChipRow.dockGap)
        #expect(done.frame.maxX <= layout.board.maxX)
        #expect(layout.chips.allSatisfy { layout.board.contains(rect: $0.frame) })
    }

    @Test func aSideDockLeavesTheRowClear() {
        let screen = GlassBoardRect(x: 0, y: 0, width: 1600, height: 1000)
        let left = laid(screen: screen, edge: .left, thickness: 64)
        let leftBand = GlassBoardChipRow.dockBand(screen: screen, dockEdge: .left, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipRow.clearsDock(left, band: leftBand))
        #expect(chip(left, "done").frame.minX >= 64 + GlassBoardChipRow.dockGap)
        let right = laid(screen: screen, edge: .right, thickness: 64)
        let rightBand = GlassBoardChipRow.dockBand(screen: screen, dockEdge: .right, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipRow.clearsDock(right, band: rightBand))
        #expect(chip(right, "done").frame.maxX <= screen.maxX - 64 - GlassBoardChipRow.dockGap)
    }

    @Test func anAutoHiddenDockStillClearsDone() {
        let layout = laid(thickness: 0, reserved: GlassBoardChipRow.autoHideReserve)
        let band = GlassBoardChipRow.dockBand(screen: wide, dockEdge: .bottom, dockThickness: 0, dockReserved: GlassBoardChipRow.autoHideReserve)!
        #expect(band.height == GlassBoardChipRow.autoHideReserve)
        #expect(GlassBoardChipRow.clearsDock(layout, band: band))
        #expect(chip(layout, "done").frame.minY >= GlassBoardChipRow.autoHideReserve + GlassBoardChipRow.dockGap)
        let measured = GlassBoardChipRow.measure(screen: wide, visible: wide)
        #expect(measured?.edge == .bottom)
        #expect(measured?.thickness == 0)
        #expect(measured?.reserved == GlassBoardChipRow.autoHideReserve)
    }

    @Test func aNarrowScreenWrapsUpwardAndDoneStaysAboveTheDock() {
        let screen = GlassBoardRect(x: 0, y: 0, width: 360, height: 800)
        let layout = laid(screen: screen, thickness: 64)
        let done = chip(layout, "done")
        let glass = chip(layout, "glass")
        #expect(done.frame.minY > glass.frame.minY)
        #expect(done.frame.minY >= 64 + GlassBoardChipRow.dockGap)
        let band = GlassBoardChipRow.dockBand(screen: screen, dockEdge: .bottom, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipRow.clearsDock(layout, band: band))
        #expect(layout.chips.allSatisfy { layout.board.contains(rect: $0.frame) })
    }

    @Test func aPassivePillAndEmptyGlassDoNotTakeTheClick() {
        let layout = laid()
        let glass = chip(layout, "glass")
        let done = chip(layout, "done")
        #expect(glass.takesClick == false)
        #expect(GlassBoardChipRow.hit(layout, x: glass.frame.midX, y: glass.frame.midY) == nil)
        #expect(GlassBoardChipRow.hit(layout, x: done.frame.midX, y: done.frame.midY) == "done")
        #expect(GlassBoardChipRow.hit(layout, x: layout.board.minX + 1, y: layout.board.minY + 1) == nil)
        #expect(GlassBoardChipRow.hit(layout, x: layout.board.minX - 4, y: done.frame.midY) == nil)
        var state = GlassBoardChipRow.State.initial
        state = GlassBoardChipRow.press("glass", state: state, layout: layout)
        #expect(state.pressed == nil)
        #expect(state.selected == "select")
    }

    @Test func escapeClearsAPressWithoutChangingTheTool() {
        let layout = laid()
        let pressed = GlassBoardChipRow.press("box", state: .initial, layout: layout)
        #expect(pressed.pressed == "box")
        let cancelled = GlassBoardChipRow.cancelPress(pressed)
        #expect(cancelled.pressed == nil)
        #expect(cancelled.selected == "select")
        let escaped = GlassBoardChipRow.key(.escape, state: pressed, layout: layout, reduceMotion: false)
        #expect(escaped.pressed == nil)
        #expect(escaped.selected == "select")
        #expect(escaped.focused == "select")
        #expect(escaped.dismissed == false)
        let moved = GlassBoardChipRow.key(.right, state: .initial, layout: layout, reduceMotion: false)
        let back = GlassBoardChipRow.key(.escape, state: moved, layout: layout, reduceMotion: false)
        #expect(moved.focused == "box")
        #expect(back.focused == "select")
        #expect(back.selected == "select")
    }

    @Test func arrowKeysMoveAndDoneDismisses() {
        let layout = laid()
        let right = GlassBoardChipRow.key(.right, state: .initial, layout: layout, reduceMotion: false)
        #expect(right.focused == "box")
        #expect(right.selected == "select")
        let chosen = GlassBoardChipRow.key(.confirm, state: right, layout: layout, reduceMotion: false)
        #expect(chosen.selected == "box")
        #expect(chip(layout, "box").showsCheck == false)
        let shown = laid(selected: chosen.selected)
        #expect(chip(shown, "box").showsCheck)
        #expect(chip(shown, "select").showsCheck == false)
        var atDone = GlassBoardChipRow.State.initial
        atDone.focused = "done"
        let dismissed = GlassBoardChipRow.key(.confirm, state: atDone, layout: layout, reduceMotion: true)
        #expect(dismissed.dismissed)
        #expect(dismissed.selected == "select")
        let wrapped = GlassBoardChipRow.key(.left, state: .initial, layout: layout, reduceMotion: false)
        #expect(wrapped.focused == "done")
    }

    @Test func reduceMotionDoesNotTravelTheSelection() {
        let layout = laid()
        let pressed = GlassBoardChipRow.press("pen", state: .initial, layout: layout)
        let still = GlassBoardChipRow.release("pen", state: pressed, layout: layout, reduceMotion: true)
        let moving = GlassBoardChipRow.release("pen", state: pressed, layout: layout, reduceMotion: false)
        let pen = chip(layout, "pen")
        let select = chip(layout, "select")
        let distance = abs(pen.frame.midX - select.frame.midX)
        #expect(distance > 0)
        #expect(still.travel == 0)
        #expect(still.selected == "pen")
        #expect(still.pressed == nil)
        #expect(moving.travel == distance)
        #expect(moving.selected == "pen")
        let same = GlassBoardChipRow.release("select", state: .initial, layout: layout, reduceMotion: false)
        #expect(same.travel == 0)
        #expect(same.selected == "select")
    }

    @Test func aDockTallerThanTheScreenHasNoRow() {
        #expect(GlassBoardChipRow.layout(screen: wide, menuBar: 25, dockEdge: .bottom, dockThickness: 900, dockReserved: 0, selected: "select") == nil)
        #expect(GlassBoardChipRow.layout(screen: wide, menuBar: -1, dockEdge: .bottom, dockThickness: 70, dockReserved: 0, selected: "select") == nil)
        #expect(GlassBoardChipRow.layout(screen: GlassBoardRect(x: 0, y: 0, width: 0, height: 900), menuBar: 25, dockEdge: .bottom, dockThickness: 70, dockReserved: 0, selected: "select") == nil)
        #expect(GlassBoardChipRow.hit(laid(), x: .nan, y: 100) == nil)
    }
}
