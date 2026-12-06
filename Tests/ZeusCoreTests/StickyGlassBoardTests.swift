import Foundation
import Testing
@testable import ZeusCore

@Suite("Sticky ink on clear glass")
struct StickyGlassBoardTests {
    private let screen = StickyGlassRect(x: 0, y: 0, width: 1440, height: 900)

    @Test func stickyInkStaysReadableOnClearGlass() {
        #expect(abs(StickyGlassInk.contrast(StickyGlassInk.black, against: StickyGlassInk.white) - 21) < 0.05)
        #expect(StickyGlassInk.boardOpacity(reduceTransparency: false) == 0)
        #expect(StickyGlassInk.boardOpacity(reduceTransparency: true) == 0)
        #expect(StickyGlassInk.shapeFillOpacity(reduceTransparency: false) == 0)
        #expect(StickyGlassInk.shapeFillOpacity(reduceTransparency: true) == 0)
        #expect(StickyGlassInk.wash(reduceTransparency: false).alpha == 140.0 / 255.0)
        #expect(StickyGlassInk.wash(reduceTransparency: true).alpha == StickyGlassInk.solidWashAlpha)
        #expect(StickyGlassInk.halo(reduceTransparency: false)?.alpha == StickyGlassInk.haloColor.alpha)
        #expect(StickyGlassInk.halo(reduceTransparency: true) == nil)
        for reduced in [false, true] {
            for underlay in [StickyGlassInk.white, StickyGlassInk.black] {
                let ratio = StickyGlassInk.inkContrast(reduceTransparency: reduced, underlay: underlay)
                #expect(ratio >= StickyGlassInk.minimumContrast)
            }
        }
    }

    @Test func shapesArrowsInkAndStickiesSitOnClearGlass() {
        var editor = StickyGlassEditor()
        draw(.rectangle, from: StickyGlassPoint(x: 200, y: 200), to: StickyGlassPoint(x: 360, y: 320), on: &editor)
        draw(.oval, from: StickyGlassPoint(x: 400, y: 200), to: StickyGlassPoint(x: 560, y: 360), on: &editor)
        draw(.arrow, from: StickyGlassPoint(x: 600, y: 240), to: StickyGlassPoint(x: 760, y: 240), on: &editor)
        draw(.ink, from: StickyGlassPoint(x: 800, y: 240), to: StickyGlassPoint(x: 960, y: 280), on: &editor)
        placeSticky(at: StickyGlassPoint(x: 500, y: 500), on: &editor)

        #expect(editor.marks.map(\.kind) == [.rectangle, .oval, .arrow, .ink, .sticky])
        #expect(editor.hitMark(at: StickyGlassPoint(x: 280, y: 260))?.kind == .rectangle)
        #expect(editor.hitMark(at: StickyGlassPoint(x: 480, y: 280))?.kind == .oval)
        #expect(editor.hitMark(at: StickyGlassPoint(x: 680, y: 240))?.kind == .arrow)
        #expect(editor.hitMark(at: StickyGlassPoint(x: 880, y: 260))?.kind == .ink)
        #expect(editor.hitMark(at: StickyGlassPoint(x: 520, y: 520))?.kind == .sticky)
        #expect(editor.tool == nil)
        #expect(StickyGlassInk.boardOpacity(reduceTransparency: false) == 0)
    }

