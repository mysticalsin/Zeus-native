import AppKit
import Metal
import RealityKit
import SceneKit
import SwiftUI
import simd
import ZeusCore

/// SceneKit and RealityKit hosts for one admitted overlay-clock snapshot.
///
/// The snapshot is the pose, including grouped rotation, material shade, and
/// markers already placed at the clock sample. Neither host runs an action, a
/// display-link spin, a model shader, or JavaScript. A host that cannot build
/// the snapshot returns nil so the overlay can draw the flat marks instead.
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
              snapshot.markers.count <= OverlayClock3DLimits.maxMarkers,
              snapshot.labels.count <= OverlayClock3DLimits.maxLabels else { return false }
        let primitivesFit = snapshot.primitives.allSatisfy { primitive in
            OverlayClock3DLimits.shapes.contains(primitive.shape)
                && primitive.shade.isFinite && primitive.metalness.isFinite && primitive.roughness.isFinite
                && primitive.turn.isFinite
                && primitive.accessibleDescription.utf8.count <= OverlayClock3DLimits.maxAccessibleBytes
        }
        let markersFit = snapshot.markers.allSatisfy { marker in
            marker.radius.isFinite && marker.radius > 0 && marker.radius <= OverlayClock3DLimits.maxRadius
                && marker.shade.isFinite
        }
        return primitivesFit && markersFit && snapshot.labels.allSatisfy { $0.text.utf8.count <= OverlayClock3DLimits.maxLabelBytes }
    }
}

@MainActor
struct OverlayClock3DRepresentable: NSViewRepresentable {
    var snapshot: OverlayClock3DSnapshot

    func makeNSView(context: Context) -> OverlayClock3DHostView {
        OverlayClock3DHostView(snapshot: snapshot)
    }

