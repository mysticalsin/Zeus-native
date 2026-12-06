import Foundation
import Testing
@testable import ZeusCore

@Suite("Clear glass board")
struct GlassBoardTests {
    private let screen = GlassRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func emptyGlassIsClickThrough() {
        var editor = GlassBoardEditor()
        #expect(editor.marks.isEmpty)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 40, y: 40), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 720, y: 500), screens: [screen]))
        #expect(editor.pointerDown(at: GlassPoint(x: 40, y: 40), screens: [screen]) == .clickThrough)
    }

    @Test func theBoardFillStaysClear() {
        #expect(GlassBoardEditor.backgroundOpacity(reduceTransparency: false) == 0)
        #expect(GlassBoardEditor.backgroundOpacity(reduceTransparency: true) == 0)
        #expect(GlassBoardEditor.cardFillOpacity(reduceTransparency: true) > GlassBoardEditor.cardFillOpacity(reduceTransparency: false))
        #expect(GlassBoardEditor.shapeFillOpacity(reduceTransparency: true) > GlassBoardEditor.shapeFillOpacity(reduceTransparency: false))
    }

    @Test func theToolStripSitsInsideTheScreenAndTheGlassAroundItIsClickThrough() {
        let editor = GlassBoardEditor()
        let bar = editor.toolbarFrame(on: screen)
        #expect(screen.contains(GlassPoint(x: bar.x, y: bar.y)))
        #expect(screen.contains(GlassPoint(x: bar.maxX, y: bar.maxY)))
        let beside = GlassPoint(x: bar.x - 12, y: bar.center.y)
        #expect(editor.ignoresMouseEvents(at: beside, screens: [screen]))
        let roles = editor.buttons(on: screen).map(\.role)
        #expect(roles == [
            .tool(.rectangle), .tool(.ellipse), .tool(.arrow), .tool(.ink), .tool(.text), .tool(.sticky), .close,
        ])
        for button in editor.buttons(on: screen) {
            #expect(bar.contains(button.rect.center))
            #expect(!editor.ignoresMouseEvents(at: button.rect.center, screens: [screen]))
        }
    }

    @Test func theToolStripTakesThePointerAndASecondPressDisarms() {
        var editor = GlassBoardEditor()
        press(.rectangle, on: &editor)
        #expect(editor.tool == .rectangle)
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 80, y: 80), screens: [screen]))
        press(.rectangle, on: &editor)
        #expect(editor.tool == nil)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 80, y: 80), screens: [screen]))
        #expect(editor.marks.isEmpty)
    }

    @Test func shapesArrowsInkTextAndStickiesTakeThePointer() {
        var editor = GlassBoardEditor()
        draw(.rectangle, from: GlassPoint(x: 200, y: 200), to: GlassPoint(x: 360, y: 320), on: &editor)
        draw(.ellipse, from: GlassPoint(x: 400, y: 200), to: GlassPoint(x: 560, y: 360), on: &editor)
        draw(.arrow, from: GlassPoint(x: 600, y: 240), to: GlassPoint(x: 760, y: 240), on: &editor)
        draw(.ink, from: GlassPoint(x: 800, y: 240), to: GlassPoint(x: 960, y: 280), on: &editor)
        place(.text, at: GlassPoint(x: 200, y: 500), on: &editor)
        place(.sticky, at: GlassPoint(x: 500, y: 500), on: &editor)

        #expect(editor.marks.map(\.kind) == [.rectangle, .ellipse, .arrow, .ink, .text, .sticky])
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 280, y: 260), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 480, y: 280), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 680, y: 240), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 880, y: 260), screens: [screen]))
        #expect(editor.hitMark(at: GlassPoint(x: 210, y: 510))?.kind == .text)
        #expect(editor.hitMark(at: GlassPoint(x: 520, y: 520))?.kind == .sticky)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 40, y: 40), screens: [screen]))
        #expect(editor.tool == nil)
    }

    @Test func anArrowAndInkLeaveTheirEmptyCornersClickThrough() {
        var editor = GlassBoardEditor()
        draw(.arrow, from: GlassPoint(x: 0, y: 0), to: GlassPoint(x: 100, y: 100), on: &editor)
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 50, y: 50), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 50, y: 58), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 0, y: 100), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 50, y: 70), screens: [screen]))

        draw(.ink, from: GlassPoint(x: 300, y: 300), to: GlassPoint(x: 460, y: 300), on: &editor)
        press(.ink, on: &editor)
        #expect(editor.pointerDown(at: GlassPoint(x: 300, y: 460), screens: [screen]) == .handled)
        editor.pointerDrag(to: GlassPoint(x: 460, y: 460))
        editor.pointerDrag(to: GlassPoint(x: 460, y: 300))
        editor.pointerUp(at: GlassPoint(x: 460, y: 300))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 300, y: 300), screens: [screen]) == false)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 300, y: 460), screens: [screen]) == false)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 300, y: 380), screens: [screen]))
    }

    @Test func anOvalCornerStaysClickThrough() {
        var editor = GlassBoardEditor()
        draw(.ellipse, from: GlassPoint(x: 100, y: 100), to: GlassPoint(x: 300, y: 300), on: &editor)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 100, y: 100), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 300, y: 300), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 200, y: 200), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 200, y: 100), screens: [screen]))
    }

    @Test func theFrontMarkWins() {
        var editor = GlassBoardEditor()
        draw(.rectangle, from: GlassPoint(x: 100, y: 100), to: GlassPoint(x: 400, y: 400), on: &editor)
        place(.sticky, at: GlassPoint(x: 120, y: 120), on: &editor)
        #expect(editor.hitMark(at: GlassPoint(x: 180, y: 180))?.kind == .sticky)
        #expect(editor.hitMark(at: GlassPoint(x: 360, y: 360))?.kind == .rectangle)
    }

    @Test func anArmedToolHoldsTheScreenUntilTheStrokeEnds() {
        var editor = GlassBoardEditor()
        press(.ink, on: &editor)
        #expect(!editor.ignoresMouseEvents(at: GlassPoint(x: 100, y: 100), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: -20, y: -20), screens: [screen]))
        #expect(editor.pointerDown(at: GlassPoint(x: 100, y: 100), screens: [screen]) == .handled)
        editor.pointerUp(at: GlassPoint(x: 100, y: 100))
        #expect(editor.tool == nil)
        #expect(editor.marks.isEmpty)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 100, y: 100), screens: [screen]))
    }

    @Test func draggingAStickyMovesItsHitAndLeavesTheOldSpotClickThrough() {
        var editor = GlassBoardEditor()
        place(.sticky, at: GlassPoint(x: 200, y: 200), on: &editor)
        let grabbed = GlassPoint(x: 220, y: 220)
        #expect(editor.pointerDown(at: grabbed, screens: [screen]) == .handled)
        editor.pointerDrag(to: GlassPoint(x: 520, y: 260))
        editor.pointerUp(at: GlassPoint(x: 520, y: 260))
        #expect(editor.ignoresMouseEvents(at: grabbed, screens: [screen]))
        #expect(editor.hitMark(at: GlassPoint(x: 520, y: 260))?.kind == .sticky)
    }

    @Test func aStickyPlacedAtTheCornerStaysOnTheScreen() {
        var editor = GlassBoardEditor()
        place(.sticky, at: GlassPoint(x: 1400, y: 860), on: &editor)
        let box = editor.marks[0].bounds
        #expect(box.maxX <= screen.maxX)
        #expect(box.maxY <= screen.maxY)
        #expect(box.x >= screen.x)
        #expect(box.y >= screen.y)
        #expect(editor.hitMark(at: box.center)?.kind == .sticky)
    }

    @Test func aNonFinitePointNeverCaptures() {
        var editor = GlassBoardEditor()
        draw(.rectangle, from: GlassPoint(x: 100, y: 100), to: GlassPoint(x: 240, y: 200), on: &editor)
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: .infinity, y: 0), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: .nan, y: .nan), screens: [screen]))
        #expect(editor.pointerDown(at: GlassPoint(x: .nan, y: 10), screens: [screen]) == .clickThrough)
        #expect(editor.marks.count == 1)
    }

    @Test func theArrowHeadSitsOnTheTip() {
        let head = GlassBoardEditor.arrowHead(from: GlassPoint(x: 0, y: 0), to: GlassPoint(x: 100, y: 0))
        #expect(head.count == 3)
        #expect(head[0] == GlassPoint(x: 100, y: 0))
        #expect(head[1].y != 0)
        #expect(head[2].y == -head[1].y)
        let still = GlassBoardEditor.arrowHead(from: GlassPoint(x: 4, y: 4), to: GlassPoint(x: 4, y: 4))
        #expect(still == [GlassPoint(x: 4, y: 4)])
    }

    @Test func marksRoundTripAndStopAtTheCap() throws {
        var editor = GlassBoardEditor()
        for index in 0..<GlassBoardEditor.maxMarks {
            place(.text, at: GlassPoint(x: 40, y: 40 + Double(index)), on: &editor)
        }
        #expect(editor.marks.count == GlassBoardEditor.maxMarks)
        press(.text, on: &editor)
        #expect(editor.pointerDown(at: GlassPoint(x: 40, y: 700), screens: [screen]) == .handled)
        #expect(editor.marks.count == GlassBoardEditor.maxMarks)
        #expect(editor.tool == nil)
        let long = String(repeating: "a", count: 200)
        editor.setText(long, of: editor.marks[0].id)
        #expect(editor.marks[0].text.count == GlassBoardEditor.maxTextCharacters)
        let data = try JSONEncoder().encode(editor.marks)
        let decoded = try JSONDecoder().decode([GlassMark].self, from: data)
        #expect(decoded == editor.marks)
    }

    @Test func closeAsksToLeaveAndAddsNothing() {
        var editor = GlassBoardEditor()
        press(.arrow, on: &editor)
        let close = editor.buttons(on: screen).first { $0.role == .close }
        let point = close?.rect.center ?? GlassPoint(x: 0, y: 0)
        #expect(editor.pointerDown(at: point, screens: [screen]) == .close)
        editor.pointerUp(at: point)
        #expect(editor.tool == nil)
        #expect(editor.marks.isEmpty)
    }

    @Test func zeusBoardLinkAsksToShowTheBoard() throws {
        #expect(GlassBoardLink.requestsShow(try #require(URL(string: "zeus://board"))))
        #expect(GlassBoardLink.requestsShow(try #require(URL(string: "zeus://board/show"))))
        #expect(!GlassBoardLink.requestsShow(try #require(URL(string: "zeus://sticky/new"))))
        #expect(!GlassBoardLink.requestsShow(try #require(URL(string: "zeus://settings"))))
        #expect(!GlassBoardLink.requestsShow(try #require(URL(string: "https://example.com/board"))))
    }

    @Test func eachScreenKeepsItsOwnToolStrip() {
        let left = GlassRect(x: -1920, y: 0, width: 1920, height: 1080)
        let editor = GlassBoardEditor()
        let leftBar = editor.toolbarFrame(on: left)
        let rightBar = editor.toolbarFrame(on: screen)
        #expect(left.contains(leftBar.center))
        #expect(screen.contains(rightBar.center))
        #expect(!editor.ignoresMouseEvents(at: leftBar.center, screens: [left, screen]))
        #expect(!editor.ignoresMouseEvents(at: rightBar.center, screens: [left, screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: -100, y: 400), screens: [left, screen]))
        #expect(editor.ignoresMouseEvents(at: GlassPoint(x: 100, y: 400), screens: [left, screen]))
    }

    private func button(_ tool: GlassTool, on editor: GlassBoardEditor) -> GlassPoint {
        editor.buttons(on: screen).first { $0.role == .tool(tool) }?.rect.center ?? GlassPoint(x: 0, y: 0)
    }

    private func press(_ tool: GlassTool, on editor: inout GlassBoardEditor) {
        let point = button(tool, on: editor)
        _ = editor.pointerDown(at: point, screens: [screen])
        editor.pointerUp(at: point)
    }

    private func draw(_ tool: GlassTool, from start: GlassPoint, to end: GlassPoint, on editor: inout GlassBoardEditor) {
        press(tool, on: &editor)
        _ = editor.pointerDown(at: start, screens: [screen])
        editor.pointerDrag(to: end)
        editor.pointerUp(at: end)
    }

    private func place(_ tool: GlassTool, at point: GlassPoint, on editor: inout GlassBoardEditor) {
        press(tool, on: &editor)
        _ = editor.pointerDown(at: point, screens: [screen])
        editor.pointerUp(at: point)
    }
}
