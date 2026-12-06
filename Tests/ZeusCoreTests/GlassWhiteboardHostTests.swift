import Foundation
import Testing
@testable import ZeusCore

@Suite struct GlassWhiteboardHostTests {
    private let main = GlassWhiteboardHost.Display(
        id: "main",
        frame: .init(x: 0, y: 0, width: 1440, height: 900),
        chrome: .init(top: 25, bottom: 70, leading: 0, trailing: 0))

    @Test func theVeilStaysClickThroughAndTheBoardClearsTheMenuBar() {
        let placed = GlassWhiteboardHost.place(display: main, reduceMotion: false, reduceTransparency: false)
        let placement = tryRequire(placed)
        #expect(placement.panelFrame == main.frame)
        #expect(placement.veilClickThrough)
        #expect(GlassWhiteboardHost.panelIgnoresMouseEvents)
        #expect(!GlassWhiteboardHost.isOpaque)
        #expect(!GlassWhiteboardHost.canBecomeKey)
        #expect(!GlassWhiteboardHost.canBecomeMain)
        #expect(!GlassWhiteboardHost.capturesScreen)
        #expect(!GlassWhiteboardHost.performsUserAction)
        #expect(GlassWhiteboardHost.sharingHiddenByDefault)
        #expect(GlassWhiteboardHost.windowLevelName == "screenSaver")
        #expect(placement.frostRadius == GlassWhiteboardHost.frostRadius)
        #expect(placement.veilOpacity == GlassWhiteboardHost.veilOpacity)
        #expect(placement.glassOpacity == GlassWhiteboardHost.glassFillOpacity)
        #expect(!placement.solidGlass)
        #expect(placement.fadeSeconds == GlassWhiteboardHost.fadeSeconds)
        #expect(placement.cornerRadius == GlassWhiteboardHost.cornerRadius)

        #expect(placement.boardGlobal.x == 240)
        #expect(placement.boardGlobal.y == 172.5)
        #expect(placement.boardGlobal.width == 960)
        #expect(placement.boardGlobal.height == 600)
        for band in placement.reserved {
            #expect(!placement.boardGlobal.intersects(band))
        }
        let menu = GlassWhiteboardHost.Point(x: 100, y: 890)
        let ink = GlassWhiteboardHost.Point(x: 720, y: 400)
        #expect(GlassWhiteboardHost.region(menu, panelFrame: placement.panelFrame, boardGlobal: placement.boardGlobal) == .veil)
        #expect(GlassWhiteboardHost.region(ink, panelFrame: placement.panelFrame, boardGlobal: placement.boardGlobal) == .board)
        #expect(GlassWhiteboardHost.region(.init(x: -1, y: 10), panelFrame: placement.panelFrame, boardGlobal: placement.boardGlobal) == .outside)
    }

    @Test func reduceTransparencyDropsTheFrostAndReduceMotionDropsTheFade() {
        let still = tryRequire(GlassWhiteboardHost.place(display: main, reduceMotion: true, reduceTransparency: true))
        #expect(still.frostRadius == 0)
        #expect(still.fadeSeconds == 0)
        #expect(still.solidGlass)
        #expect(still.veilOpacity == GlassWhiteboardHost.solidVeilOpacity)
        #expect(still.glassOpacity == GlassWhiteboardHost.solidGlassOpacity)
        #expect(still.hairlineOpacity == GlassWhiteboardHost.solidHairlineOpacity)
        #expect(still.boardGlobal == tryRequire(GlassWhiteboardHost.place(display: main, reduceMotion: false, reduceTransparency: false)).boardGlobal)
    }

