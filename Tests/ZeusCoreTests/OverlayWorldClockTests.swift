import Foundation
import Testing
@testable import ZeusCore

@Suite struct OverlayWorldClockTests {
    private func motorScene() -> ExplanationScene {
        let motor = ExplanationPart(id: "motor", kind: .recipe, recipe: .motor,
                                    spin: .init(radiansPerSecond: 1, axis: .z),
                                    accessibleDescription: "Motor")
        var scene = ExplanationScene(sessionID: UUID(), sceneID: UUID(), canvasSize: .init(width: 1280, height: 720))
        scene.model = ExplanationModel3D(
            parts: ["motor": motor],
            paths: ["route": .init(id: "route", points: [.init(x: -1, y: 0, z: 0), .init(x: 1, y: 0, z: 0)])],
            flows: ["energy": .init(id: "energy", pathID: "route", speed: 1, count: 1)])
        return scene
    }

    private func x(_ frame: OverlayWorldFrame, _ id: String) -> Double {
        frame.marks.mark(id)?.points.first?.x ?? .nan
    }

    @Test func theOverlayClockPosesSpinAndFlowFromPresentationTime() {
        let scene = motorScene()
        let rest = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: false,
                                            availability: .init(sceneKit: false, realityKit: false))
        let later = OverlayWorldClock.sample(scene, presentationTime: .pi / 2, reduceMotion: false,
                                             availability: .init(sceneKit: false, realityKit: false))
        #expect(rest.backend == .flat && rest.hasWorld)
        #expect(rest.clock.elapsed == 0)
        #expect(abs((later.clock.spinAngles["motor"] ?? 0) - .pi / 2) < 1e-9)
        #expect(abs((later.clock.flowProgress["energy"] ?? 0) - .pi / 2) < 1e-9)
        #expect(x(rest, "motor.rotor-mark").isFinite)
        #expect(abs(x(later, "motor.rotor-mark") - x(rest, "motor.rotor-mark")) > 1)
        #expect(abs(x(later, "energy.0") - x(rest, "energy.0")) > 1)
        let again = OverlayWorldClock.sample(scene, presentationTime: .pi / 2, reduceMotion: false,
                                             availability: .init(sceneKit: false, realityKit: false))
        #expect(again.clock == later.clock)
        #expect(x(again, "energy.0") == x(later, "energy.0"))
    }

    @Test func pauseSeekAndReduceMotionHoldTheOverlayClock() {
        let scene = motorScene()
        let held = OverlayWorldClock.sample(scene, presentationTime: 1.5, reduceMotion: false,
                                            availability: .init(sceneKit: true, realityKit: false))
        let paused = OverlayWorldClock.sample(scene, presentationTime: 1.5, reduceMotion: false,
                                              availability: .init(sceneKit: true, realityKit: false))
        #expect(paused.clock == held.clock)
        let rewound = OverlayWorldClock.sample(scene, presentationTime: 0.25, reduceMotion: false,
                                               availability: .init(sceneKit: true, realityKit: false))
        #expect(rewound.clock != held.clock)
        #expect(rewound.clock == ExplanationModelClock.at(presentationTime: 0.25, model: scene.model ?? .empty))
        let reduced = OverlayWorldClock.sample(scene, presentationTime: 1.5, reduceMotion: true,
                                               availability: .init(sceneKit: true, realityKit: false))
        #expect(reduced.reduceMotion && reduced.clock.elapsed == 0)
        #expect(x(reduced, "motor.rotor-mark") == x(
            OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: false,
                                     availability: .init(sceneKit: false, realityKit: false)), "motor.rotor-mark"))
        let stalled = OverlayWorldClock.sample(scene, presentationTime: .nan, reduceMotion: false,
                                               availability: .init(sceneKit: false, realityKit: false))
        #expect(stalled.presentationTime == 0 && stalled.clock.elapsed == 0)
        let beforeStart = OverlayWorldClock.sample(scene, presentationTime: -2, reduceMotion: false,
                                                   availability: .init(sceneKit: false, realityKit: false))
        #expect(beforeStart.clock.elapsed == 0 && beforeStart.presentationTime == -2)
        // A display link would advance at most a quarter second. Ten seconds of spin is the speech clock.
        let jumped = ExplanationModelClock.at(presentationTime: 10, model: scene.model ?? .empty)
        #expect(abs((jumped.spinAngles["motor"] ?? 0) - (10.0).truncatingRemainder(dividingBy: 2 * Double.pi)) < 1e-9)
        #expect(abs((jumped.spinAngles["motor"] ?? 0) - ExplanationModelClock.maximumStep) > 1)
    }

    @Test func sceneKitIsChosenWhenMetalIsAvailableAndRealityKitWhenItIsTheOnlyHost() {
        let scene = motorScene()
        let both = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: true,
                                            availability: .init(sceneKit: true, realityKit: true))
        let metal = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: true,
                                             availability: .init(sceneKit: true, realityKit: false))
        let reality = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: true,
                                               availability: .init(sceneKit: false, realityKit: true))
        let neither = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: true,
                                               availability: .init(sceneKit: false, realityKit: false))
        #expect(both.backend == .sceneKit && metal.backend == .sceneKit)
        #expect(reality.backend == .realityKit)
        #expect(neither.backend == .flat)
        #expect(neither.marks.mark("motor.rotor") != nil)
        var canvas = ExplanationScene(sessionID: scene.sessionID, sceneID: scene.sceneID, canvasSize: scene.canvasSize)
        canvas.objects["note"] = ExplanationObject(id: "note", geometry: .init(kind: .card, size: .init(x: 40, y: 20)),
                                                  text: "Note", accessibleDescription: "A note.")
        let flat = OverlayWorldClock.sample(canvas, presentationTime: 1, reduceMotion: false,
                                            availability: .init(sceneKit: true, realityKit: true))
        #expect(flat.backend == .flat && !flat.hasWorld)
    }

    @Test func aPointBehindTheCameraStaysLabeledOnTheFlatDrawing() {
        var scene = motorScene()
        scene.model?.parts["motor"]?.transform.position = .init(x: 0, y: 0, z: 100)
        let frame = OverlayWorldClock.sample(scene, presentationTime: 0, reduceMotion: true,
                                             availability: .init(sceneKit: true, realityKit: false))
        let mark = frame.marks.mark("motor.rotor-mark")
        #expect(mark?.flatFallback == true)
        #expect(mark?.points.isEmpty == true)
        #expect(mark?.accessibleDescription == "Motor")
        #expect(frame.backend == .sceneKit)
    }
}
