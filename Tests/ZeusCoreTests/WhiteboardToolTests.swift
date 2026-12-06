import Foundation
import Testing
@testable import ZeusCore

@Suite("Whiteboard tools")
struct WhiteboardToolTests {
    private let harness = InkToolBuffer()

    @Test func shortcutsSelectTheInventoryTools() {
        var session = WhiteboardToolSession()
        let keys = ["v", "2", "d", "4", "a", "6", "p", "t", "n", "0", "q"]
        let tools: [WhiteboardTool] = [.selection, .rect, .diamond, .ellipse, .arrow, .line, .ink, .text, .sticky, .eraser]
        for (key, tool) in zip(keys, tools) {
            let handled = session.handleKey(Character(key))
            #expect(handled)
            #expect(session.tool == tool)
        }
        #expect(session.staysArmed)
        let locked = session.handleKey("q")
        #expect(locked)
        #expect(!session.staysArmed)
        #expect(WhiteboardOverlaySurface.backdrop == .transparent)
        #expect(WhiteboardOverlaySurface.capturesPointerByDefault == false)
    }

    @Test func selectionDoesNotPaintAShape() {
        var session = WhiteboardToolSession(tool: .selection)
        session.reduceMotion = true
        session.begin(.init(x: 10, y: 10))
        session.move(.init(x: 80, y: 60))
        session.end(.init(x: 80, y: 60))
        #expect(session.marks.isEmpty)
        let frame = harness.render(session, width: 120, height: 80)
        #expect(frame.inkPixels == 0)
        #expect(frame.alpha(x: 0, y: 0) == 0)
        #expect(frame.paperFillsDropped == 0)
    }

    @Test func rectangleDiamondEllipseArrowLineInkTextStickyAndEraser() {
        let width = 180
        let height = 140
        let shapes: [(WhiteboardTool, InkToolPoint, InkToolPoint)] = [
            (.rect, .init(x: 24, y: 24), .init(x: 90, y: 70)),
            (.diamond, .init(x: 24, y: 24), .init(x: 90, y: 70)),
            (.ellipse, .init(x: 24, y: 24), .init(x: 90, y: 70)),
            (.arrow, .init(x: 20, y: 70), .init(x: 140, y: 70)),
            (.line, .init(x: 20, y: 40), .init(x: 140, y: 40)),
        ]
        for (tool, start, end) in shapes {
            var session = WhiteboardToolSession(tool: tool)
            session.reduceMotion = true
            draw(&session, from: start, to: end)
            #expect(session.marks.count == 1)
            #expect(session.marks[0].tool == tool)
            session.clearSelection()
            let frame = harness.render(session, width: width, height: height)
            #expect(frame.inkPixels > 0)
            #expect(frame.alpha(x: 1, y: 1) == 0)
            #expect(frame.alpha(x: width - 2, y: height - 2) == 0)
            #expect(frame.paperFillsDropped == 0)
            #expect(session.renderCommands().first == .clearBackdrop)
        }

        var ink = WhiteboardToolSession(tool: .ink)
        ink.reduceMotion = true
        ink.begin(.init(x: 20, y: 20))
        ink.move(.init(x: 40, y: 50))
        ink.move(.init(x: 70, y: 30))
        ink.end(.init(x: 110, y: 80))
        #expect(ink.marks.first?.tool == .ink)
        ink.clearSelection()
        let inkFrame = harness.render(ink, width: width, height: height)
        #expect(inkFrame.inkPixels > 0)
        #expect(inkFrame.alpha(x: 1, y: height - 2) == 0)

        var text = WhiteboardToolSession(tool: .text)
        text.reduceMotion = true
        text.begin(.init(x: 16, y: 16))
        let wroteH = text.handleKey("H")
        let wroteI = text.handleKey("i")
        text.end(.init(x: 16, y: 16))
        #expect(wroteH && wroteI)
        #expect(text.marks.first?.text == "Hi")
        text.clearSelection()
        let textFrame = harness.render(text, width: width, height: height)
        #expect(textFrame.inkPixels > 0)
        #expect(textFrame.alpha(x: width - 2, y: 1) == 0)

        var note = WhiteboardToolSession(tool: .sticky)
        note.reduceMotion = true
        draw(&note, from: .init(x: 30, y: 28), to: .init(x: 150, y: 110))
        note.commitText("Note")
        #expect(note.marks.first?.tool == .sticky)
        note.clearSelection()
        let noteFrame = harness.render(note, width: width, height: height)
        let wash = noteFrame.alpha(x: 140, y: 100)
        #expect(wash > 80 && wash < 220)
        #expect(noteFrame.alpha(x: 2, y: 2) == 0)
        #expect(noteFrame.paperFillsDropped == 0)
    }

