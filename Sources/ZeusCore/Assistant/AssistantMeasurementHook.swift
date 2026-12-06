import Foundation

/// Samples a caller can push from a fixture clock or, later, from a live player.
///
/// The hook evaluates the proposed budgets in `AssistantTimingBudget`. It does
/// not read a wall clock, a microphone, or a display. `devicePercentile` stays
/// false unless the conditions name a real machine and every scored series has
/// at least the stable sample count. A pass here is not reference parity.
public struct AssistantMeasurementHook: Equatable, Sendable {
    public var conditions: MeasurementConditions
    public var cueErrors: [Double]
    public var acknowledgement: [Double]
    public var frameSeconds: [Double]
    public var geometry: ComposerGeometryError?
    public var latency: [LatencySample]
    /// Set only by a runner that actually sampled a Mac. A hardware name alone is not enough.
    public var sampledOnDevice: Bool

    public init(conditions: MeasurementConditions = .notADevice, cueErrors: [Double] = [],
                acknowledgement: [Double] = [], frameSeconds: [Double] = [],
                geometry: ComposerGeometryError? = nil, latency: [LatencySample] = [],
                sampledOnDevice: Bool = false) {
        self.conditions = conditions
        self.cueErrors = cueErrors
        self.acknowledgement = acknowledgement
        self.frameSeconds = frameSeconds
        self.geometry = geometry
        self.latency = latency
        self.sampledOnDevice = sampledOnDevice
    }

    public struct Verdict: Equatable, Sendable {
        public var fakeClockPass: Bool
        public var acknowledgementPass: Bool
        public var framePass: Bool
        public var geometryPass: Bool?
        public var devicePercentile: Bool
        public var preliminary: Bool
        public var latency: [LatencyStageReport]

        public init(fakeClockPass: Bool, acknowledgementPass: Bool, framePass: Bool, geometryPass: Bool?,
                    devicePercentile: Bool, preliminary: Bool, latency: [LatencyStageReport]) {
            self.fakeClockPass = fakeClockPass
            self.acknowledgementPass = acknowledgementPass
            self.framePass = framePass
            self.geometryPass = geometryPass
            self.devicePercentile = devicePercentile
            self.preliminary = preliminary
            self.latency = latency
        }
    }

    public func verdict() -> Verdict {
        let cue = AssistantTimingBudget.distribution(cueErrors)
        let ack = AssistantTimingBudget.distribution(acknowledgement)
        let frames = AssistantTimingBudget.distribution(frameSeconds)
        let preliminary = [cue, ack, frames].contains { $0?.preliminary == true }
            || cue == nil || ack == nil || frames == nil || !conditions.complete
        // This harness has no device sample source. A host rename and `sampledOnDevice` do not create one.
        let device = false
        return Verdict(
            fakeClockPass: AssistantTimingBudget.meetsFakeClockBudget(cueErrors),
            acknowledgementPass: AssistantTimingBudget.meetsAcknowledgement(acknowledgement),
            framePass: AssistantTimingBudget.meetsControlled60Hz(frameSeconds),
            geometryPass: geometry.map(ComposerGeometryBudget.meets),
            devicePercentile: device,
            preliminary: preliminary,
            latency: LatencyReport.summarize(latency))
    }
}

/// Whether sections 22–27 have a checked-in artifact. `deviceProven` stays false.
/// Totos and Mac hosts are not proof.
public struct AssistantSpecSection: Equatable, Sendable {
    public var section: String
    public var artifact: String
    public var present: Bool
    public var deviceProven: Bool

    public init(section: String, artifact: String, present: Bool, deviceProven: Bool) {
        self.section = section
        self.artifact = artifact
        self.present = present
        self.deviceProven = deviceProven
    }
}

public enum AssistantSpecChecklist {
    public static func evaluate(report: DeliveryReport, matrix: AssistantMatrixDocument,
                                hook: AssistantMeasurementHook) -> [AssistantSpecSection] {
        // A renamed fixture can set the hook flag. Section 23 does not copy it.
        _ = hook.verdict().devicePercentile
        let problems = AssistantProductMatrix.problems(in: matrix)
        let required = Set(AssistantProductMatrix.requiredIDs)
        let ids = Set(matrix.rows.map(\.id))
        let parity = AssistantParityStudy.study(.none)
        let phases = AssistantPhasePlan.snapshot(parityUnmeasured: true)
        return [
            AssistantSpecSection(section: "22", artifact: "qa/heyclicky-product-matrix.json",
                                 present: problems.isEmpty && required.isSubset(of: ids), deviceProven: false),
            AssistantSpecSection(section: "23", artifact: "AssistantMeasurementHook",
                                 present: true, deviceProven: false),
            AssistantSpecSection(section: "24", artifact: "AssistantParityStudy",
                                 present: parity.verdict == AssistantParityStudy.unmeasured && !parity.claimParity,
                                 deviceProven: false),
            AssistantSpecSection(section: "25", artifact: "AssistantPhasePlan",
                                 present: phases.count == 8 && phases.contains { $0.id == 8 && $0.state == AssistantPhasePlan.blocked },
                                 deviceProven: false),
            AssistantSpecSection(section: "26", artifact: "AssistantBuildingBlocks",
                                 present: AssistantBuildingBlocks.blocks.count == 8 && AssistantBuildingBlocks.newlyAddedPackages.isEmpty,
                                 deviceProven: false),
            AssistantSpecSection(section: "27", artifact: "AssistantDeliveryHarness.report",
                                 present: report.sections.count == 10 && report.truthfulDeliveryRecorded && !report.productDeviceAcceptance,
                                 deviceProven: false),
        ]
    }

    public static func sectionsAddressed(_ sections: [AssistantSpecSection]) -> Bool {
        sections.map(\.section) == ["22", "23", "24", "25", "26", "27"]
            && sections.allSatisfy { $0.present && !$0.deviceProven }
    }
}
