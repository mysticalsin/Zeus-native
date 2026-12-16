import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize scene metrics: budgets on lesson fixtures and failure detection")
struct VisualizeSceneMetricsTests {

    private func report(ofFixture name: String) throws -> VisualizeSceneMetrics.Report {
        var parser = VisualizeStreamParser()
        _ = parser.feed(try VisualizeLessonStreamTests.fixtureText(name))
        let finishedScene = parser.finish()
        let scene = try #require(finishedScene)
        return VisualizeSceneMetrics.measure(scene, skippedLines: parser.skippedObjectCount)
    }

    private func scene(_ parts: [VisualizePartSpec], bindings: [VisualizeBindingSpec] = []) -> VisualizeScene {
        VisualizeScene(
            header: VisualizeHeader(engine: .engineA, title: "T", mode: .lesson),
            parts: parts,
            rig: VisualizeRigSpec(sim: [], bindings: bindings),
            steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "One.")]
        )
    }

    // MARK: - Fixtures

    @Test(arguments: ["bicycle", "jetengine"])
    func fixtureMeetsTheLessonBudgets(name: String) throws {
        let result = try report(ofFixture: name)
        #expect(result.floatingParts.isEmpty, "floating: \(result.floatingParts)")
        #expect(result.escapingParts.isEmpty, "escaping: \(result.escapingParts)")
        #expect(result.glassEnclosures.isEmpty)
        #expect(result.motionParts.count >= 1)
        #expect(result.estimatedTriangles > 0 && result.isWithinTriangleBudget)
        #expect(result.skippedLines == 0)
        #expect(result.framingFit >= 1.0, "framing fit \(result.framingFit)")
        #expect(result.partCount <= VisualizeStreamParser.maxLessonParts)
    }

    @Test func fixtureReportsPartsPerBeat() throws {
        let bicycle = try report(ofFixture: "bicycle")
        #expect(bicycle.partsPerBeat == [1, 2, 2, 2, 1])
        let jetEngine = try report(ofFixture: "jetengine")
        #expect(jetEngine.partsPerBeat == [1, 1, 4, 1, 3, 1])
    }

    // MARK: - Failure detection

    @Test func aPartTouchingNothingFloats() {
        let result = VisualizeSceneMetrics.measure(scene([
            VisualizePartSpec(id: "base", kind: .boxPlate, position: .zero, size: VisualizeVec3(x: 2, y: 0.2, z: 2)),
            VisualizePartSpec(id: "ghostPart", kind: .sphere, position: VisualizeVec3(x: 0, y: 3, z: 0), radius: 0.3),
        ]))
        #expect(Set(result.floatingParts) == ["base", "ghostPart"])
    }

    @Test func aParentedPartAndAVolumetricFieldAreNotFloating() {
        let result = VisualizeSceneMetrics.measure(scene([
            VisualizePartSpec(id: "base", kind: .boxPlate, size: VisualizeVec3(x: 2, y: 0.2, z: 2)),
            VisualizePartSpec(id: "child", kind: .sphere, parent: "base", position: VisualizeVec3(x: 0, y: 0.15, z: 0), radius: 0.2),
            VisualizePartSpec(id: "air", kind: .airVolume, position: VisualizeVec3(x: 0, y: 9, z: 0)),
        ]))
        #expect(result.partCount == 3)
        #expect(result.estimatedTriangles > 0)
        #expect(result.floatingParts.isEmpty)
    }

    @Test func aSingleStandalonePartIsNotFloating() {
        let result = VisualizeSceneMetrics.measure(scene([VisualizePartSpec(id: "only", kind: .sphere, radius: 1)]))
        #expect(result.partCount == 1)
        #expect(result.floatingParts.isEmpty)
    }

    @Test func aPartPokingThroughAHousingWallEscapes() {
        let housing = VisualizePartSpec(id: "housing", kind: .cutawayCylinder, radius: 1, length: 2, cutAngleDeg: 100)
        let fits = VisualizePartSpec(id: "fits", kind: .shaft, radius: 0.1, length: 1.5)
        let pokes = VisualizePartSpec(id: "pokes", kind: .shaft, radius: 0.1, length: 3.4)
        let result = VisualizeSceneMetrics.measure(scene([housing, fits, pokes]))
        #expect(result.escapingParts == ["pokes"])
    }

    @Test func aGlassHousingHoldingAPartIsAGlassEnclosure() {
        let glass = VisualizePartSpec(id: "bottle", kind: .glassVessel, size: VisualizeVec3(x: 2, y: 2, z: 2))
        let inside = VisualizePartSpec(id: "gearInside", kind: .gear, radius: 0.5)
        let empty = VisualizePartSpec(id: "emptyGlass", kind: .glassVessel, position: VisualizeVec3(x: 8, y: 0, z: 0), size: VisualizeVec3(x: 1, y: 1, z: 1))
        let result = VisualizeSceneMetrics.measure(scene([glass, inside, empty]))
        #expect(result.glassEnclosures == ["bottle"])
    }

    @Test func motionComesFromRigBindingsAndMovingKinds() {
        let result = VisualizeSceneMetrics.measure(scene(
            [
                VisualizePartSpec(id: "plate", kind: .boxPlate),
                VisualizePartSpec(id: "bolt", kind: .boxPlate),
                VisualizePartSpec(id: "cog", kind: .gear),
            ],
            bindings: [
                VisualizeBindingSpec(target: "plate", property: .posY, expr: "sin(t)"),
                VisualizeBindingSpec(target: "bolt", property: .intensity, expr: "1"),
            ]
        ))
        #expect(Set(result.motionParts) == ["plate", "cog"])
    }

    @Test func triangleBudgetFlagsAnOversizedScene() {
        let heavy = (0..<48).map { VisualizePartSpec(id: "shell\($0)", kind: .loftedShell, parent: nil) }
        let result = VisualizeSceneMetrics.measure(scene(heavy))
        #expect(result.estimatedTriangles == 48 * 24_000)
        #expect(!result.isWithinTriangleBudget)
    }

    @Test func aTightCameraReportsPoorFraming() {
        let wide = VisualizeScene(
            header: VisualizeHeader(
                engine: .engineA, title: "T",
                camera: VisualizeCameraPose(position: VisualizeVec3(x: 0, y: 0, z: 3), target: .zero, fov: 30, orthographic: false),
                mode: .lesson
            ),
            parts: [VisualizePartSpec(id: "big", kind: .boxPlate, size: VisualizeVec3(x: 8, y: 4, z: 4))],
            steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "One.")]
        )
        let fit = VisualizeSceneMetrics.measure(wide).framingFit
        #expect(fit > 0 && fit < 1.0)
    }

    @Test func studioSceneKeepsEverythingAtBeatZero() {
        let studio = VisualizeScene(
            header: VisualizeHeader(engine: .engineA, title: "T"),
            parts: [VisualizePartSpec(id: "a", kind: .sphere), VisualizePartSpec(id: "b", kind: .sphere)],
            steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "One."), VisualizeStepSpec(id: "s2", label: "2", narration: "Two.")]
        )
        #expect(VisualizeSceneMetrics.measure(studio).partsPerBeat == [2, 0])
    }
}

