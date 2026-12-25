import Foundation

/// Built-in Live Lessons L3 compiled samples (`piston_engine`, `electric_motor`).
/// Kept separate from `VisualizeLessonSamples.all` so existing L1 sample-list contracts remain intact,
/// while proving the full L3 declarative pipeline (kits, cutaway planner, layout solver, compiler, quality gate).
public enum VisualizeLessonL3Samples {
    public static let allSpecs: [VisualizeLessonSpec] = [pistonEngineSpec, electricMotorSpec]

    public static var all: [VisualizeLessonSample] {
        allSpecs.map { spec in
            let compiled = VisualizeLessonCompiler.compile(spec)
            return VisualizeLessonSample(
                slug: spec.slug,
                title: spec.title,
                topic: spec.topic,
                ndjson: compiled.ndjson
            )
        }
    }

    public static func sample(forSlug slug: String) -> VisualizeLessonSample? {
        let wanted = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.first { $0.slug == wanted }
    }

    public static let pistonEngineSpec = VisualizeLessonSpec(
        slug: "piston_engine",
        title: "How a piston engine works",
        subtitle: "Intake, compression, ignition, exhaust",
        topic: "a piston engine",
        presentation: .hologram,
        beats: [
            VisualizeLessonBeatSpec(
                id: "s1",
                label: "01 Cylinder block",
                narration: "A four-stroke piston engine burns fuel inside a strong cylinder block sealed on top by the cylinder head.",
                callouts: [
                    VisualizeCalloutSpec(target: "engineBlock", label: "Cylinder block"),
                    VisualizeCalloutSpec(target: "cylinderHead", label: "Cylinder head"),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s2",
                label: "02 Crankshaft",
                narration: "At the bottom, the crankshaft spins inside the engine block and turns the heavy flywheel smoothly.",
                callouts: [
                    VisualizeCalloutSpec(target: "engineCrank", label: "Crankshaft"),
                    VisualizeCalloutSpec(target: "flywheel", label: "Flywheel"),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s3",
                label: "03 Piston and rod",
                narration: "The piston slides up and down inside the bore, linked to the spinning crankshaft by the connecting rod.",
                callouts: [
                    VisualizeCalloutSpec(target: "enginePiston", label: "Piston"),
                    VisualizeCalloutSpec(target: "engineRod", label: "Connecting rod", accent: .orange),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s4",
                label: "04 Valves and intake",
                narration: "As the piston moves down, the intake valve opens to pull cool air and fuel into the chamber while the exhaust valve stays shut.",
                callouts: [
                    VisualizeCalloutSpec(target: "intakeValve", label: "Intake valve", accent: .cobalt),
                    VisualizeCalloutSpec(target: "exhaustValve", label: "Exhaust valve", accent: .ember),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s5",
                label: "05 Spark ignition",
                narration: "After the piston compresses the mixture, the spark plug fires and ignites the combustion chamber, driving the piston down with force.",
                accent: ["combustionGlow"],
                callouts: [
                    VisualizeCalloutSpec(target: "sparkPlug", label: "Spark plug", accent: .gold),
                    VisualizeCalloutSpec(target: "combustionGlow", label: "Combustion", accent: .orange),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s6",
                label: "06 Exhaust stroke",
                narration: "Finally, the exhaust valve opens and the rising piston pushes hot gas out through the exhaust port.",
                accent: ["exhaustPlume"],
                callouts: [
                    VisualizeCalloutSpec(target: "exhaustPort", label: "Exhaust port"),
                    VisualizeCalloutSpec(target: "exhaustPlume", label: "Exhaust gas", accent: .ember),
                ]
            ),
        ],
        ops: [
            .addKit(VisualizeLessonKit.singleCylinderCrankAssembly(idPrefix: "engine"), beat: 0),
            .addPart(
                VisualizePartSpec(
                    id: "cylinderHead",
                    kind: .boxPlate,
                    label: "Cylinder head",
                    detail: "Seals the top of the cylinder and holds the valves and spark plug.",
                    position: VisualizeVec3(x: 0, y: 2.14, z: 0),
                    size: VisualizeVec3(x: 2.6, y: 0.28, z: 2.6),
                    tone: .clayDark,
                    finish: .brushed
                ),
                beat: 0
            ),
            .attach(VisualizeLessonAttachment(partID: "cylinderHead", hostID: "engineBlock", face: .posY, clearance: -0.02)),
            .addPart(
                VisualizePartSpec(
                    id: "baseSump",
                    kind: .baseMount,
                    label: "Oil sump base",
                    detail: "Supports the lower engine block and holds lubricating oil.",
                    position: VisualizeVec3(x: 0, y: -1.8, z: 0),
                    size: VisualizeVec3(x: 2.8, y: 0.36, z: 2.6),
                    tone: .graphite,
                    finish: .brushed
                ),
                beat: 1
            ),
            .attach(VisualizeLessonAttachment(partID: "baseSump", hostID: "engineBlock", face: .negY, clearance: 0.0)),
            .addPart(
                VisualizePartSpec(
                    id: "flywheel",
                    kind: .forgedWheel,
                    label: "Flywheel",
                    detail: "Stores rotational momentum between power strokes.",
                    position: VisualizeVec3(x: -1.48, y: -1.15, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.90,
                    thickness: 0.22,
                    tone: .clayMid,
                    finish: .brushed
                ),
                beat: 1
            ),
            .bind(VisualizeBindingSpec(target: "flywheel", property: .spinY, expr: "3.20")),
            .addPart(
                VisualizePartSpec(
                    id: "pistonRing",
                    kind: .curvedRim,
                    label: "Compression ring",
                    detail: "Seals hot combustion gas above the moving piston.",
                    position: VisualizeVec3(x: 0, y: 0.72, z: 0),
                    radius: 0.86,
                    thickness: 0.08,
                    tone: .gold,
                    finish: .castBronze
                ),
                beat: 2
            ),
            .bind(VisualizeBindingSpec(target: "pistonRing", property: .posY, expr: "0.72 + 0.30 * sin(t * 3.20)")),
            .addPart(
                VisualizePartSpec(
                    id: "intakeValve",
                    kind: .pistonPlunger,
                    label: "Intake valve",
                    detail: "Opens on the intake stroke to admit fresh air and fuel.",
                    position: VisualizeVec3(x: -0.42, y: 1.48, z: 0),
                    radius: 0.16,
                    length: 0.86,
                    tone: .cobalt,
                    finish: .brushed
                ),
                beat: 3
            ),
            .addPart(
                VisualizePartSpec(
                    id: "exhaustValve",
                    kind: .pistonPlunger,
                    label: "Exhaust valve",
                    detail: "Opens on the exhaust stroke to vent spent gas.",
                    position: VisualizeVec3(x: 0.42, y: 1.48, z: 0),
                    radius: 0.16,
                    length: 0.86,
                    tone: .ember,
                    finish: .brushed
                ),
                beat: 3
            ),
            .addPart(
                VisualizePartSpec(
                    id: "intakeAir",
                    kind: .airVolume,
                    label: "Intake air",
                    position: VisualizeVec3(x: -1.65, y: 1.65, z: 0),
                    size: VisualizeVec3(x: 0.8, y: 0.45, z: 0.5),
                    tone: .cobalt
                ),
                beat: 3
            ),
            .bind(VisualizeBindingSpec(target: "intakeValve", property: .posY, expr: "1.48 - 0.10 * max(0, sin(t * 1.60))")),
            .bind(VisualizeBindingSpec(target: "exhaustValve", property: .posY, expr: "1.48 - 0.10 * max(0, -sin(t * 1.60))")),
            .addPart(
                VisualizePartSpec(
                    id: "sparkPlug",
                    kind: .shaft,
                    label: "Spark plug",
                    detail: "Delivers the high-voltage spark that ignites the mixture.",
                    position: VisualizeVec3(x: 0, y: 1.62, z: 0),
                    radius: 0.09,
                    length: 0.72,
                    tone: .gold,
                    finish: .brushed
                ),
                beat: 4
            ),
            .addPart(
                VisualizePartSpec(
                    id: "combustionGlow",
                    kind: .combustorRing,
                    label: "Combustion chamber",
                    detail: "Expanding hot gas pushes the piston downward.",
                    position: VisualizeVec3(x: 0, y: 1.05, z: 0),
                    radius: 0.72,
                    length: 0.36,
                    tone: .orange,
                    finish: .emissive
                ),
                beat: 4
            ),
            .bind(VisualizeBindingSpec(target: "combustionGlow", property: .intensity, expr: "0.35 + 0.65 * max(0, sin(t * 3.20 + 1.2))")),
            .addPart(
                VisualizePartSpec(
                    id: "exhaustPort",
                    kind: .pipe,
                    label: "Exhaust port",
                    detail: "Channels hot exhaust gas out of the cylinder.",
                    position: VisualizeVec3(x: 1.72, y: 1.55, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.18,
                    length: 0.76,
                    tone: .clayDark,
                    finish: .brushed
                ),
                beat: 5
            ),
            .addPart(
                VisualizePartSpec(
                    id: "exhaustPlume",
                    kind: .jetPlume,
                    label: "Exhaust gas",
                    position: VisualizeVec3(x: 2.55, y: 1.55, z: 0),
                    rotation: VisualizeVec3(x: 0, y: 0, z: .pi / 2),
                    radius: 0.24,
                    length: 0.95,
                    tone: .ember
                ),
                beat: 5
            ),
        ]
    )

    public static let electricMotorSpec = VisualizeLessonSpec(
        slug: "electric_motor",
        title: "How an electric motor works",
        subtitle: "Stator field, rotor magnets, smooth torque",
        topic: "an electric motor",
        presentation: .hologram,
        beats: [
            VisualizeLessonBeatSpec(
                id: "s1",
                label: "01 Stator shell",
                narration: "An electric motor sits inside a sturdy stator shell bolted to its mounting base, cut open here so you can see the core.",
                callouts: [
                    VisualizeCalloutSpec(target: "motorShell", label: "Stator shell"),
                    VisualizeCalloutSpec(target: "motorBase", label: "Mounting base"),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s2",
                label: "02 Copper windings",
                narration: "Inside the shell, stationary copper windings carry alternating electric current around the stator core.",
                callouts: [
                    VisualizeCalloutSpec(target: "motorCoils", label: "Copper windings", accent: .gold),
                    VisualizeCalloutSpec(target: "coilFront", label: "Front coil", accent: .gold),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s3",
                label: "03 Rotating field",
                narration: "As current switches through each coil in sequence, the stator builds a smooth rotating magnetic field.",
                accent: ["fluxField"],
                callouts: [
                    VisualizeCalloutSpec(target: "fluxField", label: "Magnetic field", accent: .cobalt),
                    VisualizeCalloutSpec(target: "statorCore", label: "Stator core"),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s4",
                label: "04 Magnetic rotor",
                narration: "The rotor carries strong permanent magnets that chase the rotating stator field, producing continuous torque.",
                callouts: [
                    VisualizeCalloutSpec(target: "motorRotor", label: "Rotor", accent: .orange),
                    VisualizeCalloutSpec(target: "magnetRing", label: "Magnet ring", accent: .teal),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s5",
                label: "05 Shaft and bearings",
                narration: "Low-friction bearings hold the central drive shaft centered while it delivers rotor spin out of the housing.",
                callouts: [
                    VisualizeCalloutSpec(target: "motorShaft", label: "Drive shaft"),
                    VisualizeCalloutSpec(target: "frontBearing", label: "Bearing"),
                ]
            ),
            VisualizeLessonBeatSpec(
                id: "s6",
                label: "06 Cooling and output",
                narration: "At one end an output gear drives the load, while a rear cooling fan pulls air across the housing to shed heat.",
                callouts: [
                    VisualizeCalloutSpec(target: "outputGear", label: "Output gear", accent: .orange),
                    VisualizeCalloutSpec(target: "coolingFan", label: "Cooling fan"),
                ]
            ),
        ],
        ops: [
            .addKit(VisualizeLessonKit.statorRotorCore(idPrefix: "motor"), beat: 0),
            .addPart(
                VisualizePartSpec(
                    id: "motorBase",
                    kind: .baseMount,
                    label: "Mounting base",
                    detail: "Anchors the motor housing firmly against reaction torque.",
                    position: VisualizeVec3(x: 0, y: -1.66, z: 0),
                    size: VisualizeVec3(x: 3.6, y: 0.34, z: 2.2),
                    tone: .clayDark,
                    finish: .brushed
                ),
                beat: 0
            ),
            .attach(VisualizeLessonAttachment(partID: "motorBase", hostID: "motorShell", face: .negY, clearance: 0.0)),
            .addPart(
                VisualizePartSpec(
                    id: "coilFront",
                    kind: .torus,
                    label: "Front copper coil",
                    detail: "Front stator winding phase.",
                    position: VisualizeVec3(x: -0.85, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 1.12,
                    thickness: 0.32,
                    tone: .gold,
                    finish: .castBronze
                ),
                beat: 1
            ),
            .addPart(
                VisualizePartSpec(
                    id: "coilRear",
                    kind: .torus,
                    label: "Rear copper coil",
                    detail: "Rear stator winding phase.",
                    position: VisualizeVec3(x: 0.85, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 1.12,
                    thickness: 0.32,
                    tone: .gold,
                    finish: .castBronze
                ),
                beat: 1
            ),
            .addPart(
                VisualizePartSpec(
                    id: "statorCore",
                    kind: .curvedRim,
                    label: "Laminated stator core",
                    detail: "Concentrates magnetic flux around the rotor air gap.",
                    position: .zero,
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 1.24,
                    thickness: 2.4,
                    tone: .graphite,
                    finish: .brushed
                ),
                beat: 2
            ),
            .addPart(
                VisualizePartSpec(
                    id: "fluxField",
                    kind: .flowRibbon,
                    label: "Magnetic flux",
                    position: .zero,
                    size: VisualizeVec3(x: 2.4, y: 1.6, z: 1.6),
                    tone: .cobalt
                ),
                beat: 2
            ),
            .bind(VisualizeBindingSpec(target: "fluxField", property: .intensity, expr: "0.5 + 0.5 * sin(t * 5.0)")),
            .addPart(
                VisualizePartSpec(
                    id: "magnetRing",
                    kind: .curvedRim,
                    label: "Permanent magnet ring",
                    detail: "Alternating magnetic poles bonded to the rotor surface.",
                    position: .zero,
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.78,
                    thickness: 1.9,
                    tone: .teal,
                    finish: .lacquer
                ),
                beat: 3
            ),
            .bind(VisualizeBindingSpec(target: "magnetRing", property: .spinY, expr: "5.00")),
            .addPart(
                VisualizePartSpec(
                    id: "frontBearing",
                    kind: .torus,
                    label: "Front bearing",
                    detail: "Keeps the drive shaft aligned under radial load.",
                    position: VisualizeVec3(x: -1.68, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.42,
                    thickness: 0.24,
                    tone: .graphite,
                    finish: .brushed
                ),
                beat: 4
            ),
            .addPart(
                VisualizePartSpec(
                    id: "rearBearing",
                    kind: .torus,
                    label: "Rear bearing",
                    detail: "Supports the fan side of the spinning shaft.",
                    position: VisualizeVec3(x: 1.68, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.42,
                    thickness: 0.24,
                    tone: .graphite,
                    finish: .brushed
                ),
                beat: 4
            ),
            .addPart(
                VisualizePartSpec(
                    id: "coolingFan",
                    kind: .bladeRing,
                    label: "Cooling fan",
                    detail: "Draws cooling air over the stator shell.",
                    position: VisualizeVec3(x: 2.14, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 1.10,
                    innerRadius: 0.22,
                    length: 0.24,
                    count: 12,
                    pitch: 0.6,
                    tone: .clayLight,
                    finish: .brushed
                ),
                beat: 5
            ),
            .attach(VisualizeLessonAttachment(partID: "coolingFan", hostID: "motorShell", face: .posX, clearance: 0.01)),
            .addPart(
                VisualizePartSpec(
                    id: "outputGear",
                    kind: .gear,
                    label: "Output gear",
                    detail: "Couples the electric motor to the driven mechanism.",
                    position: VisualizeVec3(x: -2.12, y: 0, z: 0),
                    rotation: VisualizeLessonAxis.x.cylinderRotation,
                    radius: 0.44,
                    thickness: 0.22,
                    count: 14,
                    tone: .orange,
                    finish: .brushed
                ),
                beat: 5
            ),
            .attach(VisualizeLessonAttachment(partID: "outputGear", hostID: "motorShell", face: .negX, clearance: 0.01)),
            .bind(VisualizeBindingSpec(target: "coolingFan", property: .spinY, expr: "5.00")),
            .bind(VisualizeBindingSpec(target: "outputGear", property: .spinY, expr: "5.00")),
        ]
    )
}
