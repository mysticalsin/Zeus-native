import Foundation
import Testing
@testable import ZeusCore

@Suite("Whiteboard sticky ink")
struct WhiteboardStickyInkTests {
    @Test func aStickyWashStaysTranslucentAndTheCornerStaysClear() {
        var glass = WhiteboardStickyGlass(width: 160, height: 140)
        let id = glass.placeSticky(text: "Hi", at: WhiteboardStickyInk.Point(x: 30, y: 24),
                                    size: WhiteboardStickyInk.Size(width: 100, height: 80))
        #expect(id == "g1")
        let wash = glass.pixel(x: 80, y: 70)
        let mixed = WhiteboardStickyInk.wash(for: .bolt)
        #expect(glass.role(x: 80, y: 70) == .wash)
        #expect(wash.r == mixed.r && wash.g == mixed.g && wash.b == mixed.b)
        #expect(wash.a == WhiteboardStickyInk.washAlpha)
        #expect(wash.a == 140)
        #expect(wash.a < 255)
        let shadow = glass.pixel(x: 80, y: 106)
        #expect(glass.role(x: 80, y: 106) == .shadow)
        #expect(shadow.a == WhiteboardStickyInk.shadowAlpha)
        #expect(glass.pixel(x: 0, y: 0) == .clear)
        #expect(glass.pixel(x: 159, y: 0) == .clear)
        #expect(glass.peakAlpha < 255)
        #expect(WhiteboardStickyInk.pass == 2)
        #expect(WhiteboardStickyInk.Tint.bolt.source == WhiteboardStickyInk.RGB(hex: ZeusThemeTokens.lightningGold))
    }

    @Test func inkSitsOnTheWashAndMissesTheFold() {
        var glass = WhiteboardStickyGlass(width: 160, height: 140)
        _ = glass.placeSticky(text: "Hi", at: WhiteboardStickyInk.Point(x: 30, y: 24),
                               size: WhiteboardStickyInk.Size(width: 100, height: 80))
        #expect(glass.role(x: 126, y: 30) == .fold)
        let fold = glass.pixel(x: 126, y: 30)
        #expect(fold.a == WhiteboardStickyInk.foldAlpha)
        #expect(fold.a < 255)
        #expect(glass.role(x: 51, y: 46) == .ink)
        let ink = glass.pixel(x: 51, y: 46)
        let wash = glass.pixel(x: 80, y: 70)
        #expect(ink.a > WhiteboardStickyInk.washAlpha)
        #expect(ink.a < 255)
        #expect(ink.luminance < wash.luminance)
        let runs = glass.inkRuns(id: "g1")
        #expect(runs.count == 1)
        #expect(runs[0].from.y >= 24 + WhiteboardStickyInk.fold)
        #expect(runs[0].to.x <= 130 - WhiteboardStickyInk.insetRight + 0.01)
    }

    @Test func overflowInkStaysInsideTheCard() throws {
        var glass = WhiteboardStickyGlass(width: 180, height: 140)
        let id = glass.placeSticky(text: String(repeating: "MMMM ", count: 40),
                                    at: WhiteboardStickyInk.Point(x: 16, y: 16),
                                    size: WhiteboardStickyInk.Size(width: 120, height: 80))
        let claimed = try #require(id)
        #expect(glass.isTruncated(claimed))
        let bottom = 16 + 80 - WhiteboardStickyInk.insetBottom
        let runs = glass.inkRuns(id: claimed)
        #expect(!runs.isEmpty)
        #expect(runs.count <= 2)
        for run in runs {
            #expect(run.from.y <= bottom)
            #expect(run.to.y <= bottom)
            #expect(run.to.x <= 16 + 120 - WhiteboardStickyInk.insetRight + 0.01)
        }
        #expect(glass.role(x: 70, y: 90) == .wash)
    }

    @Test func aHeavierDotKeepsAWiderGap() {
        #expect(WhiteboardStickyInk.dashGap(weight: 8) >= WhiteboardStickyInk.dashGap(weight: 2) + 8)
        let light = dottedRow(weight: 2)
        let heavy = dottedRow(weight: 8)
        #expect(heavy > light)
        #expect(heavy >= light + 4)
    }

    @Test func aClickThatDoesNotTravelPaintsNothing() {
        var glass = WhiteboardStickyGlass(width: 80, height: 60)
        let id = glass.placeStroke(points: [
            WhiteboardStickyInk.Point(x: 12, y: 12),
            WhiteboardStickyInk.Point(x: 14, y: 13),
        ])
        #expect(id == nil)
        #expect(glass.refusals.map(\.reason) == ["travel"])
        #expect(glass.peakAlpha == 0)
        #expect(glass.markIDs.isEmpty)
    }

    @Test func aPointListPastSixtyFourIsRefused() {
        var glass = WhiteboardStickyGlass(width: 80, height: 40)
        let points = (0..<65).map { WhiteboardStickyInk.Point(x: Double($0), y: 8) }
        #expect(glass.placeStroke(points: points) == nil)
        #expect(glass.refusals.map(\.reason) == ["points"])
        #expect(glass.peakAlpha == 0)
    }

