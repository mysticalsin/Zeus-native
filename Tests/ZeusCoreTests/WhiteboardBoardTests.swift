import Foundation
import Testing
@testable import ZeusCore

struct WhiteboardBoardTests {
    @Test func aClickThatDoesNotMoveLeavesTheGlassClear() {
        var session = WhiteboardSession()
        session.tool = .rectangle
        session.pointerDown(BoardPoint(x: 40, y: 40))
        session.pointerMove(BoardPoint(x: 42, y: 41))
        session.pointerUp(BoardPoint(x: 42, y: 41))
        #expect(session.marks.isEmpty)
        #expect(session.draft == nil)

        var buffer = WhiteboardBuffer(width: 48, height: 48)
        buffer.paint(session.marks, reduceMotion: true)
        #expect(buffer.peakAlpha == 0)
        #expect(buffer.cornersClear)
        #expect(buffer.paintSheet(opacity: 0.4) == false)
        #expect(buffer.peakAlpha == 0)
        #expect(WhiteboardBackdrop.fillOpacity == 0)
        #expect(WhiteboardBackdrop.admitsSheet(opacity: 0))
        #expect(!WhiteboardBackdrop.admitsSheet(opacity: 0.4))
    }

    @Test func aDragDrawsAnOutlineAndMissesTheDiamondCorner() {
        var session = WhiteboardSession()
        session.tool = .rectangle
        session.pointerDown(BoardPoint(x: 30, y: 30))
        session.pointerMove(BoardPoint(x: 130, y: 110))
        session.pointerUp(BoardPoint(x: 130, y: 110))
        #expect(session.marks.count == 1)

        let box = WhiteboardMark(
            body: .shape(.rectangle, BoardRect(x: 30, y: 30, width: 100, height: 80)),
            ink: WhiteboardInk(hex: 0x8B5CF6, weight: 3)
        )
        let diamond = WhiteboardMark(
            body: .shape(.diamond, BoardRect(x: 20, y: 20, width: 80, height: 60)),
            ink: WhiteboardInk(hex: 0x8B5CF6, weight: 3)
        )
        var buffer = WhiteboardBuffer(width: 180, height: 160)
        buffer.paint([box, diamond], reduceMotion: true)
        #expect(buffer.alpha(80, 70) == 0)
        #expect(buffer.alpha(80, 30) > 0)
        #expect(buffer.alpha(20, 20) == 0)
        #expect(buffer.alpha(60, 20) > 0)
        #expect(buffer.cornersClear)
        #expect(!WhiteboardGeometry.hits(BoardPoint(x: 80, y: 70), box))
        #expect(WhiteboardGeometry.hits(BoardPoint(x: 80, y: 30), box))
        #expect(!WhiteboardGeometry.hits(BoardPoint(x: 20, y: 20), diamond))
        #expect(WhiteboardGeometry.hits(BoardPoint(x: 60, y: 20), diamond))

        session.tool = .select
        session.pointerDown(BoardPoint(x: 80, y: 30))
        session.pointerMove(BoardPoint(x: 100, y: 30))
        session.pointerUp(BoardPoint(x: 100, y: 30))
        guard case .shape(.rectangle, let moved) = session.marks[0].body else {
            Issue.record("The dragged box was not a rectangle")
            return
        }
        #expect(abs(moved.x - 50) < 0.001)
        #expect(abs(moved.y - 30) < 0.001)
    }

    @Test func anArrowHeadSitsOffTheShaft() {
        let from = BoardPoint(x: 16, y: 40)
        let to = BoardPoint(x: 140, y: 40)
        let parts = WhiteboardGeometry.arrow(from: from, to: to, weight: 3)
        #expect(parts.headLength >= 14)
        #expect(abs((parts.tip.x - parts.shaftEnd.x) - parts.headLength) < 0.001)
        #expect(abs(parts.left.y - parts.shaftEnd.y) > parts.headLength * 0.3)
        #expect(WhiteboardGeometry.segment(parts.left, parts.shaftStart, parts.shaftEnd).distance > 4)

        let mark = WhiteboardMark(body: .arrow(from, to), ink: WhiteboardInk(hex: 0x8B5CF6, weight: 3))
        var buffer = WhiteboardBuffer(width: 180, height: 80)
        buffer.paint(mark, reduceMotion: true)
        #expect(inkNear(buffer, Int(parts.tip.x), Int(parts.tip.y)))
        #expect(inkNear(buffer, Int(parts.left.x), Int(parts.left.y)))
        #expect(buffer.alpha(70, 28) == 0)
        #expect(buffer.cornersClear)
    }