    func updateNSView(_ view: OverlayClock3DHostView, context: Context) {
        view.update(snapshot)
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
            let scaleX = canvasBounds.width / canvasSize.width
            let scaleY = canvasBounds.height / canvasSize.height
            func mapped(_ point: ExplanationVector3) -> CGPoint {
                CGPoint(x: canvasBounds.minX + point.x * scaleX, y: canvasBounds.minY + point.y * scaleY)
            }
            for mark in marks {
                guard let origin = mark.points.first else { continue }
                let center = mapped(origin)
                if mark.points.count > 1 {
                    var line = Path()
                    line.move(to: center)
                    line.addLine(to: mapped(mark.points[1]))
                    context.stroke(line, with: .color(Color.white.opacity(0.85)), lineWidth: 1.5)
                }
                let dot = CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
                context.fill(Path(ellipseIn: dot), with: .color(Color.white.opacity(mark.shade ?? 0.92)))
                if mark.kind == .callout, let text = mark.text, !text.isEmpty, let label = mark.labelPoint {
                    let placed = mapped(label)
                    context.draw(Text(text).font(.system(size: 11, weight: .medium)), at: placed, anchor: .topLeading)
                } else if mark.kind == .primitive, let text = mark.text, text != "flow" {
                    context.draw(Text(text).font(.system(size: 11, weight: .medium)),
                                 at: CGPoint(x: center.x + 14, y: center.y), anchor: .leading)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(marks.map { $0.text ?? $0.accessibleDescription }.joined(separator: ", "))
    }
}

@MainActor
final class OverlayClock3DHostView: NSView {
    private var snapshot: OverlayClock3DSnapshot
    private var content: NSView?
    private var labels: [NSTextField] = []
    private var slots: [String: Int] = [:]

    init(snapshot: OverlayClock3DSnapshot) {
        self.snapshot = snapshot
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        install()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(_ snapshot: OverlayClock3DSnapshot) {
        guard snapshot != self.snapshot else { return }
        self.snapshot = snapshot
        install()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        content?.frame = bounds
        guard bounds.width >= 1, bounds.height >= 1 else { return }
        let viewport = ExplanationSize2(width: bounds.width, height: bounds.height)
        let placed = OverlayClock3DPolicy.labelFrames(snapshot: snapshot, viewport: viewport, previousSlots: slots)
        slots = placed.slots
        for (field, item) in zip(labels, snapshot.labels) {
            guard let frame = placed.frames[item.id] else {
                field.isHidden = true
                continue
            }
            field.isHidden = false
            field.frame = CGRect(x: frame.x, y: bounds.height - frame.y - frame.height, width: frame.width, height: frame.height)
        }
    }

    private func install() {
        content?.removeFromSuperview()
        labels.forEach { $0.removeFromSuperview() }
        labels.removeAll()
        guard OverlayClock3DNative.canRender(snapshot) else { content = nil; return }
        let hosted: NSView?
        if snapshot.backend == .realityKit, #available(macOS 15, *) {
            let reality = NSHostingView(rootView: OverlayRealityClock(snapshot: snapshot))
            reality.sizingOptions = []
            hosted = reality
        } else {
            hosted = OverlaySceneKitClock.make(snapshot)
        }
        guard let hosted else { content = nil; return }
        hosted.frame = bounds
        hosted.autoresizingMask = [.width, .height]
        addSubview(hosted)
        content = hosted
        labels = snapshot.labels.map { item in
            let field = NSTextField(labelWithString: item.text)
            field.font = .systemFont(ofSize: 12, weight: .medium)
            field.textColor = .labelColor
            field.drawsBackground = false
            field.isBezeled = false
            field.isEditable = false
            field.isSelectable = false
            field.setAccessibilityLabel(item.accessibleDescription)
            addSubview(field)
            return field
        }
        let names = snapshot.labels.map(\.text).joined(separator: ", ")
        let described = snapshot.primitives.map(\.accessibleDescription).joined(separator: ". ")
        setAccessibilityElement(true)
        setAccessibilityLabel(names.isEmpty ? described : names)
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
    private let sceneView = SCNView()

    init(snapshot: OverlayClock3DSnapshot) {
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
        ambient.light?.intensity = CGFloat(OverlayClock3DLimits.ambientIntensity * 1000)
        root.addChildNode(ambient)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = CGFloat(OverlayClock3DLimits.directionalIntensity * 1000)
        let direction = snapshot.lights[1].direction
        key.position = SCNVector3(Float(direction.x) * 4, Float(direction.y) * 4, Float(direction.z) * 4)
        key.look(at: SCNVector3(0, 0, 0))
        root.addChildNode(key)

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = CGFloat(snapshot.camera.fieldOfView)
        camera.camera?.zNear = 0.05
        camera.camera?.zFar = 80
        camera.camera?.automaticallyAdjustsZRange = false
        camera.position = SCNVector3(Float(snapshot.camera.position.x), Float(snapshot.camera.position.y), Float(snapshot.camera.position.z))
        camera.look(at: SCNVector3(Float(snapshot.camera.target.x), Float(snapshot.camera.target.y), Float(snapshot.camera.target.z)))
        root.addChildNode(camera)

        for primitive in snapshot.primitives {
            guard let node = Self.node(primitive) else { continue }
            root.addChildNode(node)
        }
        for marker in snapshot.markers {
            root.addChildNode(Self.marker(marker))
        }

        sceneView.scene = scene
        sceneView.pointOfView = camera
        sceneView.backgroundColor = .clear
        sceneView.allowsCameraControl = false
        sceneView.autoenablesDefaultLighting = false
        sceneView.antialiasingMode = ExplanationSceneRenderBudget.overlay.antialiasingSamples >= 4
            ? .multisampling4X : .none
        // The playback sample is the clock. This view does not start a display link.
        sceneView.rendersContinuously = false
        sceneView.isPlaying = false
        sceneView.scene?.isPaused = true
        addSubview(sceneView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        sceneView.frame = bounds
    }

    private static func node(_ primitive: OverlayClock3DPrimitive) -> SCNNode? {
        let geometry: SCNGeometry
        switch primitive.shape {
        case "box", "plane":
            geometry = SCNBox(width: CGFloat(primitive.size.x), height: CGFloat(primitive.size.y),
                              length: CGFloat(primitive.size.z), chamferRadius: 0)
        case "sphere":
            let sphere = SCNSphere(radius: CGFloat(primitive.size.x))
            sphere.segmentCount = ExplanationSceneRenderBudget.overlay.radialSegments
            geometry = sphere
        case "cylinder":
            let cylinder = SCNCylinder(radius: CGFloat(primitive.size.x), height: CGFloat(primitive.size.y))
            cylinder.radialSegmentCount = ExplanationSceneRenderBudget.overlay.radialSegments
            geometry = cylinder
        case "cone":
            let cone = SCNCone(topRadius: CGFloat(primitive.size.z), bottomRadius: CGFloat(primitive.size.x),
                               height: CGFloat(primitive.size.y))
            cone.radialSegmentCount = ExplanationSceneRenderBudget.overlay.radialSegments
            geometry = cone
        default:
            return nil
        }
        geometry.materials = [material(color: primitive.color, shade: primitive.shade, metalness: primitive.metalness,
                                       roughness: primitive.roughness, opacity: primitive.opacity)]
        let content = SCNNode(geometry: geometry)
        switch primitive.axis {
        case "x": content.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
        case "z": content.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
        default: break
        }
        let posed = OverlayClock3DPolicy.posedRotation(primitive)
        let node = SCNNode()
        node.addChildNode(content)
        node.position = SCNVector3(Float(primitive.position.x), Float(primitive.position.y), Float(primitive.position.z))
        node.eulerAngles = SCNVector3(Float(posed.x), Float(posed.y), Float(posed.z))
        node.setAccessibilityLabel(primitive.accessibleDescription)
        return node
    }

    private static func marker(_ marker: OverlayClock3DMarker) -> SCNNode {
        let sphere = SCNSphere(radius: CGFloat(marker.radius))
        sphere.segmentCount = 12
        sphere.materials = [material(color: marker.color, shade: marker.shade, metalness: marker.metalness,
                                     roughness: marker.roughness, opacity: 1)]
        let node = SCNNode(geometry: sphere)
        node.position = SCNVector3(Float(marker.position.x), Float(marker.position.y), Float(marker.position.z))
        let direction = SIMD3<Float>(Float(marker.tangent.x), Float(marker.tangent.y), Float(marker.tangent.z))
        if simd_length(direction) > 0.0001 {
            node.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: simd_normalize(direction))
        }
        return node
    }

    private static func material(color: String, shade: Double, metalness: Double, roughness: Double, opacity: Double) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = ExplanationRenderPalette.native(ExplanationColor(rawValue: color) ?? .secondary)
        material.diffuse.intensity = CGFloat(OverlayClock3DHostContract.diffuseIntensity(shade))
        material.metalness.contents = OverlayClock3DHostContract.metalness(metalness)
        material.roughness.contents = OverlayClock3DHostContract.roughness(roughness)
        material.transparency = CGFloat(opacity)
        if opacity < 1 { material.isDoubleSided = true }
        return material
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
        .realityViewCameraControls(.none)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.labels.map(\.text).joined(separator: ", "))
    }

    private static func root(_ snapshot: OverlayClock3DSnapshot) -> Entity {
        let root = Entity()
        let fill = DirectionalLight()
        fill.light.intensity = OverlayClock3DLimits.ambientIntensity * 1000
        fill.look(at: .zero, from: SIMD3<Float>(0, 1, 0.2), relativeTo: nil)
        root.addChild(fill)
        let key = DirectionalLight()
        key.light.intensity = OverlayClock3DLimits.directionalIntensity * 1000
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
        for marker in snapshot.markers {
            root.addChild(sphere(radius: marker.radius, color: marker.color, shade: marker.shade,
                                 metalness: marker.metalness, roughness: marker.roughness, opacity: 1,
                                 position: marker.position))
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
            if primitive.size.z <= 0.0001 {
                mesh = MeshResource.generateCone(height: Float(primitive.size.y), radius: Float(primitive.size.x))
            } else if abs(primitive.size.z - primitive.size.x) <= 0.0001 {
                mesh = MeshResource.generateCylinder(height: Float(primitive.size.y), radius: Float(primitive.size.x))
            } else if let frustum = frustum(bottom: Float(primitive.size.x), top: Float(primitive.size.z), height: Float(primitive.size.y)) {
                mesh = frustum
            } else {
                mesh = MeshResource.generateCone(height: Float(primitive.size.y), radius: Float(primitive.size.x))
            }
        default:
            return nil
        }
        let entity = ModelEntity(mesh: mesh, materials: [finish(color: primitive.color, shade: primitive.shade,
                                                                metalness: primitive.metalness, roughness: primitive.roughness)])
        entity.position = SIMD3(Float(primitive.position.x), Float(primitive.position.y), Float(primitive.position.z))
        let posed = OverlayClock3DPolicy.posedRotation(primitive)
        let pitch = simd_quatf(angle: Float(posed.x), axis: SIMD3(1, 0, 0))
        let yaw = simd_quatf(angle: Float(posed.y), axis: SIMD3(0, 1, 0))
        let roll = simd_quatf(angle: Float(posed.z), axis: SIMD3(0, 0, 1))
        let axis: simd_quatf
        switch primitive.axis {
        case "x": axis = simd_quatf(angle: Float.pi / 2, axis: SIMD3(0, 0, 1))
        case "z": axis = simd_quatf(angle: Float.pi / 2, axis: SIMD3(1, 0, 0))
        default: axis = simd_quatf(angle: 0, axis: SIMD3(0, 1, 0))
        }
        entity.orientation = yaw * pitch * roll * axis
        entity.components.set(OpacityComponent(opacity: Float(primitive.opacity)))
        return entity
    }

    private static func sphere(radius: Double, color: String, shade: Double, metalness: Double, roughness: Double,
                              opacity: Double, position: ExplanationVector3) -> Entity {
        let entity = ModelEntity(mesh: .generateSphere(radius: Float(radius)),
                                 materials: [finish(color: color, shade: shade, metalness: metalness, roughness: roughness)])
        entity.position = SIMD3(Float(position.x), Float(position.y), Float(position.z))
        entity.components.set(OpacityComponent(opacity: Float(opacity)))
        return entity
    }

    private static func finish(color: String, shade: Double, metalness: Double, roughness: Double) -> SimpleMaterial {
        var material = SimpleMaterial()
        let native = ExplanationRenderPalette.native(ExplanationColor(rawValue: color) ?? .secondary)
        material.color = .init(tint: native.withAlphaComponent(OverlayClock3DHostContract.diffuseIntensity(shade)))
        material.roughness = .float(Float(OverlayClock3DHostContract.roughness(roughness)))
        material.metallic = .float(Float(OverlayClock3DHostContract.metalness(metalness)))
        return material
    }

    /// Renderer-owned truncated cone. The model does not supply vertices or a shader.
    private static func frustum(bottom: Float, top: Float, height: Float) -> MeshResource? {
        let sides = 12
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        let lower = -height / 2
        let upper = height / 2
        func ring(_ radius: Float, _ y: Float) {
            for index in 0..<sides {
                let angle = Float(index) / Float(sides) * 2 * .pi
                positions.append(SIMD3(cos(angle) * radius, y, sin(angle) * radius))
            }
        }
        ring(bottom, lower)
        ring(top, upper)
        let bottomCenter = UInt32(positions.count)
        positions.append(SIMD3(0, lower, 0))
        let topCenter = UInt32(positions.count)
        positions.append(SIMD3(0, upper, 0))
        for index in 0..<sides {
            let next = (index + 1) % sides
            let b0 = UInt32(index), b1 = UInt32(next)
            let t0 = UInt32(sides + index), t1 = UInt32(sides + next)
            indices.append(contentsOf: [b0, t0, b1, b1, t0, t1, bottomCenter, b1, b0, topCenter, t0, t1])
        }
        var descriptor = MeshDescriptor(name: "frustum")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }
}
