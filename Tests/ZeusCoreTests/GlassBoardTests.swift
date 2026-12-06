import Foundation
import Testing
@testable import ZeusCore

@Suite struct GlassBoardTests {
    private let panel = GlassRect(x: 0, y: 0, width: 1440, height: 900)
    private let chip = GlassRect(x: 400, y: 820, width: 640, height: 44)

    @Test func inkToolsLeaveTheBackdropClearAndAPaperFillIsDropped() {
        var buffer = GlassInkBuffer(width: 48, height: 48)
        buffer.rejectPaperFill()
        let line = GlassInkMark(id: "line", kind: .line, points: [GlassPoint(x: 6, y: 24), GlassPoint(x: 40, y: 24)])
        buffer.render([line], reducedMotion: true)
        #expect(buffer.rejectedFills == 1)
        #expect(buffer.alpha(x: 0, y: 0) == 0)
        #expect(buffer.alpha(x: 47, y: 47) == 0)
        #expect(buffer.paintedCount > 0)
        #expect(buffer.maxFillOpacity < 1)
        #expect(GlassInkLimits.boardFillOpacity == 0)
    }

    @Test func aHeavyDottedStrokeKeepsAGapAndAHeavierStrokeCoversMore() {
        #expect(GlassInkLimits.dottedGap(weight: 10) > GlassInkLimits.dottedGap(weight: 2))
        var heavy = GlassInkBuffer(width: 90, height: 24)
        let dotted = GlassInkMark(id: "dot", kind: .line,
                                   points: [GlassPoint(x: 4, y: 12), GlassPoint(x: 86, y: 12)],
                                   style: GlassStrokeStyle(weight: 8, color: "#1C1C1E", dash: .dotted))
        heavy.render([dotted], reducedMotion: true)
        #expect(interiorClear(heavy, row: 12, from: 8, to: 80) > 0)
        var thin = GlassInkBuffer(width: 90, height: 24)
        var thick = GlassInkBuffer(width: 90, height: 24)
        let span = [GlassPoint(x: 8, y: 12), GlassPoint(x: 70, y: 12)]
        thin.render([GlassInkMark(id: "thin", kind: .line, points: span, style: GlassStrokeStyle(weight: 1, color: "#1C1C1E", dash: .solid))], reducedMotion: true)
        thick.render([GlassInkMark(id: "thick", kind: .line, points: span, style: GlassStrokeStyle(weight: 8, color: "#1C1C1E", dash: .solid))], reducedMotion: true)
        #expect(thick.paintedCount > thin.paintedCount)
    }

    @Test func aDiamondAndASmallEllipseMissTheBoxCorner() {
        let diamond = GlassInkMark(id: "d", kind: .diamond, points: [GlassPoint(x: 10, y: 10), GlassPoint(x: 50, y: 50)])
        #expect(!diamond.hit(diamond.boxCorner))
        #expect(diamond.hit(GlassPoint(x: 30, y: 10)))
        let ellipse = GlassInkMark(id: "e", kind: .ellipse, points: [GlassPoint(x: 0, y: 0), GlassPoint(x: 3, y: 3)])
        #expect(!ellipse.hit(ellipse.boxCorner, slop: GlassInkLimits.hitSlop))
        var session = GlassBoardSession()
        session.place(diamond)
        session.selectTool(.select)
        session.pointerDown(at: diamond.boxCorner)
        session.pointerUp(at: diamond.boxCorner)
        #expect(session.marks.allSatisfy { !$0.selected })
        session.pointerDown(at: GlassPoint(x: 0, y: 0))
        session.pointerUp(at: GlassPoint(x: 80, y: 80))
        #expect(session.marks.contains { $0.id == "d" && $0.selected })
        var buffer = GlassInkBuffer(width: 60, height: 60)
        buffer.render([diamond], reducedMotion: true)
        #expect(buffer.alpha(x: 10, y: 10) == 0)
    }

