import Foundation
import Testing
@testable import ZeusCore

@Suite struct DeskGlassBoardTests {
    @Test func inkToolsLeaveTheBackdropClearAndAPaperFillIsDropped() {
        var board = DeskGlassSession()
        #expect(board.backdropAlpha == 0)
        #expect(board.coverage(at: DeskPoint(x: 80, y: 80)) == .clear)
        board.tool = .box
        draw(&board, from: DeskPoint(x: 40, y: 40), to: DeskPoint(x: 160, y: 120))
        #expect(board.coverage(at: DeskPoint(x: 100, y: 40)).role == .outline)
        #expect(board.coverage(at: DeskPoint(x: 100, y: 80)) == .clear)
        #expect(board.backdropAlpha == 0)
        board.tool = .eraser
        let edge = board.pointerDown(at: DeskPoint(x: 100, y: 40), monitor: .local)
        #expect(edge == .capture)
        #expect(board.marks.isEmpty)
        #expect(board.coverage(at: DeskPoint(x: 100, y: 40)) == .clear)
        #expect(board.paintedWhite == false)

        board.tool = .box
        draw(&board, from: DeskPoint(x: 0, y: 0), to: DeskPoint(x: board.canvas.width, y: board.canvas.height))
        #expect(board.marks.isEmpty)
        #expect(board.coverage(at: DeskPoint(x: 12, y: 12)) == .clear)
        #expect(board.backdropAlpha == 0)
    }

    @Test func aHeavyDottedStrokeKeepsAWiderGapAndAHeavierStrokeCoversMore() {
        var board = DeskGlassSession()
        board.pattern = .dotted
        board.weight = .fine
        board.tool = .arrow
        draw(&board, from: DeskPoint(x: 0, y: 40), to: DeskPoint(x: 280, y: 40))
        board.weight = .bold
        draw(&board, from: DeskPoint(x: 0, y: 100), to: DeskPoint(x: 280, y: 100))
        let fineGap = clearRun(board, y: 40)
        let boldGap = clearRun(board, y: 100)
        #expect(fineGap > 2)
        #expect(boldGap > fineGap + 4)

        board.pattern = .solid
        board.weight = .fine
        draw(&board, from: DeskPoint(x: 0, y: 180), to: DeskPoint(x: 220, y: 180))
        board.weight = .bold
        draw(&board, from: DeskPoint(x: 0, y: 250), to: DeskPoint(x: 220, y: 250))
        #expect(board.coverage(at: DeskPoint(x: 40, y: 182.2)).alpha == 0)
        #expect(board.coverage(at: DeskPoint(x: 40, y: 252.2)).alpha > 0)
    }

    @Test func aDiamondAndASmallEllipseMissTheBoxCorner() {
        var board = DeskGlassSession()
        board.tool = .diamond
        draw(&board, from: DeskPoint(x: 10, y: 10), to: DeskPoint(x: 110, y: 90))
        #expect(board.coverage(at: DeskPoint(x: 10, y: 10)) == .clear)
        #expect(board.coverage(at: DeskPoint(x: 85, y: 30)).role == .outline)

        board.tool = .oval
        draw(&board, from: DeskPoint(x: 0, y: 200), to: DeskPoint(x: 30, y: 216))
        #expect(board.coverage(at: DeskPoint(x: 0, y: 200)) == .clear)
        #expect(board.coverage(at: DeskPoint(x: 30, y: 208)).role == .outline)
    }

    @Test func anArrowHeadSitsOffTheShaftAndAStickyWashIsNotOpaque() {
        var board = DeskGlassSession()
        board.tool = .arrow
        let end = DeskPoint(x: 180, y: 60)
        draw(&board, from: DeskPoint(x: 20, y: 60), to: end)
        let baseX = end.x - DeskGlassMetrics.headLength
        let wing = DeskPoint(x: baseX, y: end.y + DeskGlassMetrics.headHalf)
        #expect(board.coverage(at: wing).role == .head)
        #expect(board.coverage(at: DeskPoint(x: 40, y: 60)).role == .shaft)
        #expect(abs(wing.y - end.y) > 1)

        board.tool = .note
        tap(&board, DeskPoint(x: 420, y: 180))
        let note = board.marks.compactMap { mark -> DeskSticky? in
            if case .sticky(let note) = mark { return note }
            return nil
        }.first
        guard let sticky = note else {
            Issue.record("missing sticky")
            return
        }
        let center = sticky.rect.center
        #expect(abs(board.coverage(at: center).alpha - DeskGlassMetrics.stickyWash) < 0.001)
        #expect(board.coverage(at: center).alpha < 1)
        #expect(board.backdropAlpha == 0)
        let prose = String(repeating: "note ", count: 40)
        let wrote = board.setText(prose, of: sticky.id)
        #expect(wrote)
        guard let layout = board.stickyLayout(sticky.id) else {
            Issue.record("missing sticky layout")
            return
        }
        #expect(layout.shown.contains("…"))
        #expect(layout.textRect.maxX <= layout.fold[0].x)
        #expect(layout.fold[0].x > layout.textRect.minX)
    }

