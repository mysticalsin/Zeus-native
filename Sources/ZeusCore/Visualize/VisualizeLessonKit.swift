import Foundation

/// Reusable parametric mechanical sub-assembly kits for Live Lessons L3.
/// Each kit guarantees physical contact between its own parts (zero floating components) and pairs
/// moving elements with deterministic rig expressions.
public enum VisualizeLessonKit {
    public struct SubAssembly: Equatable, Sendable {
        public let parts: [VisualizePartSpec]
        public let bindings: [VisualizeBindingSpec]

        public init(parts: [VisualizePartSpec], bindings: [VisualizeBindingSpec] = []) {
            self.parts = parts
            self.bindings = bindings
        }
    }

    /// A drive shaft with two end bearings seated flush around the shaft near its ends.
    public static func shaftWithBearings(
        idPrefix: String,
        axis: VisualizeLessonAxis = .x,
        center: VisualizeVec3 = .zero,
        length: Double = 3.6,
        shaftRadius: Double = 0.16,
        bearingRadius: Double = 0.40,
        bearingInset: Double = 0.25,
        spinExpr: String = "4.0",
        shaftTone: VisualizeTone = .clayLight,
        bearingTone: VisualizeTone = .graphite
    ) -> SubAssembly {
        let safeLength = max(0.8, length.isFinite ? length : 3.6)
        let safeShaftR = max(0.05, shaftRadius.isFinite ? shaftRadius : 0.16)
        let safeBearingR = max(safeShaftR + 0.1, bearingRadius.isFinite ? bearingRadius : 0.40)
        let offset = max(0.15, safeLength * 0.5 - max(0.12, bearingInset.isFinite ? bearingInset : 0.25))
        let rot = axis.cylinderRotation

        func displaced(_ delta: Double) -> VisualizeVec3 {
            switch axis {
            case .x: VisualizeVec3(x: center.x + delta, y: center.y, z: center.z)
            case .y: VisualizeVec3(x: center.x, y: center.y + delta, z: center.z)
            case .z: VisualizeVec3(x: center.x, y: center.y, z: center.z + delta)
            }
        }

        let shaftID = "\(idPrefix)Shaft"
        let frontID = "\(idPrefix)FrontBearing"
        let rearID = "\(idPrefix)RearBearing"
        let parts: [VisualizePartSpec] = [
            VisualizePartSpec(
                id: shaftID,
                kind: .shaft,
                label: "Drive shaft",
                detail: "Carries rotational torque along the assembly axis.",
                position: center,
                rotation: rot,
                radius: safeShaftR,
                length: safeLength,
                tone: shaftTone,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: frontID,
                kind: .torus,
                label: "Front bearing",
                detail: "Supports the front end of the spinning shaft.",
                position: displaced(-offset),
                rotation: rot,
                radius: safeBearingR,
                thickness: 0.22,
                tone: bearingTone,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: rearID,
                kind: .torus,
                label: "Rear bearing",
                detail: "Supports the rear end of the spinning shaft.",
                position: displaced(offset),
                rotation: rot,
                radius: safeBearingR,
                thickness: 0.22,
                tone: bearingTone,
                finish: .brushed
            ),
        ]
        let bindings = [
            VisualizeBindingSpec(target: shaftID, property: axis.spinProperty, expr: spinExpr),
        ]
        return SubAssembly(parts: parts, bindings: bindings)
    }

