import Foundation

/// Pure scene quality measurements for lessons: part and triangle budgets, parts that float or
/// poke through a housing, glass enclosures, motion, camera framing and per-beat part counts.
///
/// The geometry is an estimate (an axis-aligned box per part, from the same size, radius and
/// length fields the SceneKit builders read), good enough to catch a scene a model got wrong
/// without a renderer. It runs on Linux, so budgets are enforced in the portable gate.
public enum VisualizeSceneMetrics {
    public static let triangleBudget = 600_000
    /// How far a box may poke out of a housing wall before it counts as escaping.
    public static let escapeTolerance = 0.15
    /// How far apart two boxes may be and still count as touching.
    public static let contactTolerance = 0.05

    public struct Report: Equatable, Sendable {
        public var partCount: Int
        public var estimatedTriangles: Int
        /// Parts (not volumetric fields) that touch no other part and have no parent.
        public var floatingParts: [String]
        /// Parts mostly inside a housing that stick out through its wall.
        public var escapingParts: [String]
        /// Glass or transparent housings that hold at least one part (budget: 0).
        public var glassEnclosures: [String]
        /// Parts that move: driven by a rig binding, or a kind that moves by default.
        public var motionParts: [String]
        /// Visible half-height at the target distance over the scene radius; >= 1 means it fits.
        public var framingFit: Double
        /// JSON objects the parser dropped (malformed, duplicate or over a bound).
        public var skippedLines: Int
        /// Parts introduced at each beat (index = beat); a Studio scene has everything at beat 0.
        public var partsPerBeat: [Int]

        public var isWithinTriangleBudget: Bool { estimatedTriangles <= VisualizeSceneMetrics.triangleBudget }
    }

    public static func measure(_ scene: VisualizeScene, skippedLines: Int = 0) -> Report {
        let boxes = worldBoxes(for: scene.parts)

        let floating = floatingPartIDs(parts: scene.parts, boxes: boxes)
        let (escaping, glassEnclosures) = enclosureFindings(parts: scene.parts, boxes: boxes)
        let motion = motionPartIDs(scene: scene)

        let beatCount = max(1, scene.steps.count)
        var partsPerBeat = Array(repeating: 0, count: beatCount)
        for part in scene.parts {
            let beat = min(max(scene.revealStepByPart[part.id] ?? 0, 0), beatCount - 1)
            partsPerBeat[beat] += 1
        }

        return Report(
            partCount: scene.parts.count,
            estimatedTriangles: scene.parts.reduce(0) { $0 + estimatedTriangles(for: $1) },
            floatingParts: floating,
            escapingParts: escaping,
            glassEnclosures: glassEnclosures,
            motionParts: motion,
            framingFit: framingFit(boxes: Array(boxes.values), camera: scene.header.camera ?? .defaultPose),
            skippedLines: skippedLines,
            partsPerBeat: partsPerBeat
        )
    }

    // MARK: - Boxes

    struct Box: Equatable {
        var minimum: VisualizeVec3
        var maximum: VisualizeVec3

        var center: VisualizeVec3 {
            VisualizeVec3(x: (minimum.x + maximum.x) / 2, y: (minimum.y + maximum.y) / 2, z: (minimum.z + maximum.z) / 2)
        }

        var volume: Double {
            max(maximum.x - minimum.x, 1e-6) * max(maximum.y - minimum.y, 1e-6) * max(maximum.z - minimum.z, 1e-6)
        }

        func expanded(by amount: Double) -> Box {
            Box(
                minimum: VisualizeVec3(x: minimum.x - amount, y: minimum.y - amount, z: minimum.z - amount),
                maximum: VisualizeVec3(x: maximum.x + amount, y: maximum.y + amount, z: maximum.z + amount)
            )
        }

        func intersects(_ other: Box) -> Bool {
            minimum.x <= other.maximum.x && maximum.x >= other.minimum.x
                && minimum.y <= other.maximum.y && maximum.y >= other.minimum.y
                && minimum.z <= other.maximum.z && maximum.z >= other.minimum.z
        }

        func intersectionVolume(with other: Box) -> Double {
            let dx = min(maximum.x, other.maximum.x) - max(minimum.x, other.minimum.x)
            let dy = min(maximum.y, other.maximum.y) - max(minimum.y, other.minimum.y)
            let dz = min(maximum.z, other.maximum.z) - max(minimum.z, other.minimum.z)
            guard dx > 0, dy > 0, dz > 0 else { return 0 }
            return dx * dy * dz
        }

