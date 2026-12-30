import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize Live Lessons L3: cutaway planner, parametric kits, and deterministic compiler")
struct VisualizeLessonL3OpsTests {

    @Test func cutawayPlannerClampsAnglesAndChecksInteriorBounds() {
        let tooSmall = VisualizeLessonCutaway.plan(housingRadius: 1.5, housingLength: 4.0, wallThickness: 0.16, preferredCutAngleDeg: 35)
        #expect(tooSmall.cutAngleDeg == VisualizeLessonCutaway.minimumCutAngleDeg)

        let tooWide = VisualizeLessonCutaway.plan(housingRadius: 1.5, housingLength: 4.0, wallThickness: 0.16, preferredCutAngleDeg: 260)
        #expect(tooWide.cutAngleDeg == VisualizeLessonCutaway.maximumCutAngleDeg)

        let nonFinite = VisualizeLessonCutaway.plan(housingRadius: .nan, housingLength: .infinity, wallThickness: .nan, preferredCutAngleDeg: .nan)
        #expect(nonFinite.cutAngleDeg == VisualizeLessonCutaway.defaultCutAngleDeg)
        #expect(nonFinite.interiorMaxRadius > 0)
        #expect(nonFinite.interiorMaxHalfLength > 0)

        // Glass finish requests are forced opaque so cutaways never become glass enclosures.
        let housing = VisualizeLessonCutaway.makeHousingPart(
            id: "shell",
            label: "Shell",
            axis: .x,
            plan: tooSmall,
            finish: .glass
        )
        #expect(housing.kind == .cutawayCylinder)
        #expect(housing.finish == .brushed)
        #expect(housing.opacity == 1.0)
        #expect(housing.cutAngleDeg == VisualizeLessonCutaway.minimumCutAngleDeg)

        // Interior bounds check accepts centered sub-parts and rejects wall-poking parts.
        let fits = VisualizeLessonCutaway.fitsInside(
            halfExtents: VisualizeVec3(x: 1.4, y: 0.9, z: 0.9),
            localOffset: .zero,
            axis: .x,
            plan: tooSmall
        )
        #expect(fits)

        let pokes = VisualizeLessonCutaway.fitsInside(
            halfExtents: VisualizeVec3(x: 2.3, y: 0.9, z: 0.9),
            localOffset: .zero,
            axis: .x,
            plan: tooSmall
        )
        #expect(!pokes)
    }

    @Test func kitsProduceContactingAssembliesWithExactGearRatios() {
        let shaftKit = VisualizeLessonKit.shaftWithBearings(idPrefix: "drive", axis: .x)
        #expect(shaftKit.parts.count == 3)
        #expect(shaftKit.bindings.count == 1)

        let gearKit = VisualizeLessonKit.meshedGearPair(
            idPrefix: "gear",
            driverRadius: 0.9,
            drivenRadius: 0.45,
            driverTeeth: 24,
            drivenTeeth: 12,
            driverSpeed: 2.0
        )
        #expect(gearKit.parts.count == 2)
        #expect(gearKit.bindings.count == 2)
        // Inverse angular velocity matches -(24 / 12) * 2.0 = -4.000.
        #expect(gearKit.bindings[0].expr == "2.000")
        #expect(gearKit.bindings[1].expr == "-4.000")

        let crankKit = VisualizeLessonKit.singleCylinderCrankAssembly(idPrefix: "cyl")
        #expect(crankKit.parts.count == 4)
        #expect(crankKit.bindings.count == 3)

        let motorKit = VisualizeLessonKit.statorRotorCore(idPrefix: "em")
        #expect(motorKit.parts.count == 4)
        #expect(motorKit.bindings.count == 2)

        for (label, kit) in [("shaft", shaftKit), ("gear", gearKit), ("crank", crankKit), ("motor", motorKit)] {
            let spec = VisualizeLessonSpec(
                slug: "kit_\(label)",
                title: "Kit \(label)",
                topic: "a \(label) kit",
                beats: [VisualizeLessonBeatSpec(id: "s1", label: "01 Core", narration: "This kit moves cleanly in contact.")],
                ops: [.addKit(kit, beat: 0)]
            )
            let compiled = VisualizeLessonCompiler.compile(spec)
            let verdict = VisualizeLessonQualityGate.evaluate(compiled.scene)
            #expect(verdict.passed, "kit \(label) failed quality gate: \(verdict.violations)")
            #expect(compiled.report.floatingParts.isEmpty)
            #expect(compiled.report.escapingParts.isEmpty)
            #expect(compiled.report.glassEnclosures.isEmpty)
            #expect(!compiled.report.motionParts.isEmpty)
        }
    }

    @Test func compilerProducesZeroSkippedNDJSONThatRoundTripsThroughStreamParser() throws {
        let spec = VisualizeLessonSpec(
            slug: "gearbox_demo",
            title: "How a simple gearbox works",
            subtitle: "Meshed gears and bearings",
            topic: "a simple gearbox",
            beats: [
                VisualizeLessonBeatSpec(
                    id: "s1",
                    label: "01 Gears",
                    narration: "The driver gear meshes directly with the smaller driven gear to double its speed.",
                    callouts: [
                        VisualizeCalloutSpec(target: "gbDriver", label: "Driver gear"),
                        VisualizeCalloutSpec(target: "gbDriven", label: "Driven gear", accent: .orange),
                    ]
                ),
                VisualizeLessonBeatSpec(
                    id: "s2",
                    label: "02 Base",
                    narration: "A solid mounting base anchors the gearbox housing underneath.",
                    callouts: [VisualizeCalloutSpec(target: "mountBase", label: "Mounting base")]
                ),
            ],
            ops: [
                .addKit(VisualizeLessonKit.meshedGearPair(idPrefix: "gb", axis: .z), beat: 0),
                .addPart(
                    VisualizePartSpec(
                        id: "mountBase",
                        kind: .baseMount,
                        label: "Mounting base",
                        size: VisualizeVec3(x: 2.2, y: 0.3, z: 0.8),
                        tone: .clayDark,
                        finish: .brushed
                    ),
                    beat: 1
                ),
                .attach(VisualizeLessonAttachment(partID: "mountBase", hostID: "gbDriver", face: .negY, clearance: 0.0)),
                .bind(VisualizeBindingSpec(target: "nonExistentPart", property: .spinY, expr: "9.0")),
            ]
        )

        let compiled = VisualizeLessonCompiler.compile(spec)
        // Dangling binding to a missing part is stripped during compilation.
        #expect(!compiled.scene.rig.bindings.contains { $0.target == "nonExistentPart" })
        #expect(compiled.scene.revealStepByPart == ["gbDriver": 0, "gbDriven": 0, "mountBase": 1])

        // Chunked streaming replay through the production VisualizeStreamParser yields zero skipped lines.
        var parser = VisualizeStreamParser()
        for chunk in VisualizeFixtureStream(ndjson: compiled.ndjson, charactersPerChunk: 11).chunks {
            _ = parser.feed(chunk.text)
        }
        let finished = parser.finish()
        let parsedScene = try #require(finished)
        #expect(parser.skippedObjectCount == 0)
        #expect(parsedScene.header.mode == .lesson)
        #expect(parsedScene.parts.count == 3)
        #expect(parsedScene.revealStepByPart == ["gbDriver": 0, "gbDriven": 0, "mountBase": 1])

        let verdict = VisualizeLessonQualityGate.evaluate(parsedScene, skippedLines: parser.skippedObjectCount)
        #expect(verdict.passed, "compiled gearbox failed quality gate: \(verdict.violations)")
    }
}
