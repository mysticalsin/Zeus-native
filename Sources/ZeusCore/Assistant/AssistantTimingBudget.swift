import Foundation

/// Proposed Zeus timing targets from the product spec. These are not observed
/// reference measurements and not a stable device percentile.
public enum AssistantTimingBudget {
    public static let acknowledgementP95Seconds = 0.100
    public static let controlled60HzFrameSeconds = 0.0167
    public static let firstVisibleSlackSeconds = 0.100
    public static let fakeClockAbsoluteErrorP95Seconds = 0.050
    public static let liveSpeechToCueP95Seconds = 0.120
    public static let phraseVisualOnsetSlackSeconds = 0.250
    public static let composerMedianEdgePoints = 3.0
    public static let composerMaxEdgePoints = 6.0
    public static let composerCornerRadiusPoints = 4.0
    public static let stableSampleCount = 10
    public static let strokeRevealSeconds: ClosedRange<Double> = 0.300...0.500

    public static let latencyStages = [
        "requestToFirstTranscript",
        "endOfSpeechToFirstAudible",
        "modelTimeToFirstContent",
        "ttsTimeToFirstAudio",
        "firstAudioToFirstMark",
        "cueError",
        "framePacing",
        "audioUnderrun",
        "cancellationLatency",
        "cpu",
        "gpu",
        "memory",
        "assetLoad",
    ]

    /// Frame time for a named refresh rate. The 60 Hz proposal stays
    /// `controlled60HzFrameSeconds` even when this returns a shorter interval.
    public static func refreshFrameSeconds(_ refreshHz: Double) -> Double? {
        guard refreshHz.isFinite, refreshHz >= 1, refreshHz <= 480 else { return nil }
        return 1.0 / refreshHz
    }

    /// Nearest-rank percentile. Rank is `ceil(fraction * count)`, then clamped.
    /// A nil result means there was no finite sample.
    public static func percentile(_ samples: [Double], fraction: Double) -> Double? {
        let finite = samples.filter(\.isFinite).sorted()
        guard !finite.isEmpty, fraction.isFinite, (0...1).contains(fraction) else { return nil }
        let rank = Int((fraction * Double(finite.count)).rounded(.up))
        let index = min(finite.count, max(1, rank)) - 1
        return finite[index]
    }

    public struct Distribution: Equatable, Sendable {
        public var count: Int
        public var p50: Double
        public var p95: Double
        public var worst: Double
        public var preliminary: Bool

        public init(count: Int, p50: Double, p95: Double, worst: Double, preliminary: Bool) {
            self.count = count
            self.p50 = p50
            self.p95 = p95
            self.worst = worst
            self.preliminary = preliminary
        }
    }

    /// Summarizes finite samples. Fewer than `stableSampleCount` is preliminary
    /// even when the p95 number is inside a budget.
    public static func distribution(_ samples: [Double]) -> Distribution? {
        let finite = samples.filter(\.isFinite).sorted()
        guard !finite.isEmpty, let p50 = percentile(finite, fraction: 0.50), let p95 = percentile(finite, fraction: 0.95) else {
            return nil
        }
        return Distribution(count: finite.count, p50: p50, p95: p95, worst: finite[finite.count - 1],
                            preliminary: finite.count < stableSampleCount)
    }

    /// Scores the absolute error. A negative sample is early, not a pass under the budget.
    public static func meetsFakeClockBudget(_ absoluteErrors: [Double]) -> Bool {
        let finite = absoluteErrors.filter(\.isFinite).map { abs($0) }
        guard finite.count >= stableSampleCount, let summary = distribution(finite) else { return false }
        return summary.p95 <= fakeClockAbsoluteErrorP95Seconds && !summary.preliminary
    }

    public static func meetsAcknowledgement(_ samples: [Double]) -> Bool {
        let finite = samples.filter(\.isFinite)
        guard !finite.isEmpty, finite.allSatisfy({ $0 >= 0 }) else { return false }
        guard let summary = distribution(finite), !summary.preliminary else { return false }
        return summary.p95 <= acknowledgementP95Seconds
    }

    public static func meetsControlled60Hz(_ frameSeconds: [Double]) -> Bool {
        let finite = frameSeconds.filter(\.isFinite)
        guard !finite.isEmpty, finite.allSatisfy({ $0 >= 0 }) else { return false }
        guard let summary = distribution(finite), !summary.preliminary else { return false }
        return summary.p95 <= controlled60HzFrameSeconds
    }

    public static func missedFrames(_ frameSeconds: [Double], refreshHz: Double) -> Int? {
        guard let budget = refreshFrameSeconds(refreshHz) else { return nil }
        return frameSeconds.filter { $0.isFinite && $0 > budget + 0.000_000_1 }.count
    }

