import Foundation

public struct DeliverySection: Equatable, Sendable {
    public var index: Int
    public var title: String
    public var state: String
    public var detail: String

    public init(index: Int, title: String, state: String, detail: String) {
        self.index = index
        self.title = title
        self.state = state
        self.detail = detail
    }
}

/// The section 27 record. `truthfulDeliveryRecorded` means the ten sections exist
/// and no parity, clone, device-percentile, or secret claim was made.
/// `productDeviceAcceptance` stays false on this host.
public struct DeliveryReport: Equatable, Sendable {
    public var sections: [DeliverySection]
    public var matrixProblems: [String]
    public var clockSource: String
    public var clockAuthoritative: Bool
    public var parityVerdict: String
    public var exactClone: Bool
    public var claimParity: Bool
    public var devicePercentile: Bool
    public var productDeviceAcceptance: Bool
    public var secretsInReport: Bool
    public var observedTestResult: String
    public var truthfulDeliveryRecorded: Bool

    public init(sections: [DeliverySection], matrixProblems: [String], clockSource: String,
                clockAuthoritative: Bool, parityVerdict: String, exactClone: Bool, claimParity: Bool,
                devicePercentile: Bool, productDeviceAcceptance: Bool, secretsInReport: Bool,
                observedTestResult: String, truthfulDeliveryRecorded: Bool) {
        self.sections = sections
        self.matrixProblems = matrixProblems
        self.clockSource = clockSource
        self.clockAuthoritative = clockAuthoritative
        self.parityVerdict = parityVerdict
        self.exactClone = exactClone
        self.claimParity = claimParity
        self.devicePercentile = devicePercentile
        self.productDeviceAcceptance = productDeviceAcceptance
        self.secretsInReport = secretsInReport
        self.observedTestResult = observedTestResult
        self.truthfulDeliveryRecorded = truthfulDeliveryRecorded
    }
}

public enum AssistantDeliveryHarness {
    public static let entryPoint = "AssistantDeliveryHarness.report"
    public static let portableCommand = "python3 qa/portable-core/prepare.py --group assistant-delivery --output /tmp/zeus-assistant-delivery-NEW --run --jobs 4"

    public static func report(matrix: AssistantMatrixDocument? = nil,
                               parity: ParityStudyInput = .none,
                               observedTestResult: String = "not run") -> DeliveryReport {
        let loaded: AssistantMatrixDocument
        let problems: [String]
        if let matrix {
            loaded = matrix
            problems = AssistantProductMatrix.problems(in: matrix)
        } else if let decoded = try? AssistantProductMatrix.load() {
            loaded = decoded
            problems = AssistantProductMatrix.problems(in: decoded)
        } else {
            loaded = AssistantMatrixDocument(
                schema: 0, note: "", whiteboard: AssistantMatrixWhiteboard(present: true, lookedFor: "", note: ""),
                holds: [], productRule: AssistantProductRule(
                    generalExplain: "missing", generalExplainId: "", generalExplainPath: "", goldenFixtures: [],
                    softDigests: "missing", softDigestId: "", zeusDesk: "missing", zeusDeskPull: 0, note: ""),
                rows: [])
            problems = ["matrix did not decode"]
        }
        let clock = AssistantClockBridge.select(AssistantClockBridge.thisCheckout())
        let parityReport = AssistantParityStudy.study(parity)
        // This harness stores paths. It does not open the files, so phase 8 stays blocked.
        let phases = AssistantPhasePlan.deliveryPhases(
            filesOpened: false, comparisonRecorded: parityReport.comparisonRecorded)
        let blocked = loaded.rows.filter { $0.status == "blocked" || $0.status == "unsupported" }.map(\.id)
        let sections = makeSections(clock: clock, parity: parityReport, phases: phases, blocked: blocked,
                                    observedTestResult: observedTestResult, rowCount: loaded.rows.count)
        let body = sections.map(\.detail).joined(separator: "\n") + observedTestResult
        let secrets = containsSecret(body)
        let indexed = sections.map(\.index) == Array(1...10)
        let feature38 = loaded.rows.first { $0.id == "F38" }
        let feature38Honest = feature38?.evidence == "unmeasured" && feature38?.status == "blocked"
            && feature38?.referenceParity == "unmeasured"
        let section9 = sections.first { $0.index == 9 }?.state
        let pairedBeat = parityReport.deltas.contains { $0.deltaSeconds != nil }
        let section9Honest = parityReport.comparisonRecorded
            ? section9 == "measured" : section9 == "unmeasured"
        let attestedWithoutBeats = parity.recordingsAttested && !pairedBeat
        let phase8Blocked = sections.first { $0.index == 10 }?.detail.contains("8:blocked") == true
        let recorded = indexed && problems.isEmpty && !secrets && feature38Honest && section9Honest
            && !parityReport.claimParity && !parityReport.exactClone
            && !attestedWithoutBeats
            && phase8Blocked
            && clock.authoritative && clock.source != AssistantClockBridge.stubSource
        return DeliveryReport(
            sections: sections, matrixProblems: problems, clockSource: clock.source,
            clockAuthoritative: clock.authoritative, parityVerdict: parityReport.verdict,
            exactClone: false, claimParity: false, devicePercentile: false,
            productDeviceAcceptance: false, secretsInReport: secrets,
            observedTestResult: observedTestResult, truthfulDeliveryRecorded: recorded)
    }

