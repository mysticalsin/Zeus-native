import Foundation
import Testing
@testable import ZeusCore

@Suite("Desktop explanation card: owner drag, hit rect and keep-on-screen clamp")
struct ExplanationCardDragTests {
    private typealias Drag = ExplanationCardDrag
    private let main = ExplanationRect(x: 0, y: 0, width: 1440, height: 875)
    /// A second display to the left, so its origin is negative, and a little taller.
    private let left = ExplanationRect(x: -1920, y: -100, width: 1920, height: 1080)

    private func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> ExplanationRect {
        ExplanationRect(x: x, y: y, width: width, height: height)
    }

    /// Width and height of the part of `frame` that lies on `screen`.
    private func overlap(_ frame: ExplanationRect, _ screen: ExplanationRect) -> (width: Double, height: Double) {
        (max(0, min(frame.x + frame.width, screen.x + screen.width) - max(frame.x, screen.x)),
         max(0, min(frame.y + frame.height, screen.y + screen.height) - max(frame.y, screen.y)))
    }

    // MARK: drag delta

    @Test func dragMovesTheOriginByExactlyThePointerDeltaAndKeepsTheSize() {
        let session = ExplanationCardDragSession(frame: rect(100, 200, 460, 300), pointerX: 150, pointerY: 450)
        let moved = session.frame(pointerX: 190, pointerY: 400)
        #expect(moved == rect(140, 150, 460, 300))
    }

    @Test func dragWithNoPointerMovementDoesNotMoveTheCard() {
        let session = ExplanationCardDragSession(frame: rect(-300, 40, 380, 250), pointerX: -250, pointerY: 100)
        #expect(session.frame(pointerX: -250, pointerY: 100) == rect(-300, 40, 380, 250))
    }

    @Test func dragIsMeasuredFromWhereTheCardWasGrabbedNotFromItsCorner() {
        let session = ExplanationCardDragSession(frame: rect(100, 100, 400, 300), pointerX: 450, pointerY: 350)
        // Back at the grab point the card is back at its start, however far the pointer went in between.
        #expect(session.frame(pointerX: 900, pointerY: 20).x == 550)
        #expect(session.frame(pointerX: 450, pointerY: 350) == rect(100, 100, 400, 300))
    }

    // MARK: hit rect

    @Test func hitRectIsTheCardFrameAndNothingAroundIt() {
        let card = rect(300, 200, 460, 300)
        #expect(Drag.hitRect(card: card) == card)
        #expect(Drag.grabsCard(x: 301, y: 201, card: card))
        #expect(Drag.grabsCard(x: 500, y: 350, card: card))
        #expect(!Drag.grabsCard(x: 299, y: 350, card: card))
        #expect(!Drag.grabsCard(x: 500, y: 501, card: card))
        #expect(!Drag.grabsCard(x: 761, y: 350, card: card))
    }

    @Test func closeControlSitsInTheTopRightCornerAndDoesNotStartADrag() {
        let card = rect(300, 200, 460, 300)
        let close = Drag.closeControlRect(card: card)
        #expect(close == rect(300 + 460 - 34, 200 + 300 - 34, 28, 28))
        #expect(!Drag.grabsCard(x: close.x + 14, y: close.y + 14, card: card))
        // The strip beside it is still card.
        #expect(Drag.grabsCard(x: close.x - 4, y: close.y + 14, card: card))
    }

    // MARK: keep on screen

    @Test func aCardThatIsAlreadyOnAScreenIsLeftExactlyWhereItIs() {
        let frame = rect(500, 300, 460, 300)
        #expect(Drag.clamp(frame, screens: [main]) == frame)
    }

    @Test func draggingFarRightKeepsTheRightEdgeAndSoTheCloseControlOnTheDisplay() {
        let result = Drag.clamp(rect(5000, 300, 460, 300), screens: [main])
        #expect(overlap(result, main).width >= Drag.minimumVisible)
        // The right edge stays on the display so the close control (top-right) does too.
        #expect(result.x == main.width - 460)
        #expect(result.y == 300)
    }

    @Test func draggingFarLeftLeavesAtLeastEightyPointsVisible() {
        let result = Drag.clamp(rect(-5000, 300, 460, 300), screens: [main])
        #expect(overlap(result, main).width >= Drag.minimumVisible)
        #expect(result.x == Drag.minimumVisible - 460)
    }

