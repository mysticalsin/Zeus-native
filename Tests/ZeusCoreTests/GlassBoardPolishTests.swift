import Testing
@testable import ZeusCore

struct GlassBoardPolishTests {
    private func screen(dockSide: GlassDockSide = .bottom) -> GlassScreen {
        GlassScreen(full: GlassRect(x: 0, y: 0, width: 1440, height: 900), menuBar: 24, dock: 80, dockSide: dockSide)
    }

    private func desk(motion: Bool = false, dockSide: GlassDockSide = .bottom) -> GlassBoardDesk {
        GlassBoardDesk(screen: screen(dockSide: dockSide), reduceMotion: motion)
    }

    @Test func sheetStaysClearWhenTransparencyIsReduced() {
        #expect(GlassBoardPolish.sheetOpacity(reduceTransparency: true) == 0)
        #expect(GlassBoardPolish.sheetOpacity(reduceTransparency: false) == 0)
        #expect(GlassBoardPolish.panelLevel == 25)
        let board = desk()
        #expect(board.fillOpacity == 0)
        #expect(board.paint().isEmpty)
    }

    @Test func aFullCanvasShapeIsRefusedAndErasingLeavesTheGlassClear() {
        let visible = screen().visible
        #expect(!GlassBoardPolish.acceptsShape(visible, canvas: visible))
        #expect(GlassBoardPolish.acceptsShape(GlassRect(x: 40, y: 40, width: 80, height: 50), canvas: visible))
        var board = desk()
        board.choose(.box)
        board.begin(at: GlassPoint(x: 120, y: 160))
        board.end(at: GlassPoint(x: 280, y: 300))
        #expect(board.marks.count == 1)
        guard case .shape(let shape) = board.marks[0] else {
            Issue.record("expected a box")
            return
        }
        let edge = GlassPoint(x: shape.rect.midX, y: shape.rect.minY)
        #expect(GlassBoardPolish.hits(board.marks[0], edge))
        board.choose(.erase)
        board.begin(at: edge)
        board.end(at: edge)
        #expect(board.marks.isEmpty)
        #expect(board.paint().isEmpty)
        #expect(board.fillOpacity == 0)
    }

    @Test func aDiamondAndARoundedBoxMissTheSquareCorner() {
        var board = desk()
        board.choose(.diamond)
        board.begin(at: GlassPoint(x: 100, y: 140))
        board.end(at: GlassPoint(x: 260, y: 300))
        let corner = GlassPoint(x: 100, y: 140)
        let crown = GlassPoint(x: 180, y: 140)
        #expect(GlassBoardPolish.hits(board.marks[0], corner) == false)
        #expect(GlassBoardPolish.hits(board.marks[0], crown))
        #expect(board.claim(corner) == .pass)
        #expect(board.claim(GlassPoint(x: 180, y: 220)) == .pass)

        board.choose(.box)
        board.begin(at: GlassPoint(x: 400, y: 140))
        board.end(at: GlassPoint(x: 560, y: 300))
        let boxCorner = GlassPoint(x: 400, y: 140)
        let boxEdge = GlassPoint(x: 480, y: 140)
        guard case .shape(let box) = board.marks[1] else {
            Issue.record("expected a box")
            return
        }
        #expect(box.kind == .box)
        #expect(GlassBoardPolish.hits(board.marks[1], boxCorner) == false)
        #expect(GlassBoardPolish.hits(board.marks[1], boxEdge))
        board.choose(.oval)
        board.begin(at: GlassPoint(x: 700, y: 140))
        board.end(at: GlassPoint(x: 860, y: 300))
        #expect(GlassBoardPolish.hits(board.marks[2], GlassPoint(x: 700, y: 140)) == false)
        #expect(GlassBoardPolish.hits(board.marks[2], GlassPoint(x: 860, y: 220)))
    }

