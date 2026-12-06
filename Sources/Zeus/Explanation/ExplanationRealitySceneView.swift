import RealityKit
import SwiftUI
import simd
import ZeusCore

/// RealityKit host for one overlay-clock sample. It builds entities from the supplied pose and
/// does not subscribe to a display link. Available where RealityView exists; SceneKit remains
/// the host on the macOS 14 floor when Metal is present.
@available(macOS 15, *)
struct ExplanationRealitySceneView: View {
    let scene: ExplanationScene
    let clock: ExplanationModelClock
    let reduceMotion: Bool

    var body: some View {
        RealityView { (content: inout RealityViewCameraContent) in
            ExplanationRealityGraph.install(&content)
        } update: { (content: inout RealityViewCameraContent) in
            ExplanationRealityGraph.apply(&content, scene: scene, clock: clock, reduceMotion: reduceMotion)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let parts = scene.model?.parts.values.map(\.accessibleDescription).filter { !$0.isEmpty }.sorted() ?? []
        if parts.isEmpty { return "Procedural 3D illustration" }
        return "Procedural 3D illustration. " + parts.joined(separator: ". ")
    }
}

@available(macOS 15, *)
@MainActor
enum ExplanationRealityGraph {
    static func install(_ content: inout RealityViewCameraContent) {
        content.camera = .virtual
        let root = Entity()
        root.name = "explanation.world"
        content.add(root)
        let camera = Entity()
        camera.name = "explanation.camera"
        camera.components.set(PerspectiveCameraComponent())
        content.add(camera)
    }

    static func apply(_ content: inout RealityViewCameraContent, scene: ExplanationScene,
                      clock: ExplanationModelClock, reduceMotion: Bool) {
        guard let root = entity(named: "explanation.world", in: content),
              let camera = entity(named: "explanation.camera", in: content) else { return }
        var lens = camera.components[PerspectiveCameraComponent.self] ?? PerspectiveCameraComponent()
        lens.fieldOfViewInDegrees = Float(scene.camera.fieldOfView)
        camera.components.set(lens)
        camera.look(at: simd(scene.camera.target), from: simd(scene.camera.position), relativeTo: nil)
        for child in Array(root.children) { child.removeFromParent() }
        let sun = DirectionalLight()
        var lighting = sun.light
        lighting.intensity = 10_000
        sun.light = lighting
        sun.look(at: .zero, from: SIMD3<Float>(0.4, 1, 0.3), relativeTo: nil)
        root.addChild(sun)
        guard (try? ExplanationSceneReducer.validate(scene)) != nil else { return }
        var nodes: [String: Entity] = [:]
        if let model = scene.model {
            for part in model.parts.values.sorted(by: { $0.id < $1.id }) {
                let entity = partEntity(part, model: model, clock: clock, reduceMotion: reduceMotion)
                nodes[part.id] = entity
            }
            for part in model.parts.values {
                guard let entity = nodes[part.id] else { continue }
                let parent = part.parentID.flatMap { nodes[$0] } ?? root
                parent.addChild(entity)
            }
            for flow in model.flows.values.sorted(by: { $0.id < $1.id }) {
                guard let path = model.paths[flow.pathID] else { continue }
                root.addChild(flowEntity(flow, path: path, clock: clock, reduceMotion: reduceMotion))
            }
        }
        for object in scene.objects.values.sorted(by: { $0.id < $1.id }) where object.space == .world {
            guard let mesh = worldMesh(object) else { continue }
            let entity = ModelEntity(mesh: mesh, materials: [material(object.style.fill, metal: 0.3, rough: 0.55)])
            entity.name = object.id
            place(entity, transform: object.transform)
            entity.isEnabled = object.reveal > 0 && object.style.opacity > 0
            nodes[object.id] = entity
        }
        for object in scene.objects.values where object.space == .world {
            guard let entity = nodes[object.id], entity.parent == nil else { continue }
            let parent = object.parentID.flatMap { nodes[$0] } ?? root
            parent.addChild(entity)
        }
    }

