import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize Live Lessons L1 hardening: punctuation, overflow, non-finite timing, transformed metrics")
struct VisualizeLessonHardeningTests {

    @Test func introSentenceStripsTrailingPunctuationAndIgnoresWhitespace() {
        #expect(VisualizeLessonPlan.introSentence(forTopic: "a jet engine.") == "Let's look at how a jet engine works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "a jet engine?!") == "Let's look at how a jet engine works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "How a fridge works?") == "Let's look at how a fridge works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "  How a piston engine works...  ") == "Let's look at how a piston engine works.")
        #expect(VisualizeLessonPlan.introSentence(forTopic: "  ...?!  ") == nil)
    }

    @Test func lessonPlanHandlesIntMaxBeatsOverflowAndClosedStates() {
        var plan = VisualizeLessonPlan()
        #expect(plan.handle(.beatsAppended(count: Int.max)).isEmpty)
        // Adding more beats saturates cleanly at Int.max instead of trapping on overflow.
        #expect(plan.handle(.beatsAppended(count: 42)).isEmpty)
        #expect(plan.handle(.beatsAppended(count: 0)).isEmpty)
        #expect(plan.handle(.beatsAppended(count: -5)).isEmpty)

        _ = plan.handle(.start(introText: nil))
        let startCommands = plan.handle(.stageReady)
        #expect(startCommands == [.seekBeat(0), .prefetch(1), .speak(beat: 0, token: 1)])

        // Selecting the highest addressable beat never overflows beat + 1 checks.
        let jumpCommands = plan.handle(.userSelectedBeat(Int.max - 1))
        #expect(jumpCommands == [.stopSpeech, .seekBeat(Int.max - 1), .speak(beat: Int.max - 1, token: 2)])
        #expect(plan.handle(.beatSpeechFinished(token: 2)) == [.stopSpeech])
        #expect(plan.handle(.beatStreamEnded) == [.finished])
        #expect(plan.handle(.lessonClosed) == [.stopSpeech])
        #expect(plan.handle(.userSelectedBeat(0)).isEmpty)
    }

    @Test func lessonTimingGuardsNonFiniteDurationAndNormalizesExtendedPlurals() throws {
        let labels = [VisualizeCalloutSpec(target: "motor_brushes", label: "Carbon brush")]
        let narration = "Current enters through the carbon brushes and feeds the batteries and switches"

        for badDuration in [Double.infinity, -Double.infinity, Double.nan, 0.0, -3.5] {
            let offsets = VisualizeLessonTiming.labelRevealOffsets(
                narration: narration,
                labels: labels,
                speechDuration: badDuration
            )
            #expect(offsets.count == 1)
            let offset = try #require(offsets.first)
            #expect(offset.isFinite && offset >= 0)
            // "carbon brush" matches "carbon brushes" at word index 4 -> 4 / 2.6 s fallback.
            #expect(abs(offset - 4.0 / VisualizeLessonTiming.wordsPerSecond) < 1e-9)
        }

        let batteryOffsets = VisualizeLessonTiming.labelRevealOffsets(
            narration: narration,
            labels: [VisualizeCalloutSpec(target: "pack", label: "Battery"), VisualizeCalloutSpec(target: "relay", label: "Switch")],
            speechDuration: 12.0
        )
        #expect(batteryOffsets.count == 2)
        #expect(batteryOffsets[0].isFinite && batteryOffsets[0] > 0)
        #expect(batteryOffsets[1].isFinite && batteryOffsets[1] > batteryOffsets[0])
    }

    @Test func sceneMetricsTransformsRotatedScaledChildrenAndGuardsZeroDistanceCamera() throws {
        // Parent at (2, 0, 0), scaled 2x on X, rotated +90 deg around Z.
        // Local child at (1, 0, 0) scales to (2, 0, 0), rotates to (0, 2, 0), translates to (2, 2, 0).
        let parent = VisualizePartSpec(
            id: "arm",
            kind: .boxPlate,
            position: VisualizeVec3(x: 2, y: 0, z: 0),
            rotation: VisualizeVec3(x: 0, y: 0, z: .pi / 2),
            scale: VisualizeVec3(x: 2, y: 1, z: 1),
            size: VisualizeVec3(x: 1, y: 0.4, z: 0.4)
        )
        let child = VisualizePartSpec(
            id: "tip",
            kind: .sphere,
            parent: "arm",
            position: VisualizeVec3(x: 1, y: 0, z: 0),
            radius: 0.2
        )
        let boxes = VisualizeSceneMetrics.worldBoxes(for: [parent, child])
        let tipBox = try #require(boxes["tip"])
        #expect(abs(tipBox.center.x - 2.0) < 1e-6)
        #expect(abs(tipBox.center.y - 2.0) < 1e-6)
        #expect(abs(tipBox.center.z - 0.0) < 1e-6)

        // Cyclic parent references terminate cleanly without infinite recursion.
        let cycleA = VisualizePartSpec(id: "cycleA", kind: .sphere, parent: "cycleB", position: VisualizeVec3(x: 1, y: 0, z: 0), radius: 0.2)
        let cycleB = VisualizePartSpec(id: "cycleB", kind: .sphere, parent: "cycleA", position: VisualizeVec3(x: -1, y: 0, z: 0), radius: 0.2)
        let cycleBoxes = VisualizeSceneMetrics.worldBoxes(for: [cycleA, cycleB])
        #expect(cycleBoxes.count == 2)

        // Degenerate camera where position == target reports finite 0 framingFit instead of NaN/Inf.
        let zeroDistanceCamera = VisualizeCameraPose(
            position: VisualizeVec3(x: 1, y: 2, z: 3),
            target: VisualizeVec3(x: 1, y: 2, z: 3),
            fov: 32,
            orthographic: false
        )
        let scene = VisualizeScene(
            header: VisualizeHeader(engine: .engineA, title: "Degenerate camera", camera: zeroDistanceCamera, mode: .lesson),
            parts: [parent, child],
            steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "One.")]
        )
        let report = VisualizeSceneMetrics.measure(scene)
        #expect(report.framingFit == 0)
        #expect(report.framingFit.isFinite)
    }
}
