import Foundation
import Testing
@testable import ZeusCore

@Suite struct OverlayClockDrawTests {
    @Test func sceneKitCannotDrawParksBoundedPrimitivesOnTheFlatOverlay() throws {
        let scene = try VisualKindGallery.scene()
        let parked = OverlayClockDraw.frame(scene: scene, presentationTime: 1.25, sceneKitCanDraw: false)
        #expect(parked.host == .flatOverlay)
        #expect(parked.parked)
        #expect(parked.presentationTime == 1.25)
        #expect(parked.truncated == false)
        let nozzle = try #require(parked.primitive("nozzle"))
        let bounds = try #require(nozzle.bounds)
        #expect(nozzle.shape == "cone")
        #expect(nozzle.flatFallback == false)
        #expect(nozzle.performsAction == false)
        #expect(nozzle.shade == VisualShade.factor(metalness: 0))
        #expect(bounds.width >= 1 && bounds.height >= 1)
        #expect(bounds.x >= 0 && bounds.y >= 0)
        #expect(bounds.maxX <= scene.canvasSize.width + 0.001)
        #expect(bounds.maxY <= scene.canvasSize.height + 0.001)
        let behind = try #require(parked.primitive("back-cone"))
        #expect(behind.flatFallback)
        #expect(behind.bounds == nil)
        #expect(behind.performsAction == false)
        for primitive in parked.primitives {
            #expect(primitive.performsAction == false)
            if let rect = primitive.bounds {
                #expect(rect.x >= 0 && rect.y >= 0)
                #expect(rect.maxX <= scene.canvasSize.width + 0.001)
                #expect(rect.maxY <= scene.canvasSize.height + 0.001)
            }
        }
        #expect(parked.primitive("stroke") == nil)
        #expect(parked.primitives.contains { $0.shape == "box" })
        #expect(parked.primitives.contains { $0.shape == "sphere" })
        #expect(parked.primitives.contains { $0.shape == "cylinder" })

        let drawn = OverlayClockDraw.frame(scene: scene, presentationTime: 1.25, sceneKitCanDraw: true)
        #expect(drawn.host == .sceneKit)
        #expect(drawn.parked == false)
        #expect(drawn.primitive("nozzle")?.bounds == nozzle.bounds)
        #expect(drawn.primitive("back-cone")?.flatFallback == true)

        let refused = OverlayClockDraw.frame(scene: scene, presentationTime: .nan, sceneKitCanDraw: true)
        #expect(refused.parked)
        #expect(refused.host == .flatOverlay)
        #expect(refused.primitives.isEmpty)
        #expect(refused.presentationTime == 0)
    }

    @Test func yawChangesTheBoundedFootprintAndAHiddenSolidIsOmitted() throws {
        let straight = try scene(yaw: 0, hidden: false)
        let turned = try scene(yaw: 0.9, hidden: false)
        let hidden = try scene(yaw: 0, hidden: true)
        let open = OverlayClockDraw.frame(scene: straight, presentationTime: 0, sceneKitCanDraw: false)
        let spun = OverlayClockDraw.frame(scene: turned, presentationTime: 0, sceneKitCanDraw: false)
        let closed = OverlayClockDraw.frame(scene: hidden, presentationTime: 0, sceneKitCanDraw: false)
        let box = try #require(open.primitive("crate")?.bounds)
        let spunBox = try #require(spun.primitive("crate")?.bounds)
        #expect(box.width != spunBox.width || box.height != spunBox.height)
        #expect(open.primitive("mesh") == nil)
        #expect(open.primitive("tube") == nil)
        #expect(open.primitive("shell")?.shape == "box")
        #expect(open.primitive("shell")?.shade == VisualShade.factor(metalness: nil))
        #expect(closed.primitive("shell") == nil)
        #expect(closed.primitive("crate")?.bounds != nil)
        #expect(open.primitives.allSatisfy { $0.performsAction == false })
        let copies = open.primitives.filter { $0.id == "post.0" || $0.id == "post.1" }
        #expect(copies.count == 2)
        #expect(copies.allSatisfy { $0.shape == "cylinder" && $0.bounds != nil })
    }