    @Test func anArrowHeadSitsOffTheShaft() {
        let start = GlassPoint(x: 120, y: 400)
        let end = GlassPoint(x: 360, y: 400)
        let straight = GlassBoardPolish.arrowGeometry(from: start, to: end, weight: 3, reducedMotion: true)
        let bowed = GlassBoardPolish.arrowGeometry(from: start, to: end, weight: 3, reducedMotion: false)
        guard let straight, let bowed else {
            Issue.record("arrow geometry missing")
            return
        }
        #expect(straight.shaftEnd != straight.tip)
        #expect(GlassBoardPolish.distance(straight.shaftEnd, straight.tip) > 0.5)
        #expect(straight.samples.last == straight.shaftEnd)
        #expect(straight.samples.contains(straight.tip) == false)
        let shaft = GlassPoint(x: straight.shaftEnd.x - start.x, y: straight.shaftEnd.y - start.y)
        let aim = GlassPoint(x: straight.tip.x - start.x, y: straight.tip.y - start.y)
        #expect(abs(shaft.x * aim.y - shaft.y * aim.x) < 0.001)
        let bend = bowed.samples[1]
        #expect(abs(bend.y - start.y - GlassBoardPolish.bow) < 0.001)
        #expect(GlassBoardPolish.arrowGeometry(from: start, to: start, weight: 3, reducedMotion: true) == nil)

        var board = desk(motion: true)
        board.choose(.arrow)
        board.begin(at: start)
        board.end(at: end)
        #expect(GlassBoardPolish.hits(board.marks[0], end))
        #expect(GlassBoardPolish.hits(board.marks[0], GlassPoint(x: 120, y: 330)) == false)
        let along = GlassPoint(x: (start.x + straight.shaftEnd.x) / 2, y: start.y)
        #expect(GlassBoardPolish.hits(board.marks[0], along))
    }

    @Test func freehandBowsUnlessMotionIsReduced() {
        let points = [GlassPoint(x: 100, y: 200), GlassPoint(x: 180, y: 200)]
        let bowed = GlassBoardPolish.inkSamples(points, reducedMotion: false)
        let straight = GlassBoardPolish.inkSamples(points, reducedMotion: true)
        #expect(bowed?.count == 3)
        #expect(abs((bowed?[1].y ?? 0) - 200 - GlassBoardPolish.bow) < 0.001)
        #expect(straight == points)
        var board = desk()
        board.choose(.pen)
        board.begin(at: points[0])
        board.end(at: points[1])
        guard case .ink(let ink) = board.marks[0] else {
            Issue.record("expected ink")
            return
        }
        #expect(ink.bowed)
        #expect(ink.owner == .user)
        #expect(ink.samples.contains { abs($0.y - 200) > 1 })
    }

    @Test func aClickThatDoesNotTravelStaysArmed() {
        var board = desk()
        board.choose(.pen)
        let start = GlassPoint(x: 400, y: 200)
        board.begin(at: start)
        board.end(at: GlassPoint(x: 401, y: 200))
        #expect(board.marks.isEmpty)
        #expect(board.tool == .pen)
        #expect(board.claim(start) == .draw)
        board.choose(.note)
        board.begin(at: GlassPoint(x: 420, y: 220))
        board.end(at: GlassPoint(x: 460, y: 260))
        #expect(board.marks.isEmpty)
        #expect(board.tool == .note)
    }

    @Test func aPointListPastSixtyFourIsRefused() {
        let packed = (0..<64).map { GlassPoint(x: Double($0), y: 20) }
        let extra = packed + [GlassPoint(x: 64, y: 20)]
        #expect(GlassBoardPolish.inkSamples(extra, reducedMotion: true) == nil)
        let kept = GlassBoardPolish.inkSamples(packed, reducedMotion: true)
        #expect(kept?.count == 64)
        let bowed = GlassBoardPolish.inkSamples(packed, reducedMotion: false)
        #expect((bowed?.count ?? 0) <= 64)
        #expect((bowed?.count ?? 0) >= 2)
    }

    @Test func aHeavierDotKeepsAWiderGap() {
        let light = GlassBoardPolish.gap(dash: .dotted, weight: 2)
        let heavy = GlassBoardPolish.gap(dash: .dotted, weight: 8)
        #expect(heavy > light)
        #expect(light > 0)
        #expect(GlassBoardPolish.gap(dash: .dashed, weight: 3) > 0)
        #expect(GlassBoardPolish.gap(dash: .solid, weight: 8) == 0)
        let heavyPattern = GlassBoardPolish.dashPattern(dash: .dotted, weight: 8)
        let lightPattern = GlassBoardPolish.dashPattern(dash: .dotted, weight: 2)
        #expect(heavyPattern.off > lightPattern.off)
    }