    @Test func freehandInkAndAStickyStayTranslucent() {
        var session = WhiteboardSession()
        session.tool = .freehand
        session.pointerDown(BoardPoint(x: 18, y: 18))
        session.pointerMove(BoardPoint(x: 48, y: 36))
        session.pointerMove(BoardPoint(x: 70, y: 64))
        session.pointerUp(BoardPoint(x: 90, y: 40))
        #expect(session.marks.count == 1)
        guard case .ink(let points) = session.marks[0].body else {
            Issue.record("Pen did not keep the stroke")
            return
        }
        #expect(points.count >= 2)

        session.placeSticky(at: BoardPoint(x: 120, y: 90))
        #expect(session.marks.count == 2)
        guard case .sticky(let card, let text) = session.marks[1].body else {
            Issue.record("The note was not a card")
            return
        }
        #expect(text.isEmpty)
        session.setStickyText(String(repeating: "n", count: 2500), id: session.marks[1].id)
        guard case .sticky(_, let clipped) = session.marks[1].body else {
            Issue.record("The note lost its text")
            return
        }
        #expect(clipped.count == WhiteboardSession.textLimit)

        var buffer = WhiteboardBuffer(width: 240, height: 180)
        buffer.paint(session.marks, reduceMotion: true)
        #expect(buffer.alpha(Int(card.midX), Int(card.midY)) == WhiteboardBackdrop.stickyWash)
        #expect(WhiteboardBackdrop.stickyWash < 255)
        #expect(buffer.cornersClear)
        #expect(buffer.peakAlpha > 0)

        session.selectedID = session.marks[0].id
        session.deleteSelected()
        session.selectedID = session.marks[0].id
        session.deleteSelected()
        #expect(session.marks.isEmpty)
        var cleared = WhiteboardBuffer(width: 240, height: 180)
        cleared.paint(session.marks, reduceMotion: true)
        #expect(cleared.peakAlpha == 0)
    }

    @Test func aDashedGapGrowsWithTheStrokeAndASheetIsRefused() {
        let light = line(weight: 2, pattern: .dotted)
        let heavy = line(weight: 12, pattern: .dotted)
        var lightBuffer = WhiteboardBuffer(width: 260, height: 80)
        var heavyBuffer = WhiteboardBuffer(width: 260, height: 80)
        lightBuffer.paint(light, reduceMotion: true)
        heavyBuffer.paint(heavy, reduceMotion: true)
        let lightGap = internalClearRun(lightBuffer, y: 30, from: 10, to: 230)
        let heavyGap = internalClearRun(heavyBuffer, y: 30, from: 10, to: 230)
        #expect(lightGap >= 3)
        #expect(heavyGap > lightGap + 8)

        let dashed = line(weight: 4, pattern: .dashed)
        var dashedBuffer = WhiteboardBuffer(width: 260, height: 80)
        dashedBuffer.paint(dashed, reduceMotion: true)
        #expect(internalClearRun(dashedBuffer, y: 30, from: 10, to: 230) >= 4)
        #expect(dashedBuffer.cornersClear)

        var sheet = WhiteboardBuffer(width: 32, height: 32)
        #expect(sheet.paintSheet(opacity: 1) == false)
        #expect(sheet.peakAlpha == 0)
        #expect(sheet.cornersClear)
    }

