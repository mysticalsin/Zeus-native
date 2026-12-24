import AppKit
import SceneKit
import SwiftUI
import ZeusCore

/// Native Metal-backed SceneKit host view for Visualize Engine A (3D Physical CAD Studio).
///
/// Features 4-point architectural studio lighting + softbox IBL, damped user orbit drag that cleanly
/// supersedes auto-camera until Reset View or step advance, cycle-safe parent-child hierarchies,
/// progressive part pop-in during NDJSON streaming, live 3D-to-2D callout projection, and zero
/// background spin when paused or occluded.
@MainActor
final class VisualizeSCNHostView: SCNView {
    private struct FocusKey: Equatable {
        let focus: Double
        let accent: Double
        let theme: VisualizeTheme
        let selected: Bool
    }

    private let sceneRoot = SCNScene()
    private let assemblyRoot = SCNNode()
    private let cameraNode = SCNNode()
    private var mountedNodes: [String: SCNNode] = [:]
    private var mountedSpecs: [String: VisualizePartSpec] = [:]
    private var popInProgress: [String: Double] = [:]
    private var lastFocusApplied: [String: FocusKey] = [:]
    private var mountedTheme: VisualizeTheme = .light
    private var lastSceneEpoch: Int = -1
    private var lastCameraRevision: Int = -1
    private var lastCallouts: [VisualizeCalloutSpec] = []
    private var isDisposed = false

    // Orbit camera state (spherical coordinates around cameraTarget)
    private var camTarget = SCNVector3(0, 0.7, 0)
    private var camYaw: Double = 0.75
    private var camPitch: Double = 0.34
    private var camDistance: Double = 9.5
    private var targetCamTarget = SCNVector3(0, 0.7, 0)
    private var targetYaw: Double = 0.75
    private var targetPitch: Double = 0.34
    private var targetDistance: Double = 9.5
    private var userOrbitOverride = false
    private var mouseDownPoint: NSPoint?
    private var lastDragPoint: NSPoint?
    private var didDragSinceMouseDown = false

    var onUserInteract: (() -> Void)?
    var onSelectPart: ((String?) -> Void)?
    var onProjectedAnchors: (([String: VisualizePoint2D]) -> Void)?

    // MARK: Hologram presentation (lessons)

    /// `.hologram`: transparent background, no floor, no cast shadows, drag-to-move on empty space,
    /// grow-in and progressive framing. `.studio`: exactly the regular stage.
    var presentation: VisualizePresentation = .studio {
        didSet {
            guard presentation != oldValue else { return }
            applyPresentation()
        }
    }
    /// Lesson reveal gate: a part whose reveal step is above this has no node. nil = no gate (Studio, samples).
    var revealedThroughStep: Int?
    var revealStepByPart: [String: Int] = [:]
    /// Asked to move the whole panel. Defaults to `window.performDrag(with:)`.
    var onRequestWindowMove: ((NSEvent) -> Void)?
    /// Test seam for the mouse-down hit test; nil uses the real SceneKit hit test.
    var objectHitProvider: ((NSPoint) -> Bool)?
    private var keyLightNode: SCNNode?
    private var needsPartRebuildForPresentation = false
    private var lastFramingPartCount = -1
    private var rightDragLastPoint: NSPoint?

    /// Prevent AppKit's `isMovableByWindowBackground` from hijacking 3D orbit drags.
    override var mouseDownCanMoveWindow: Bool { false }

    /// The first click on an inactive (non-activating) panel orbits or moves; it is not swallowed.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override init(frame frameRect: NSRect, options: [String: Any]? = nil) {
        var opts = options ?? [:]
        opts[SCNView.Option.preferredRenderingAPI.rawValue] = SCNRenderingAPI.metal.rawValue
        super.init(frame: frameRect, options: opts)
        configureStudioScene()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func configureStudioScene() {
        scene = sceneRoot
        antialiasingMode = VisualizeLessonLook.scenePost(for: .studio).antialiasing
        autoenablesDefaultLighting = false
        allowsCameraControl = false
        isPlaying = false
        rendersContinuously = false
        wantsLayer = true

        assemblyRoot.name = "assemblyRoot"
        sceneRoot.rootNode.addChildNode(assemblyRoot)

        // Telephoto architectural CAD lens (26 deg FOV)
        let cam = SCNCamera()
        cam.fieldOfView = 26
        cam.zNear = 0.1
        cam.zFar = 160
        cam.wantsHDR = true
        cam.exposureOffset = 0.05
        cameraNode.camera = cam
        sceneRoot.rootNode.addChildNode(cameraNode)
        pointOfView = cameraNode

        installFourPointLighting()
        applyTheme(.light)
        applyCameraTransform()
    }