    private static func entity(named name: String, in content: RealityViewCameraContent) -> Entity? {
        for entity in content.entities where entity.name == name { return entity }
        return nil
    }

    private static func partEntity(_ part: ExplanationPart, model: ExplanationModel3D,
                                   clock: ExplanationModelClock, reduceMotion: Bool) -> Entity {
        let entity = Entity()
        entity.name = part.id
        place(entity, transform: part.transform)
        let appearance = ExplanationModelAppearance.appearance(of: part.id, in: model)
        entity.isEnabled = appearance?.visible == true && (appearance?.opacity ?? 0) > 0
        let angle = reduceMotion ? 0 : (clock.spinAngles[part.id] ?? 0)
        let copies = max(1, part.repeats?.count ?? 1)
        let offset = part.repeats?.offset ?? .zero
        for index in 0..<copies {
            let instance = Entity()
            instance.position = simd(.init(x: offset.x * Double(index), y: offset.y * Double(index), z: offset.z * Double(index)))
            switch part.kind {
            case .group: break
            case .recipe:
                for primitive in ExplanationRecipes.primitives(part.recipe ?? .carShell) {
                    instance.addChild(primitiveEntity(primitive, part: part, angle: angle))
                }
            case .box:
                let size = part.size ?? .one
                instance.addChild(solid(mesh: .generateBox(width: Float(size.x), height: Float(size.y), depth: Float(size.z), cornerRadius: 0),
                                        color: part.material.color ?? .secondary, metal: part.material.metalness ?? 0.3,
                                        rough: part.material.roughness ?? 0.55))
            case .cylinder:
                instance.addChild(solid(mesh: .generateCylinder(height: Float(part.depth ?? 0.1), radius: Float(part.radius ?? 0.1)),
                                        color: part.material.color ?? .secondary, metal: part.material.metalness ?? 0.3,
                                        rough: part.material.roughness ?? 0.55))
            case .sphere:
                instance.addChild(solid(mesh: .generateSphere(radius: Float(part.radius ?? 0.1)),
                                        color: part.material.color ?? .secondary, metal: part.material.metalness ?? 0.3,
                                        rough: part.material.roughness ?? 0.55))
            }
            entity.addChild(instance)
        }
        return entity
    }

    private static func primitiveEntity(_ primitive: ExplanationRecipePrimitive, part: ExplanationPart, angle: Double) -> Entity {
        let color = part.material.color ?? primitive.color
        let metal = part.material.metalness ?? primitive.metalness
        let rough = part.material.roughness ?? primitive.roughness
        let mesh = recipeMesh(primitive)
        let body = solid(mesh: mesh, color: color, metal: metal, rough: rough)
        switch primitive.shape {
        case .box: body.orientation = simd_quatf(angle: Float(primitive.roll), axis: [0, 0, 1])
        case .cylinder(_, _, let axis): body.orientation = cylinderOrientation(axis)
        case .sphere: break
        }
        guard let spin = primitive.spin, angle != 0 else {
            body.position = simd(primitive.position)
            return body
        }
        let wrapper = Entity()
        wrapper.position = simd(spin.pivot)
        wrapper.orientation = simd_quatf(angle: Float(angle * spin.factor), axis: axisVector(part.spin?.axis ?? .z))
        body.position = simd(.init(x: primitive.position.x - spin.pivot.x, y: primitive.position.y - spin.pivot.y,
                                   z: primitive.position.z - spin.pivot.z))
        wrapper.addChild(body)
        return wrapper
    }

    private static func flowEntity(_ flow: ExplanationFlow, path: ExplanationFlowPath,
                                   clock: ExplanationModelClock, reduceMotion: Bool) -> Entity {
        let group = Entity()
        group.name = flow.id
        group.isEnabled = flow.active
        let progress = reduceMotion ? 0 : (clock.flowProgress[flow.id] ?? 0)
        for marker in ExplanationFlowMath.markers(for: flow, path: path, progress: progress) {
            let mesh = MeshResource.generateCone(height: Float(flow.markerSize * 2.2), radius: Float(flow.markerSize * 0.7))
            let node = solid(mesh: mesh, color: flow.color, metal: 0, rough: 0.4)
            node.position = simd(marker.position)
            let direction = SIMD3<Float>(Float(marker.tangent.x), Float(marker.tangent.y), Float(marker.tangent.z))
            if simd_length(direction) > 0.0001 {
                node.orientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(direction))
            }
            group.addChild(node)
        }
        return group
    }