    @Test func emptyGlassStaysClickThroughUntilTheStrokeTravels() {
        #expect(!WhiteboardGlassPolicy.capturesOnMouseDown(.glass))
        #expect(WhiteboardGlassPolicy.capturesOnMouseDown(.chip))
        #expect(WhiteboardGlassPolicy.capturesOnMouseDown(.mark(UUID())))
        #expect(WhiteboardGlassPolicy.ignoresMouseEvents(target: .glass, strokeTraveling: false))
        #expect(!WhiteboardGlassPolicy.ignoresMouseEvents(target: .glass, strokeTraveling: true))
        #expect(!WhiteboardGlassPolicy.ignoresMouseEvents(target: .chip, strokeTraveling: false))
        #expect(!WhiteboardGlassPolicy.strokeHasStarted(distance: 3.9))
        #expect(WhiteboardGlassPolicy.strokeHasStarted(distance: 4))

        let chip = WhiteboardChrome.chip
        #expect(WhiteboardGeometry.target(at: BoardPoint(x: 24, y: 24), chip: chip, marks: [], draft: nil) == .chip)
        #expect(WhiteboardGeometry.target(at: BoardPoint(x: 420, y: 300), chip: chip, marks: [], draft: nil) == .glass)

        var session = WhiteboardSession()
        session.tool = .arrow
        session.pointerDown(BoardPoint(x: 12, y: 12))
        session.pointerUp(BoardPoint(x: 14, y: 13))
        #expect(session.marks.isEmpty)
        session.pointerDown(BoardPoint(x: 12, y: 80))
        session.pointerUp(BoardPoint(x: 90, y: 80))
        #expect(session.marks.count == 1)
    }

    @Test func reduceMotionDrawsAStraightStroke() {
        let start = BoardPoint(x: 10, y: 50)
        let end = BoardPoint(x: 190, y: 50)
        let bowed = WhiteboardGeometry.bowed(from: start, to: end, reduceMotion: false)
        let straight = WhiteboardGeometry.bowed(from: start, to: end, reduceMotion: true)
        #expect(straight.count == 2)
        #expect(bowed.count > 2)
        let mid = bowed[bowed.count / 2]
        #expect(abs(mid.y - 50) > 4)

        let mark = WhiteboardMark(
            body: .shape(.rectangle, BoardRect(x: 10, y: 50, width: 180, height: 30)),
            ink: WhiteboardInk(hex: 0x8B5CF6, weight: 2)
        )
        var curved = WhiteboardBuffer(width: 220, height: 120)
        var flat = WhiteboardBuffer(width: 220, height: 120)
        curved.paint(mark, reduceMotion: false)
        flat.paint(mark, reduceMotion: true)
        let x = Int(mid.x.rounded())
        let y = Int(mid.y.rounded())
        #expect(inkNear(curved, x, y))
        #expect(flat.alpha(x, y) == 0)
        #expect(flat.alpha(100, 50) > 0)
    }
}

private func line(weight: Double, pattern: WhiteboardInk.Pattern) -> WhiteboardMark {
    WhiteboardMark(
        body: .ink([BoardPoint(x: 8, y: 30), BoardPoint(x: 236, y: 30)]),
        ink: WhiteboardInk(hex: 0x8B5CF6, weight: weight, pattern: pattern)
    )
}

private func inkNear(_ buffer: WhiteboardBuffer, _ x: Int, _ y: Int) -> Bool {
    for dy in -1...1 {
        for dx in -1...1 where buffer.alpha(x + dx, y + dy) > 0 {
            return true
        }
    }
    return false
}

private func internalClearRun(_ buffer: WhiteboardBuffer, y: Int, from start: Int, to end: Int) -> Int {
    var ink: [Int] = []
    var x = start
    while x <= end {
        if buffer.alpha(x, y) > 0 { ink.append(x) }
        x += 1
    }
    guard let first = ink.first, let last = ink.last, last > first else { return 0 }
    var best = 0
    var run = 0
    x = first
    while x <= last {
        if buffer.alpha(x, y) == 0 {
            run += 1
            if run > best { best = run }
        } else {
            run = 0
        }
        x += 1
    }
    return best
}