    private func installFourPointLighting() {
        let amb = SCNNode()
        amb.light = SCNLight()
        amb.light?.type = .ambient
        amb.light?.intensity = 340
        amb.light?.color = NSColor(srgbRed: 0.96, green: 0.96, blue: 0.98, alpha: 1)
        sceneRoot.rootNode.addChildNode(amb)

        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 1080
        key.light?.color = NSColor(srgbRed: 1.0, green: 0.97, blue: 0.93, alpha: 1)
        key.light?.castsShadow = VisualizeLessonLook.scenePost(for: presentation).castsShadows
        key.light?.shadowRadius = 4.0
        key.light?.shadowSampleCount = 8
        key.light?.shadowColor = NSColor.black.withAlphaComponent(0.22)
        key.eulerAngles = SCNVector3(-0.68, 0.58, 0)
        sceneRoot.rootNode.addChildNode(key)
        keyLightNode = key

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .directional
        fill.light?.intensity = 460
        fill.light?.color = NSColor(srgbRed: 0.86, green: 0.92, blue: 1.0, alpha: 1)
        fill.eulerAngles = SCNVector3(-0.35, -0.92, 0)
        sceneRoot.rootNode.addChildNode(fill)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 520
        rim.light?.color = NSColor.white
        rim.eulerAngles = SCNVector3(-0.42, 2.55, 0)
        sceneRoot.rootNode.addChildNode(rim)
    }

    func applyTheme(_ theme: VisualizeTheme) {
        mountedTheme = theme
        let post = VisualizeLessonLook.scenePost(for: presentation)
        // Hologram: clear background so the object floats over the desktop; the IBL below is kept.
        let bg = presentation == .hologram ? NSColor.clear : VisualizeCADGeometry.nsColor(theme.backdrop)
        backgroundColor = bg
        sceneRoot.background.contents = bg
        sceneRoot.lightingEnvironment.contents = VisualizeCADGeometry.studioSoftboxEnvironment(theme: theme)
        sceneRoot.lightingEnvironment.intensity = theme == .light ? post.environmentIntensityLight : post.environmentIntensityDark
    }

    private func applyPresentation() {
        let post = VisualizeLessonLook.scenePost(for: presentation)
        keyLightNode?.light?.castsShadow = post.castsShadows
        antialiasingMode = post.antialiasing
        cameraNode.camera?.wantsHDR = post.wantsHDR
        cameraNode.camera?.exposureOffset = CGFloat(post.exposureOffset)
        layer?.isOpaque = presentation != .hologram
        applyTheme(mountedTheme)
        needsPartRebuildForPresentation = true
        lastFramingPartCount = -1
        updateTrackingAreas()
    }

    var backgroundAlpha: CGFloat {
        (backgroundColor.usingColorSpace(.sRGB) ?? backgroundColor).alphaComponent
    }

    var sceneBackgroundAlpha: CGFloat {
        guard let color = sceneRoot.background.contents as? NSColor else { return 1 }
        return (color.usingColorSpace(.sRGB) ?? color).alphaComponent
    }

    /// Any mounted floor plate, contact blob or ring. In hologram mode a base mount is only an invisible
    /// transform node, so this is true only when a base mount node actually carries geometry.
    var hasFloorOrShadowGeometry: Bool {
        mountedSpecs.contains { id, spec in
            spec.kind == .baseMount && mountedNodes[id]?.geometry != nil
        }
    }

    var sceneCastsShadows: Bool {
        var casts = false
        sceneRoot.rootNode.enumerateHierarchy { node, stop in
            if node.light?.castsShadow == true {
                casts = true
                stop.pointee = true
            }
        }
        return casts
    }