@Suite("Visualize hologram layout and pointer gestures")
struct VisualizeHologramLayoutTests {
    private let screen = VisualizeLayoutRect(x: 0, y: 0, width: 1728, height: 1117)

    @Test func panelIsAboutFiftyFivePercentWideAndCentredUnderTheNotch() {
        let notch = VisualizeLayoutRect(x: 764, y: 1117 - 38, width: 200, height: 38)
        let frame = VisualizeHologramLayout.frame(screenFrame: screen, notchRect: notch)
        #expect(abs(frame.width - 1728 * 0.55) < 1e-9)
        #expect(abs(frame.midX - notch.midX) < 1e-9)
        #expect(frame.maxY <= notch.minY - VisualizeHologramLayout.gapBelowNotch + 1e-9)
        #expect(frame.height <= 1117 * VisualizeHologramLayout.maxHeightFraction + 1e-9)
    }

    @Test func aScreenWithoutANotchUsesTheScreenCentre() {
        let frame = VisualizeHologramLayout.frame(screenFrame: screen, notchRect: nil)
        #expect(abs(frame.midX - screen.midX) < 1e-9)
        #expect(frame.maxY < screen.maxY)
    }

    @Test func panelStaysOnAScreenWithANegativeOrigin() {
        let secondScreen = VisualizeLayoutRect(x: -1440, y: 200, width: 1440, height: 900)
        let frame = VisualizeHologramLayout.frame(screenFrame: secondScreen, notchRect: nil)
        #expect(frame.minX >= secondScreen.minX && frame.maxX <= secondScreen.maxX)
        #expect(frame.minY >= secondScreen.minY && frame.maxY <= secondScreen.maxY)
    }

    @Test func aNotchNearTheEdgeStillKeepsThePanelOnScreen() {
        let edgeNotch = VisualizeLayoutRect(x: 0, y: 1117 - 38, width: 200, height: 38)
        let frame = VisualizeHologramLayout.frame(screenFrame: screen, notchRect: edgeNotch)
        #expect(frame.minX >= screen.minX + VisualizeHologramLayout.screenMargin - 1e-9)
    }

    @Test func clampingKeepsAMovedPanelReachable() {
        let moved = VisualizeLayoutRect(x: 5000, y: -400, width: 900, height: 600)
        let clamped = VisualizeHologramLayout.clamped(moved, in: screen)
        #expect(clamped.maxX <= screen.maxX && clamped.minY >= screen.minY)
        #expect(clamped.width == 900 && clamped.height == 600)
    }

    @Test func gestureMappingMatchesTheHologramControls() {
        typealias Gesture = VisualizePointerGesture
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: false) == .orbit)
        #expect(Gesture.action(button: .right, modifiers: [], overHandle: false) == .pan)
        #expect(Gesture.action(button: .scroll, modifiers: [], overHandle: false) == .zoom)
        #expect(Gesture.action(button: .left, modifiers: [.option], overHandle: false) == .moveWindow)
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: true) == .moveWindow)
        #expect(Gesture.action(button: .right, modifiers: [.option], overHandle: true) == .pan)
        #expect(Gesture.isHandledByWindow(.moveWindow))
        #expect(!Gesture.isHandledByWindow(.orbit))
    }

    @Test func leftDragOnEmptySpaceMovesTheWindowAndOnTheObjectOrbits() {
        typealias Gesture = VisualizePointerGesture
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: false, overObject: false) == .moveWindow)
        #expect(Gesture.action(button: .left, modifiers: [], overHandle: false, overObject: true) == .orbit)
        #expect(Gesture.action(button: .left, modifiers: [.option], overHandle: false, overObject: true) == .moveWindow)
        #expect(Gesture.action(button: .right, modifiers: [], overHandle: false, overObject: false) == .pan)
        #expect(Gesture.action(button: .scroll, modifiers: [], overHandle: false, overObject: false) == .zoom)
    }
}