    public static func meetsFirstVisibleSlack(_ onsetErrorSeconds: Double) -> Bool {
        onsetErrorSeconds.isFinite && abs(onsetErrorSeconds) <= firstVisibleSlackSeconds
    }

    public static func meetsPhraseOnsetSlack(_ onsetErrorSeconds: Double) -> Bool {
        onsetErrorSeconds.isFinite && abs(onsetErrorSeconds) <= phraseVisualOnsetSlackSeconds
    }
}

public enum AssistantStrokeMotion {
    public static let proposedStroke = 0.400

    public static func strokeIsInsideProposedRange(_ duration: Double) -> Bool {
        duration.isFinite && AssistantTimingBudget.strokeRevealSeconds.contains(duration)
    }

    /// Smoothstep on 0...1. The result does not leave that interval.
    public static func ease(_ unit: Double) -> Double {
        guard unit.isFinite else { return 0 }
        let x = min(1, max(0, unit))
        return x * x * (3 - 2 * x)
    }

    public static func progress(time: Double, start: Double, duration: Double, reducedMotion: Bool) -> Double {
        guard time.isFinite, start.isFinite else { return 0 }
        guard time >= start else { return 0 }
        if reducedMotion { return 1 }
        let span = duration.isFinite && duration > 0 ? duration : AssistantTimingBudget.controlled60HzFrameSeconds
        return ease((time - start) / span)
    }
}

public struct ComposerGeometryError: Equatable, Sendable {
    public var edgeErrors: [Double]
    public var cornerRadiusDifference: Double

    public init(edgeErrors: [Double], cornerRadiusDifference: Double) {
        self.edgeErrors = edgeErrors
        self.cornerRadiusDifference = cornerRadiusDifference
    }
}

public enum ComposerGeometryBudget {
    public static func median(_ values: [Double]) -> Double? {
        let finite = values.filter(\.isFinite).sorted()
        guard !finite.isEmpty else { return nil }
        if finite.count % 2 == 1 { return finite[finite.count / 2] }
        let upper = finite[finite.count / 2]
        let lower = finite[finite.count / 2 - 1]
        return (lower + upper) / 2
    }

    /// Proposed controlled-fixture budgets. Edge error is a distance, so the sign is ignored.
    /// A pass here is not a live placement measurement.
    public static func meets(_ error: ComposerGeometryError) -> Bool {
        let magnitudes = error.edgeErrors.filter(\.isFinite).map { abs($0) }
        guard let median = median(magnitudes), error.cornerRadiusDifference.isFinite else { return false }
        let worst = magnitudes.max() ?? .infinity
        return median <= AssistantTimingBudget.composerMedianEdgePoints
            && worst <= AssistantTimingBudget.composerMaxEdgePoints
            && abs(error.cornerRadiusDifference) <= AssistantTimingBudget.composerCornerRadiusPoints
    }
}

public struct MeasurementConditions: Equatable, Sendable {
    public var hardware: String
    public var operatingSystem: String
    public var displayScale: String
    public var refreshHz: Double
    public var provider: String
    public var network: String

    public init(hardware: String, operatingSystem: String, displayScale: String, refreshHz: Double,
                provider: String, network: String) {
        self.hardware = hardware
        self.operatingSystem = operatingSystem
        self.displayScale = displayScale
        self.refreshHz = refreshHz
        self.provider = provider
        self.network = network
    }

    public static let notADevice = MeasurementConditions(
        hardware: "not a device", operatingSystem: "portable fixture", displayScale: "not a display",
        refreshHz: 60, provider: "none", network: "none")

    public var complete: Bool {
        !hardware.isEmpty && !operatingSystem.isEmpty && !displayScale.isEmpty && !provider.isEmpty && !network.isEmpty
            && refreshHz.isFinite && refreshHz > 0
    }

    public var devicePercentile: Bool { hardware != "not a device" && operatingSystem != "portable fixture" }
}

public struct LatencySample: Equatable, Sendable {
    public var stage: String
    public var seconds: Double

    public init(stage: String, seconds: Double) {
        self.stage = stage
        self.seconds = seconds
    }
}

public struct LatencyStageReport: Equatable, Sendable {
    public var stage: String
    public var distribution: AssistantTimingBudget.Distribution?

    public init(stage: String, distribution: AssistantTimingBudget.Distribution?) {
        self.stage = stage
        self.distribution = distribution
    }
}

public enum LatencyReport {
    /// Stages with no finite samples stay nil. A missing stage is not recorded as zero.
    public static func summarize(_ samples: [LatencySample]) -> [LatencyStageReport] {
        AssistantTimingBudget.latencyStages.map { stage in
            let values = samples.filter { $0.stage == stage }.map(\.seconds)
            return LatencyStageReport(stage: stage, distribution: AssistantTimingBudget.distribution(values))
        }
    }
}