    private static func makeSections(clock: AssistantClockSelection, parity: ParityStudyReport,
                                     phases: [AssistantPhaseSnapshot], blocked: [String],
                                     observedTestResult: String, rowCount: Int) -> [DeliverySection] {
        let phaseLine = phases.map { "\($0.id):\($0.state)" }.joined(separator: " ")
        return [
            DeliverySection(index: 1, title: "Architecture reused", state: "recorded",
                            detail: "General explain anything is required and lives on ExplainShowcase. Roadster and Message Zeus are golden fixtures only. Soft Digests are void. Pull 754 is hold forever. Main already has onboarding, notch, chat, dictation, pointing, explanation playback, routines, and memory. Pull 947 landed on main at 634a75d1 with the scene protocol. Pull 949 landed on main at c5f5263e with walkthrough, approval, and snapshot records. Pull 950 landed on main at f808aa66 with the Roadster fixture and a stub playback clock. That stub is not the delivery clock. Sibling pulls 948, 951, and 952 add the speech clock, composer outline, and Claude card. Whiteboard pulls 954, 956, and 957 are open and are not on this checkout."),
            DeliverySection(index: 2, title: "Files changed", state: "recorded",
                            detail: "Sources/ZeusCore/Assistant, Tests/ZeusCoreTests/AssistantDeliveryHarnessTests.swift, qa/heyclicky-product-matrix.json, docs/HEYCLICKY-PRODUCT-DELIVERY.md, docs/HEYCLICKY-PARITY-STUDY.md, docs/HEYCLICKY-BUILDING-BLOCKS.md, docs/HEYCLICKY-PHASED-TESTS.md. No sibling core file is rewritten."),
            DeliverySection(index: 3, title: "Selected paths", state: "recorded",
                            detail: "Input stays on the existing voice and dictation path. Speech output stays on the existing speaker. The delivery clock on this checkout is \(clock.source). \(clock.reason) Live TTS, ScreenCaptureKit, and SceneKit were not run."),
            DeliverySection(index: 4, title: "Event schema", state: "recorded",
                            detail: "The versioned scene events landed with PR 947 in VoiceVisualScene.swift on main at 634a75d1. This branch does not publish a second schema. The illustrative composer-outline event in the product spec is an example contract, not a measured live cue."),
            DeliverySection(index: 5, title: "Permission and environment", state: "recorded",
                            detail: "Microphone, screen capture, and accessibility stay opt-in on the existing Zeus permission copy. No secret, token, or provider key is stored in this record. Signing and notarization were not run."),
            DeliverySection(index: 6, title: "Build and test", state: "recorded",
                            detail: "Command: \(portableCommand). Observed result: \(observedTestResult). Linux cannot build the Zeus app target."),
            DeliverySection(index: 7, title: "Per-feature matrix", state: "recorded",
                            detail: "qa/heyclicky-product-matrix.json has \(rowCount) rows. Blocked or unsupported ids: \(blocked.joined(separator: ", ")). Reference parity is unmeasured on every row."),
            DeliverySection(index: 8, title: "Measured timing", state: "recorded",
                            detail: "Proposed budgets are in AssistantTimingBudget. Observed results in this suite are synthetic fixture distributions with hardware marked not a device. They are not a device p95."),
            DeliverySection(index: 9, title: "Comparison recordings",
                            state: parity.comparisonRecorded ? "measured" : "unmeasured",
                            detail: "Verdict \(parity.verdict). exactClone is false. \(parity.uncertainty)"),
            DeliverySection(index: 10, title: "Limitations", state: "recorded",
                            detail: "Phases \(phaseLine). Pull 947 is on main at 634a75d1. Pull 949 is on main at c5f5263e. Pull 950 is on main at f808aa66 and its stub clock is not a result. Next work is to link PRs 948 and 951. Whiteboard pulls 954, 956, and 957 are not on this checkout. PR 952 is a separate card fix. PR 754 stays held forever. A preliminary study does not finish phase 8. Beat math does not finish phase 8 either, because this harness does not open the recordings."),
        ]
    }

    private static func containsSecret(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let markers = ["sk-", "api_key", "bearer ", "secret_key", "begin private"]
        return markers.contains { lowered.contains($0) }
    }
}