    func hasNode(forPartID id: String) -> Bool { mountedNodes[id] != nil }
    func node(forPartID id: String) -> SCNNode? { mountedNodes[id] }
    var orbitYaw: Double { camYaw }
    var cameraTargetPosition: SCNVector3 { camTarget }

    /// Whether part `spec` has a node right now: the lesson reveal gate. (A base mount is still mounted in
    /// hologram mode, as an invisible transform node, so its children keep its offset.)
    private func isPartRevealed(_ spec: VisualizePartSpec) -> Bool {
        guard let limit = revealedThroughStep else { return true }
        return (revealStepByPart[spec.id] ?? 0) <= limit
    }

    /// Synchronizes SceneKit nodes with the current streaming scene parts and evaluated physics frame.
    func sync(
        scene specScene: VisualizeScene,
        frame: VisualizeEvaluatedFrame,
        theme: VisualizeTheme,
        sceneEpoch: Int,
        cameraRevision: Int,
        isPlaying playing: Bool,
        dt: Double,
        selectedPartID: String? = nil
    ) {
        guard !isDisposed else { return }
        let clampedDT = min(0.1, max(0.0, dt.isFinite ? dt : 0))
        lastCallouts = frame.callouts

        let epochChanged = (sceneEpoch != lastSceneEpoch)
        let lastCameraRevisionBeforeSync = lastCameraRevision
        if epochChanged {
            lastSceneEpoch = sceneEpoch
            lastCameraRevision = cameraRevision
            userOrbitOverride = false
            popInProgress.removeAll()
            lastFocusApplied.removeAll()
        }

        if theme != mountedTheme {
            applyTheme(theme)
            rebuildAllParts(for: specScene, theme: theme)
        } else if needsPartRebuildForPresentation {
            needsPartRebuildForPresentation = false
            rebuildAllParts(for: specScene, theme: theme)
        } else {
            reconcileParts(for: specScene, theme: theme)
        }
        let cameraPoseChanged = epochChanged || cameraRevision != lastCameraRevisionBeforeSync

        if epochChanged {
            setTargetCameraPose(frame.camera, snap: true)
        } else if cameraRevision != lastCameraRevision {
            let isInitialPose = (lastCameraRevision < 0)
            lastCameraRevision = cameraRevision
            userOrbitOverride = false
            setTargetCameraPose(frame.camera, snap: frame.reducedMotion || isInitialPose)
        }

        if presentation == .hologram, !userOrbitOverride {
            applyProgressiveFraming(for: specScene, fieldOfView: frame.camera.fov, forced: cameraPoseChanged, snap: frame.reducedMotion)
        }

        // Smooth exponential camera tween strictly when dt > 0 (never double-step on dt == 0)
        if !userOrbitOverride {
            if frame.reducedMotion {
                camTarget = targetCamTarget
                camYaw = targetYaw
                camPitch = targetPitch
                camDistance = targetDistance
            } else if clampedDT > 0 {
                let k = VisualizeMotionMath.expSmoothFactor(dt: clampedDT, speed: presentation == .hologram ? 5.0 : 6.5)
                camTarget.x += (targetCamTarget.x - camTarget.x) * CGFloat(k)
                camTarget.y += (targetCamTarget.y - camTarget.y) * CGFloat(k)
                camTarget.z += (targetCamTarget.z - camTarget.z) * CGFloat(k)
                camYaw += shortestAngleDelta(from: camYaw, to: targetYaw) * k
                camPitch += (targetPitch - camPitch) * k
                camDistance += (targetDistance - camDistance) * k
            }
        }
        cameraNode.camera?.fieldOfView = CGFloat(frame.camera.fov)
        cameraNode.camera?.usesOrthographicProjection = frame.camera.orthographic
        applyCameraTransform()

        // Apply live per-part transforms, rotor spins, volumetrics, pop-in reveal, and cached Dim & Illuminate
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for spec in specScene.parts {
            guard let node = mountedNodes[spec.id],
                  let state = frame.partStates[spec.id] else { continue }
            node.isHidden = !state.visible
            guard state.visible else { continue }

            let reveal: Double
            let isHologram = presentation == .hologram
            if frame.reducedMotion {
                reveal = 1.0
                popInProgress[spec.id] = 1.0
                if isHologram { node.opacity = 1 }
            } else if isHologram {
                // Lesson grow-in: 300 ms, scale 0.85 to 1, opacity 0 to 1, ease-out.
                let cur = popInProgress[spec.id] ?? 1.0
                let next = clampedDT > 0 ? min(1.0, cur + clampedDT / VisualizeLessonLook.growInDuration) : cur
                popInProgress[spec.id] = next
                let eased = VisualizeMotionMath.easeOut(next)
                reveal = VisualizeLessonLook.growInStartScale + (1 - VisualizeLessonLook.growInStartScale) * eased
                node.opacity = CGFloat(eased)
            } else {
                let cur = popInProgress[spec.id] ?? 1.0
                let next = clampedDT > 0 ? min(1.0, cur + clampedDT * 3.8) : cur
                popInProgress[spec.id] = next
                reveal = 0.88 + 0.12 * VisualizeMotionMath.easeOut(next)
            }

            node.position = VisualizeCADGeometry.scnVec(state.position)
            node.eulerAngles = VisualizeCADGeometry.scnVec(state.rotation)
            node.scale = SCNVector3(
                CGFloat(state.scale.x * reveal),
                CGFloat(state.scale.y * reveal),
                CGFloat(state.scale.z * reveal)
            )

            // Continuous spin on rotors/wheels/gears strictly while playing and dt > 0 (never while paused settling!)
            if playing && !frame.reducedMotion && clampedDT > 0
                && (abs(state.spinVelocity.x) > 1e-4 || abs(state.spinVelocity.y) > 1e-4 || abs(state.spinVelocity.z) > 1e-4) {
                let spinner = node.childNode(withName: "spinGroup", recursively: true) ?? node
                spinner.eulerAngles.x += CGFloat(state.spinVelocity.x * clampedDT)
                spinner.eulerAngles.y += CGFloat(state.spinVelocity.y * clampedDT)
                spinner.eulerAngles.z += CGFloat(state.spinVelocity.z * clampedDT)
            }

            if spec.kind.isVolumetric || spec.kind == .combustorRing {
                VisualizeCADGeometry.updateVolumetric(
                    node: node,
                    kind: spec.kind,
                    time: frame.time,
                    intensity: state.intensity,
                    fill: state.fill,
                    reducedMotion: frame.reducedMotion
                )
            } else {
                let isSelected = (selectedPartID == spec.id)
                let effFocus = isSelected ? 1.0 : state.focusWeight
                let effAccent = isSelected ? 1.0 : state.accentWeight
                let focusKey = FocusKey(focus: effFocus, accent: effAccent, theme: theme, selected: isSelected)
                if lastFocusApplied[spec.id] != focusKey {
                    lastFocusApplied[spec.id] = focusKey
                    VisualizeCADGeometry.applyFocusStyling(
                        to: node,
                        spec: spec,
                        theme: theme,
                        focusWeight: effFocus,
                        accentWeight: effAccent
                    )
                }
            }
        }
        SCNTransaction.commit()

        projectCalloutAnchors()
    }