    @Test func reducedMotionKeepsTheStrokeStraight() {
        let offset = WhiteboardStickyInk.bowOffset(id: "bow", index: 0, reducedMotion: false)
        #expect(abs(offset) >= 2.1)
        #expect(WhiteboardStickyInk.bowOffset(id: "bow", index: 0, reducedMotion: true) == 0)
        let sign = offset > 0 ? 1.0 : -1.0
        let bowedY = Int((40.5 + sign * 2).rounded(.down))
        let motion = strokeGlass(reducedMotion: false)
        let straight = strokeGlass(reducedMotion: true)
        #expect(motion.role(x: 50, y: bowedY) == .ink)
        #expect(straight.role(x: 50, y: 40) == .ink)
        #expect(straight.role(x: 50, y: bowedY) == .clear)
        #expect(motion != straight)
        #expect(strokeGlass(reducedMotion: false) == motion)
    }

    @Test func aURLStickyIsRefusedAndPaintsNothing() {
        var glass = WhiteboardStickyGlass(width: 120, height: 90)
        let refused = glass.placeSticky(text: "see https://example.com/note",
                                         at: WhiteboardStickyInk.Point(x: 12, y: 12),
                                         size: WhiteboardStickyInk.Size(width: 80, height: 60))
        #expect(refused == nil)
        #expect(glass.refusals.map(\.reason) == ["url"])
        #expect(glass.peakAlpha == 0)
        let kept = glass.placeSticky(text: "Ok", at: WhiteboardStickyInk.Point(x: 12, y: 12),
                                      size: WhiteboardStickyInk.Size(width: 80, height: 60))
        #expect(kept == "g1")
    }

    @Test func aFullCanvasSheetIsDropped() {
        var glass = WhiteboardStickyGlass(width: 90, height: 70)
        let sheet = glass.placeSticky(text: "paper", at: WhiteboardStickyInk.Point(x: 0, y: 0),
                                       size: WhiteboardStickyInk.Size(width: 90, height: 70))
        #expect(sheet == nil)
        #expect(glass.droppedFills == 1)
        #expect(glass.refusals.map(\.reason) == ["sheet"])
        #expect(glass.peakAlpha == 0)
        let inset = glass.placeSticky(text: "glass", at: WhiteboardStickyInk.Point(x: 8, y: 8),
                                       size: WhiteboardStickyInk.Size(width: 70, height: 50))
        #expect(inset == "g1")
        #expect(glass.pixel(x: 0, y: 0) == .clear)
    }

    @Test func erasingTheStickyLeavesTheGlassClear() throws {
        var glass = WhiteboardStickyGlass(width: 140, height: 110)
        let id = glass.placeSticky(text: "Gone", at: WhiteboardStickyInk.Point(x: 20, y: 16),
                                    size: WhiteboardStickyInk.Size(width: 90, height: 70))
        let claimed = try #require(id)
        #expect(glass.peakAlpha > 0)
        glass.erase(claimed)
        #expect(glass.markIDs.isEmpty)
        #expect(glass.peakAlpha == 0)
        #expect(glass.pixel(x: 40, y: 40) == .clear)
        #expect(glass.pixel(x: 0, y: 0) == .clear)
    }

    @Test func theSelectionOutlineIsHollow() {
        var glass = WhiteboardStickyGlass(width: 160, height: 140)
        _ = glass.placeSticky(text: "Hi", at: WhiteboardStickyInk.Point(x: 30, y: 24),
                               size: WhiteboardStickyInk.Size(width: 100, height: 80), selected: true)
        #expect(glass.role(x: 80, y: 70) == .wash)
        #expect(glass.pixel(x: 80, y: 70).a == WhiteboardStickyInk.washAlpha)
        #expect(glass.role(x: 80, y: 21) == .outline)
        let outline = glass.pixel(x: 80, y: 21)
        #expect(outline.a == WhiteboardStickyInk.outlineAlpha)
        #expect(outline.a < 255)
        #expect(glass.role(x: 80, y: 8) == .clear)
    }

    @Test func adoptingG1MintsG2() {
        var glass = WhiteboardStickyGlass(width: 180, height: 90)
        let first = glass.placeSticky(id: "g1", text: "One", at: WhiteboardStickyInk.Point(x: 8, y: 8),
                                       size: WhiteboardStickyInk.Size(width: 70, height: 60))
        let second = glass.placeSticky(text: "Two", at: WhiteboardStickyInk.Point(x: 90, y: 8),
                                        size: WhiteboardStickyInk.Size(width: 70, height: 60))
        #expect(first == "g1")
        #expect(second == "g2")
        #expect(glass.markIDs == ["g1", "g2"])
        #expect(glass.nextSerial == 3)
    }

    private func strokeGlass(reducedMotion: Bool) -> WhiteboardStickyGlass {
        var glass = WhiteboardStickyGlass(width: 120, height: 80)
        _ = glass.placeStroke(id: "bow", points: [
            WhiteboardStickyInk.Point(x: 20, y: 40.5),
            WhiteboardStickyInk.Point(x: 80, y: 40.5),
        ], weight: 3, style: .solid, reducedMotion: reducedMotion)
        return glass
    }

    private func dottedRow(weight: Double) -> Int {
        var glass = WhiteboardStickyGlass(width: 220, height: 80)
        _ = glass.placeStroke(points: [
            WhiteboardStickyInk.Point(x: 10, y: 40),
            WhiteboardStickyInk.Point(x: 200, y: 40),
        ], weight: weight, style: .dotted, reducedMotion: true)
        var best = 0
        var run = 0
        var seenInk = false
        for x in 0..<glass.width {
            if glass.pixel(x: x, y: 40).a == 0 {
                if seenInk { run += 1 }
            } else {
                if seenInk { best = max(best, run) }
                seenInk = true
                run = 0
            }
        }
        return best
    }
}
