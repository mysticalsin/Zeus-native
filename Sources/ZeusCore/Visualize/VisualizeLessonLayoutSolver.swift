import Foundation

/// Deterministic 3D contact attachment solver and automatic camera framing solver for Live Lessons L3.
/// Guarantees attached parts touch their host within `VisualizeSceneMetrics.contactTolerance` and
/// computes a camera pose whose `framingFit` is strictly `>= targetFit` (`>= 1.15` by default).
public enum VisualizeLessonLayoutSolver {
    /// Resolves `attachments` in topological dependency order (cycle-safe) so every attached part
    /// sits flush against its host's specified face with `clearance` clamped to prevent floating.
    public static func resolveAttachments(
        parts: [VisualizePartSpec],
        attachments: [VisualizeLessonAttachment]
    ) -> [VisualizePartSpec] {
        guard !attachments.isEmpty, !parts.isEmpty else { return parts }
        var resolved = parts
        var indexByID: [String: Int] = [:]
        for (idx, part) in resolved.enumerated() where indexByID[part.id] == nil {
            indexByID[part.id] = idx
        }
        var attachmentByPart: [String: VisualizeLessonAttachment] = [:]
        for att in attachments {
            guard att.partID != att.hostID,
                  indexByID[att.partID] != nil,
                  indexByID[att.hostID] != nil else { continue }
            attachmentByPart[att.partID] = att
        }

        // Topological pass (with cycle guard) so chained A -> B -> C attachments settle in order.
        var visited: Set<String> = []
        var activeStack: Set<String> = []
        var order: [String] = []

        func visit(_ partID: String) {
            guard !visited.contains(partID), !activeStack.contains(partID) else { return }
            activeStack.insert(partID)
            if let att = attachmentByPart[partID], attachmentByPart[att.hostID] != nil {
                visit(att.hostID)
            }
            activeStack.remove(partID)
            visited.insert(partID)
            if attachmentByPart[partID] != nil {
                order.append(partID)
            }
        }

        for att in attachments {
            visit(att.partID)
        }

        for partID in order {
            guard let att = attachmentByPart[partID],
                  let partIndex = indexByID[att.partID],
                  let hostIndex = indexByID[att.hostID] else { continue }
            let boxes = VisualizeSceneMetrics.worldBoxes(for: resolved)
            guard let hostBox = boxes[resolved[hostIndex].id] else { continue }
            let part = resolved[partIndex]
            let partHalf = VisualizeSceneMetrics.rotatedHalfExtents(of: part)
            let hostCenter = hostBox.center
            // Keep clearance strictly inside contactTolerance when positive so attachment guarantees contact.
            let safeClearance = min(VisualizeSceneMetrics.contactTolerance * 0.5, max(-0.25, att.clearance))
            let newPos: VisualizeVec3
            switch att.face {
            case .posX:
                newPos = VisualizeVec3(x: hostBox.maximum.x + partHalf.x + safeClearance, y: hostCenter.y, z: hostCenter.z)
            case .negX:
                newPos = VisualizeVec3(x: hostBox.minimum.x - partHalf.x - safeClearance, y: hostCenter.y, z: hostCenter.z)
            case .posY:
                newPos = VisualizeVec3(x: hostCenter.x, y: hostBox.maximum.y + partHalf.y + safeClearance, z: hostCenter.z)
            case .negY:
                newPos = VisualizeVec3(x: hostCenter.x, y: hostBox.minimum.y - partHalf.y - safeClearance, z: hostCenter.z)
            case .posZ:
                newPos = VisualizeVec3(x: hostCenter.x, y: hostCenter.y, z: hostBox.maximum.z + partHalf.z + safeClearance)
            case .negZ:
                newPos = VisualizeVec3(x: hostCenter.x, y: hostCenter.y, z: hostBox.minimum.z - partHalf.z - safeClearance)
            }
            resolved[partIndex] = repositioned(part, to: newPos)
        }
        return resolved
    }

    /// Computes a well-framed 3/4 isometric camera looking directly at the assembly's AABB center
    /// so `VisualizeSceneMetrics.measure` reports `framingFit >= targetFit`.
    public static func solveCamera(
        for parts: [VisualizePartSpec],
        elevationDeg: Double = 16,
        azimuthDeg: Double = 18,
        fov: Double = 32,
        targetFit: Double = 1.25
    ) -> VisualizeCameraPose {
        let boxes = Array(VisualizeSceneMetrics.worldBoxes(for: parts).values)
        guard !boxes.isEmpty else { return .defaultPose }

        var minimum = boxes[0].minimum
        var maximum = boxes[0].maximum
        for box in boxes.dropFirst() {
            minimum = VisualizeVec3(x: min(minimum.x, box.minimum.x), y: min(minimum.y, box.minimum.y), z: min(minimum.z, box.minimum.z))
            maximum = VisualizeVec3(x: max(maximum.x, box.maximum.x), y: max(maximum.y, box.maximum.y), z: max(maximum.z, box.maximum.z))
        }
        let center = VisualizeVec3(
            x: (minimum.x + maximum.x) * 0.5,
            y: (minimum.y + maximum.y) * 0.5,
            z: (minimum.z + maximum.z) * 0.5
        )
        let dx = maximum.x - minimum.x
        let dy = maximum.y - minimum.y
        let dz = maximum.z - minimum.z
        let sceneRadius = max(0.25, (dx * dx + dy * dy + dz * dz).squareRoot() * 0.5)

        let safeFov = min(60, max(18, fov.isFinite ? fov : 32))
        let safeFit = max(1.05, min(2.5, targetFit.isFinite ? targetFit : 1.25))
        let halfTan = tan(safeFov * .pi / 360.0)
        let distance = (sceneRadius * safeFit) / max(0.05, halfTan)

        let elevRad = (elevationDeg.isFinite ? min(60, max(-45, elevationDeg)) : 16) * .pi / 180.0
        let azimRad = (azimuthDeg.isFinite ? azimuthDeg : 18) * .pi / 180.0
        let horiz = distance * cos(elevRad)
        let pos = VisualizeVec3(
            x: rounded(center.x + horiz * sin(azimRad)),
            y: rounded(center.y + distance * sin(elevRad)),
            z: rounded(center.z + horiz * cos(azimRad))
        )
        let target = VisualizeVec3(x: rounded(center.x), y: rounded(center.y), z: rounded(center.z))
        return VisualizeCameraPose(position: pos, target: target, fov: safeFov, orthographic: false)
    }

    private static func rounded(_ v: Double) -> Double {
        guard v.isFinite else { return 0 }
        if abs(v) > 1e12 { return v }
        return (v * 1000.0).rounded() / 1000.0
    }

    private static func repositioned(_ part: VisualizePartSpec, to position: VisualizeVec3) -> VisualizePartSpec {
        VisualizePartSpec(
            id: part.id,
            kind: part.kind,
            label: part.label,
            detail: part.detail,
            parent: nil,
            position: position,
            rotation: part.rotation,
            scale: part.scale,
            size: part.size,
            radius: part.radius,
            innerRadius: part.innerRadius,
            length: part.length,
            thickness: part.thickness,
            count: part.count,
            pitch: part.pitch,
            cutAngleDeg: part.cutAngleDeg,
            profile: part.profile,
            tone: part.tone,
            finish: part.finish,
            opacity: part.opacity,
            edgeThresholdDeg: part.edgeThresholdDeg,
            accent: part.accent,
            visibleInVariants: part.visibleInVariants
        )
    }
}