    @Test func theOverlayClockAdmitsPrimitivesInSpeechOrderAndHoldsWhenPaused() throws {
        var player = ExplainScenePlayer(plan: try clockPlan())
        let early = try player.overlayClockFrame(sceneKitCanDraw: false)
        #expect(early.presentationTime == 0)
        #expect(early.parked)
        #expect(early.primitive("ball")?.shape == "sphere")
        #expect(early.primitive("ball")?.bounds != nil)
        #expect(early.primitive("nozzle") == nil)
        player.clock.seek(to: 3)
        let later = try player.overlayClockFrame(sceneKitCanDraw: true)
        #expect(later.presentationTime == 3)
        #expect(later.host == .sceneKit)
        #expect(later.parked == false)
        #expect(later.primitive("ball")?.bounds != nil)
        #expect(later.primitive("nozzle")?.shape == "cone")
        #expect(later.primitive("nozzle")?.bounds != nil)
        player.clock.pause()
        player.clock.advance(by: 4)
        let paused = try player.overlayClockFrame(sceneKitCanDraw: false)
        #expect(paused.presentationTime == 3)
        #expect(paused.primitive("nozzle")?.id == later.primitive("nozzle")?.id)
        player.clock.resume()
        player.clock.setBuffering(true)
        player.clock.advance(by: 4)
        let buffering = try player.overlayClockFrame(sceneKitCanDraw: false)
        #expect(buffering.presentationTime == 3)
        #expect(buffering.primitives.map(\.id) == paused.primitives.map(\.id))

        let roadster = RoadsterPlayer()
        let opening = try roadster.overlayClockFrame(sceneKitCanDraw: false)
        #expect(opening.parked)
        let body = try #require(opening.primitive("roadster.lower-body"))
        #expect(body.shape == "box")
        #expect(body.bounds != nil)
        #expect(body.accessibleDescription.contains("illustrative") || body.accessibleDescription.contains("Illustrative"))
        #expect(opening.primitive("ground")?.shape == "box")
    }

    private func scene(yaw: Double, hidden: Bool) throws -> ExplanationScene {
        var scene = ExplanationScene(sessionID: VisualKindGallery.sessionID, sceneID: VisualKindGallery.sceneID,
                                     canvasSize: .init(width: 1280, height: 720))
        scene.objects["crate"] = ExplanationObject(
            id: "crate", space: .world,
            geometry: .init(kind: .box, size: .init(x: 1.6, y: 0.4, z: 0.3)),
            transform: .init(position: .init(x: 0, y: 0.4, z: 0), rotation: .init(x: 0, y: yaw, z: 0)),
            accessibleDescription: "Example crate.")
        scene.objects["mesh"] = ExplanationObject(
            id: "mesh", space: .world,
            geometry: .init(kind: .mesh, vertices: [.zero, .init(x: 1, y: 0, z: 0), .init(x: 0, y: 1, z: 0)], indices: [0, 1, 2]),
            accessibleDescription: "Not an F21 solid.")
        scene.objects["tube"] = ExplanationObject(
            id: "tube", space: .world,
            geometry: .init(kind: .tube, radius: 0.1, points: [.zero, .init(x: 1, y: 0, z: 0)]),
            accessibleDescription: "Not an F21 solid.")
        var shell = ExplanationPart(id: "shell", kind: .box, size: .init(x: 0.8, y: 0.4, z: 0.5),
                                   accessibleDescription: "Example shell.")
        if hidden { shell.visible = false }
        let post = ExplanationPart(id: "post", kind: .cylinder, radius: 0.1, depth: 0.8,
                                  repeats: .init(count: 2, offset: .init(x: 0.4, y: 0, z: 0)),
                                  accessibleDescription: "Example posts.")
        scene.model = ExplanationModel3D(parts: ["shell": shell, "post": post])
        return scene
    }

    private func clockPlan() throws -> ExplainScenePlan {
        let session = VisualKindGallery.sessionID
        let turn = VisualKindGallery.turnID
        let scene = VisualKindGallery.sceneID
        func event(_ sequence: Int, _ beat: String, _ text: String, _ operations: [ExplanationOperation]) -> ExplanationEvent {
            ExplanationEvent(sessionID: session, turnID: turn, sceneID: scene, sequence: sequence,
                             baseRevision: sequence, revision: sequence + 1, beatID: beat,
                             speech: .init(chunkID: beat, text: text),
                             cues: [.init(id: "\(beat)-show", operations: operations)])
        }
        let ball = ExplanationOperation.create(ExplanationObject(
            id: "ball", space: .world, geometry: .init(kind: .sphere, radius: 0.3),
            transform: .init(position: .init(x: 0, y: 0.3, z: 0)),
            accessibleDescription: "Example sphere on the overlay clock."))
        let nozzle = ExplanationOperation.create(ExplanationObject(
            id: "nozzle", space: .world, geometry: .init(kind: .cone, radius: 0.25, depth: 0.6),
            transform: .init(position: .init(x: 0.8, y: 0.4, z: 0)),
            accessibleDescription: "Example cone on the overlay clock."))
        return ExplainScenePlan(
            request: "Explain the bounded primitives", sessionID: session, turnID: turn, sceneID: scene,
            canvas: .init(width: 1280, height: 720),
            events: [
                event(0, "first", "A sphere is the first bounded primitive on the overlay clock.", [ball]),
                event(1, "second", "A cone is the next bounded primitive on the overlay clock.", [nozzle]),
            ],
            phrases: [.init(beatID: "first", duration: 2), .init(beatID: "second", duration: 2)],
            subject: "primitives", asked: "bounds")
    }
}