    /// Two meshed gears positioned at exact pitch-circle contact (`r1 + r2 - 0.03`) with inverse
    /// angular velocity proportional to tooth ratio `-(driverTeeth / drivenTeeth)`.
    public static func meshedGearPair(
        idPrefix: String,
        center: VisualizeVec3 = .zero,
        axis: VisualizeLessonAxis = .z,
        driverRadius: Double = 0.85,
        drivenRadius: Double = 0.50,
        thickness: Double = 0.16,
        driverTeeth: Int = 24,
        drivenTeeth: Int = 14,
        driverSpeed: Double = 1.8,
        driverTone: VisualizeTone = .clayMid,
        drivenTone: VisualizeTone = .orange
    ) -> SubAssembly {
        let r1 = max(0.18, driverRadius.isFinite ? driverRadius : 0.85)
        let r2 = max(0.14, drivenRadius.isFinite ? drivenRadius : 0.50)
        let thick = max(0.06, thickness.isFinite ? thickness : 0.16)
        let t1 = max(8, min(48, driverTeeth))
        let t2 = max(8, min(48, drivenTeeth))
        let speed = driverSpeed.isFinite ? driverSpeed : 1.8
        let meshDistance = r1 + r2 - 0.03
        let halfSpan = meshDistance * 0.5
        let rot = axis.cylinderRotation

        let driverPos: VisualizeVec3
        let drivenPos: VisualizeVec3
        switch axis {
        case .x:
            driverPos = VisualizeVec3(x: center.x, y: center.y - halfSpan, z: center.z)
            drivenPos = VisualizeVec3(x: center.x, y: center.y + halfSpan, z: center.z)
        case .y, .z:
            driverPos = VisualizeVec3(x: center.x - halfSpan, y: center.y, z: center.z)
            drivenPos = VisualizeVec3(x: center.x + halfSpan, y: center.y, z: center.z)
        }

        let ratio = Double(t1) / Double(t2)
        let drivenSpeed = -(speed * ratio)
        let posix = Locale(identifier: "en_US_POSIX")
        let driverExpr = String(format: "%.3f", locale: posix, speed)
        let drivenExpr = String(format: "%.3f", locale: posix, drivenSpeed)

        let driverID = "\(idPrefix)Driver"
        let drivenID = "\(idPrefix)Driven"
        let parts = [
            VisualizePartSpec(
                id: driverID,
                kind: .gear,
                label: "Driver gear",
                detail: "Input gear delivering torque to the meshed pair.",
                position: driverPos,
                rotation: rot,
                radius: r1,
                thickness: thick,
                count: t1,
                tone: driverTone,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: drivenID,
                kind: .gear,
                label: "Driven gear",
                detail: "Output gear spinning in the opposite direction at the tooth ratio.",
                position: drivenPos,
                rotation: rot,
                radius: r2,
                thickness: thick,
                count: t2,
                tone: drivenTone,
                finish: .brushed
            ),
        ]
        let bindings = [
            VisualizeBindingSpec(target: driverID, property: axis.spinProperty, expr: driverExpr),
            VisualizeBindingSpec(target: drivenID, property: axis.spinProperty, expr: drivenExpr),
        ]
        return SubAssembly(parts: parts, bindings: bindings)
    }

    /// A vertical cylinder cutaway block containing a reciprocating piston, connecting rod, and crankshaft.
    public static func singleCylinderCrankAssembly(
        idPrefix: String,
        center: VisualizeVec3 = .zero,
        boreRadius: Double = 0.85,
        stroke: Double = 0.60,
        angularSpeed: Double = 3.2
    ) -> SubAssembly {
        let bore = max(0.45, boreRadius.isFinite ? boreRadius : 0.85)
        let safeStroke = max(0.3, min(bore * 1.1, stroke.isFinite ? stroke : 0.60))
        let speed = angularSpeed.isFinite ? angularSpeed : 3.2
        let plan = VisualizeLessonCutaway.plan(
            housingRadius: bore + 0.50,
            housingLength: 3.6,
            wallThickness: 0.16,
            preferredCutAngleDeg: 145
        )
        let blockCenter = VisualizeVec3(x: center.x, y: center.y + 0.2, z: center.z)
        let pistonCenterY = center.y + 0.50
        let rodCenterY = center.y - 0.45
        let crankY = center.y - 1.15
        let amp = safeStroke * 0.5
        let rodAmp = amp * 0.6

        let blockID = "\(idPrefix)Block"
        let pistonID = "\(idPrefix)Piston"
        let rodID = "\(idPrefix)Rod"
        let crankID = "\(idPrefix)Crank"

        let parts: [VisualizePartSpec] = [
            VisualizeLessonCutaway.makeHousingPart(
                id: blockID,
                label: "Cylinder block",
                detail: "Cutaway engine block guiding the piston stroke.",
                center: blockCenter,
                axis: .y,
                plan: plan,
                tone: .clayMid,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: pistonID,
                kind: .pistonPlunger,
                label: "Piston",
                detail: "Slides up and down inside the cylinder bore.",
                position: VisualizeVec3(x: center.x, y: pistonCenterY, z: center.z),
                radius: bore,
                length: 0.72,
                tone: .clayLight,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: rodID,
                kind: .strut,
                label: "Connecting rod",
                detail: "Links linear piston travel to the spinning crankshaft.",
                position: VisualizeVec3(x: center.x, y: rodCenterY, z: center.z),
                radius: 0.10,
                length: 1.36,
                tone: .orange,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: crankID,
                kind: .shaft,
                label: "Crankshaft",
                detail: "Converts reciprocating force into smooth rotation.",
                position: VisualizeVec3(x: center.x, y: crankY, z: center.z),
                rotation: VisualizeLessonAxis.x.cylinderRotation,
                radius: 0.18,
                length: min(plan.interiorMaxRadius * 2.0 - 0.08, 2.3),
                tone: .graphite,
                finish: .brushed
            ),
        ]
        let posix = Locale(identifier: "en_US_POSIX")
        let speedStr = String(format: "%.2f", locale: posix, speed)
        let bindings: [VisualizeBindingSpec] = [
            VisualizeBindingSpec(target: crankID, property: .spinY, expr: speedStr),
            VisualizeBindingSpec(target: pistonID, property: .posY, expr: String(format: "%.2f + %.2f * sin(t * %.2f)", locale: posix, pistonCenterY, amp, speed)),
            VisualizeBindingSpec(target: rodID, property: .posY, expr: String(format: "%.2f + %.2f * sin(t * %.2f)", locale: posix, rodCenterY, rodAmp, speed)),
        ]
        return SubAssembly(parts: parts, bindings: bindings)
    }