    @Test func anEraserClearsInkAndDoesNotPaintWhite() {
        var board = DeskGlassSession()
        board.tool = .pen
        draw(&board, from: DeskPoint(x: 30, y: 70), to: DeskPoint(x: 160, y: 90))
        #expect(board.marks.count == 1)
        board.tool = .eraser
        let missed = board.pointerDown(at: DeskPoint(x: 8, y: 8), monitor: .local)
        #expect(missed == .passThrough)
        #expect(board.marks.count == 1)
        let ink = board.marks[0]
        guard case .ink(let stroke) = ink else {
            Issue.record("pen kept a stroke")
            return
        }
        let target = stroke.points[0]
        _ = board.pointerDown(at: target, monitor: .local)
        #expect(board.marks.isEmpty)
        #expect(board.coverage(at: target) == .clear)
        #expect(board.paintedWhite == false)
        #expect(board.swatch != .white || board.marks.isEmpty)
    }

    @Test func emptyTextDropsOnToolChangeLaterClickAndUndo() {
        var placed = DeskGlassSession()
        placed.tool = .note
        tap(&placed, DeskPoint(x: 200, y: 180))
        #expect(placed.marks.count == 1)
        #expect(placed.editing)
        placed.choose(.pen)
        #expect(placed.marks.isEmpty)

        var later = DeskGlassSession()
        later.tool = .note
        tap(&later, DeskPoint(x: 200, y: 180))
        _ = later.pointerDown(at: DeskPoint(x: 420, y: 300), monitor: .local)
        _ = later.pointerMove(to: DeskPoint(x: 460, y: 330))
        _ = later.pointerUp(at: DeskPoint(x: 460, y: 330))
        #expect(later.marks.isEmpty)

        var undone = DeskGlassSession()
        undone.tool = .note
        tap(&undone, DeskPoint(x: 200, y: 180))
        let removed = undone.undo()
        #expect(removed)
        #expect(undone.marks.isEmpty)
    }

    @Test func aSelectionDragReturnsInsideTwoPoints() {
        var board = DeskGlassSession()
        board.tool = .box
        draw(&board, from: DeskPoint(x: 80, y: 80), to: DeskPoint(x: 200, y: 160))
        let original = board.shape(board.marks[0].id)?.rect
        board.tool = .select
        let start = DeskPoint(x: 140, y: 80)
        _ = board.pointerDown(at: start, monitor: .local)
        _ = board.pointerMove(to: DeskPoint(x: 140, y: 140))
        _ = board.pointerMove(to: DeskPoint(x: start.x + 1, y: start.y + 1))
        _ = board.pointerUp(at: DeskPoint(x: start.x + 1, y: start.y + 1))
        #expect(board.shape(board.marks[0].id)?.rect == original)
        #expect(board.coverage(at: DeskPoint(x: 140, y: 120)) == .clear)
    }

    @Test func emptyGlassStaysClickThroughUntilThePointerTravelsOnEitherMonitor() {
        for monitor in [DeskMonitor.local, DeskMonitor.global] {
            var board = DeskGlassSession()
            board.tool = .pen
            let down = board.pointerDown(at: DeskPoint(x: 40, y: 40), monitor: monitor)
            #expect(down == .passThrough)
            #expect(board.lastMonitor == monitor)
            let nudge = board.pointerMove(to: DeskPoint(x: 43, y: 40))
            #expect(nudge == .passThrough)
            let up = board.pointerUp(at: DeskPoint(x: 43, y: 40))
            #expect(up == .passThrough)
            #expect(board.marks.isEmpty)
            #expect(board.isArmed)
            _ = board.pointerDown(at: DeskPoint(x: 40, y: 40), monitor: monitor)
            let live = board.pointerMove(to: DeskPoint(x: 48, y: 40))
            #expect(live == .capture)
            _ = board.pointerUp(at: DeskPoint(x: 90, y: 46))
            #expect(board.marks.count == 1)
        }
    }

