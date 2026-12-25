import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize Live Lessons L3: layout solver, quality gate, and built-in L3 samples")
struct VisualizeLessonL3LayoutAndRulesTests {

    @Test func attachmentSolverResolvesChainedAndCyclicAttachmentsWithinContactTolerance() {
        let anchor = VisualizePartSpec(
            id: "anchor",
            kind: .boxPlate,
            position: VisualizeVec3(x: 0, y: 0, z: 0),
            size: VisualizeVec3(x: 2, y: 1, z: 2)
        )
        let mid = VisualizePartSpec(
            id: "mid",
            kind: .boxPlate,
            position: VisualizeVec3(x: 50, y: 50, z: 50),
            size: VisualizeVec3(x: 1, y: 1, z: 1)
        )
        let cap = VisualizePartSpec(
            id: "cap",
            kind: .boxPlate,
            position: VisualizeVec3(x: -50, y: -50, z: -50),
            size: VisualizeVec3(x: 0.8, y: 0.6, z: 0.8)
        )

        // Intentionally supply cap -> mid BEFORE mid -> anchor to prove topological ordering.
        let resolved = VisualizeLessonLayoutSolver.resolveAttachments(
            parts: [anchor, mid, cap],
            attachments: [
                VisualizeLessonAttachment(partID: "cap", hostID: "mid", face: .posY, clearance: 0.01),
                VisualizeLessonAttachment(partID: "mid", hostID: "anchor", face: .posY, clearance: 0.01),
            ]
        )
        let scene = VisualizeScene(
            header: VisualizeHeader(engine: .engineA, title: "Stack", mode: .lesson),
            parts: resolved,
            steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "Stacked blocks.")]
        )
        let report = VisualizeSceneMetrics.measure(scene)
        #expect(report.floatingParts.isEmpty)
        let boxes = VisualizeSceneMetrics.worldBoxes(for: resolved)
        #expect((boxes["cap"]?.minimum.y ?? 0) > (boxes["mid"]?.maximum.y ?? 0))
        #expect((boxes["mid"]?.minimum.y ?? 0) > (boxes["anchor"]?.maximum.y ?? 0))

        // Self-loops and 2-cycles terminate cleanly without crashing or producing non-finite positions.
        let cyclic = VisualizeLessonLayoutSolver.resolveAttachments(
            parts: [anchor, mid],
            attachments: [
                VisualizeLessonAttachment(partID: "anchor", hostID: "anchor", face: .posX),
                VisualizeLessonAttachment(partID: "anchor", hostID: "mid", face: .posX),
                VisualizeLessonAttachment(partID: "mid", hostID: "anchor", face: .negX),
            ]
        )
        #expect(cyclic.count == 2)
        #expect(cyclic.allSatisfy { $0.position.x.isFinite && $0.position.y.isFinite && $0.position.z.isFinite })
    }

    @Test func cameraSolverGuaranteesFramingFitAboveTargetForArbitraryAssemblies() {
        let assemblies: [[VisualizePartSpec]] = [
            // Tiny assembly
            [VisualizePartSpec(id: "tiny", kind: .sphere, position: .zero, radius: 0.15)],
            // Wide horizontal assembly
            [
                VisualizePartSpec(id: "left", kind: .boxPlate, position: VisualizeVec3(x: -6, y: 0, z: 0), size: VisualizeVec3(x: 2, y: 1, z: 1)),
                VisualizePartSpec(id: "right", kind: .boxPlate, position: VisualizeVec3(x: 6, y: 0, z: 0), size: VisualizeVec3(x: 2, y: 1, z: 1)),
            ],
            // Tall off-center assembly
            [
                VisualizePartSpec(id: "tower", kind: .boxPlate, position: VisualizeVec3(x: 12, y: 8, z: -5), size: VisualizeVec3(x: 1, y: 9, z: 1)),
            ],
        ]

        for parts in assemblies {
            let camera = VisualizeLessonLayoutSolver.solveCamera(for: parts, targetFit: 1.25)
            let scene = VisualizeScene(
                header: VisualizeHeader(engine: .engineA, title: "Framed", camera: camera, mode: .lesson),
                parts: parts,
                steps: [VisualizeStepSpec(id: "s1", label: "1", narration: "Framed cleanly.")]
            )
            let fit = VisualizeSceneMetrics.measure(scene).framingFit
            #expect(fit.isFinite && fit >= 1.2, "expected framingFit >= 1.2, got \(fit)")
        }
    }

    @Test func qualityGateCatchesEveryClassOfLessonViolation() {
        let broken = VisualizeScene(
            header: VisualizeHeader(
                engine: .engineA,
                title: "Bad lesson \u{2014} em-dash",
                camera: VisualizeCameraPose(position: .zero, target: .zero, fov: 30, orthographic: false),
                mode: .studio
            ),
            parts: [
                VisualizePartSpec(id: "glassJar", kind: .glassVessel, position: .zero, size: VisualizeVec3(x: 2, y: 2, z: 2)),
                VisualizePartSpec(id: "pokingShaft", kind: .shaft, position: .zero, radius: 0.1, length: 3.4),
                VisualizePartSpec(id: "floater", kind: .sphere, position: VisualizeVec3(x: 9, y: 0, z: 0), radius: 0.3),
            ],
            rig: .empty,
            steps: [
                VisualizeStepSpec(
                    id: "s1",
                    label: "01 Broken \u{2014} step",
                    narration: "   ",
                    callouts: [VisualizeCalloutSpec(target: "missingPart", label: "Ghost")]
                ),
            ]
        )

        let verdict = VisualizeLessonQualityGate.evaluate(broken, skippedLines: 2)
        #expect(!verdict.passed)
        #expect(verdict.violations.contains(.wrongMode(.studio)))
        #expect(verdict.violations.contains(.floatingParts(["floater"])))
        #expect(verdict.violations.contains(.escapingParts(["pokingShaft"])))
        #expect(verdict.violations.contains(.glassEnclosures(["glassJar"])))
        #expect(verdict.violations.contains(.noMotion))
        #expect(verdict.violations.contains(.skippedNDJSONLines(2)))
        #expect(verdict.violations.contains(.emptyNarration(stepID: "s1")))
        #expect(verdict.violations.contains(.missingCalloutTarget(stepID: "s1", target: "missingPart")))
        #expect(verdict.violations.contains(.forbiddenEmDash(location: "header")))
        #expect(verdict.violations.contains(.forbiddenEmDash(location: "s1")))
        #expect(verdict.violations.contains { violation in
            if case .poorFraming = violation { return true }
            return false
        })
    }

    @Test func l3BuiltInSamplesPassStrictQualityGateAndChunkedRoundTrip() throws {
        // Existing L1 built-in sample list contract stays intact.
        #expect(VisualizeLessonSamples.all.map(\.slug) == ["bicycle", "jetengine"])

        // L3 compiled samples cover both mechanical domains cleanly.
        #expect(VisualizeLessonL3Samples.all.map(\.slug) == ["piston_engine", "electric_motor"])
        #expect(VisualizeLessonL3Samples.sample(forSlug: " Piston_Engine ")?.slug == "piston_engine")
        #expect(VisualizeLessonL3Samples.sample(forSlug: "electric_motor")?.slug == "electric_motor")
        #expect(VisualizeLessonL3Samples.sample(forSlug: "unknown") == nil)

        for sample in VisualizeLessonL3Samples.all {
            let verdict = try #require(VisualizeLessonQualityGate.evaluateNDJSON(sample.ndjson, minimumFramingFit: 1.15))
            #expect(verdict.passed, "L3 sample \(sample.slug) failed quality gate: \(verdict.violations)")
            #expect(verdict.violations.isEmpty)
            #expect(verdict.metrics.floatingParts.isEmpty)
            #expect(verdict.metrics.escapingParts.isEmpty)
            #expect(verdict.metrics.glassEnclosures.isEmpty)
            #expect(verdict.metrics.skippedLines == 0)
            #expect(verdict.metrics.isWithinTriangleBudget)
            #expect(verdict.metrics.motionParts.count >= 4)
            #expect(verdict.metrics.partsPerBeat.count == 6)
            #expect(verdict.metrics.partsPerBeat.allSatisfy { $0 >= 1 })

            // Verify chunked streaming replay matches one-shot parsing identically.
            var oneShot = VisualizeStreamParser()
            _ = oneShot.feed(sample.ndjson)
            let oneShotFinished = oneShot.finish()
            let whole = try #require(oneShotFinished)

            var chunked = VisualizeStreamParser()
            for chunk in VisualizeFixtureStream(ndjson: sample.ndjson, charactersPerChunk: 13).chunks {
                _ = chunked.feed(chunk.text)
            }
            let chunkedFinished = chunked.finish()
            let replayed = try #require(chunkedFinished)
            #expect(chunked.skippedObjectCount == 0)
            #expect(replayed == whole)
            #expect(replayed.revealStepByPart.count == replayed.parts.count)
            for binding in replayed.rig.bindings {
                let expr = VisualizeExpr(binding.expr)
                #expect(expr.isValid, "invalid rig expr on \(sample.slug)/\(binding.target): \(binding.expr)")
                #expect(expr.evaluate(in: VisualizeExpr.Context(numbers: ["t": 1.25])).isFinite)
            }
        }
    }
}