    @Test func rectangleIsAStrokeAndDiamondMissesTheBoxCorner() {
        var box = WhiteboardToolSession(tool: .rect, style: InkToolStyle(weight: 3))
        box.reduceMotion = true
        draw(&box, from: .init(x: 20, y: 20), to: .init(x: 70, y: 60))
        box.clearSelection()
        let rect = harness.render(box, width: 100, height: 90)
        #expect(rect.alpha(x: 20, y: 20) > 0)
        #expect(rect.alpha(x: 45, y: 40) == 0)

        var diamond = WhiteboardToolSession(tool: .diamond, style: InkToolStyle(weight: 2))
        diamond.reduceMotion = true
        draw(&diamond, from: .init(x: 20, y: 20), to: .init(x: 70, y: 60))
        diamond.clearSelection()
        let gem = harness.render(diamond, width: 100, height: 90)
        #expect(gem.alpha(x: 20, y: 20) == 0)
        #expect(gem.alpha(x: 45, y: 20) > 0)

        var oval = WhiteboardToolSession(tool: .ellipse, style: InkToolStyle(weight: 2))
        oval.reduceMotion = true
        draw(&oval, from: .init(x: 20, y: 20), to: .init(x: 70, y: 60))
        oval.clearSelection()
        let ellipse = harness.render(oval, width: 100, height: 90)
        #expect(ellipse.alpha(x: 45, y: 40) == 0)
        #expect(ellipse.inkPixels > 0)
    }

