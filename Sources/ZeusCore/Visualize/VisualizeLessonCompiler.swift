import Foundation

/// Deterministic Live Lessons L3 compiler: lowers a declarative `VisualizeLessonSpec` into a
/// validated `VisualizeScene`, its canonical single-line-per-op NDJSON stream (guaranteed to round-trip
/// through `VisualizeStreamParser` with `skippedObjectCount == 0`), and its metrics report.
public enum VisualizeLessonCompiler {
    public struct CompiledLesson: Equatable, Sendable {
        public let scene: VisualizeScene
        public let ndjson: String
        public let report: VisualizeSceneMetrics.Report

        public init(scene: VisualizeScene, ndjson: String, report: VisualizeSceneMetrics.Report) {
            self.scene = scene
            self.ndjson = ndjson
            self.report = report
        }
    }

    public static func compile(_ spec: VisualizeLessonSpec) -> CompiledLesson {
        let steps: [VisualizeStepSpec] = Array(spec.beats.prefix(VisualizeStreamParser.maxSteps)).enumerated().map { idx, beat in
            let rawStep = beat.toStepSpec()
            guard rawStep.id.isEmpty else { return rawStep }
            return VisualizeStepSpec(
                id: "s\(idx + 1)",
                label: rawStep.label.isEmpty ? "Beat \(idx + 1)" : rawStep.label,
                narration: rawStep.narration,
                duration: rawStep.duration,
                camera: rawStep.camera,
                focus: rawStep.focus,
                accent: rawStep.accent,
                callouts: rawStep.callouts
            )
        }
        let beatCount = max(1, steps.count)

        var parts: [VisualizePartSpec] = []
        var seenPartIDs: Set<String> = []
        var revealByPart: [String: Int] = [:]
        var attachments: [VisualizeLessonAttachment] = []
        var bindings: [VisualizeBindingSpec] = []
        var cutawayOverrides: [String: Double] = [:]

        func appendPart(_ part: VisualizePartSpec, beat: Int) {
            guard !part.id.isEmpty,
                  parts.count < VisualizeStreamParser.maxLessonParts,
                  seenPartIDs.insert(part.id).inserted else { return }
            let clampedBeat = min(max(beat, 0), beatCount - 1)
            parts.append(part)
            revealByPart[part.id] = clampedBeat
        }

        for op in spec.ops {
            switch op {
            case .addPart(let part, let beat):
                appendPart(part, beat: beat)
            case .addKit(let sub, let beat):
                for part in sub.parts { appendPart(part, beat: beat) }
                bindings.append(contentsOf: sub.bindings)
            case .attach(let attachment):
                attachments.append(attachment)
            case .bind(let binding):
                bindings.append(binding)
            case .cutaway(let partID, let angleDeg):
                cutawayOverrides[partID] = min(
                    VisualizeLessonCutaway.maximumCutAngleDeg,
                    max(VisualizeLessonCutaway.minimumCutAngleDeg, angleDeg.isFinite ? angleDeg : VisualizeLessonCutaway.defaultCutAngleDeg)
                )
            }
        }

        if !cutawayOverrides.isEmpty {
            parts = parts.map { part in
                guard let angle = cutawayOverrides[part.id] else { return part }
                return VisualizePartSpec(
                    id: part.id,
                    kind: part.kind,
                    label: part.label,
                    detail: part.detail,
                    parent: part.parent,
                    position: part.position,
                    rotation: part.rotation,
                    scale: part.scale,
                    size: part.size,
                    radius: part.radius,
                    innerRadius: part.innerRadius,
                    length: part.length,
                    thickness: part.thickness,
                    count: part.count,
                    pitch: part.pitch,
                    cutAngleDeg: angle,
                    profile: part.profile,
                    tone: part.tone,
                    finish: part.finish == .glass ? .brushed : part.finish,
                    opacity: 1.0,
                    edgeThresholdDeg: part.edgeThresholdDeg,
                    accent: part.accent,
                    visibleInVariants: part.visibleInVariants
                )
            }
        }

        parts = VisualizeLessonLayoutSolver.resolveAttachments(parts: parts, attachments: attachments)

        // Filter bindings so only bindings targeting existing parts survive.
        let validPartIDs = Set(parts.map(\.id))
        let validBindings = bindings.filter { validPartIDs.contains($0.target) }
        let rig = VisualizeRigSpec(sim: spec.sim, bindings: validBindings)

        let solvedCamera: VisualizeCameraPose
        if let explicit = spec.camera {
            let probeHeader = VisualizeHeader(
                engine: .engineA,
                title: spec.title,
                subtitle: spec.subtitle,
                theme: spec.theme,
                camera: explicit,
                mode: .lesson,
                presentation: spec.presentation
            )
            let probeScene = VisualizeScene(header: probeHeader, parts: parts, rig: rig, steps: steps, revealStepByPart: revealByPart)
            let probeFit = VisualizeSceneMetrics.measure(probeScene).framingFit
            solvedCamera = probeFit >= 1.05 ? explicit : VisualizeLessonLayoutSolver.solveCamera(for: parts)
        } else {
            solvedCamera = VisualizeLessonLayoutSolver.solveCamera(for: parts)
        }

        let header = VisualizeHeader(
            engine: .engineA,
            title: spec.title,
            subtitle: spec.subtitle,
            theme: spec.theme,
            camera: solvedCamera,
            mode: .lesson,
            presentation: spec.presentation
        )
        let scene = VisualizeScene(
            header: header,
            parts: parts,
            elements: [],
            rig: rig,
            steps: steps,
            revealStepByPart: revealByPart
        )
        let ndjson = serializeNDJSON(scene)
        let report = VisualizeSceneMetrics.measure(scene, skippedLines: 0)
        return CompiledLesson(scene: scene, ndjson: ndjson, report: report)
    }

    /// Serializes a compiled lesson into deterministic streaming NDJSON (`header`, interleaved `step` + `part`
    /// lines in beat order, followed by `rig`) that round-trips cleanly through `VisualizeStreamParser`.
    public static func serializeNDJSON(_ scene: VisualizeScene) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        func encodeOp<T: Encodable>(_ op: String, _ value: T) -> String {
            guard let data = try? encoder.encode(value),
                  let raw = String(data: data, encoding: .utf8),
                  raw.hasPrefix("{") else { return "" }
            if raw == "{}" {
                return "{\"op\":\"\(op)\"}"
            }
            return "{\"op\":\"\(op)\"," + raw.dropFirst()
        }

        var lines: [String] = []
        lines.append(encodeOp("header", scene.header))

        if scene.steps.isEmpty {
            for part in scene.parts {
                lines.append(encodeOp("part", part))
            }
        } else {
            for (beatIndex, step) in scene.steps.enumerated() {
                lines.append(encodeOp("step", step))
                for part in scene.parts {
                    let reveal = min(max(scene.revealStepByPart[part.id] ?? 0, 0), scene.steps.count - 1)
                    if reveal == beatIndex {
                        lines.append(encodeOp("part", part))
                    }
                }
            }
        }

        if !scene.rig.sim.isEmpty || !scene.rig.bindings.isEmpty {
            lines.append(encodeOp("rig", scene.rig))
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