    @Test func textLandsOnMouseUpAndEditingLeavesEmptyGlassClickThrough() {
        var board = DeskGlassSession()
        board.tool = .note
        let down = board.pointerDown(at: DeskPoint(x: 240, y: 200), monitor: .local)
        #expect(down == .passThrough)
        #expect(board.marks.isEmpty)
        _ = board.pointerUp(at: DeskPoint(x: 240, y: 200))
        let note = board.marks.compactMap { mark -> DeskSticky? in
            if case .sticky(let note) = mark { return note }
            return nil
        }.first
        guard let sticky = note else {
            Issue.record("missing sticky")
            return
        }
        #expect(sticky.editing)
        #expect(board.editorCanBeKey)
        #expect(board.route(at: DeskPoint(x: 12, y: 12)) == .passThrough)
        #expect(board.route(at: sticky.rect.center) == .capture)
    }

    @Test func theChipSitsInTheVisibleFrameAndStaysReachableWhileGlassIsHidden() {
        let board = DeskGlassSession(canvas: DeskSize(width: 1440, height: 900), dockHeight: 80)
        let chip = board.chipFrame()
        #expect(chip.maxY <= board.canvas.height - board.dockHeight)
        #expect(chip.minX >= 0)
        #expect(chip.maxX <= board.canvas.width)
        #expect(board.panelFlags.isOpaque == false)
        #expect(DeskGlassMetrics.panelLevel == 25)
        let targets = board.accessTargets()
        #expect(targets.contains { !$0.isGlass && !$0.isPill && $0.included })
        #expect(targets.contains { $0.isGlass && !$0.included })
        let weights = board.chipControls().filter { $0.weight != nil }
        #expect(weights.allSatisfy { $0.frame.width == DeskGlassMetrics.weightHitTarget && $0.frame.height == DeskGlassMetrics.weightHitTarget })
    }

    @Test func adoptClaimsG1AndThePillDoesNotCapture() {
        var board = DeskGlassSession()
        board.adopt(["g1"])
        board.tool = .box
        draw(&board, from: DeskPoint(x: 50, y: 50), to: DeskPoint(x: 120, y: 110))
        #expect(board.marks.map(\.id) == ["g2"])
        guard let pill = board.chipControls().first(where: { $0.isPill }) else {
            Issue.record("missing pill")
            return
        }
        let route = board.pointerDown(at: pill.frame.center, monitor: .global)
        #expect(route == .passThrough)
        #expect(board.hoverCaptures(pill.frame.center) == false)
        #expect(board.tool == .box)
        #expect(board.marks.count == 1)
    }

    @Test func aFutureCueStaysOffTheGlassAndReducedMotionDrawsStraight() {
        var board = DeskGlassSession()
        board.tool = .box
        draw(&board, from: DeskPoint(x: 300, y: 40), to: DeskPoint(x: 420, y: 100))
        let boxID = board.marks[0].id
        board.scheduleReveal(of: boxID, atMs: 1000)
        board.playheadMs = 400
        #expect(!board.revealedIDs(playheadMs: 400).contains(boxID))
        #expect(board.coverage(at: DeskPoint(x: 360, y: 40)) == .clear)
        board.playheadMs = 1000
        #expect(board.revealedIDs(playheadMs: 1000).contains(boxID))
        #expect(board.coverage(at: DeskPoint(x: 360, y: 40)).role == .outline)

        board.tool = .pen
        draw(&board, from: DeskPoint(x: 20, y: 320), to: DeskPoint(x: 140, y: 320))
        #expect(board.coverage(at: DeskPoint(x: 80, y: 326)).alpha > 0)
        #expect(board.coverage(at: DeskPoint(x: 80, y: 320)).alpha == 0)
        board.reduceMotion = true
        #expect(board.coverage(at: DeskPoint(x: 80, y: 320)).alpha > 0)
        #expect(board.coverage(at: DeskPoint(x: 80, y: 326)).alpha == 0)
    }