    @Test func anArrowHeadSitsOffTheShaftAndAStickyWashIsNotOpaque() {
        var arrows = GlassInkBuffer(width: 100, height: 40)
        let arrow = GlassInkMark(id: "a", kind: .arrow, points: [GlassPoint(x: 8, y: 20), GlassPoint(x: 78, y: 20)])
        arrows.render([arrow], reducedMotion: true)
        #expect(arrows.alpha(x: 40, y: 20) > 0)
        #expect(arrows.alpha(x: 70, y: 14) > 0 || arrows.alpha(x: 70, y: 26) > 0)
        var notes = GlassInkBuffer(width: 48, height: 40)
        let sticky = GlassInkMark(id: "s", kind: .sticky, points: [GlassPoint(x: 8, y: 4), GlassPoint(x: 36, y: 28)], text: "note")
        notes.render([sticky], reducedMotion: true)
        #expect(notes.maxFillOpacity <= GlassInkLimits.maxFillOpacity)
        #expect(notes.maxAlpha > 0)
        #expect(notes.maxAlpha < 200)
        #expect(notes.alpha(x: 0, y: 0) == 0)
    }

    @Test func anEraserClearsInkAndDoesNotPaintWhite() {
        var session = GlassBoardSession()
        session.selectTool(.line)
        session.pointerDown(at: GlassPoint(x: 8, y: 12))
        session.pointerMove(to: GlassPoint(x: 40, y: 12))
        session.pointerUp(at: GlassPoint(x: 40, y: 12))
        #expect(session.marks.count == 1)
        let target = session.marks[0].points[0]
        session.selectTool(.eraser)
        session.pointerDown(at: GlassPoint(x: target.x + 4, y: target.y))
        session.pointerUp(at: GlassPoint(x: target.x + 4, y: target.y))
        #expect(session.marks.isEmpty)
        #expect(session.marks.allSatisfy { $0.kind != .eraser })
        var buffer = GlassInkBuffer(width: 48, height: 24)
        buffer.render(session.presented(in: panel).map(\.mark), reducedMotion: true)
        #expect(buffer.paintedCount == 0)
        #expect(buffer.maxAlpha == 0)
    }

    @Test func emptyTextDropsOnPointerUpToolChangeAndUndo() {
        var session = GlassBoardSession()
        session.selectTool(.text)
        let origin = GlassPoint(x: 30, y: 30)
        session.pointerDown(at: origin)
        session.pointerUp(at: origin)
        #expect(session.phase == .editing)
        #expect(session.marks.count == 1)
        session.selectTool(.ink)
        #expect(session.marks.isEmpty)
        #expect(session.editingMarkID == nil)

        session.selectTool(.text)
        session.pointerDown(at: origin)
        session.pointerUp(at: origin)
        session.pointerDown(at: GlassPoint(x: 200, y: 200))
        #expect(session.marks.isEmpty)
        #expect(session.editingMarkID == nil)

        session.selectTool(.text)
        session.pointerDown(at: origin)
        session.pointerUp(at: origin)
        session.handleKey("a")
        session.undo()
        #expect(session.editingMarkID == nil)
        #expect(session.marks.isEmpty)
        session.redo()
        #expect(session.editingMarkID == nil)
        #expect(session.marks.first?.text == "a")
    }

    @Test func aSelectionDragReturnsInsideTheSlop() {
        var session = GlassBoardSession()
        session.selectTool(.rectangle)
        session.pointerDown(at: GlassPoint(x: 10, y: 10))
        session.pointerMove(to: GlassPoint(x: 50, y: 40))
        session.pointerUp(at: GlassPoint(x: 50, y: 40))
        let baseline = session.marks[0].points
        let edge = GlassPoint(x: 30, y: 10)
        session.selectTool(.select)
        session.pointerDown(at: edge)
        session.pointerMove(to: GlassPoint(x: 60, y: 10))
        #expect(session.marks[0].points != baseline)
        session.pointerUp(at: GlassPoint(x: 31, y: 10))
        #expect(session.marks[0].points == baseline)
    }

    @Test func emptyGlassStaysClickThroughUntilThePointerTravels() {
        var session = GlassBoardSession()
        session.selectTool(.ink)
        let empty = GlassPoint(x: 20, y: 20)
        #expect(session.chromePolicy(at: empty, chip: chip).ignoresMouseEvents)
        session.pointerDown(at: empty)
        #expect(session.phase == .latent)
        #expect(session.marks.isEmpty)
        #expect(session.chromePolicy(at: empty, chip: chip).ignoresMouseEvents)
        session.pointerMove(to: GlassPoint(x: 23, y: 20))
        #expect(session.phase == .latent)
        session.pointerUp(at: GlassPoint(x: 23, y: 20))
        #expect(session.phase == .armed)
        #expect(session.marks.isEmpty)
        session.pointerDown(at: empty)
        session.pointerMove(to: GlassPoint(x: 24, y: 20))
        #expect(session.phase == .drawing)
        #expect(!session.chromePolicy(at: empty, chip: chip).ignoresMouseEvents)
        #expect(session.armedToolID == GlassTool.ink.rawValue)
        session.hide()
        #expect(session.armedToolID == nil)
    }