    private static func worldMesh(_ object: ExplanationObject) -> MeshResource? {
        switch object.geometry.kind {
        case .box:
            let size = object.geometry.size ?? .one
            return .generateBox(width: Float(size.x), height: Float(size.y), depth: Float(size.z), cornerRadius: 0)
        case .sphere:
            return .generateSphere(radius: Float(object.geometry.radius ?? 0.1))
        case .cylinder:
            return .generateCylinder(height: Float(object.geometry.depth ?? object.geometry.size?.y ?? 0.2),
                                    radius: Float(object.geometry.radius ?? 0.1))
        case .cone:
            return .generateCone(height: Float(object.geometry.depth ?? 0.2), radius: Float(object.geometry.radius ?? 0.1))
        case .tube, .extrusion, .mesh:
            let size = object.geometry.size ?? .init(x: 0.2, y: 0.2, z: 0.2)
            return .generateBox(width: Float(max(size.x, 0.02)), height: Float(max(size.y, 0.02)), depth: Float(max(size.z, 0.02)), cornerRadius: 0)
        default:
            return nil
        }
    }

    private static func recipeMesh(_ primitive: ExplanationRecipePrimitive) -> MeshResource {
        switch primitive.shape {
        case .box(let size):
            return .generateBox(width: Float(max(size.x, 0.001)), height: Float(max(size.y, 0.001)), depth: Float(max(size.z, 0.001)), cornerRadius: 0)
        case .cylinder(let radius, let length, _):
            return .generateCylinder(height: Float(max(length, 0.001)), radius: Float(max(radius, 0.001)))
        case .sphere(let radius):
            return .generateSphere(radius: Float(max(radius, 0.001)))
        }
    }

    private static func solid(mesh: MeshResource, color: ExplanationColor, metal: Double, rough: Double) -> ModelEntity {
        ModelEntity(mesh: mesh, materials: [material(color, metal: metal, rough: rough)])
    }

    private static func material(_ color: ExplanationColor, metal: Double, rough: Double) -> SimpleMaterial {
        _ = rough
        return SimpleMaterial(color: ExplanationRenderPalette.native(color), isMetallic: metal > 0.5)
    }

    private static func place(_ entity: Entity, transform: ExplanationTransform) {
        entity.position = simd(transform.position)
        entity.orientation = orientation(transform.rotation)
        entity.scale = SIMD3<Float>(Float(transform.scale.x), Float(transform.scale.y), Float(transform.scale.z))
    }

    private static func orientation(_ rotation: ExplanationVector3) -> simd_quatf {
        let pitch = simd_quatf(angle: Float(rotation.x), axis: [1, 0, 0])
        let yaw = simd_quatf(angle: Float(rotation.y), axis: [0, 1, 0])
        let roll = simd_quatf(angle: Float(rotation.z), axis: [0, 0, 1])
        return pitch * yaw * roll
    }

    private static func cylinderOrientation(_ axis: ExplanationAxis) -> simd_quatf {
        switch axis {
        case .y: return simd_quatf(angle: 0, axis: [0, 1, 0])
        case .z: return simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        case .x: return simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
        }
    }

    private static func axisVector(_ axis: ExplanationAxis) -> SIMD3<Float> {
        switch axis {
        case .x: [1, 0, 0]
        case .y: [0, 1, 0]
        case .z: [0, 0, 1]
        }
    }

    private static func simd(_ value: ExplanationVector3) -> SIMD3<Float> {
        SIMD3(Float(value.x), Float(value.y), Float(value.z))
    }
}