    var mountedPartCount: Int { mountedNodes.count }

    /// Resolves any SceneKit child node from a 3D hitTest back up to its owning mounted `VisualizePartSpec.id`.
    func partID(forHitNode node: SCNNode?) -> String? {
        var cursor = node
        while let current = cursor {
            if let name = current.name, mountedNodes[name] === current {
                return name
            }
            cursor = current.parent
        }
        return nil
    }

    /// Selects the closest solid CAD part from an ordered list of hit nodes, falling back to a volumetric
    /// envelope (such as `airVolume` or `jetPlume`) only when no solid structural part lies beneath the click.
    func preferredPartID(forHitNodes nodes: [SCNNode]) -> String? {
        var firstVolumetric: String?
        for hitNode in nodes {
            guard let id = partID(forHitNode: hitNode) else { continue }
            if mountedSpecs[id]?.kind.isVolumetric == true {
                if firstVolumetric == nil { firstVolumetric = id }
            } else {
                return id
            }
        }
        return firstVolumetric
    }

    func dispose() {
        guard !isDisposed else { return }
        isDisposed = true
        isPlaying = false
        rendersContinuously = false
        onUserInteract = nil
        onSelectPart = nil
        onProjectedAnchors = nil
        onRequestWindowMove = nil
        objectHitProvider = nil
        for node in mountedNodes.values {
            node.enumerateHierarchy { child, _ in
                child.geometry?.materials = []
                child.geometry = nil
            }
            node.removeFromParentNode()
        }
        mountedNodes.removeAll()
        mountedSpecs.removeAll()
        popInProgress.removeAll()
        lastFocusApplied.removeAll()
        lastCallouts.removeAll()
        pointOfView = nil
        sceneRoot.lightingEnvironment.contents = nil
        sceneRoot.background.contents = nil
        scene = nil
    }