    /// A brushless stator-and-rotor core nested inside an opaque cutaway motor shell.
    public static func statorRotorCore(
        idPrefix: String,
        center: VisualizeVec3 = .zero,
        outerRadius: Double = 1.50,
        length: Double = 4.0,
        spinSpeed: Double = 5.0
    ) -> SubAssembly {
        let plan = VisualizeLessonCutaway.plan(
            housingRadius: outerRadius,
            housingLength: length,
            wallThickness: 0.18,
            preferredCutAngleDeg: 142
        )
        let rot = VisualizeLessonAxis.x.cylinderRotation
        let speedStr = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), spinSpeed.isFinite ? spinSpeed : 5.0)

        let shellID = "\(idPrefix)Shell"
        let coilID = "\(idPrefix)Coils"
        let rotorID = "\(idPrefix)Rotor"
        let shaftID = "\(idPrefix)Shaft"

        let parts: [VisualizePartSpec] = [
            VisualizeLessonCutaway.makeHousingPart(
                id: shellID,
                label: "Stator housing",
                detail: "Cutaway outer shell enclosing the stator coils and rotor.",
                center: center,
                axis: .x,
                plan: plan,
                tone: .clayMid,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: coilID,
                kind: .torus,
                label: "Stator windings",
                detail: "Copper windings that create a rotating magnetic field.",
                position: center,
                rotation: rot,
                radius: min(plan.interiorMaxRadius - 0.15, 1.12),
                thickness: 0.32,
                tone: .gold,
                finish: .castBronze
            ),
            VisualizePartSpec(
                id: rotorID,
                kind: .gear,
                label: "Magnetic rotor",
                detail: "Spins inside the stator field to deliver torque.",
                position: center,
                rotation: rot,
                radius: min(plan.interiorMaxRadius * 0.55, 0.72),
                thickness: min(plan.interiorMaxHalfLength * 1.1, 2.0),
                count: 16,
                tone: .orange,
                finish: .brushed
            ),
            VisualizePartSpec(
                id: shaftID,
                kind: .shaft,
                label: "Drive shaft",
                detail: "Carries rotor rotation to the mechanical load.",
                position: center,
                rotation: rot,
                radius: 0.18,
                length: min(plan.interiorMaxHalfLength * 1.9, 3.6),
                tone: .clayLight,
                finish: .brushed
            ),
        ]
        let bindings: [VisualizeBindingSpec] = [
            VisualizeBindingSpec(target: rotorID, property: .spinY, expr: speedStr),
            VisualizeBindingSpec(target: shaftID, property: .spinY, expr: speedStr),
        ]
        return SubAssembly(parts: parts, bindings: bindings)
    }
}