    @Test func textLandsOnMouseUpAndEditingLeavesEmptyGlassClickThrough() {
        var session = GlassBoardSession()
        session.selectTool(.text)
        let origin = GlassPoint(x: 40, y: 40)
        session.pointerDown(at: origin)
        #expect(session.phase == .latent)
        #expect(session.marks.isEmpty)
        session.pointerUp(at: origin)
        #expect(session.phase == .editing)
        #expect(session.marks.count == 1)
        let away = GlassPoint(x: 400, y: 80)
        let policy = session.chromePolicy(at: away, chip: chip)
        #expect(policy.ignoresMouseEvents)
        #expect(policy.canBecomeKey)
        session.handleKey("n")
        session.handleKey("escape")
        #expect(session.editingMarkID == nil)
        #expect(session.marks.first?.text == "n")
    }

    @Test func theChipSitsInTheVisibleFrameAndStaysReachableWhileGlassIsHidden() {
        let visible = GlassRect(x: 0, y: 24, width: 1440, height: 820)
        let placed = GlassChipLayout.frame(panel: panel, visible: visible, contentWidth: 640, contentHeight: 44)
        #expect(visible.contains(placed))
        #expect(placed.maxY <= visible.maxY - 12)
        #expect(placed.minY >= visible.minY)
        var session = GlassBoardSession()
        session.selectTool(.arrow)
        let map = session.accessibilityMap(chip: placed)
        #expect(map.glassHidden)
        #expect(map.chip.contains { $0.label == "Done" })
        #expect(map.chip.allSatisfy { placed.contains($0.frame) })
        let onChip = session.chromePolicy(at: GlassPoint(x: placed.x + 8, y: placed.y + 8), chip: placed)
        #expect(!onChip.ignoresMouseEvents)
        #expect(onChip.canBecomeKey)
    }

    @Test func adoptClaimsIssuedIDsAndAPassivePillDoesNotCapture() {
        var session = GlassBoardSession()
        let kept = GlassInkMark(id: "g1", kind: .line, points: [GlassPoint(x: 10, y: 10), GlassPoint(x: 40, y: 10)])
        session.adopt([kept])
        session.selectTool(.ink)
        session.pointerDown(at: GlassPoint(x: 80, y: 80))
        session.pointerMove(to: GlassPoint(x: 100, y: 90))
        session.pointerUp(at: GlassPoint(x: 100, y: 90))
        #expect(session.marks.contains { $0.id == "g1" })
        #expect(session.marks.contains { $0.id == "g2" })
        let pill = GlassInkMark(id: "pill", kind: .text, role: .callout,
                                 points: [GlassPoint(x: 200, y: 200), GlassPoint(x: 260, y: 230)], text: "Later")
        #expect(!pill.hit(pill.center))
        session.place(pill)
        #expect(session.topHit(pill.center) == nil)
        #expect(session.chromePolicy(at: pill.center, chip: chip).ignoresMouseEvents)
        let frame = GlassCalloutPlacement.frame(anchor: pill.center, panel: panel)
        #expect(panel.contains(frame))
        #expect(!frame.contains(pill.center))
    }

    @Test func aFutureCueStaysOffTheGlassAndReducedMotionDrawsStraight() {
        var session = GlassBoardSession()
        let line = GlassInkMark(id: "soon", kind: .line, points: [GlassPoint(x: 12, y: 20), GlassPoint(x: 80, y: 20)])
        session.place(line)
        session.cues = [GlassCue(markID: "soon", atMs: 1000)]
        session.playheadMs = 0
        #expect(session.scheduledReveal(id: "soon") == 0)
        #expect(session.presented(in: panel).isEmpty)
        session.playheadMs = 1000
        #expect(session.presented(in: panel).count == 1)
        let start = GlassPoint(x: 8, y: 20)
        let end = GlassPoint(x: 80, y: 20)
        let straight = GlassSketch.control(from: start, to: end, reducedMotion: true)
        let bowed = GlassSketch.control(from: start, to: end, reducedMotion: false)
        #expect(straight.y == 20)
        #expect(bowed.y != 20)
        #expect(GlassSketch.control(from: start, to: end, reducedMotion: false) == bowed)
        var still = GlassInkBuffer(width: 96, height: 40)
        var moving = GlassInkBuffer(width: 96, height: 40)
        still.render([line], reducedMotion: true)
        moving.render([line], reducedMotion: false)
        #expect(!hasOffset(still, from: 20, by: 4))
        #expect(hasOffset(moving, from: 20, by: 4))
    }