    @Test func aStickyWashesTheGlassAndFitsTheFold() {
        var board = desk()
        board.choose(.note)
        let drop = GlassPoint(x: 200, y: 180)
        board.begin(at: drop)
        board.end(at: drop)
        guard case .sticky(let note) = board.marks[0] else {
            Issue.record("expected a sticky")
            return
        }
        #expect(abs(note.wash - 140.0 / 255.0) < 0.0001)
        #expect(note.owner == .user)
        #expect(note.text == "Note")
        let bounds = GlassBoardPolish.textBounds(in: note.rect)
        #expect(bounds.maxX <= note.rect.maxX - GlassBoardPolish.stickyFold)
        let story = String(repeating: "milk ", count: 80)
        let revised = board.revise(id: note.id, text: story)
        #expect(revised)
        guard case .sticky(let written) = board.marks[0] else {
            Issue.record("sticky disappeared")
            return
        }
        let capacity = Int(bounds.width / GlassBoardPolish.characterWidth)
        #expect(written.lines.contains { $0.contains("…") })
        #expect(written.lines.allSatisfy { $0.count <= capacity })
        #expect(Double(written.lines.count) * GlassBoardPolish.lineHeight <= bounds.height + 0.001)
        #expect(GlassBoardPolish.coversCanvas(written.rect, canvas: board.screen.visible) == false)
        let before = written.rect
        let grip = GlassPoint(x: before.midX, y: before.midY)
        board.begin(at: grip)
        board.move(to: GlassPoint(x: grip.x + 30, y: grip.y + 20))
        board.end(at: GlassPoint(x: grip.x + 30, y: grip.y + 20))
        guard case .sticky(let moved) = board.marks[0] else {
            Issue.record("sticky missing after drag")
            return
        }
        #expect(moved.rect.width == before.width)
        #expect(moved.rect.height == before.height)
        #expect(abs(moved.rect.x - before.x - 30) < 0.001)
        #expect(board.screen.visible.contains(GlassPoint(x: moved.rect.maxX, y: moved.rect.maxY)))
    }

    @Test func aURLDoesNotBecomeASticky() {
        let canvas = screen().visible
        #expect(GlassBoardPolish.makeSticky(text: "https://example.com/note", at: GlassPoint(x: 40, y: 40), canvas: canvas) == nil)
        #expect(GlassBoardPolish.makeSticky(text: "buy milk", at: GlassPoint(x: 40, y: 40), canvas: canvas) != nil)
        var board = desk()
        board.choose(.note)
        board.begin(at: GlassPoint(x: 200, y: 180))
        board.end(at: GlassPoint(x: 200, y: 180))
        let id = board.marks[0].id
        let refused = board.revise(id: id, text: " https://example.com/board ")
        #expect(refused == false)
        guard case .sticky(let note) = board.marks[0] else {
            Issue.record("sticky missing")
            return
        }
        #expect(note.text == "Note")
    }

    @Test func adoptingG1MintsG2() {
        var board = desk()
        board.adopt("g1")
        board.choose(.note)
        let drop = GlassPoint(x: 200, y: 180)
        board.begin(at: drop)
        board.end(at: drop)
        #expect(board.marks.map(\.id) == ["g2"])
        board.choose(.note)
        let again = GlassPoint(x: 500, y: 180)
        board.begin(at: again)
        board.end(at: again)
        #expect(board.marks.map(\.id) == ["g2", "g3"])
    }

    @Test func anAssistantPatchCannotReplaceUserInk() {
        var board = desk(motion: true)
        board.choose(.pen)
        let start = GlassPoint(x: 200, y: 300)
        let end = GlassPoint(x: 280, y: 300)
        board.begin(at: start)
        board.end(at: end)
        guard case .ink(let ink) = board.marks[0] else {
            Issue.record("expected ink")
            return
        }
        let before = ink.samples
        let patched = board.applyAssistant(id: ink.id, points: [start, GlassPoint(x: 10, y: 10), end])
        #expect(patched == false)
        guard case .ink(let after) = board.marks[0] else {
            Issue.record("ink missing")
            return
        }
        #expect(after.samples == before)
        #expect(after.owner == .user)
    }

    @Test func theMenuBarAndDockStayOutsideTheGlass() {
        var board = desk()
        board.choose(.pen)
        #expect(board.claim(GlassPoint(x: 400, y: 4)) == .pass)
        #expect(board.claim(GlassPoint(x: 400, y: 860)) == .pass)
        #expect(board.claim(GlassPoint(x: 400, y: 200)) == .draw)
        let chip = GlassPoint(x: board.chip.midX, y: board.chip.midY)
        #expect(board.screen.visible.contains(chip))
        #expect(board.claim(chip) == .chip)
        #expect(board.chip.maxY <= board.screen.visible.maxY)
        var side = desk(dockSide: .left)
        side.choose(.arrow)
        #expect(side.claim(GlassPoint(x: 10, y: 200)) == .pass)
        #expect(side.claim(GlassPoint(x: 200, y: 200)) == .draw)
    }

    @Test func finishingAStrokeReturnsEmptyGlassToClickThrough() {
        var board = desk()
        board.choose(.pen)
        board.begin(at: GlassPoint(x: 300, y: 240))
        board.end(at: GlassPoint(x: 380, y: 240))
        #expect(board.tool == .select)
        #expect(board.marks.count == 1)
        #expect(board.claim(GlassPoint(x: 520, y: 240)) == .pass)
        let empty = board.paint()
        #expect(empty.contains { if case .sticky = $0 { return true }; return false } == false)
    }
}