    // MARK: - Part Reconciliation (Cycle-Safe)

    private func reconcileParts(for specScene: VisualizeScene, theme: VisualizeTheme) {
        let visibleParts = specScene.parts.filter(isPartRevealed)
        let wantedIDs = Set(visibleParts.map(\.id))
        for id in Array(mountedNodes.keys) where !wantedIDs.contains(id) {
            mountedNodes[id]?.removeFromParentNode()
            mountedNodes.removeValue(forKey: id)
            mountedSpecs.removeValue(forKey: id)
            popInProgress.removeValue(forKey: id)
            lastFocusApplied.removeValue(forKey: id)
        }
        let materialProvider: ((VisualizePartSpec, VisualizeTheme, Bool) -> SCNMaterial)? =
            specScene.header.mode == .lesson ? { VisualizeLessonLook.material(for: $0, theme: $1, doubleSided: $2) } : nil
        for spec in visibleParts {
            if let existing = mountedSpecs[spec.id], existing == spec { continue }
            mountedNodes[spec.id]?.removeFromParentNode()
            let node: SCNNode
            if presentation == .hologram, spec.kind == .baseMount {
                // No floor in the hologram: keep only the transform, so parts parented to the mount still sit right.
                node = SCNNode()
                node.name = spec.id
                node.position = VisualizeCADGeometry.scnVec(spec.position)
                node.eulerAngles = VisualizeCADGeometry.scnVec(spec.rotation)
                node.scale = VisualizeCADGeometry.scnVec(spec.scale)
            } else {
                node = VisualizeCADGeometry.buildNode(for: spec, theme: theme, materialProvider: materialProvider)
            }
            mountedNodes[spec.id] = node
            mountedSpecs[spec.id] = spec
            popInProgress[spec.id] = 0.0
            lastFocusApplied.removeValue(forKey: spec.id)
            assemblyRoot.addChildNode(node)
        }
        // Wire parent-child hierarchy safely: prevent self-parenting or cycles from malformed LLM JSON
        for spec in visibleParts {
            guard let node = mountedNodes[spec.id] else { continue }
            var candidateParent = spec.parent.flatMap { mountedNodes[$0] } ?? assemblyRoot
            var ancestor: SCNNode? = candidateParent
            while let current = ancestor {
                if current === node {
                    candidateParent = assemblyRoot
                    break
                }
                ancestor = current.parent
            }
            if node.parent !== candidateParent {
                node.removeFromParentNode()
                candidateParent.addChildNode(node)
            }
        }
    }

    private func rebuildAllParts(for specScene: VisualizeScene, theme: VisualizeTheme) {
        mountedNodes.values.forEach { $0.removeFromParentNode() }
        mountedNodes.removeAll()
        mountedSpecs.removeAll()
        lastFocusApplied.removeAll()
        reconcileParts(for: specScene, theme: theme)
    }

    // MARK: - Callout Anchor Projection

    private func projectCalloutAnchors() {
        guard !isDisposed, let report = onProjectedAnchors else { return }
        if lastCallouts.isEmpty || bounds.width <= 10 || bounds.height <= 10 {
            report([:])
            return
        }
        var projected: [String: VisualizePoint2D] = [:]
        for c in lastCallouts {
            if let targetNode = mountedNodes[c.target] {
                let worldPos = targetNode.worldPosition
                let p = projectPoint(worldPos)
                let x = Double(p.x)
                let y = Double(bounds.height - p.y)
                if x.isFinite, y.isFinite {
                    projected[c.target] = VisualizePoint2D(x: x, y: y)
                }
            }
        }
        report(projected)
    }