    @Test func aUserStrokeStaysLockedAndAURLStickyIsRefused() throws {
        let panel = GlassRect(x: 0, y: 0, width: 200, height: 200)
        let stroke = GlassInkMark(id: "mine", kind: .ink, points: [GlassPoint(x: 10, y: 20), GlassPoint(x: 80, y: 40)], text: "")
        var scene = VoiceVisualScene(sessionId: "s1", turnId: "t1", generationId: "g1")
        try GlassSceneLink.commit(stroke, into: &scene, panel: panel)
        #expect(scene.objects["mine"]?.owner == .user)
        #expect(scene.objects["mine"]?.kind == .path)
        let patch = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: 0, type: .visualCue,
                                      payload: .cue(VoiceVisualCue(cueId: "c", atMs: 0, durationMs: 10,
                                                                    ops: [.patch(id: "mine", expectedRevision: 1, text: "theirs", stroke: nil, strokeWidthPt: nil, cornerRadiusPt: nil, opacity: nil)])))
        #expect(throws: VoiceVisualFailure.userEditKept) {
            try VoiceVisualSceneReducer.apply(patch, to: scene)
        }
        #expect(scene.objects["mine"]?.owner == .user)
        let sticky = GlassInkMark(id: "note", kind: .sticky, points: [GlassPoint(x: 4, y: 4), GlassPoint(x: 40, y: 40)], text: "https://example.test")
        #expect(throws: GlassBoardFailure.executableContent) {
            try GlassSceneLink.object(for: sticky, panel: panel)
        }
        let flat = GlassInkMark(id: "flat", kind: .triangle, points: [GlassPoint(x: 0, y: 0), GlassPoint(x: 10, y: 0), GlassPoint(x: 20, y: 0)])
        #expect(throws: GlassBoardFailure.collinear) {
            try GlassSceneLink.object(for: flat, panel: panel)
        }
        let zero = GlassInkMark(id: "zero", kind: .line, points: [GlassPoint(x: 5, y: 5), GlassPoint(x: 5, y: 5)])
        #expect(throws: GlassBoardFailure.emptyStroke) {
            try GlassSceneLink.object(for: zero, panel: panel)
        }
        var crowded: [GlassPoint] = []
        for index in 0..<65 {
            crowded.append(GlassPoint(x: Double(index), y: Double(index)))
        }
        #expect(throws: GlassBoardFailure.oversized) {
            try GlassSceneLink.object(for: GlassInkMark(id: "long", kind: .ink, points: crowded), panel: panel)
        }
        var forged = try #require(scene.objects["mine"])
        forged.id = "forged"
        forged.owner = .user
        let minted = VoiceVisualEvent(sessionId: "s1", turnId: "t1", generationId: "g1", sequence: 0, type: .visualCue,
                                       payload: .cue(VoiceVisualCue(cueId: "c", atMs: 0, durationMs: 10, ops: [.upsert(forged)])))
        #expect(throws: VoiceVisualFailure.outOfRange("owner")) {
            try VoiceVisualSceneReducer.apply(minted, to: scene)
        }
        #expect(scene.objects["forged"] == nil)
        #expect(scene.objects["mine"]?.owner == .user)
    }

    private func interiorClear(_ buffer: GlassInkBuffer, row: Int, from start: Int, to end: Int) -> Int {
        var best = 0
        var run = 0
        for x in start...end {
            if buffer.alpha(x: x, y: row) == 0 {
                run += 1
                best = max(best, run)
            } else {
                run = 0
            }
        }
        return best
    }

    private func hasOffset(_ buffer: GlassInkBuffer, from row: Int, by delta: Int) -> Bool {
        for y in 0..<buffer.height where abs(y - row) >= delta {
            for x in 0..<buffer.width where buffer.alpha(x: x, y: y) > 0 {
                return true
            }
        }
        return false
    }
}