    @Test func styleWeightColorAndDashReachTheInk() {
        var thin = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 1.5, color: .blue, dash: .solid))
        thin.reduceMotion = true
        draw(&thin, from: .init(x: 16, y: 40), to: .init(x: 140, y: 40))
        thin.clearSelection()
        let thinFrame = harness.render(thin, width: 160, height: 80)
        var heavy = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 8, color: .red, dash: .solid))
        heavy.reduceMotion = true
        draw(&heavy, from: .init(x: 16, y: 40), to: .init(x: 140, y: 40))
        heavy.clearSelection()
        let heavyFrame = harness.render(heavy, width: 160, height: 80)
        #expect(heavyFrame.inkPixels > thinFrame.inkPixels)
        let red = heavyFrame.channels(x: 40, y: 40)
        #expect(red.alpha > 0)
        #expect(red.red > red.green && red.red > red.blue)

        var dashed = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 2, color: .ink, dash: .dashed))
        dashed.reduceMotion = true
        draw(&dashed, from: .init(x: 20, y: 40), to: .init(x: 100, y: 40))
        dashed.clearSelection()
        let gaps = harness.render(dashed, width: 140, height: 80)
        #expect(gaps.alpha(x: 24, y: 40) > 0)
        #expect(gaps.alpha(x: 34, y: 40) == 0)
        #expect(dashed.marks[0].style.dash == .dashed)
        #expect(dashed.marks[0].style.weight == 2)
    }

    @Test func arrowHeadLeavesTheShaft() {
        var session = WhiteboardToolSession(tool: .arrow, style: InkToolStyle(weight: 2))
        session.reduceMotion = true
        draw(&session, from: .init(x: 20, y: 40), to: .init(x: 110, y: 40))
        session.clearSelection()
        let frame = harness.render(session, width: 140, height: 80)
        #expect(frame.alpha(x: 40, y: 40) > 0)
        #expect(frame.alpha(x: 98, y: 46) > 0 || frame.alpha(x: 98, y: 34) > 0)
        #expect(frame.alpha(x: 2, y: 2) == 0)
    }

    @Test func eraserRemovesInkWithoutPaintingPaper() {
        var session = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 3))
        session.reduceMotion = true
        draw(&session, from: .init(x: 20, y: 40), to: .init(x: 120, y: 40))
        session.selectTool(.eraser)
        session.begin(.init(x: 70, y: 40))
        session.end(.init(x: 70, y: 40))
        #expect(session.marks.isEmpty)
        let frame = harness.render(session, width: 150, height: 80)
        #expect(frame.inkPixels == 0)
        #expect(frame.alpha(x: 70, y: 40) == 0)
        #expect(frame.paperFillsDropped == 0)
    }

    @Test func aFullCanvasPaperFillIsDropped() {
        let wash = WhiteboardDrawCommand.fill(
            points: [
                .init(x: 0, y: 0), .init(x: 120, y: 0), .init(x: 120, y: 80), .init(x: 0, y: 80),
            ],
            color: .blue,
            alpha: 0.4
        )
        #expect(WhiteboardToolRender.isOpaquePaper(wash, width: 120, height: 80))
        let washed = harness.render([.clearBackdrop, wash], width: 120, height: 80)
        #expect(washed.paperFillsDropped == 1)
        #expect(washed.inkPixels == 0)
        let paper = WhiteboardDrawCommand.fill(
            points: [
                .init(x: 0, y: 0), .init(x: 120, y: 0), .init(x: 120, y: 80), .init(x: 0, y: 80),
            ],
            color: .red,
            alpha: 1
        )
        #expect(WhiteboardToolRender.isOpaquePaper(paper, width: 120, height: 80))
        let frame = harness.render([.clearBackdrop, paper], width: 120, height: 80)
        #expect(frame.paperFillsDropped == 1)
        #expect(frame.inkPixels == 0)
        #expect(frame.clearPixels == 120 * 80)
    }

    @Test func reducedMotionStrokesStayStraight() {
        let straight = InkToolSketch.bowed(.init(x: 10, y: 40), .init(x: 110, y: 40), seed: 3, reduceMotion: true)
        #expect(straight.allSatisfy { abs($0.y - 40) < 0.01 })
        let sketched = InkToolSketch.bowed(.init(x: 10, y: 40), .init(x: 110, y: 40), seed: 3, reduceMotion: false)
        #expect(sketched.contains { abs($0.y - 40) > 0.8 })
        #expect(sketched.first?.x == 10)
        #expect(sketched.last?.x == 110)
    }

    @Test func undoRestoresARemovedMark() {
        var session = WhiteboardToolSession(tool: .rect)
        session.reduceMotion = true
        draw(&session, from: .init(x: 10, y: 10), to: .init(x: 40, y: 30))
        #expect(session.marks.count == 1)
        session.undo()
        #expect(session.marks.isEmpty)
        session.redo()
        #expect(session.marks.count == 1)
        #expect(session.marks[0].tool == .rect)
    }

    @Test func changingStyleDoesNotRepaintAnOlderMark() {
        var session = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 2, color: .blue, dash: .solid))
        draw(&session, from: .init(x: 5, y: 5), to: .init(x: 40, y: 5))
        session.style = InkToolStyle(weight: 9, color: .red, dash: .dotted)
        #expect(session.marks[0].style.color == .blue)
        #expect(session.marks[0].style.dash == .solid)
        #expect(session.marks[0].style.weight == 2)
    }

    @Test func heavyDottedInkKeepsAGapOnAClearBoard() {
        var session = WhiteboardToolSession(tool: .line, style: InkToolStyle(weight: 8, color: .ink, dash: .dotted))
        session.reduceMotion = true
        draw(&session, from: .init(x: 16, y: 40), to: .init(x: 160, y: 40))
        session.clearSelection()
        let frame = harness.render(session, width: 180, height: 80)
        var sawInk = false
        var sawGap = false
        for x in 24..<150 {
            if frame.alpha(x: x, y: 40) > 0 {
                sawInk = true
            } else if sawInk {
                sawGap = true
            }
        }
        #expect(sawInk)
        #expect(sawGap)
        #expect(frame.alpha(x: 2, y: 2) == 0)
        #expect(frame.paperFillsDropped == 0)
    }

    @Test func diamondStrokeOutsideTheFillStillHits() {
        var session = WhiteboardToolSession(tool: .diamond)
        session.reduceMotion = true
        draw(&session, from: .init(x: 20, y: 20), to: .init(x: 80, y: 80))
        let mark = session.marks[0]
        let onEdge = InkToolPoint(x: 65, y: 35)
        let justOutside = InkToolPoint(x: 67.1, y: 32.9)
        let boxCorner = InkToolPoint(x: 20, y: 20)
        #expect(mark.hit(onEdge, slop: 6))
        #expect(mark.hit(justOutside, slop: 6))
        #expect(!mark.hit(boxCorner, slop: 6))
        session.selectTool(.eraser)
        session.begin(justOutside)
        session.end(justOutside)
        #expect(session.marks.isEmpty)
    }

    @Test func escapeDropsAnEmptyTextMark() {
        var session = WhiteboardToolSession(tool: .text)
        session.begin(.init(x: 12, y: 12))
        #expect(session.marks.count == 1)
        let cancelled = session.handleKey("\u{1b}")
        #expect(cancelled)
        #expect(session.marks.isEmpty)
        #expect(!session.canUndo)
        session.begin(.init(x: 20, y: 20))
        session.end(.init(x: 20, y: 20))
        #expect(session.marks.isEmpty)
        #expect(session.editingMarkID == nil)
        session.selectTool(.ink)
        let armedArrow = session.handleKey("A")
        #expect(armedArrow)
        #expect(session.tool == .arrow)
        #expect(session.marks.isEmpty)
    }

    @Test func releasingThePointerDropsEmptyTextAndRedoDoesNotRestoreIt() {
        var session = WhiteboardToolSession(tool: .text)
        session.begin(.init(x: 16, y: 16))
        let typed = session.handleKey("H")
        let deleted = session.handleKey("\u{7f}")
        #expect(typed && deleted)
        session.undo()
        session.redo()
        #expect(session.marks.isEmpty)
        #expect(session.editingMarkID == nil)
        session.end(.init(x: 16, y: 16))
        session.begin(.init(x: 30, y: 30))
        let kept = session.handleKey("H")
        #expect(kept)
        session.end(.init(x: 30, y: 30))
        #expect(session.marks.count == 1)
        #expect(session.marks[0].text == "H")
        #expect(session.editingMarkID == nil)
    }

    @Test func aSelectionDragReturnsWhenThePointerReturns() {
        var session = WhiteboardToolSession(tool: .rect)
        session.reduceMotion = true
        draw(&session, from: .init(x: 10, y: 10), to: .init(x: 40, y: 30))
        let origin = session.marks[0].start
        session.selectTool(.selection)
        session.begin(.init(x: 20, y: 20))
        session.move(.init(x: 32, y: 20))
        #expect(session.marks[0].start.x == origin.x + 12)
        session.end(.init(x: 21, y: 20))
        #expect(session.marks[0].start.x == origin.x)
        #expect(session.marks[0].start.y == origin.y)
    }

    @Test func aDiamondBoxCornerDoesNotSelectTheDiamond() {
        var session = WhiteboardToolSession(tool: .diamond)
        session.reduceMotion = true
        draw(&session, from: .init(x: 20, y: 20), to: .init(x: 80, y: 80))
        session.selectTool(.selection)
        session.begin(.init(x: 20, y: 20))
        session.end(.init(x: 20, y: 20))
        #expect(session.selection.isEmpty)
        var tiny = WhiteboardToolSession(tool: .diamond)
        tiny.reduceMotion = true
        draw(&tiny, from: .init(x: 10, y: 10), to: .init(x: 13, y: 13))
        #expect(!tiny.marks[0].hit(.init(x: 10, y: 10), slop: 6))
    }

    @Test func marqueeSelectsBothShapesAndADragMovesThem() {
        var session = WhiteboardToolSession(tool: .rect)
        session.reduceMotion = true
        draw(&session, from: .init(x: 10, y: 10), to: .init(x: 40, y: 30))
        session.selectTool(.ellipse)
        draw(&session, from: .init(x: 50, y: 12), to: .init(x: 90, y: 40))
        session.selectTool(.selection)
        session.begin(.init(x: 0, y: 0))
        session.move(.init(x: 100, y: 50))
        session.end(.init(x: 100, y: 50))
        #expect(session.selection.count == 2)
        let before = session.marks.map(\.start)
        session.begin(.init(x: 20, y: 20))
        session.move(.init(x: 30, y: 28))
        session.end(.init(x: 30, y: 28))
        #expect(session.marks[0].start.x == before[0].x + 10)
        #expect(session.marks[1].start.x == before[1].x + 10)
        session.undo()
        #expect(session.marks[0].start.x == before[0].x)
    }

    private func draw(_ session: inout WhiteboardToolSession, from start: InkToolPoint, to end: InkToolPoint) {
        session.begin(start)
        session.move(end)
        session.end(end)
    }
}
