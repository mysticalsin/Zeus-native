import AppKit
import Metal
import RealityKit
import SceneKit
import SwiftUI
import simd
import ZeusCore

/// SceneKit and RealityKit hosts for one admitted overlay-clock snapshot.
///
/// The snapshot is the pose. Neither host runs an action, a display-link spin,
/// a model shader, or JavaScript. A host that cannot build the snapshot returns
/// nil so the overlay can draw the flat marks instead.
@MainActor
enum OverlayClock3DNative {
    static func probe() -> OverlayClock3DHost {
        let metal = MTLCreateSystemDefaultDevice() != nil
        let reality = metal && isRealityKitHost
        return OverlayClock3DHost(sceneKitAvailable: metal, realityKitAvailable: reality)
    }

    static func canRender(_ snapshot: OverlayClock3DSnapshot) -> Bool {
        MTLCreateSystemDefaultDevice() != nil && snapshotIsBounded(snapshot)
    }

    private static var isRealityKitHost: Bool {
        if #available(macOS 15, *) { return true }
        return false
    }

    /// The fixed pair, the closed shapes, and the camera window. A snapshot that
    /// fails this is not handed to a renderer.
    static func snapshotIsBounded(_ snapshot: OverlayClock3DSnapshot) -> Bool {
        guard snapshot.presentationTime.isFinite, snapshot.presentationTime >= 0 else { return false }
        guard snapshot.lights.count == OverlayClock3DLimits.lightCount,
              snapshot.lights.map(\.kind) == [.ambient, .directional],
              snapshot.lights[0].intensity == OverlayClock3DLimits.ambientIntensity,
              snapshot.lights[1].intensity == OverlayClock3DLimits.directionalIntensity else { return false }
        guard (OverlayClock3DLimits.minFieldOfView...OverlayClock3DLimits.maxFieldOfView).contains(snapshot.camera.fieldOfView) else {
            return false
        }
        guard snapshot.primitives.count <= OverlayClock3DLimits.maxPrimitives,
              snapshot.labels.count <= OverlayClock3DLimits.maxLabels else { return false }
        return snapshot.primitives.allSatisfy { primitive in
            OverlayClock3DLimits.shapes.contains(primitive.shape)
                && primitive.accessibleDescription.utf8.count <= OverlayClock3DLimits.maxAccessibleBytes
        } && snapshot.labels.allSatisfy { $0.text.utf8.count <= OverlayClock3DLimits.maxLabelBytes }
    }
}

@MainActor
struct OverlayClock3DRepresentable: NSViewRepresentable {
    var snapshot: OverlayClock3DSnapshot

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.subviews.forEach { $0.removeFromSuperview() }
        guard OverlayClock3DNative.canRender(snapshot) else { return }
        let hosted: NSView?
        if snapshot.backend == .realityKit, #available(macOS 15, *) {
            let reality = NSHostingView(rootView: OverlayRealityClock(snapshot: snapshot))
            reality.sizingOptions = []
            hosted = reality
        } else {
            hosted = OverlaySceneKitClock.make(snapshot)
        }
        guard let hosted else { return }
        hosted.frame = view.bounds
        hosted.autoresizingMask = [.width, .height]
        view.addSubview(hosted)
    }
}

/// Flat marks for a clock sample the 3D host could not draw. Positions stay in the
/// canvas the projection used. A mark with no point is named and not given a pixel.
@MainActor
struct OverlayClockFlatMarks: View {
    var marks: [VisualDrawMark]
    var canvasBounds: CGRect
    var canvasSize: ExplanationSize2