    @Test func emptyGlassAndEmptyStrokeCornersStayClickThrough() {
        var editor = StickyGlassEditor()
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 40, y: 40), screens: [screen]))
        #expect(editor.pointerDown(at: StickyGlassPoint(x: 40, y: 40), screens: [screen]) == .clickThrough)

        draw(.arrow, from: StickyGlassPoint(x: 0, y: 0), to: StickyGlassPoint(x: 100, y: 100), on: &editor)
        #expect(!editor.ignoresMouseEvents(at: StickyGlassPoint(x: 50, y: 50), screens: [screen]))
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 0, y: 100), screens: [screen]))

        draw(.oval, from: StickyGlassPoint(x: 400, y: 400), to: StickyGlassPoint(x: 600, y: 600), on: &editor)
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 400, y: 400), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: StickyGlassPoint(x: 500, y: 500), screens: [screen]))

        press(.ink, on: &editor)
        #expect(editor.pointerDown(at: StickyGlassPoint(x: 300, y: 460), screens: [screen]) == .handled)
        editor.pointerDrag(to: StickyGlassPoint(x: 460, y: 460))
        editor.pointerDrag(to: StickyGlassPoint(x: 460, y: 300))
        editor.pointerUp(at: StickyGlassPoint(x: 460, y: 300), screens: [screen])
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 300, y: 380), screens: [screen]))
        #expect(!editor.ignoresMouseEvents(at: StickyGlassPoint(x: 300, y: 460), screens: [screen]))
    }

    @Test func aFullCanvasSheetIsRefusedAndClearingLeavesTheBufferClear() {
        var editor = StickyGlassEditor()
        draw(.rectangle, from: StickyGlassPoint(x: 0, y: 0), to: StickyGlassPoint(x: 1440, y: 900), on: &editor)
        #expect(editor.marks.isEmpty)
        #expect(editor.bufferIsClear)
        draw(.rectangle, from: StickyGlassPoint(x: 40, y: 40), to: StickyGlassPoint(x: 200, y: 180), on: &editor)
        placeSticky(at: StickyGlassPoint(x: 400, y: 400), on: &editor)
        #expect(editor.marks.count == 2)
        editor.clear()
        #expect(editor.marks.isEmpty)
        #expect(editor.bufferIsClear)
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 80, y: 80), screens: [screen]))
    }

    @Test func aClickThatDoesNotTravelDoesNotStartInk() {
        var editor = StickyGlassEditor()
        press(.ink, on: &editor)
        #expect(editor.pointerDown(at: StickyGlassPoint(x: 100, y: 100), screens: [screen]) == .handled)
        editor.pointerUp(at: StickyGlassPoint(x: 100, y: 100), screens: [screen])
        #expect(editor.marks.isEmpty)
        #expect(editor.tool == nil)
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: 100, y: 100), screens: [screen]))
    }

    @Test func reduceMotionKeepsTheRecordedInkSamples() {
        let points = [
            StickyGlassPoint(x: 0, y: 0),
            StickyGlassPoint(x: 10, y: 0),
            StickyGlassPoint(x: 10, y: 12),
        ]
        let still = StickyGlassInk.strokeSamples(points, reduceMotion: true)
        let moving = StickyGlassInk.strokeSamples(points, reduceMotion: false)
        #expect(still == points)
        #expect(moving.count == 5)
        #expect(moving.first == points.first)
        #expect(moving.last == points.last)
        #expect(moving[1] == StickyGlassPoint(x: 5, y: 0))
    }

    @Test func aStickyKeepsItsWordsOffTheSpokenLabel() {
        var editor = StickyGlassEditor()
        placeSticky(at: StickyGlassPoint(x: 200, y: 200), on: &editor)
        editor.setText("secret groceries", of: editor.marks[0].id)
        let label = editor.accessibilityLabel(on: screen)
        #expect(editor.marks[0].text == "secret groceries")
        #expect(!label.contains("secret"))
        #expect(!label.contains("groceries"))
        #expect(label.contains("Sticky"))
        let long = String(repeating: "a", count: 400)
        editor.setText(long, of: editor.marks[0].id)
        #expect(editor.marks[0].text.count == StickyGlassEditor.maxStickyCharacters)
    }

    @Test func theToolStripSitsInsideTheScreen() {
        let editor = StickyGlassEditor()
        let bar = editor.toolbarFrame(on: screen)
        #expect(screen.contains(bar.center))
        let roles = editor.buttons(on: screen).map(\.role)
        #expect(roles == [
            .tool(.rectangle), .tool(.oval), .tool(.arrow), .tool(.ink), .tool(.sticky), .close,
        ])
        #expect(editor.ignoresMouseEvents(at: StickyGlassPoint(x: bar.x - 12, y: bar.center.y), screens: [screen]))
        for button in editor.buttons(on: screen) {
            #expect(!editor.ignoresMouseEvents(at: button.rect.center, screens: [screen]))
        }
    }

    @Test func draggingAStickyMovesItsHit() {
        var editor = StickyGlassEditor()
        placeSticky(at: StickyGlassPoint(x: 200, y: 200), on: &editor)
        let grabbed = StickyGlassPoint(x: 220, y: 220)
        #expect(editor.pointerDown(at: grabbed, screens: [screen]) == .handled)
        editor.pointerDrag(to: StickyGlassPoint(x: 520, y: 260))
        editor.pointerUp(at: StickyGlassPoint(x: 520, y: 260), screens: [screen])
        #expect(editor.ignoresMouseEvents(at: grabbed, screens: [screen]))
        #expect(editor.hitMark(at: StickyGlassPoint(x: 520, y: 260))?.kind == .sticky)
    }

    @Test func theArrowHeadSitsOnTheTip() {
        let head = StickyGlassEditor.arrowHead(from: StickyGlassPoint(x: 0, y: 0), to: StickyGlassPoint(x: 100, y: 0))
        #expect(head.count == 3)
        #expect(head[0] == StickyGlassPoint(x: 100, y: 0))
        #expect(head[1].y != 0)
        #expect(head[2].y == -head[1].y)
    }

    private func button(_ tool: StickyGlassTool, on editor: StickyGlassEditor) -> StickyGlassPoint {
        editor.buttons(on: screen).first { $0.role == .tool(tool) }?.rect.center ?? StickyGlassPoint(x: 0, y: 0)
    }

    private func press(_ tool: StickyGlassTool, on editor: inout StickyGlassEditor) {
        let point = button(tool, on: editor)
        _ = editor.pointerDown(at: point, screens: [screen])
        editor.pointerUp(at: point, screens: [screen])
    }

    private func draw(_ tool: StickyGlassTool, from start: StickyGlassPoint, to end: StickyGlassPoint, on editor: inout StickyGlassEditor) {
        press(tool, on: &editor)
        _ = editor.pointerDown(at: start, screens: [screen])
        editor.pointerDrag(to: end)
        editor.pointerUp(at: end, screens: [screen])
    }

    private func placeSticky(at point: StickyGlassPoint, on editor: inout StickyGlassEditor) {
        press(.sticky, on: &editor)
        _ = editor.pointerDown(at: point, screens: [screen])
        editor.pointerUp(at: point, screens: [screen])
    }
}
