import Testing
import ZeusCore

@Suite("Glass board tool chips, polish pass 2")
struct GlassBoardChipPolishTests {
    private let wide = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 1440, height: 900)

    private func laid(
        screen: GlassBoardChipPolish.Rect = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 1440, height: 900),
        menuBar: Double = 25,
        edge: GlassBoardChipPolish.DockEdge = .bottom,
        thickness: Double = 70,
        reserved: Double = 0,
        selected: String = "select"
    ) -> GlassBoardChipPolish.Layout {
        let layout = GlassBoardChipPolish.layout(
            screen: screen, menuBar: menuBar, dockEdge: edge, dockThickness: thickness, dockReserved: reserved, selected: selected)
        #expect(layout != nil)
        return layout!
    }

    private func chip(_ layout: GlassBoardChipPolish.Layout, _ id: String) -> GlassBoardChipPolish.Chip {
        let found = layout.chips.first { $0.id == id }
        #expect(found != nil)
        return found!
    }

    @Test func theChipRowSitsAboveABottomDock() {
        let layout = laid()
        let band = GlassBoardChipPolish.dockBand(screen: wide, dockEdge: .bottom, dockThickness: 70, dockReserved: 0)
        #expect(band != nil)
        #expect(layout.panelLevel == 25)
        #expect(GlassBoardChipPolish.clearsDock(layout, band: band!))
        let done = chip(layout, "done")
        let select = chip(layout, "select")
        #expect(done.frame.minY >= 70 + GlassBoardChipPolish.dockGap)
        #expect(done.frame.minY == select.frame.minY)
        #expect(layout.board.minY >= 70 + GlassBoardChipPolish.dockGap)
        #expect(abs(layout.board.midX - 720) < 0.05)
        #expect(layout.chips.allSatisfy { layout.board.contains(rect: $0.frame) })
        let lines = Dictionary(grouping: layout.chips, by: { $0.frame.minY })
        for line in lines.values {
            let minX = line.map(\.frame.minX).min()!
            let maxX = line.map(\.frame.maxX).max()!
            #expect(abs((minX + maxX) / 2 - layout.board.midX) < 0.05)
        }
    }

    @Test func aSideDockLeavesTheRowClear() {
        let screen = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 1600, height: 1000)
        let left = laid(screen: screen, edge: .left, thickness: 64)
        let leftBand = GlassBoardChipPolish.dockBand(screen: screen, dockEdge: .left, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipPolish.clearsDock(left, band: leftBand))
        #expect(chip(left, "done").frame.minX >= 64 + GlassBoardChipPolish.dockGap)
        #expect(abs(left.board.midX - (76 + 1592) / 2) < 0.05)
        let right = laid(screen: screen, edge: .right, thickness: 64)
        let rightBand = GlassBoardChipPolish.dockBand(screen: screen, dockEdge: .right, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipPolish.clearsDock(right, band: rightBand))
        #expect(chip(right, "done").frame.maxX <= screen.maxX - 64 - GlassBoardChipPolish.dockGap)
    }

    @Test func anAutoHiddenDockStillClearsDone() {
        let layout = laid(thickness: 0, reserved: GlassBoardChipPolish.autoHideReserve)
        let band = GlassBoardChipPolish.dockBand(
            screen: wide, dockEdge: .bottom, dockThickness: 0, dockReserved: GlassBoardChipPolish.autoHideReserve)!
        #expect(band.height == GlassBoardChipPolish.autoHideReserve)
        #expect(GlassBoardChipPolish.clearsDock(layout, band: band))
        #expect(chip(layout, "done").frame.minY >= GlassBoardChipPolish.autoHideReserve + GlassBoardChipPolish.dockGap)
        let measured = GlassBoardChipPolish.measure(screen: wide, visible: wide)
        #expect(measured?.edge == .bottom)
        #expect(measured?.thickness == 0)
        #expect(measured?.reserved == GlassBoardChipPolish.autoHideReserve)
    }

    @Test func aNarrowScreenWrapsLaterChipsUpwardAndKeepsTitles() {
        let screen = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 360, height: 800)
        let layout = laid(screen: screen, thickness: 64)
        let done = chip(layout, "done")
        let glass = chip(layout, "glass")
        #expect(done.frame.minY > glass.frame.minY)
        #expect(done.frame.minY >= 64 + GlassBoardChipPolish.dockGap)
        let band = GlassBoardChipPolish.dockBand(screen: screen, dockEdge: .bottom, dockThickness: 64, dockReserved: 0)!
        #expect(GlassBoardChipPolish.clearsDock(layout, band: band))
        #expect(layout.chips.allSatisfy { $0.showsTitle })
        #expect(layout.chips.allSatisfy { layout.board.contains(rect: $0.frame) })
        let lines = Dictionary(grouping: layout.chips, by: { $0.frame.minY })
        #expect(lines.count > 1)
        for line in lines.values {
            let minX = line.map(\.frame.minX).min()!
            let maxX = line.map(\.frame.maxX).max()!
            #expect(abs((minX + maxX) / 2 - layout.board.midX) < 0.05)
        }
    }

    @Test func paddingAndTheGlassLabelTakeNoClick() {
        let layout = laid()
        let glass = chip(layout, "glass")
        let done = chip(layout, "done")
        #expect(glass.takesClick == false)
        #expect(glass.symbol.isEmpty)
        #expect(GlassBoardChipPolish.hit(layout, x: glass.frame.midX, y: glass.frame.midY) == nil)
        #expect(GlassBoardChipPolish.hit(layout, x: done.frame.midX, y: done.frame.midY) == "done")
        #expect(GlassBoardChipPolish.hit(layout, x: layout.board.minX + 1, y: layout.board.minY + 1) == nil)
        #expect(GlassBoardChipPolish.hit(layout, x: layout.board.minX - 4, y: done.frame.midY) == nil)
        #expect(GlassBoardChipPolish.hit(layout, x: .nan, y: 100) == nil)
        let state = GlassBoardChipPolish.press("glass", state: .initial, layout: layout)
        #expect(state.pressed == nil)
        #expect(state.selected == "select")
        #expect(GlassBoardChipPolish.spokenValue(chip: glass, state: state) == "")
        #expect(GlassBoardChipPolish.spokenHint(chip: glass) == "")
    }

    @Test func escapeClearsAPressAndRestoresFocus() {
        let layout = laid()
        let pressed = GlassBoardChipPolish.press("box", state: .initial, layout: layout)
        #expect(pressed.pressed == "box")
        let face = GlassBoardChipPolish.face(chip: chip(layout, "box"), state: pressed, reduceMotion: false)
        #expect(face.scale == GlassBoardChipPolish.pressScale)
        #expect(face.fill == .pressed)
        let escaped = GlassBoardChipPolish.key(.escape, state: pressed, layout: layout, reduceMotion: false)
        #expect(escaped.pressed == nil)
        #expect(escaped.selected == "select")
        #expect(escaped.focused == "select")
        #expect(escaped.dismissed == false)
        #expect(escaped.travel == 0)
        let resting = GlassBoardChipPolish.face(chip: chip(layout, "box"), state: escaped, reduceMotion: false)
        #expect(resting.scale == 1)
        let moved = GlassBoardChipPolish.key(.right, state: .initial, layout: layout, reduceMotion: false)
        let back = GlassBoardChipPolish.key(.escape, state: moved, layout: layout, reduceMotion: false)
        #expect(moved.focused == "box")
        #expect(moved.selected == "select")
        #expect(back.focused == "select")
    }

    @Test func arrowKeysFollowToolOrderAndDoneDismisses() {
        let layout = laid()
        let ids = layout.chips.filter(\.takesClick).map(\.id)
        #expect(ids.first == "select")
        #expect(ids.last == "done")
        var state = GlassBoardChipPolish.State.initial
        for id in ids.dropFirst() {
            state = GlassBoardChipPolish.key(.right, state: state, layout: layout, reduceMotion: false)
            #expect(state.focused == id)
            #expect(state.selected == "select")
            #expect(state.travel == 0)
        }
        state = GlassBoardChipPolish.key(.right, state: state, layout: layout, reduceMotion: false)
        #expect(state.focused == "select")
        let wrapped = GlassBoardChipPolish.key(.left, state: .initial, layout: layout, reduceMotion: false)
        #expect(wrapped.focused == "done")
        let chosen = GlassBoardChipPolish.key(.confirm, state: GlassBoardChipPolish.key(.right, state: .initial, layout: layout, reduceMotion: false), layout: layout, reduceMotion: false)
        #expect(chosen.selected == "box")
        var atDone = GlassBoardChipPolish.State.initial
        atDone.focused = "done"
        let dismissed = GlassBoardChipPolish.key(.confirm, state: atDone, layout: layout, reduceMotion: true)
        #expect(dismissed.dismissed)
        #expect(dismissed.selected == "select")
        #expect(dismissed.travel == 0)
        #expect(GlassBoardChipPolish.spokenHint(chip: chip(layout, "done")) == "Hides the board")
    }

    @Test func reduceMotionKeepsThePillStillAndThePressAtFullSize() {
        let layout = laid()
        let pressed = GlassBoardChipPolish.press("pen", state: .initial, layout: layout)
        let still = GlassBoardChipPolish.release("pen", state: pressed, layout: layout, reduceMotion: true)
        let moving = GlassBoardChipPolish.release("pen", state: pressed, layout: layout, reduceMotion: false)
        let pen = chip(layout, "pen")
        let select = chip(layout, "select")
        let dx = pen.frame.midX - select.frame.midX
        let dy = pen.frame.midY - select.frame.midY
        let distance = (dx * dx + dy * dy).squareRoot()
        #expect(distance > 0.5)
        #expect(still.travel == 0)
        #expect(still.selected == "pen")
        #expect(still.pressed == nil)
        #expect(abs(moving.travel - distance) < 0.001)
        let held = GlassBoardChipPolish.face(chip: pen, state: pressed, reduceMotion: true)
        #expect(held.scale == 1)
        #expect(held.fill == .pressed)
        let same = GlassBoardChipPolish.release("select", state: .initial, layout: layout, reduceMotion: false)
        #expect(same.travel == 0)
        #expect(same.selected == "select")
        #expect(GlassBoardChipPolish.pressScale == MotionTokens.pressScale)
        #expect(GlassBoardChipPolish.selectionResponse == MotionTokens.panelResize.response)
        #expect(GlassBoardChipPolish.selectionDamping == MotionTokens.panelResize.damping)
    }

    @Test func theSelectedToolIsAPillWithACheckAndTheOthersAreNot() {
        let layout = laid(selected: "diamond")
        let diamond = chip(layout, "diamond")
        let select = chip(layout, "select")
        let done = chip(layout, "done")
        let glass = chip(layout, "glass")
        let state = GlassBoardChipPolish.State(selected: "diamond", focused: "pen", pressed: nil, travel: 0, dismissed: false)
        let chosen = GlassBoardChipPolish.face(chip: diamond, state: state, reduceMotion: false)
        #expect(chosen.fill == .pill)
        #expect(chosen.ink == .onPill)
        #expect(chosen.showsCheck)
        #expect(chosen.ring == 0)
        #expect(diamond.showsCheck)
        #expect(select.showsCheck == false)
        let idle = GlassBoardChipPolish.face(chip: select, state: state, reduceMotion: false)
        #expect(idle.fill == .none)
        #expect(idle.showsCheck == false)
        #expect(idle.ink == .primary)
        let focused = GlassBoardChipPolish.face(chip: chip(layout, "pen"), state: state, reduceMotion: false)
        #expect(focused.ring == GlassBoardChipPolish.focusRing)
        #expect(focused.showsCheck == false)
        #expect(GlassBoardChipPolish.spokenValue(chip: diamond, state: state) == "Selected")
        #expect(GlassBoardChipPolish.spokenValue(chip: chip(layout, "pen"), state: state) == "Focused")
        let dismiss = GlassBoardChipPolish.face(chip: done, state: state, reduceMotion: false)
        #expect(dismiss.fill == .raised)
        #expect(dismiss.fill != .pill)
        #expect(dismiss.ring == GlassBoardChipPolish.hairline)
        let label = GlassBoardChipPolish.face(chip: glass, state: state, reduceMotion: false)
        #expect(label.fill == .none)
        #expect(label.ink == .secondary)
        #expect(label.ring == 0)
        let both = GlassBoardChipPolish.State(selected: "diamond", focused: "diamond", pressed: nil, travel: 12, dismissed: false)
        #expect(GlassBoardChipPolish.spokenValue(chip: diamond, state: both) == "Selected, focused")
        #expect(GlassBoardChipPolish.face(chip: diamond, state: both, reduceMotion: false).ring == GlassBoardChipPolish.focusRing)
        let again = laid(selected: "pen")
        #expect(again.board == layout.board)
        #expect(again.chips.map(\.frame) == layout.chips.map(\.frame))
    }

    @Test func aWideRowKeepsEveryTitleAndTheCheckInsideTheChip() {
        let layout = laid(selected: "diamond")
        #expect(layout.chips.allSatisfy { $0.showsTitle })
        let diamond = chip(layout, "diamond")
        let fitted = GlassBoardChipPolish.preferredWidth(id: "diamond")
        #expect(fitted != nil)
        #expect(diamond.frame.width + 0.001 >= fitted!)
        let pill = GlassBoardChipPolish.selectionPill(diamond.frame)
        #expect(pill != nil)
        #expect(diamond.frame.contains(rect: pill!))
        #expect(layout.board.contains(rect: pill!))
        #expect(pill!.minY >= 70 + GlassBoardChipPolish.dockGap)
        #expect(GlassBoardChipPolish.catalog.map(\.id) == ["glass", "select", "box", "oval", "diamond", "arrow", "pen", "note", "done"])
    }

    @Test func aCrampedRowKeepsASymbolWhenTheTitleHides() {
        let screen = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 240, height: 800)
        let layout = laid(screen: screen, thickness: 48)
        let glass = chip(layout, "glass")
        let select = chip(layout, "select")
        #expect(glass.showsTitle)
        #expect(select.showsTitle == false)
        #expect(select.symbol.isEmpty == false)
        #expect(chip(layout, "done").frame.minY > glass.frame.minY)
        let band = GlassBoardChipPolish.dockBand(screen: screen, dockEdge: .bottom, dockThickness: 48, dockReserved: 0)!
        #expect(GlassBoardChipPolish.clearsDock(layout, band: band))
        #expect(layout.chips.allSatisfy { $0.showsTitle || !$0.symbol.isEmpty })
    }

    @Test func reduceTransparencyMakesTheBoardSolid() {
        #expect(GlassBoardChipPolish.boardOpacity(reduceTransparency: false) == 0.78)
        #expect(GlassBoardChipPolish.boardOpacity(reduceTransparency: true) == 1)
        #expect(GlassBoardChipPolish.boardRadius == 22)
        #expect(GlassBoardChipPolish.chipRadius == 14)
        #expect(GlassBoardChipPolish.focusRing == 2)
        #expect(GlassBoardChipPolish.hairline == 1)
    }

    @Test func aDockTallerThanTheScreenHasNoRow() {
        #expect(GlassBoardChipPolish.layout(screen: wide, menuBar: 25, dockEdge: .bottom, dockThickness: 900, dockReserved: 0, selected: "select") == nil)
        #expect(GlassBoardChipPolish.layout(screen: wide, menuBar: -1, dockEdge: .bottom, dockThickness: 70, dockReserved: 0, selected: "select") == nil)
        #expect(GlassBoardChipPolish.layout(screen: GlassBoardChipPolish.Rect(x: 0, y: 0, width: 0, height: 900), menuBar: 25, dockEdge: .bottom, dockThickness: 70, dockReserved: 0, selected: "select") == nil)
        let short = GlassBoardChipPolish.Rect(x: 0, y: 0, width: 240, height: 180)
        #expect(GlassBoardChipPolish.layout(screen: short, menuBar: 25, dockEdge: .bottom, dockThickness: 64, dockReserved: 0, selected: "select") == nil)
    }

    @Test func aPressThatSlipsOffDoesNotChangeTheTool() {
        let layout = laid()
        let pressed = GlassBoardChipPolish.press("arrow", state: .initial, layout: layout)
        let slipped = GlassBoardChipPolish.release("pen", state: pressed, layout: layout, reduceMotion: false)
        #expect(slipped.pressed == nil)
        #expect(slipped.selected == "select")
        #expect(slipped.travel == 0)
        #expect(slipped.focused == "select")
    }
}
