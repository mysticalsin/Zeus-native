import Foundation

/// Parametric cutaway planner for Live Lessons L3 housings.
/// Computes safe cutaway sector angles and interior clearance bounds so internal assemblies stay
/// clearly visible without falling back to glass enclosures or poking through housing walls.
public enum VisualizeLessonCutaway {
    public static let minimumCutAngleDeg: Double = 110
    public static let maximumCutAngleDeg: Double = 175
    public static let defaultCutAngleDeg: Double = 145
    public static let defaultWallThickness: Double = 0.14

    public struct Plan: Equatable, Sendable {
        public let housingRadius: Double
        public let housingLength: Double
        public let wallThickness: Double
        public let cutAngleDeg: Double
        public let interiorMaxRadius: Double
        public let interiorMaxHalfLength: Double

        public init(
            housingRadius: Double,
            housingLength: Double,
            wallThickness: Double,
            cutAngleDeg: Double,
            interiorMaxRadius: Double,
            interiorMaxHalfLength: Double
        ) {
            self.housingRadius = housingRadius
            self.housingLength = housingLength
            self.wallThickness = wallThickness
            self.cutAngleDeg = cutAngleDeg
            self.interiorMaxRadius = interiorMaxRadius
            self.interiorMaxHalfLength = interiorMaxHalfLength
        }
    }

    /// Computes a clamped cutaway plan with positive wall clearance so interior parts never trigger
    /// `VisualizeSceneMetrics.escapingParts` and never require glass/transparent shells.
    public static func plan(
        housingRadius: Double,
        housingLength: Double,
        wallThickness: Double = defaultWallThickness,
        preferredCutAngleDeg: Double = defaultCutAngleDeg
    ) -> Plan {
        let safeRadius = max(0.25, housingRadius.isFinite ? housingRadius : 1.0)
        let safeLength = max(0.4, housingLength.isFinite ? housingLength : 2.0)
        let maxWall = min(safeRadius * 0.35, safeLength * 0.2)
        let safeWall = min(max(0.04, wallThickness.isFinite ? wallThickness : defaultWallThickness), maxWall)
        let rawAngle = preferredCutAngleDeg.isFinite ? preferredCutAngleDeg : defaultCutAngleDeg
        let clampedAngle = min(maximumCutAngleDeg, max(minimumCutAngleDeg, rawAngle))
        return Plan(
            housingRadius: safeRadius,
            housingLength: safeLength,
            wallThickness: safeWall,
            cutAngleDeg: clampedAngle,
            interiorMaxRadius: max(0.05, safeRadius - safeWall),
            interiorMaxHalfLength: max(0.1, safeLength * 0.5 - safeWall)
        )
    }

    /// Builds an opaque cutaway cylinder housing (never glass, never semi-transparent) aligned to `axis`.
    public static func makeHousingPart(
        id: String,
        label: String,
        detail: String? = nil,
        center: VisualizeVec3 = .zero,
        axis: VisualizeLessonAxis = .x,
        plan: Plan,
        tone: VisualizeTone = .clayMid,
        finish: VisualizeFinish = .brushed
    ) -> VisualizePartSpec {
        let safeFinish: VisualizeFinish = (finish == .glass) ? .brushed : finish
        return VisualizePartSpec(
            id: id,
            kind: .cutawayCylinder,
            label: label,
            detail: detail,
            position: center,
            rotation: axis.cylinderRotation,
            radius: plan.housingRadius,
            length: plan.housingLength,
            cutAngleDeg: plan.cutAngleDeg,
            tone: tone,
            finish: safeFinish,
            opacity: 1.0
        )
    }

    /// Checks whether a local box of `halfExtents` at `localOffset` from the housing center fits strictly
    /// inside `plan` along the housing's `axis`.
    public static func fitsInside(
        halfExtents: VisualizeVec3,
        localOffset: VisualizeVec3,
        axis: VisualizeLessonAxis,
        plan: Plan
    ) -> Bool {
        let axialHalf: Double
        let axialOffset: Double
        let radialA: Double
        let radialB: Double
        switch axis {
        case .x:
            axialHalf = halfExtents.x
            axialOffset = abs(localOffset.x)
            radialA = abs(localOffset.y) + halfExtents.y
            radialB = abs(localOffset.z) + halfExtents.z
        case .y:
            axialHalf = halfExtents.y
            axialOffset = abs(localOffset.y)
            radialA = abs(localOffset.x) + halfExtents.x
            radialB = abs(localOffset.z) + halfExtents.z
        case .z:
            axialHalf = halfExtents.z
            axialOffset = abs(localOffset.z)
            radialA = abs(localOffset.x) + halfExtents.x
            radialB = abs(localOffset.y) + halfExtents.y
        }
        return axialOffset + axialHalf <= plan.interiorMaxHalfLength + 1e-9
            && radialA <= plan.interiorMaxRadius + 1e-9
            && radialB <= plan.interiorMaxRadius + 1e-9
    }
}

/// Primary assembly axis for cylindrical kits and cutaway housings.
public enum VisualizeLessonAxis: String, Codable, Equatable, Sendable, CaseIterable {
    case x
    case y
    case z

    /// Euler Z * Y * X rotation taking a local-Y cylinder onto this world axis.
    public var cylinderRotation: VisualizeVec3 {
        switch self {
        case .x: VisualizeVec3(x: 0, y: 0, z: -.pi / 2)
        case .y: .zero
        case .z: VisualizeVec3(x: .pi / 2, y: 0, z: 0)
        }
    }

    /// The spin binding property matching rotation around this cylinder's own symmetry axis.
    public var spinProperty: VisualizeBindingProperty {
        .spinY
    }
}
