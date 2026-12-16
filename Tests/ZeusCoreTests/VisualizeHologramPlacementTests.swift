import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize hologram placement, gestures and progressive framing (pure)")
struct VisualizeHologramPlacementTests {
    private let screen = VisualizeLayoutRect(x: 0, y: 0, width: 1440, height: 900)
    private let secondScreen = VisualizeLayoutRect(x: 1440, y: 0, width: 1920, height: 1080)

    // MARK: Gesture: isOverObject

    @Test func leftDragOnEmptySpaceMovesTheWindowAndOnTheObjectOrbits() {
        typealias Gesture = VisualizePointerGesture
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: false, isOverObject: true) == .orbit)
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: false, isOverObject: false) == .moveWindow)
        #expect(Gesture.action(button: .left, modifiers: [.option], overHandle: false, isOverObject: true) == .moveWindow)
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: true, isOverObject: true) == .moveWindow)
    }

    @Test func rightDragAndScrollIgnoreWhetherThePointerIsOverTheObject() {
        typealias Gesture = VisualizePointerGesture
        #expect(Gesture.action(button: .right, modifiers: [], overHandle: false, isOverObject: false) == .pan)
        #expect(Gesture.action(button: .scroll, modifiers: [], overHandle: false, isOverObject: false) == .zoom)
    }

    @Test func omittingIsOverObjectKeepsTheOldMapping() {
        #expect(VisualizePointerGesture.action(button: .left, modifiers: [], overHandle: false) == .orbit)
    }

    // MARK: Reachable frame

    @Test func aPanelFullyOnScreenIsNotMoved() {
        let frame = VisualizeLayoutRect(x: 200, y: 100, width: 700, height: 500)
        #expect(VisualizeHologramLayout.reachableFrame(frame, visibleScreenFrames: [screen]) == frame)
    }

    @Test func aPanelFarOffScreenKeepsAtLeastEightyPointsVisible() {
        let frame = VisualizeLayoutRect(x: 5000, y: -900, width: 700, height: 500)
        let reachable = VisualizeHologramLayout.reachableFrame(frame, visibleScreenFrames: [screen])
        let visibleWidth = min(reachable.maxX, screen.maxX) - max(reachable.minX, screen.minX)
        let visibleHeight = min(reachable.maxY, screen.maxY) - max(reachable.minY, screen.minY)
        #expect(visibleWidth >= 80 - 1e-9)
        #expect(visibleHeight >= 80 - 1e-9)
        #expect(reachable.width == 700 && reachable.height == 500)
    }

    @Test func aPanelMostlyOffTheLeftEdgeIsPulledBackToEightyPoints() {
        let frame = VisualizeLayoutRect(x: -690, y: 200, width: 700, height: 500)
        let reachable = VisualizeHologramLayout.reachableFrame(frame, visibleScreenFrames: [screen])
        #expect(reachable.maxX >= screen.minX + 80 - 1e-9)
    }

    @Test func movingToAnotherDisplayIsAllowed() {
        let onSecond = VisualizeLayoutRect(x: 2000, y: 200, width: 700, height: 500)
        #expect(VisualizeHologramLayout.reachableFrame(onSecond, visibleScreenFrames: [screen, secondScreen]) == onSecond)
    }

    @Test func aPanelStraddlingTwoDisplaysIsLeftAlone() {
        let straddling = VisualizeLayoutRect(x: 1200, y: 200, width: 700, height: 500)
        #expect(VisualizeHologramLayout.reachableFrame(straddling, visibleScreenFrames: [screen, secondScreen]) == straddling)
    }

    @Test func noScreensLeavesTheFrameUnchanged() {
        let frame = VisualizeLayoutRect(x: 10, y: 10, width: 100, height: 100)
        #expect(VisualizeHologramLayout.reachableFrame(frame, visibleScreenFrames: []) == frame)
    }

    // MARK: Progressive framing

    private func part(_ id: String, at x: Double, radius: Double = 0.5) -> VisualizePartSpec {
        VisualizePartSpec(id: id, kind: .sphere, position: VisualizeVec3(x: x, y: 0, z: 0), radius: radius)
    }

    @Test func noPartsHaveNoBoundingSphere() {
        #expect(VisualizeProgressiveFraming.boundingSphere(of: []) == nil)
    }

    @Test func theSphereGrowsAsPartsAreRevealed() throws {
        let first = try #require(VisualizeProgressiveFraming.boundingSphere(of: [part("a", at: 0)]))
        let both = try #require(VisualizeProgressiveFraming.boundingSphere(of: [part("a", at: 0), part("b", at: 6)]))
        #expect(both.radius > first.radius)
        #expect(both.center.x > first.center.x)
    }

    @Test func cameraDistanceGrowsWithRadiusAndShrinksWithAWiderLens() {
        let near = VisualizeProgressiveFraming.cameraDistance(radius: 1, fieldOfViewDegrees: 30)
        let far = VisualizeProgressiveFraming.cameraDistance(radius: 4, fieldOfViewDegrees: 30)
        let wide = VisualizeProgressiveFraming.cameraDistance(radius: 4, fieldOfViewDegrees: 60)
        #expect(far > near)
        #expect(wide < far)
    }
}