    var body: some View {
        Canvas { context, _ in
            guard canvasSize.width > 0, canvasSize.height > 0, canvasBounds.width > 0, canvasBounds.height > 0 else { return }
            let scaleX = Double(canvasBounds.width) / canvasSize.width
            let scaleY = Double(canvasBounds.height) / canvasSize.height
            for mark in marks {
                guard let point = mark.points.first else { continue }
                let center = CGPoint(x: Double(canvasBounds.minX) + point.x * scaleX,
                                     y: Double(canvasBounds.minY) + point.y * scaleY)
                let dot = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .color(Color.white.opacity(0.92)))
                if let text = mark.text, !text.isEmpty {
                    context.draw(Text(text).font(.system(size: 11, weight: .medium)), at: CGPoint(x: center.x + 14, y: center.y), anchor: .leading)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(marks.map { $0.text ?? $0.accessibleDescription }.joined(separator: ", "))
    }
}

@MainActor
private enum OverlaySceneKitClock {
    static func make(_ snapshot: OverlayClock3DSnapshot) -> NSView? {
        guard OverlayClock3DNative.snapshotIsBounded(snapshot), MTLCreateSystemDefaultDevice() != nil else { return nil }
        return OverlaySceneKitClockView(snapshot: snapshot)
    }
}

@MainActor
private final class OverlaySceneKitClockView: NSView {
    private let snapshot: OverlayClock3DSnapshot
    private let sceneView = SCNView()
    private var labels: [NSTextField] = []

    init(snapshot: OverlayClock3DSnapshot) {
        self.snapshot = snapshot
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        let scene = SCNScene()
        scene.background.contents = NSColor.clear
        scene.isPaused = true
        let root = scene.rootNode

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 350
        root.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 900
        let direction = snapshot.lights[1].direction
        key.position = SCNVector3(Float(direction.x) * 4, Float(direction.y) * 4, Float(direction.z) * 4)
        key.look(at: SCNVector3(0, 0, 0))
        root.addChildNode(key)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = CGFloat(snapshot.camera.fieldOfView)
        camera.camera?.zNear = CGFloat(0.05)
        camera.camera?.zFar = CGFloat(80)
        camera.camera?.automaticallyAdjustsZRange = false
        camera.position = SCNVector3(Float(snapshot.camera.position.x), Float(snapshot.camera.position.y), Float(snapshot.camera.position.z))
        camera.look(at: SCNVector3(Float(snapshot.camera.target.x), Float(snapshot.camera.target.y), Float(snapshot.camera.target.z)))
        root.addChildNode(camera)

        for primitive in snapshot.primitives {
            guard let node = Self.node(primitive) else { continue }
            root.addChildNode(node)
        }

        sceneView.scene = scene
        sceneView.pointOfView = camera
        sceneView.backgroundColor = .clear
        sceneView.allowsCameraControl = false
        sceneView.autoenablesDefaultLighting = false
        sceneView.rendersContinuously = false
        sceneView.isPlaying = false
        sceneView.scene?.isPaused = true
        addSubview(sceneView)

        labels = snapshot.labels.map { item in
            let field = NSTextField(labelWithString: item.text)
            field.font = .systemFont(ofSize: 12, weight: .medium)
            field.textColor = .labelColor
            field.drawsBackground = false
            field.isBezeled = false
            field.isEditable = false
            field.isSelectable = false
            field.setAccessibilityLabel(item.accessibleDescription)
            field.sizeToFit()
            addSubview(field)
            return field
        }
        let names = snapshot.labels.map(\.text).joined(separator: ", ")
        let described = snapshot.primitives.map(\.accessibleDescription).joined(separator: ". ")
        setAccessibilityElement(true)
        setAccessibilityLabel(names.isEmpty ? described : names)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        sceneView.frame = bounds
        guard bounds.width >= 1, bounds.height >= 1 else { return }
        let viewport = ExplanationSize2(width: Double(bounds.width), height: Double(bounds.height))
        for (field, item) in zip(labels, snapshot.labels) {
            guard let projected = ExplanationProjection.project(item.anchor, camera: snapshot.camera, viewport: viewport) else {
                field.isHidden = true
                continue
            }
            field.isHidden = false
            let x = min(max(0, projected.x + 8), Double(bounds.width) - Double(field.frame.width))
            let y = min(max(0, Double(bounds.height) - projected.y - Double(field.frame.height) / 2),
                        Double(bounds.height) - Double(field.frame.height))
            field.frame.origin = CGPoint(x: x, y: y)
        }
    }

    private static func node(_ primitive: OverlayClock3DPrimitive) -> SCNNode? {
        let geometry: SCNGeometry
        switch primitive.shape {
        case "box", "plane":
            geometry = SCNBox(width: CGFloat(primitive.size.x), height: CGFloat(primitive.size.y),
                              length: CGFloat(primitive.size.z), chamferRadius: 0)
        case "sphere":
            let sphere = SCNSphere(radius: CGFloat(primitive.size.x))
            sphere.segmentCount = 24
            geometry = sphere
        case "cylinder":
            let cylinder = SCNCylinder(radius: CGFloat(primitive.size.x), height: CGFloat(primitive.size.y))
            cylinder.radialSegmentCount = 24
            geometry = cylinder
        case "cone":
            let cone = SCNCone(topRadius: CGFloat(primitive.size.z), bottomRadius: CGFloat(primitive.size.x),
                               height: CGFloat(primitive.size.y))
            cone.radialSegmentCount = 24
            geometry = cone
        default:
            return nil
        }
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = ExplanationRenderPalette.native(ExplanationColor(rawValue: primitive.color) ?? .secondary)
        material.roughness.contents = 0.6
        material.metalness.contents = 0.2
        material.transparency = CGFloat(primitive.opacity)
        geometry.materials = [material]
        let content = SCNNode(geometry: geometry)
        switch primitive.axis {
        case "x": content.eulerAngles = SCNVector3(Float(0), Float(0), Float(-.pi / 2))
        case "z": content.eulerAngles = SCNVector3(Float(.pi / 2), Float(0), Float(0))
        default: break
        }
        let node = SCNNode()
        node.name = primitive.id
        node.addChildNode(content)
        node.position = SCNVector3(Float(primitive.position.x), Float(primitive.position.y), Float(primitive.position.z))
        node.eulerAngles = SCNVector3(Float(primitive.rotation.x), Float(primitive.rotation.y), Float(primitive.rotation.z))
        return node
    }
}

@available(macOS 15, *)
@MainActor
private struct OverlayRealityClock: View {
    var snapshot: OverlayClock3DSnapshot

    var body: some View {
        RealityView { content in
            content.add(Self.root(snapshot))
        } update: { content in
            let existing = Array(content.entities)
            for entity in existing { content.remove(entity) }
            content.add(Self.root(snapshot))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.labels.map(\.text).joined(separator: ", "))
    }

    private static func root(_ snapshot: OverlayClock3DSnapshot) -> Entity {
        let root = Entity()
        let fill = DirectionalLight()
        fill.light.intensity = 350
        fill.look(at: .zero, from: SIMD3<Float>(0, 1, 0.2), relativeTo: nil)
        root.addChild(fill)
        let key = DirectionalLight()
        key.light.intensity = 900
        let direction = snapshot.lights[1].direction
        key.look(at: .zero, from: SIMD3<Float>(Float(direction.x), Float(direction.y), Float(direction.z)), relativeTo: nil)
        root.addChild(key)
        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = Float(snapshot.camera.fieldOfView)
        let position = snapshot.camera.position
        let target = snapshot.camera.target
        camera.look(at: SIMD3(Float(target.x), Float(target.y), Float(target.z)),
                    from: SIMD3(Float(position.x), Float(position.y), Float(position.z)), relativeTo: nil)
        root.addChild(camera)
        for primitive in snapshot.primitives {
            guard let entity = model(primitive) else { continue }
            root.addChild(entity)
        }
        return root
    }

    private static func model(_ primitive: OverlayClock3DPrimitive) -> Entity? {
        let mesh: MeshResource
        switch primitive.shape {
        case "box", "plane":
            mesh = MeshResource.generateBox(size: SIMD3(Float(primitive.size.x), Float(primitive.size.y), Float(primitive.size.z)),
                                            cornerRadius: 0)
        case "sphere":
            mesh = MeshResource.generateSphere(radius: Float(primitive.size.x))
        case "cylinder":
            mesh = MeshResource.generateCylinder(height: Float(primitive.size.y), radius: Float(primitive.size.x))
        case "cone":
            mesh = MeshResource.generateCone(height: Float(primitive.size.y), radius: Float(primitive.size.x))
        default:
            return nil
        }
        var material = SimpleMaterial()
        let color = ExplanationRenderPalette.native(ExplanationColor(rawValue: primitive.color) ?? .secondary)
        material.color = .init(tint: color)
        material.roughness = 0.6
        material.metallic = 0.2
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = SIMD3(Float(primitive.position.x), Float(primitive.position.y), Float(primitive.position.z))
        let pitch = simd_quatf(angle: Float(primitive.rotation.x), axis: SIMD3(1, 0, 0))
        let yaw = simd_quatf(angle: Float(primitive.rotation.y), axis: SIMD3(0, 1, 0))
        let roll = simd_quatf(angle: Float(primitive.rotation.z), axis: SIMD3(0, 0, 1))
        let axis: simd_quatf
        switch primitive.axis {
        case "x": axis = simd_quatf(angle: -Float.pi / 2, axis: SIMD3(0, 0, 1))
        case "z": axis = simd_quatf(angle: Float.pi / 2, axis: SIMD3(1, 0, 0))
        default: axis = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        }
        entity.orientation = yaw * pitch * roll * axis
        entity.components.set(OpacityComponent(opacity: Float(primitive.opacity)))
        return entity
    }
}