    @Test func canvasPointsLandInTheBoardAndBadDisplaysAreRefused() {
        let placement = tryRequire(GlassWhiteboardHost.place(display: main, reduceMotion: true, reduceTransparency: false))
        let canvas = GlassWhiteboardHost.Size(width: 1280, height: 720)
        let origin = tryRequire(GlassWhiteboardHost.map(.init(x: 0, y: 0), canvas: canvas, content: placement.content))
        let far = tryRequire(GlassWhiteboardHost.map(.init(x: 1280, y: 720), canvas: canvas, content: placement.content))
        #expect(origin.x == 258)
        #expect(origin.y == 145.5)
        #expect(far.x == 1182)
        #expect(far.y == 709.5)
        #expect(GlassWhiteboardHost.map(.init(x: -0.1, y: 0), canvas: canvas, content: placement.content) == nil)
        #expect(GlassWhiteboardHost.map(.init(x: .nan, y: 0), canvas: canvas, content: placement.content) == nil)
        #expect(GlassWhiteboardHost.map(.init(x: 1, y: 1), canvas: .init(width: 0, height: 10), content: placement.content) == nil)

        let shifted = mainShifted(x: -1440)
        let other = tryRequire(GlassWhiteboardHost.place(display: shifted, reduceMotion: true, reduceTransparency: false))
        #expect(other.boardGlobal.x == -1440 + 240)
        #expect(other.board == placement.board)
        #expect(other.content == placement.content)

        let broken = GlassWhiteboardHost.Display(id: "bad", frame: .init(x: 0, y: 0, width: .infinity, height: 900), chrome: .none)
        let negative = GlassWhiteboardHost.Display(id: "neg", frame: main.frame, chrome: .init(top: -1, bottom: 0, leading: 0, trailing: 0))
        let tiny = GlassWhiteboardHost.Display(id: "tiny", frame: .init(x: 0, y: 0, width: 100, height: 100), chrome: .none)
        let duplicate = GlassWhiteboardHost.place(displays: [main, main, broken, negative, tiny, GlassWhiteboardHost.Display(id: "", frame: main.frame, chrome: .none)],
                                                   reduceMotion: true, reduceTransparency: false)
        #expect(duplicate.map(\.displayID) == ["main"])

        let compact = tryRequire(GlassWhiteboardHost.place(
            display: .init(id: "compact", frame: .init(x: 0, y: 0, width: 200, height: 160), chrome: .none),
            reduceMotion: true, reduceTransparency: false))
        #expect(compact.boardGlobal.width == 176)
        #expect(compact.boardGlobal.height == 136)
        #expect(compact.boardGlobal.width < GlassWhiteboardHost.preferredBoard.width)
    }

    @Test func strokesAndTheCaptionStayInsideTheirLimits() {
        let long = Array(repeating: GlassWhiteboardHost.Point(x: 0, y: 0), count: 70)
        var strokes = (0..<40).map { _ in GlassWhiteboardHost.Stroke(points: long) }
        strokes.append(.init(points: [.init(x: 1, y: 1)]))
        let admitted = GlassWhiteboardHost.admittedStrokes(strokes)
        #expect(GlassWhiteboardHost.admittedStrokes([.init(points: [.init(x: 1, y: 1)])]).isEmpty)
        #expect(admitted.count == GlassWhiteboardHost.maxStrokes)
        #expect(admitted.allSatisfy { $0.points.count == GlassWhiteboardHost.maxPoints })
        let words = String(repeating: "a", count: 90)
        #expect(GlassWhiteboardHost.clippedCaption("  \(words)  ").count == GlassWhiteboardHost.maxCaptionCharacters)
        #expect(GlassWhiteboardHost.accessibilityLabel(caption: "   ") == GlassWhiteboardHost.accessibilityName)
        #expect(GlassWhiteboardHost.accessibilityLabel(caption: " ramp jump ") == "ramp jump")
        #expect(GlassWhiteboardHost.strokeWidth == 3)
        #expect(GlassWhiteboardHost.strokeOpacity == 0.94)
    }

    private func mainShifted(x: Double) -> GlassWhiteboardHost.Display {
        GlassWhiteboardHost.Display(id: "side", frame: .init(x: x, y: 0, width: 1440, height: 900), chrome: main.chrome)
    }

    private func tryRequire<T>(_ value: T?) -> T {
        precondition(value != nil)
        return value!
    }
}