    // MARK: - Camera Math & User Orbit Controls

    private func setTargetCameraPose(_ pose: VisualizeCameraPose, snap: Bool) {
        let tgt = VisualizeCADGeometry.scnVec(pose.target)
        let dx = pose.position.x - pose.target.x
        let dy = pose.position.y - pose.target.y
        let dz = pose.position.z - pose.target.z
        let dist = max(1.8, sqrt(dx * dx + dy * dy + dz * dz))
        let pitch = max(-1.15, min(1.35, asin(max(-0.98, min(0.98, dy / dist)))))
        let yaw = atan2(dx, dz)

        targetCamTarget = tgt
        targetYaw = yaw
        targetPitch = pitch
        targetDistance = dist

        if snap {
            camTarget = tgt
            camYaw = yaw
            camPitch = pitch
            camDistance = dist
        }
    }

    private func applyCameraTransform() {
        let cp = cos(camPitch)
        let x = Double(camTarget.x) + camDistance * cp * sin(camYaw)
        let y = Double(camTarget.y) + camDistance * sin(camPitch)
        let z = Double(camTarget.z) + camDistance * cp * cos(camYaw)
        cameraNode.position = SCNVector3(CGFloat(x), CGFloat(y), CGFloat(z))
        cameraNode.look(at: camTarget)
    }