    @Test func draggingFarDownLeavesAtLeastEightyPointsVisible() {
        let result = Drag.clamp(rect(500, -5000, 460, 300), screens: [main])
        #expect(overlap(result, main).height >= Drag.minimumVisible)
        #expect(result.y == Drag.minimumVisible - 300)
    }

    @Test func theTopEdgeNeverLeavesTheScreenSoTheCloseControlStaysReachable() {
        let result = Drag.clamp(rect(500, 5000, 460, 300), screens: [main])
        #expect(result.y + result.height == main.y + main.height)
        #expect(result.x == 500)
    }

    @Test func aCardSmallerThanEightyPointsNeedsOnlyItsOwnSizeVisible() {
        let result = Drag.clamp(rect(5000, 300, 60, 40), screens: [main])
        #expect(overlap(result, main).width == 60)
        #expect(overlap(result, main).height == 40)
    }

    @Test func aCardMayMoveToAnotherDisplayAndStaysThereWhenFullyOnIt() {
        let frame = rect(-1500, 100, 460, 300)
        #expect(Drag.clamp(frame, screens: [main, left]) == frame)
    }

    @Test func aCardStraddlingTwoDisplaysIsValidAsLongAsOneKeepsEightyPoints() {
        let frame = rect(-300, 100, 460, 300)
        #expect(Drag.clamp(frame, screens: [main, left]) == frame)
    }

    @Test func aCardDroppedInTheGapBeyondEveryDisplayIsPulledToTheNearestOne() {
        let result = Drag.clamp(rect(-6000, 100, 460, 300), screens: [main, left])
        #expect(overlap(result, left).width >= Drag.minimumVisible)
        #expect(result.x == left.x + Drag.minimumVisible - 460)
    }

    @Test func clampingNeverChangesTheCardSize() {
        let result = Drag.clamp(rect(9000, -9000, 380, 250), screens: [main])
        #expect(result.width == 380 && result.height == 250)
    }

    @Test func noScreensOrANonFiniteFrameLeavesTheFrameAlone() {
        let frame = rect(5000, 5000, 460, 300)
        #expect(Drag.clamp(frame, screens: []) == frame)
        let broken = rect(.nan, 10, 460, 300)
        #expect(Drag.clamp(broken, screens: [main]).x.isNaN)
    }

    // MARK: the close control stays reachable

    /// True when the close control lies wholly inside one display.
    private func closeControlIsOnADisplay(_ frame: ExplanationRect, _ screens: [ExplanationRect]) -> Bool {
        let close = Drag.closeControlRect(card: frame)
        return screens.contains { screen in
            close.x >= screen.x && close.x + close.width <= screen.x + screen.width
                && close.y >= screen.y && close.y + close.height <= screen.y + screen.height
        }
    }

    @Test func theCloseControlIsOnADisplayWhereverTheCardIsDropped() {
        let screens = [main, left]
        for (x, y) in [(5000.0, 300.0), (-5000.0, 300.0), (500.0, -5000.0), (500.0, 5000.0), (5000.0, 5000.0),
                       (-300.0, 650.0), (1300.0, 700.0), (-3000.0, 900.0)] {
            let result = Drag.clamp(rect(x, y, 460, 300), screens: screens)
            #expect(closeControlIsOnADisplay(result, screens), "dropped at \(x), \(y) -> \(result)")
        }
    }

    @Test func aCardOverhangingAShorterDisplayBesideATallerOneKeepsItsCloseControlOnADisplay() {
        // The left display is taller: a top edge of 950 is on it, but the close control sits at x 126...154,
        // which lies over the shorter main display, above its top (875), where no display is.
        let result = Drag.clamp(rect(-300, 650, 460, 300), screens: [main, left])
        #expect(closeControlIsOnADisplay(result, [main, left]))
    }

    // MARK: new beat after a move

    @Test func aLaterBeatThatResizesTheCardKeepsTheOwnersTopLeftCorner() {
        let moved = rect(400, 300, 460, 300) // top edge at 600
        let result = Drag.retained(moved: moved, resizedTo: .init(width: 380, height: 420), screens: [main])
        #expect(result.x == 400)
        #expect(result.y + result.height == 600)
        #expect(result.width == 380 && result.height == 420)
    }

    @Test func aResizedCardIsClampedBackOntoTheScreenItWasLeftOn() {
        let moved = rect(1400, 300, 460, 300)
        let result = Drag.retained(moved: moved, resizedTo: .init(width: 460, height: 300), screens: [main])
        #expect(overlap(result, main).width >= Drag.minimumVisible)
    }
}
