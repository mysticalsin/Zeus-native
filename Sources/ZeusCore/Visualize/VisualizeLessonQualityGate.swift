import Foundation

/// Fail-closed Live Lessons L3 quality gate.
/// Wraps `VisualizeSceneMetrics.measure` with structural, narration, callout-target, and typography checks
/// so generated or compiled lessons cannot ship with floating parts, wall escapes, glass enclosures,
/// dead motion, broken callout references, or skipped NDJSON objects.
public enum VisualizeLessonQualityGate {
    public enum Violation: Equatable, Sendable {
        case wrongMode(VisualizeMode)
        case emptyScene
        case tooManyParts(count: Int, max: Int)
        case triangleBudgetExceeded(estimated: Int, budget: Int)
        case floatingParts([String])
        case escapingParts([String])
        case glassEnclosures([String])
        case noMotion
        case poorFraming(Double)
        case skippedNDJSONLines(Int)
        case emptySteps
        case emptyNarration(stepID: String)
        case missingCalloutTarget(stepID: String, target: String)
        case tooManyCallouts(stepID: String, count: Int)
        case forbiddenEmDash(location: String)
    }

    public struct Verdict: Equatable, Sendable {
        public let passed: Bool
        public let violations: [Violation]
        public let metrics: VisualizeSceneMetrics.Report

        public init(passed: Bool, violations: [Violation], metrics: VisualizeSceneMetrics.Report) {
            self.passed = passed
            self.violations = violations
            self.metrics = metrics
        }
    }

    public static func evaluate(
        _ scene: VisualizeScene,
        skippedLines: Int = 0,
        minimumFramingFit: Double = 1.0
    ) -> Verdict {
        let report = VisualizeSceneMetrics.measure(scene, skippedLines: skippedLines)
        var violations: [Violation] = []

        if scene.header.mode != .lesson {
            violations.append(.wrongMode(scene.header.mode))
        }
        if scene.parts.isEmpty {
            violations.append(.emptyScene)
        }
        if scene.parts.count > VisualizeStreamParser.maxLessonParts {
            violations.append(.tooManyParts(count: scene.parts.count, max: VisualizeStreamParser.maxLessonParts))
        }
        if !report.isWithinTriangleBudget {
            violations.append(.triangleBudgetExceeded(estimated: report.estimatedTriangles, budget: VisualizeSceneMetrics.triangleBudget))
        }
        if !report.floatingParts.isEmpty {
            violations.append(.floatingParts(report.floatingParts))
        }
        if !report.escapingParts.isEmpty {
            violations.append(.escapingParts(report.escapingParts))
        }
        if !report.glassEnclosures.isEmpty {
            violations.append(.glassEnclosures(report.glassEnclosures))
        }
        if report.motionParts.isEmpty {
            violations.append(.noMotion)
        }
        if !report.framingFit.isFinite || report.framingFit < minimumFramingFit {
            violations.append(.poorFraming(report.framingFit))
        }
        if skippedLines > 0 {
            violations.append(.skippedNDJSONLines(skippedLines))
        }
        if scene.steps.isEmpty {
            violations.append(.emptySteps)
        }

        if scene.header.title.contains("\u{2014}") || scene.header.subtitle.contains("\u{2014}") {
            violations.append(.forbiddenEmDash(location: "header"))
        }

        let partIDs = Set(scene.parts.map(\.id))
        for step in scene.steps {
            if step.narration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                violations.append(.emptyNarration(stepID: step.id))
            }
            if step.callouts.count > 2 {
                violations.append(.tooManyCallouts(stepID: step.id, count: step.callouts.count))
            }
            if step.label.contains("\u{2014}") || step.narration.contains("\u{2014}") {
                violations.append(.forbiddenEmDash(location: step.id))
            }
            for callout in step.callouts {
                let rootTarget = callout.target.split(separator: ".").first.map(String.init) ?? callout.target
                if !partIDs.contains(rootTarget) {
                    violations.append(.missingCalloutTarget(stepID: step.id, target: callout.target))
                }
                if callout.label.contains("\u{2014}") {
                    violations.append(.forbiddenEmDash(location: "\(step.id):\(callout.label)"))
                }
            }
        }

        return Verdict(passed: violations.isEmpty, violations: violations, metrics: report)
    }

    /// Parses streaming NDJSON through the real `VisualizeStreamParser` and evaluates the resulting lesson.
    public static func evaluateNDJSON(_ ndjson: String, minimumFramingFit: Double = 1.0) -> Verdict? {
        var parser = VisualizeStreamParser()
        _ = parser.feed(ndjson)
        guard let scene = parser.finish() else { return nil }
        return evaluate(scene, skippedLines: parser.skippedObjectCount, minimumFramingFit: minimumFramingFit)
    }
}
