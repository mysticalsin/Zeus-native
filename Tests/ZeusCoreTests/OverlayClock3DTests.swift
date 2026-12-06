import Foundation
import Testing
@testable import ZeusCore

@Suite struct OverlayClock3DTests {
    private func scene(_ objects: [ExplanationObject], camera: ExplanationCamera = .init(),
                       model: ExplanationModel3D? = nil) -> ExplanationScene {
        ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                         canvasSize: .init(width: 640, height: 480),
                         objects: Dictionary(uniqueKeysWithValues: objects.map { ($0.id, $0) }),
                         camera: camera, model: model)
    }

    private func solid(_ id: String, _ kind: ExplanationGeometry.Kind, size: ExplanationVector3? = nil,
                       radius: Double? = nil, depth: Double? = nil, secondary: Double? = nil,
                       at: ExplanationVector3 = .init(x: 0, y: 0.5, z: 0),
                       yaw: Double = 0, text: String? = nil) -> ExplanationObject {
        ExplanationObject(id: id, space: .world,
                          geometry: .init(kind: kind, size: size, radius: radius, secondaryRadius: secondary, depth: depth),
                          transform: .init(position: at, rotation: .init(x: 0, y: yaw, z: 0)),
                          text: text, accessibleDescription: "Illustrative \(id).")
    }

    @Test func aSafePrimitiveIsAdmittedOnTheOverlayClock() {
        let box = solid("block", .box, size: .init(x: 1, y: 1, z: 1), yaw: 0.4, text: "block")
        let sphere = solid("ball", .sphere, radius: 0.4, at: .init(x: 1.2, y: 0.4, z: 0))
        let cylinder = solid("tube", .cylinder, radius: 0.2, depth: 0.8, at: .init(x: -1, y: 0.4, z: 0.2))
        let cone = solid("nozzle", .cone, radius: 0.3, depth: 0.6, secondary: 0, at: .init(x: 0, y: 0.3, z: 1))
        let ground = ExplanationPart(id: "ground", kind: .box, size: .init(x: 8, y: 0.12, z: 4),
                                     accessibleDescription: "Flat ground under the illustrative car.")
        var clock = FixturePlaybackClock(presentationTime: 1.25)
        let before = clock.sample
        let host = OverlayClock3DHost(sceneKitAvailable: true, realityKitAvailable: true)
        let decision = OverlayClock3DPolicy.decide(scene: scene([box, sphere, cylinder, cone], model: .init(parts: ["ground": ground])),
                                                   clock: clock, host: host, proposal: .init(shader: " \n\u{00A0}"))
        guard case .admit(let snapshot) = decision else {
            Issue.record("expected the safe primitives to be admitted")
            return
        }
        #expect(clock.sample == before)
        #expect(snapshot.presentationTime == 1.25)
        #expect(snapshot.backend == .realityKit)
        #expect(snapshot.lights == OverlayClock3DPolicy.fixedLights())
        #expect(snapshot.lights.count == OverlayClock3DLimits.lightCount)
        #expect(snapshot.primitives.map(\.id) == ["ball", "block", "ground", "nozzle", "tube"])
        #expect(snapshot.primitives.map(\.shape) == ["sphere", "box", "plane", "cone", "cylinder"])
        #expect(snapshot.primitives.first { $0.id == "block" }?.rotation.y == 0.4)
        #expect(snapshot.primitives.first { $0.id == "block" }?.shade == VisualShade.factor(metalness: nil))
        #expect(snapshot.primitives.first { $0.id == "ground" }?.shape == "plane")
        #expect(snapshot.primitives.first { $0.id == "nozzle" }?.shape == "cone")
        #expect(snapshot.labels.map(\.text) == ["block"])
        #expect(snapshot.primitives.allSatisfy { OverlayClock3DLimits.shapes.contains($0.shape) })
        let again = OverlayClock3DPolicy.decide(scene: scene([box, sphere, cylinder, cone], model: .init(parts: ["ground": ground])),
                                                clock: clock, host: host)
        #expect(again == decision)
        let sceneKitOnly = OverlayClock3DHost(sceneKitAvailable: true, realityKitAvailable: false)
        guard case .admit(let sceneKit) = OverlayClock3DPolicy.decide(scene: scene([box]), clock: clock, host: sceneKitOnly) else {
            Issue.record("expected SceneKit when RealityKit is absent")
            return
        }
        #expect(sceneKit.backend == .sceneKit)
        clock.advance(by: 0.5)
        #expect(clock.sample.presentationTime == 1.75)
    }

    @Test func aShaderScriptMeshOrOutOfRangeCameraIsRejected() {
        let box = solid("block", .box, size: .init(x: 1, y: 1, z: 1))
        let clock = FixturePlaybackClock(presentationTime: 0.5)
        let before = clock.sample
        let host = OverlayClock3DHost(sceneKitAvailable: true, realityKitAvailable: false)
        let picture = scene([box])

        func reason(_ proposal: OverlayClock3DProposal = .init(), scene: ExplanationScene? = nil,
                    time: FixturePlaybackClock? = nil) -> String? {
            let decision = OverlayClock3DPolicy.decide(scene: scene ?? picture, clock: time ?? clock, host: host, proposal: proposal)
            guard case .reject(let reason) = decision else { return nil }
            return reason
        }

        #expect(reason(.init(script: "function(){return 1}")) == "script")
        #expect(reason(.init(shader: "void main(){}")) == "shader")
        #expect(reason(.init(shader: "\u{200B}")) == "shader")
        #expect(reason(.init(extraLights: 3)) == "lights")
        #expect(reason(.init(extraLights: -1)) == "lights")
        var mesh = box
        mesh.geometry.kind = .mesh
        #expect(reason(scene: scene([mesh])) == "mesh")
        var tube = box
        tube.geometry.kind = .tube
        #expect(reason(scene: scene([tube])) == "mesh")
        var attached = box
        attached.geometry.vertices = [.zero]
        #expect(reason(scene: scene([attached])) == "mesh")
        let wide = scene([box], camera: .init(position: .init(x: 0, y: 3, z: 8), target: .zero, fieldOfView: 90))
        #expect(reason(scene: wide) == "camera")
        let far = scene([box], camera: .init(position: .init(x: 0, y: 0, z: 100), target: .zero, fieldOfView: 45))
        #expect(reason(scene: far) == "camera")
        let huge = solid("huge", .box, size: .init(x: 9, y: 1, z: 1))
        #expect(reason(scene: scene([huge])) == "primitive")
        let wordy = solid("wordy", .box, size: .init(x: 1, y: 1, z: 1), text: String(repeating: "a", count: 61))
        #expect(reason(scene: scene([wordy])) == "label")
        let many = (0..<49).map { solid("b\($0)", .box, size: .init(x: 0.2, y: 0.2, z: 0.2), at: .init(x: 0, y: 0.2, z: 0)) }
        #expect(reason(scene: scene(many)) == "primitive")
        let repeated = ExplanationPart(id: "stack", kind: .box, size: .init(x: 0.4, y: 0.4, z: 0.4),
                                      repeats: .init(count: 4, offset: .init(x: 0.5, y: 0, z: 0)),
                                      accessibleDescription: "Repeated boxes.")
        #expect(reason(scene: scene([], model: .init(parts: ["stack": repeated]))) == "primitive")
        var held = FixturePlaybackClock(presentationTime: 0.5)
        held.seek(to: .nan)
        held.seek(to: -1)
        #expect(held.sample.presentationTime == 0.5)
        guard case .admit(let heldSnapshot) = OverlayClock3DPolicy.decide(scene: picture, clock: held, host: host) else {
            Issue.record("a refused seek stays on the admitted pose")
            return
        }
        #expect(heldSnapshot.presentationTime == 0.5)
        #expect(clock.sample == before)
        let canvas = ExplanationObject(id: "flat", geometry: .init(kind: .box, size: .init(x: 1, y: 1, z: 1)),
                                      accessibleDescription: "A canvas box stays flat.")
        #expect(OverlayClock3DPolicy.decide(scene: scene([canvas]), clock: clock, host: host) == .absent)
    }

    @Test func aRendererFailureFallsBackToFlatMarksWithoutAdvancingTheClock() {
        let box = solid("block", .box, size: .init(x: 1, y: 1, z: 1), text: "block")
        let behind = solid("back-cone", .cone, radius: 0.2, depth: 0.4, at: .init(x: 0, y: 3, z: 20))
        let clock = FixturePlaybackClock(presentationTime: 2)
        let before = clock.sample
        let failed = OverlayClock3DHost(sceneKitAvailable: true, realityKitAvailable: true).failing("renderer")
        let decision = OverlayClock3DPolicy.decide(scene: scene([box, behind]), clock: clock, host: failed)
        guard case .fallback(let reason, let time, let marks) = decision else {
            Issue.record("expected a flat fallback")
            return
        }
        #expect(reason == "renderer")
        #expect(time == 2)
        #expect(clock.sample == before)
        let drawn = marks.first { $0.id == "block" }
        #expect(drawn?.kind == .primitive)
        #expect(drawn?.text == "box")
        #expect(drawn?.flatFallback == false)
        #expect(drawn?.points.isEmpty == false)
        #expect(marks.first { $0.id == "back-cone" }?.flatFallback == true)
        let unavailable = OverlayClock3DPolicy.decide(scene: scene([box]), clock: clock, host: .unavailable)
        guard case .fallback(let why, _, let flat) = unavailable else {
            Issue.record("expected the missing host to fall back")
            return
        }
        #expect(why == "renderer unavailable")
        #expect(flat.contains { $0.id == "block" && $0.flatFallback == false })
        let rejected = OverlayClock3DPolicy.decide(scene: scene([box]), clock: clock, host: failed,
                                                  proposal: .init(shader: "void main(){}"))
        #expect(rejected == .reject("shader"))
        #expect(clock.sample == before)
    }
}