    private func shortestAngleDelta(from a: Double, to b: Double) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: .pi * 2)
        if delta > .pi { delta -= .pi * 2 }
        if delta < -.pi { delta += .pi * 2 }
        return delta
    }

    // MARK: - Progressive framing (hologram)

    /// Frames the bounding sphere of the parts revealed so far. Yaw and pitch come from the beat's
    /// camera; the target and distance follow the revealed parts, so the view starts close and pulls
    /// back as the mechanism builds. Suspended while the user has taken the camera (`userOrbitOverride`).
    private func applyProgressiveFraming(for specScene: VisualizeScene, fieldOfView: Double, forced: Bool, snap: Bool) {
        let revealedParts = specScene.parts.filter { isPartRevealed($0) && !($0.kind == .baseMount && presentation == .hologram) }
        guard forced || revealedParts.count != lastFramingPartCount else { return }
        lastFramingPartCount = revealedParts.count
        guard let sphere = VisualizeProgressiveFraming.boundingSphere(of: revealedParts) else { return }
        let distance = max(2.2, min(40, VisualizeProgressiveFraming.cameraDistance(radius: sphere.radius, fieldOfViewDegrees: fieldOfView)))
        targetCamTarget = VisualizeCADGeometry.scnVec(sphere.center)
        targetDistance = distance
        if snap {
            camTarget = targetCamTarget
            camDistance = targetDistance
        }
    }

    // MARK: - Pointer routing

    private func gestureModifiers(_ event: NSEvent) -> VisualizePointerGesture.Modifiers {
        var modifiers: VisualizePointerGesture.Modifiers = []
        if event.modifierFlags.contains(.option) { modifiers.insert(.option) }
        if event.modifierFlags.contains(.shift) { modifiers.insert(.shift) }
        if event.modifierFlags.contains(.control) { modifiers.insert(.control) }
        if event.modifierFlags.contains(.command) { modifiers.insert(.command) }
        return modifiers
    }

    /// True when no solid part of the model lies under `point`. Volumetric envelopes (air, plume) do not
    /// count, so the translucent flow around an engine still drags the window.
    func isEmptyStageSpace(at point: NSPoint) -> Bool {
        guard !isDisposed else { return true }
        // Test seam: lets a test decide what is under the pointer without a rendered frame.
        if let objectHitProvider { return !objectHitProvider(point) }
        let hits = hitTest(point, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .ignoreHiddenNodes: true,
        ])
        for hit in hits {
            guard let id = partID(forHitNode: hit.node) else { continue }
            if mountedSpecs[id]?.kind.isVolumetric != true { return false }
        }
        return true
    }

    /// What a plain left drag starting at `point` does: orbit on the model, move the window elsewhere.
    func leftDragAction(at point: NSPoint, modifiers: VisualizePointerGesture.Modifiers) -> VisualizePointerGesture.Action {
        VisualizePointerGesture.action(
            button: .left,
            modifiers: modifiers,
            overHandle: false,
            overObject: !isEmptyStageSpace(at: point)
        )
    }

    private func requestWindowMove(with event: NSEvent) {
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        if let onRequestWindowMove {
            onRequestWindowMove(event)
        } else {
            // performDrag runs AppKit's own move loop and consumes the matching mouse-up.
            window?.performDrag(with: event)
        }
    }

    /// Clicking the object or empty space must not make the (non-activating) hologram panel key.
    override var needsPanelToBecomeKey: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self {
            removeTrackingArea(area)
        }
        // `.activeAlways`: the hologram panel never activates the app, and cursor feedback must still work.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    /// Open hand over empty space says "drag to move". Over the model the hologram shows a rotate cursor
    /// (drag rotates); Studio keeps the arrow (drag rotates, click selects). Option moves from anywhere.
    override func mouseMoved(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil), event: event)
    }

    override func mouseEntered(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil), event: event)
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
    }

    private func updateCursor(at point: NSPoint, event: NSEvent) {
        if isEmptyStageSpace(at: point) || (presentation == .hologram && event.modifierFlags.contains(.option)) {
            NSCursor.openHand.set()
        } else if presentation == .hologram {
            VisualizeHologramCursors.rotate.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if leftDragAction(at: pt, modifiers: gestureModifiers(event)) == .moveWindow {
            mouseDownPoint = nil
            lastDragPoint = nil
            didDragSinceMouseDown = false
            let originBeforeDrag = window?.frame.origin
            requestWindowMove(with: event)
            // A click on empty space without moving still clears the part selection, as before.
            if window?.frame.origin == originBeforeDrag {
                onSelectPart?(nil)
            }
            return
        }
        mouseDownPoint = pt
        lastDragPoint = pt
        didDragSinceMouseDown = false
    }

    override func rightMouseDown(with event: NSEvent) {
        rightDragLastPoint = convert(event.locationInWindow, from: nil)
    }

    override func rightMouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        defer { rightDragLastPoint = point }
        guard let previous = rightDragLastPoint, bounds.height > 1 else { return }
        userOrbitOverride = true
        onUserInteract?()
        let fieldOfViewRadians = Double(cameraNode.camera?.fieldOfView ?? 30) * .pi / 180
        let worldUnitsPerPoint = 2 * camDistance * tan(fieldOfViewRadians / 2) / Double(bounds.height)
        let deltaX = Double(point.x - previous.x) * worldUnitsPerPoint
        let deltaY = Double(point.y - previous.y) * worldUnitsPerPoint
        let right = cameraNode.simdWorldRight
        let up = cameraNode.simdWorldUp
        // The picture follows the pointer, so the camera target moves the other way.
        camTarget.x -= CGFloat(Double(right.x) * deltaX + Double(up.x) * deltaY)
        camTarget.y -= CGFloat(Double(right.y) * deltaX + Double(up.y) * deltaY)
        camTarget.z -= CGFloat(Double(right.z) * deltaX + Double(up.z) * deltaY)
        targetCamTarget = camTarget
        applyCameraTransform()
        projectCalloutAnchors()
        needsDisplay = true
    }

    override func rightMouseUp(with event: NSEvent) {
        rightDragLastPoint = nil
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        defer { lastDragPoint = pt }
        guard let prev = lastDragPoint else { return }
        if !didDragSinceMouseDown, let down = mouseDownPoint {
            let dist = hypot(Double(pt.x - down.x), Double(pt.y - down.y))
            if dist < 3.5 { return }
            didDragSinceMouseDown = true
            userOrbitOverride = true
            onUserInteract?()
        }
        let dx = Double(pt.x - prev.x)
        let dy = Double(pt.y - prev.y)
        camYaw -= dx * 0.009
        camPitch = max(-1.1, min(1.38, camPitch - dy * 0.008))
        applyCameraTransform()
        projectCalloutAnchors()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let hadDown = (mouseDownPoint != nil)
        let wasDrag = didDragSinceMouseDown
        mouseDownPoint = nil
        lastDragPoint = nil
        didDragSinceMouseDown = false
        guard hadDown, !wasDrag, !isDisposed else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let hits = hitTest(pt, options: [
            .searchMode: SCNHitTestSearchMode.all.rawValue,
            .ignoreHiddenNodes: true,
        ])
        let matchedID = preferredPartID(forHitNodes: hits.map(\.node))
        onSelectPart?(matchedID)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = Double(event.scrollingDeltaY)
        guard delta.isFinite, abs(delta) > 0.01 else { return }
        userOrbitOverride = true
        onUserInteract?()
        camDistance = max(2.2, min(28.0, camDistance * (1.0 - delta * 0.012)))
        applyCameraTransform()
        projectCalloutAnchors()
        needsDisplay = true
    }
}