    @Test func aUserStrokeStaysLockedAndAURLStickyIsRefused() throws {
        var board = DeskGlassSession()
        board.adopt(["g1"])
        board.tool = .box
        draw(&board, from: DeskPoint(x: 70, y: 70), to: DeskPoint(x: 150, y: 130))
        #expect(board.marks[0].id == "g2")
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        board.lockUserMarks(into: &scene)
        #expect(scene.objects["g2"]?.owner == .user)
        let patch = #"{"v":1,"sessionId":"s1","turnId":"t1","generationId":"g1","seq":0,"type":"visualCue","payload":{"cueId":"c","clock":"turnAudioMs","atMs":0,"durationMs":10,"ops":[{"op":"patch","id":"g2","expectedRevision":1,"text":"no"}]}}"#
        let event = try VoiceVisualDecoder.event(from: patch)
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.apply(event, to: scene)
        }
        #expect(scene.objects["g2"]?.owner == .user)
        #expect(scene.objects["g2"]?.text == nil)

        board.tool = .note
        tap(&board, DeskPoint(x: 500, y: 80))
        let noteID = try #require(board.marks.last?.id)
        let accepted = board.setText("https://example.test/board", of: noteID)
        #expect(accepted == false)
        #expect(board.sticky(noteID) == nil)

        #expect(DeskGlassSession.admitsTriangle(DeskPoint(x: 0, y: 0), DeskPoint(x: 10, y: 0), DeskPoint(x: 20, y: 0)) == false)
        #expect(DeskGlassSession.admitsTriangle(DeskPoint(x: 0, y: 0), DeskPoint(x: 12, y: 0), DeskPoint(x: 0, y: 12)))

        var line = DeskGlassSession()
        line.tool = .arrow
        tap(&line, DeskPoint(x: 30, y: 30))
        #expect(line.marks.isEmpty)
        #expect(line.isArmed)