        func isInside(_ outer: Box, tolerance: Double) -> Bool {
            minimum.x >= outer.minimum.x - tolerance && maximum.x <= outer.maximum.x + tolerance
                && minimum.y >= outer.minimum.y - tolerance && maximum.y <= outer.maximum.y + tolerance
                && minimum.z >= outer.minimum.z - tolerance && maximum.z <= outer.maximum.z + tolerance
        }
    }

    static func worldBoxes(for parts: [VisualizePartSpec]) -> [String: Box] {
        let partsByID = Dictionary(parts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var boxes: [String: Box] = [:]
        for part in parts {
            let halfExtents = rotatedHalfExtents(of: part)
            let center = worldCenter(of: part, partsByID: partsByID)
            boxes[part.id] = Box(
                minimum: VisualizeVec3(x: center.x - halfExtents.x, y: center.y - halfExtents.y, z: center.z - halfExtents.z),
                maximum: VisualizeVec3(x: center.x + halfExtents.x, y: center.y + halfExtents.y, z: center.z + halfExtents.z)
            )
        }
        return boxes
    }

    /// A part's position is local to its parent; applies parent scale and Euler Z * Y * X rotation along the
    /// ancestor chain (cycle-safe).
    private static func worldCenter(of part: VisualizePartSpec, partsByID: [String: VisualizePartSpec]) -> VisualizeVec3 {
        var center = part.position
        var visitedIDs: Set<String> = [part.id]
        var nextParentID = part.parent
        while let parentID = nextParentID, !visitedIDs.contains(parentID), let parent = partsByID[parentID] {
            visitedIDs.insert(parentID)
            let sx = parent.scale.x.isFinite ? parent.scale.x : 1
            let sy = parent.scale.y.isFinite ? parent.scale.y : 1
            let sz = parent.scale.z.isFinite ? parent.scale.z : 1
            let scaled = VisualizeVec3(x: center.x * sx, y: center.y * sy, z: center.z * sz)
            let rotated = rotateEulerZYX(scaled, by: parent.rotation)
            center = VisualizeVec3(
                x: rotated.x + parent.position.x,
                y: rotated.y + parent.position.y,
                z: rotated.z + parent.position.z
            )
            nextParentID = parent.parent
        }
        return center
    }

    private static func rotateEulerZYX(_ v: VisualizeVec3, by rot: VisualizeVec3) -> VisualizeVec3 {
        let rx = rot.x.isFinite ? rot.x : 0
        let ry = rot.y.isFinite ? rot.y : 0
        let rz = rot.z.isFinite ? rot.z : 0
        if rx == 0 && ry == 0 && rz == 0 { return v }
        let (sinX, cosX) = (sin(rx), cos(rx))
        let (sinY, cosY) = (sin(ry), cos(ry))
        let (sinZ, cosZ) = (sin(rz), cos(rz))
        let r00 = cosZ * cosY
        let r01 = cosZ * sinY * sinX - sinZ * cosX
        let r02 = cosZ * sinY * cosX + sinZ * sinX
        let r10 = sinZ * cosY
        let r11 = sinZ * sinY * sinX + cosZ * cosX
        let r12 = sinZ * sinY * cosX - cosZ * sinX
        let r20 = -sinY
        let r21 = cosY * sinX
        let r22 = cosY * cosX
        return VisualizeVec3(
            x: r00 * v.x + r01 * v.y + r02 * v.z,
            y: r10 * v.x + r11 * v.y + r12 * v.z,
            z: r20 * v.x + r21 * v.y + r22 * v.z
        )
    }

    /// Half extents of the part's local box, before rotation. Round kinds are cylinders along local Y.
    static func localHalfExtents(of part: VisualizePartSpec) -> VisualizeVec3 {
        func cylinder(radius: Double, length: Double) -> VisualizeVec3 {
            VisualizeVec3(x: radius, y: length / 2, z: radius)
        }
        func halfSize(minimum: VisualizeVec3) -> VisualizeVec3 {
            VisualizeVec3(
                x: max(part.size.x, minimum.x) / 2,
                y: max(part.size.y, minimum.y) / 2,
                z: max(part.size.z, minimum.z) / 2
            )
        }
        switch part.kind {
        case .gear: return cylinder(radius: part.radius ?? 0.48, length: part.thickness ?? 0.16)
        case .bladeRing: return cylinder(radius: part.radius ?? 0.65, length: part.length ?? 0.22)
        case .forgedWheel: return cylinder(radius: part.radius ?? 0.36, length: part.thickness ?? 0.24)
        case .combustorRing: return cylinder(radius: part.radius ?? 0.48, length: part.length ?? 0.5)
        case .curvedRim: return cylinder(radius: part.radius ?? 0.5, length: part.thickness ?? 0.1)
        case .torus: return cylinder(radius: part.radius ?? 0.5, length: part.thickness ?? 0.3)
        case .cutawayCylinder:
            return cylinder(radius: part.radius ?? max(0.2, part.size.x * 0.5), length: part.length ?? max(0.3, part.size.y))
        case .shaft: return cylinder(radius: part.radius ?? 0.1, length: part.length ?? max(0.5, part.size.y))
        case .pipe: return cylinder(radius: part.radius ?? 0.05, length: part.length ?? 1.4)
        case .strut: return cylinder(radius: part.radius ?? 0.045, length: part.length ?? max(0.3, part.size.y))
        case .spring: return cylinder(radius: part.radius ?? 0.24, length: part.length ?? 1.1)
        case .pistonPlunger: return cylinder(radius: part.radius ?? 0.2, length: part.length ?? max(0.3, part.size.y))
        case .jetPlume: return cylinder(radius: part.radius ?? 0.22, length: part.length ?? 1.4)
        case .cone, .mistCone: return cylinder(radius: part.radius ?? 0.5, length: part.length ?? max(0.3, part.size.y))
        case .sphere:
            let radius = part.radius ?? max(0.1, part.size.x / 2)
            return VisualizeVec3(x: radius, y: radius, z: radius)
        case .loftedShell, .carBody: return halfSize(minimum: VisualizeVec3(x: 0.4, y: 0.25, z: 0.3))
        case .boxPlate: return halfSize(minimum: VisualizeVec3(x: 0.05, y: 0.04, z: 0.05))
        case .airVolume: return halfSize(minimum: VisualizeVec3(x: 0.6, y: 0.25, z: 0.4))
        default: return halfSize(minimum: VisualizeVec3(x: 0.05, y: 0.05, z: 0.05))
        }
    }

    /// Half extents of the axis-aligned box around the rotated, scaled part (Euler Z * Y * X).
    static func rotatedHalfExtents(of part: VisualizePartSpec) -> VisualizeVec3 {
        let local = localHalfExtents(of: part)
        let halfX = local.x * abs(part.scale.x.isFinite ? part.scale.x : 1)
        let halfY = local.y * abs(part.scale.y.isFinite ? part.scale.y : 1)
        let halfZ = local.z * abs(part.scale.z.isFinite ? part.scale.z : 1)

        let rx = part.rotation.x.isFinite ? part.rotation.x : 0
        let ry = part.rotation.y.isFinite ? part.rotation.y : 0
        let rz = part.rotation.z.isFinite ? part.rotation.z : 0
        let (sinX, cosX) = (sin(rx), cos(rx))
        let (sinY, cosY) = (sin(ry), cos(ry))
        let (sinZ, cosZ) = (sin(rz), cos(rz))
        // Rows of R = Rz * Ry * Rx.
        let rows: [[Double]] = [
            [cosZ * cosY, cosZ * sinY * sinX - sinZ * cosX, cosZ * sinY * cosX + sinZ * sinX],
            [sinZ * cosY, sinZ * sinY * sinX + cosZ * cosX, sinZ * sinY * cosX - cosZ * sinX],
            [-sinY, cosY * sinX, cosY * cosX],
        ]
        func extent(_ row: [Double]) -> Double {
            abs(row[0]) * halfX + abs(row[1]) * halfY + abs(row[2]) * halfZ
        }
        return VisualizeVec3(x: extent(rows[0]), y: extent(rows[1]), z: extent(rows[2]))
    }

    // MARK: - Findings

    private static func floatingPartIDs(parts: [VisualizePartSpec], boxes: [String: Box]) -> [String] {
        guard parts.count > 1 else { return [] }
        return parts.compactMap { part in
            guard !part.kind.isVolumetric, part.parent == nil, let box = boxes[part.id] else { return nil }
            let paddedBox = box.expanded(by: contactTolerance)
            let touchesAnother = parts.contains { other in
                other.id != part.id && (boxes[other.id]?.intersects(paddedBox) ?? false)
            }
            return touchesAnother ? nil : part.id
        }
    }

    private static let housingKinds: Set<VisualizePartKind> = [.loftedShell, .carBody, .cutawayCylinder, .glassVessel]

    private static func isGlassHousing(_ part: VisualizePartSpec) -> Bool {
        part.kind == .glassVessel || part.finish == .glass || part.opacity < 0.6
    }

    private static func enclosureFindings(
        parts: [VisualizePartSpec],
        boxes: [String: Box]
    ) -> (escaping: [String], glassEnclosures: [String]) {
        var escapingIDs: [String] = []
        var glassIDs: [String] = []
        for housing in parts where housingKinds.contains(housing.kind) {
            guard let housingBox = boxes[housing.id] else { continue }
            var holdsAnyPart = false
            for part in parts where part.id != housing.id && !part.kind.isVolumetric {
                guard let partBox = boxes[part.id] else { continue }
                // "Inside" means most of the part's volume lies within the housing.
                let insideFraction = partBox.intersectionVolume(with: housingBox) / partBox.volume
                guard insideFraction >= 0.5 else { continue }
                holdsAnyPart = true
                if !partBox.isInside(housingBox, tolerance: escapeTolerance), !escapingIDs.contains(part.id) {
                    escapingIDs.append(part.id)
                }
            }
            if holdsAnyPart, isGlassHousing(housing) { glassIDs.append(housing.id) }
        }
        return (escapingIDs, glassIDs)
    }

    private static let movingKinds: Set<VisualizePartKind> = [.gear, .bladeRing, .forgedWheel, .spring, .pistonPlunger]
    private static let movingProperties: Set<VisualizeBindingProperty> = [
        .posX, .posY, .posZ, .rotX, .rotY, .rotZ, .spinX, .spinY, .spinZ, .scaleX, .scaleY, .scaleZ, .scale,
    ]

    private static func motionPartIDs(scene: VisualizeScene) -> [String] {
        let boundIDs = Set(scene.rig.bindings.filter { movingProperties.contains($0.property) }.map(\.target))
        return scene.parts.compactMap { part in
            (boundIDs.contains(part.id) || movingKinds.contains(part.kind)) ? part.id : nil
        }
    }

    private static func framingFit(boxes: [Box], camera: VisualizeCameraPose) -> Double {
        guard !boxes.isEmpty, !camera.orthographic else { return 1 }
        var minimum = boxes[0].minimum
        var maximum = boxes[0].maximum
        for box in boxes.dropFirst() {
            minimum = VisualizeVec3(x: min(minimum.x, box.minimum.x), y: min(minimum.y, box.minimum.y), z: min(minimum.z, box.minimum.z))
            maximum = VisualizeVec3(x: max(maximum.x, box.maximum.x), y: max(maximum.y, box.maximum.y), z: max(maximum.z, box.maximum.z))
        }
        let center = VisualizeVec3(x: (minimum.x + maximum.x) / 2, y: (minimum.y + maximum.y) / 2, z: (minimum.z + maximum.z) / 2)
        let sceneRadius = max(
            0.01,
            (pow(maximum.x - minimum.x, 2) + pow(maximum.y - minimum.y, 2) + pow(maximum.z - minimum.z, 2)).squareRoot() / 2
        )
        let offCentre = (
            pow(center.x - camera.target.x, 2) + pow(center.y - camera.target.y, 2) + pow(center.z - camera.target.z, 2)
        ).squareRoot()
        let distance = (
            pow(camera.position.x - camera.target.x, 2) + pow(camera.position.y - camera.target.y, 2)
                + pow(camera.position.z - camera.target.z, 2)
        ).squareRoot()
        guard distance.isFinite, distance > 1e-6 else { return 0 }
        let safeFov = camera.fov.isFinite ? min(max(camera.fov, 5), 120) : 26
        let visibleHalfHeight = distance * tan(safeFov * .pi / 360)
        let denom = sceneRadius + offCentre
        guard denom.isFinite, denom > 1e-6 else { return 1 }
        let fit = visibleHalfHeight / denom
        return fit.isFinite ? max(0, fit) : 0
    }

    // MARK: - Triangles

    /// Rough triangle counts per part, from the builders' segment counts. An estimate for budgeting.
    static func estimatedTriangles(for part: VisualizePartSpec) -> Int {
        let count = part.count ?? 0
        switch part.kind {
        case .gear: return 2_400 + 120 * max(8, min(32, count == 0 ? 16 : count))
        case .bladeRing: return 3_000 + 600 * max(4, min(32, count == 0 ? 14 : count))
        case .forgedWheel: return 14_000
        case .combustorRing: return 6_000
        case .loftedShell, .carBody: return 24_000
        case .airfoilWing: return 8_000
        case .curvedRim, .torus: return 5_000
        case .cutawayCylinder, .glassVessel: return 7_000
        case .shaft, .pipe, .strut, .cone, .pistonPlunger: return 1_500
        case .spring: return 6_000
        case .sphere: return 2_000
        case .strutBatch, .finArray, .tunedStrings, .fastenerRing: return 9_000
        case .boxPlate, .baseMount, .arrow3D: return 700
        case .liquidVolume, .gasVolume, .airVolume, .jetPlume, .mistCone, .flowRibbon, .rayBeam: return 4_000
        }
    }
}