/// SwiftUI wrapper bridging `VisualizeSCNHostView` with `VisualizeStageView`'s display-synchronized tick.
struct VisualizeEngineAView: NSViewRepresentable {
    let scene: VisualizeScene
    let frame: VisualizeEvaluatedFrame
    let theme: VisualizeTheme
    let sceneEpoch: Int
    let cameraRevision: Int
    let isPlaying: Bool
    let dt: Double
    let selectedPartID: String?
    let onUserInteract: () -> Void
    let onSelectPart: (String?) -> Void
    let onProjectedAnchors: ([String: VisualizePoint2D]) -> Void
    var presentation: VisualizePresentation = .studio
    var revealedThroughStep: Int?
    var revealStepByPart: [String: Int] = [:]
    var onRequestWindowMove: ((NSEvent) -> Void)?

    private func configureHologramInputs(_ view: VisualizeSCNHostView) {
        view.presentation = presentation
        view.revealedThroughStep = revealedThroughStep
        view.revealStepByPart = revealStepByPart
        view.onRequestWindowMove = onRequestWindowMove
    }

    func makeNSView(context: Context) -> VisualizeSCNHostView {
        let view = VisualizeSCNHostView(frame: .zero)
        view.onUserInteract = onUserInteract
        view.onSelectPart = onSelectPart
        view.onProjectedAnchors = onProjectedAnchors
        configureHologramInputs(view)
        view.sync(
            scene: scene,
            frame: frame,
            theme: theme,
            sceneEpoch: sceneEpoch,
            cameraRevision: cameraRevision,
            isPlaying: isPlaying,
            dt: dt,
            selectedPartID: selectedPartID
        )
        return view
    }

    func updateNSView(_ nsView: VisualizeSCNHostView, context: Context) {
        nsView.onUserInteract = onUserInteract
        nsView.onSelectPart = onSelectPart
        nsView.onProjectedAnchors = onProjectedAnchors
        configureHologramInputs(nsView)
        nsView.sync(
            scene: scene,
            frame: frame,
            theme: theme,
            sceneEpoch: sceneEpoch,
            cameraRevision: cameraRevision,
            isPlaying: isPlaying,
            dt: dt,
            selectedPartID: selectedPartID
        )
    }

    static func dismantleNSView(_ nsView: VisualizeSCNHostView, coordinator: ()) {
        nsView.dispose()
    }
}


/// Cursors for the hologram panel. macOS has no public rotate cursor, so one is drawn from an SF Symbol.
@MainActor
enum VisualizeHologramCursors {
    static let rotate: NSCursor = {
        func glyph(_ color: NSColor) -> NSImage? {
            let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            return NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "Rotate")?
                .withSymbolConfiguration(configuration)
        }
        guard let dark = glyph(.black), let light = glyph(.white) else { return .crosshair }
        let size = NSSize(width: 22, height: 22)
        // A white halo under a dark glyph reads on any desktop.
        let image = NSImage(size: size, flipped: false) { rect in
            light.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            dark.draw(in: rect.insetBy(dx: 2, dy: 2), from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }()
}