        var crowded = DeskGlassSession()
        crowded.tool = .pen
        _ = crowded.pointerDown(at: DeskPoint(x: 10, y: 500), monitor: .local)
        var cursor = DeskPoint(x: 10, y: 500)
        for _ in 0..<70 {
            cursor.x += 2
            _ = crowded.pointerMove(to: cursor)
        }
        _ = crowded.pointerUp(at: cursor)
        #expect(crowded.marks.isEmpty)
    }

    @Test func aSelectedMarkMovesResizesNudgesUndoesAndAConnectorFollows() {
        var board = DeskGlassSession()
        board.tool = .box
        draw(&board, from: DeskPoint(x: 40, y: 40), to: DeskPoint(x: 120, y: 100))
        draw(&board, from: DeskPoint(x: 240, y: 40), to: DeskPoint(x: 320, y: 100))
        let leftID = board.marks[0].id
        let rightID = board.marks[1].id
        board.tool = .arrow
        draw(&board, from: DeskPoint(x: 120, y: 70), to: DeskPoint(x: 240, y: 70))
        let arrowID = board.marks[2].id
        #expect(board.arrow(arrowID)?.fromId == leftID)
        #expect(board.arrow(arrowID)?.toId == rightID)

        board.tool = .select
        _ = board.pointerDown(at: DeskPoint(x: 80, y: 40), monitor: .local)
        _ = board.pointerUp(at: DeskPoint(x: 80, y: 40))
        _ = board.pointerDown(at: DeskPoint(x: 80, y: 40), monitor: .local)
        _ = board.pointerMove(to: DeskPoint(x: 80, y: 80))
        _ = board.pointerUp(at: DeskPoint(x: 80, y: 80))
        #expect(abs((board.shape(leftID)?.rect.y ?? 0) - 80) < 0.1)
        let followed = board.arrow(arrowID)?.start
        #expect(abs((followed?.x ?? 0) - 120) < 1)
        #expect(abs((followed?.y ?? 0) - 100) < 1)

        let restored = board.undo()
        #expect(restored)
        #expect(abs((board.shape(leftID)?.rect.y ?? -1) - 40) < 0.1)

        board.tool = .select
        _ = board.pointerDown(at: DeskPoint(x: 80, y: 40), monitor: .local)
        _ = board.pointerUp(at: DeskPoint(x: 80, y: 40))
        guard let before = board.shape(leftID)?.rect else {
            Issue.record("missing box")
            return
        }
        _ = board.pointerDown(at: DeskPoint(x: before.maxX, y: before.maxY), monitor: .local)
        _ = board.pointerMove(to: DeskPoint(x: before.maxX + 30, y: before.maxY + 20))
        _ = board.pointerUp(at: DeskPoint(x: before.maxX + 30, y: before.maxY + 20))
        #expect(abs((board.shape(leftID)?.rect.width ?? 0) - (before.width + 30)) < 0.1)
        #expect(abs((board.shape(leftID)?.rect.height ?? 0) - (before.height + 20)) < 0.1)

        let nudged = board.shape(leftID)!.rect.x
        let stepped = board.perform(.nudge(dx: 1, dy: 0, shift: false))
        #expect(stepped)
        #expect(abs((board.shape(leftID)?.rect.x ?? 0) - (nudged + 1)) < 0.1)
        let shifted = board.perform(.nudge(dx: 1, dy: 0, shift: true))
        #expect(shifted)
        #expect(abs((board.shape(leftID)?.rect.x ?? 0) - (nudged + 9)) < 0.1)
        let undoneNudge = board.undo()
        #expect(undoneNudge)
        #expect(abs((board.shape(leftID)?.rect.x ?? 0) - (nudged + 1)) < 0.1)

        var aligned = DeskGlassSession()
        aligned.tool = .box
        draw(&aligned, from: DeskPoint(x: 100, y: 300), to: DeskPoint(x: 150, y: 340))
        draw(&aligned, from: DeskPoint(x: 200, y: 300), to: DeskPoint(x: 250, y: 340))
        let moving = aligned.marks[1].id
        aligned.tool = .select
        _ = aligned.pointerDown(at: DeskPoint(x: 225, y: 300), monitor: .local)
        _ = aligned.pointerMove(to: DeskPoint(x: 129, y: 300))
        _ = aligned.pointerUp(at: DeskPoint(x: 129, y: 300))
        #expect(abs((aligned.shape(moving)?.rect.x ?? -1) - 100) < 0.1)

        let copied = board.perform(.duplicate)
        #expect(copied)
        #expect(board.marks.count == 4)
        #expect(Set(board.marks.map(\.id)).count == 4)
    }

    @Test func shortcutsStayOffWhileEditingAndTheRingIsNotTheSwatch() {
        var board = DeskGlassSession()
        board.tool = .note
        tap(&board, DeskPoint(x: 260, y: 220))
        let noteID = board.marks[0].id
        let originX = board.sticky(noteID)?.rect.x
        let wrote = board.setText("Remember the glass", of: noteID)
        #expect(wrote)
        let switched = board.perform(.toolSlot(1))
        #expect(switched == false)
        #expect(board.tool == .note)
        let nudged = board.perform(.nudge(dx: 1, dy: 0, shift: false))
        #expect(nudged == false)
        #expect(board.sticky(noteID)?.rect.x == originX)
        board.finishEditing()
        let armed = board.perform(.toolSlot(2))
        #expect(armed)
        #expect(board.tool == .box)
        let ring = DeskGlassMetrics.selectionRing
        #expect(DeskSwatch.allCases.map(\.hex).contains(ring) == false)
        #expect(DeskSwatch.white.hex == "#FFFFFF")
        #expect(ring != DeskSwatch.white.hex)
        #expect(DeskGlassMetrics.weightHitTarget == 28)
    }

    @Test func reduceTransparencyOpacifiesTheCardAndLeavesTheGlassClear() {
        var board = DeskGlassSession()
        board.tool = .note
        tap(&board, DeskPoint(x: 300, y: 240))
        let note = board.sticky(board.marks[0].id)!
        #expect(abs(board.coverage(at: note.rect.center).alpha - DeskGlassMetrics.stickyWash) < 0.001)
        board.reduceTransparency = true
        #expect(board.coverage(at: note.rect.center).alpha == 1)
        #expect(board.backdropAlpha == 0)
        #expect(board.panelFlags.isOpaque == false)
        var flags = board.panelFlags
        flags.assignOpacity(true)
        #expect(flags.isOpaque)
        #expect(board.panelFlags.isOpaque == false)
    }
}

private func draw(_ board: inout DeskGlassSession, from start: DeskPoint, to end: DeskPoint) {
    _ = board.pointerDown(at: start, monitor: .local)
    _ = board.pointerMove(to: end)
    _ = board.pointerUp(at: end)
}

private func tap(_ board: inout DeskGlassSession, _ point: DeskPoint) {
    _ = board.pointerDown(at: point, monitor: .local)
    _ = board.pointerUp(at: point)
}

private func clearRun(_ board: DeskGlassSession, y: Double) -> Double {
    var x = 0.0
    while x < 240, board.coverage(at: DeskPoint(x: x, y: y)).alpha > 0 { x += 0.5 }
    let start = x
    while x < 240, board.coverage(at: DeskPoint(x: x, y: y)).alpha == 0 { x += 0.5 }
    return x - start
}
