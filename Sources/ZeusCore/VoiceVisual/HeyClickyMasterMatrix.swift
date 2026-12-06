import Foundation

/// Proposed fixture-clock budgets for the HeyClicky-like scene.
///
/// These numbers are a Zeus proposal. They are not a measured HeyClicky latency,
/// edge error, or frame time. `HeyClickyParityHarness` can score a fixture
/// against them. It cannot turn them into reference parity.
public enum HeyClickyBudgets {
    public static let evidence = "proposed"
    /// How far past a cue's `atMs` the fixture playhead may be and still count as on time.
    public static let cueOnsetMs = 80
    /// Declared composer-outline offset, in points. Not a live pixel measurement.
    public static let composerEdgeMedianPt = 3.0
    public static let composerEdgeMaxPt = 6.0
    /// Caller corner radius versus the outline, in points.
    public static let cornerRadiusDeltaPt = 4.0
    /// Short TalkDraw overlay. The Roadster hook is a different path and is not clipped to this.
    public static let shortOverlayMarks = TalkDraw.maxMarks
    public static let note = "Fixture-clock proposal only. No authorized HeyClicky recording was compared."
}

/// Standing holds for this slice. A true flag means the hold was broken.
public enum HeyClickyHolds {
    public static let softDigestsAdded = false
    public static let menuBarToolkit754Implemented = false
    public static let cap3Restored = false
    public static let metisChanged = false
    public static let inventRemeasurePerformed = false
}

public enum HeyClickyFixtureVerdict: String, Equatable, Sendable, CaseIterable {
    /// The fixture clock or the caller-supplied bounds met a proposed budget.
    case withinProposedBudget
    /// The fixture missed a proposed budget. This is a contract miss, not a device measurement.
    case outsideProposedBudget
    /// An action that must not happen did not happen: sending, clipping, calling a late cue on time, or drawing after cancel.
    case refused
    /// No authorized recording was compared.
    case unmeasured
    /// The named change stays out of this slice.
    case held
}

public struct HeyClickyMatrixRow: Equatable, Sendable {
    public var id: String
    public var capability: String
    public var evidence: String
    public var budget: String
    public var verdict: HeyClickyFixtureVerdict
    public var referenceStatus: String
    public var detail: String

    public init(id: String, capability: String, evidence: String, budget: String,
                verdict: HeyClickyFixtureVerdict, referenceStatus: String, detail: String) {
        self.id = id
        self.capability = capability
        self.evidence = evidence
        self.budget = budget
        self.verdict = verdict
        self.referenceStatus = referenceStatus
        self.detail = detail
    }
}

public struct HeyClickyParityReport: Equatable, Sendable {
    public var matrix: [HeyClickyMatrixRow]
    public var referenceStatus: String
    public var recordingAuthorized: Bool
    /// Always false. This harness does not compare a recording, so it cannot report a measured pass.
    public var measuredPass: Bool
    /// Always false. `matched` would claim reference parity.
    public var matched: Bool
}

/// Scores the VoiceVisual composer hook and the Roadster fixture clock.
///
/// Reference status stays `unmeasured`. `measuredPass` and `matched` stay false
/// whether or not the caller supplies a recording id. The authorized set in this
/// checkout is empty, and recognizing an id would still not compare pixels or audio.
public enum HeyClickyParityHarness {
    public static let evidenceNote = "Rows are proposed requirements or fixture-clock checks. Reference parity is unmeasured. No row is matched to a HeyClicky recording."
    /// Empty. This checkout has no authorized HeyClicky or Zeus comparison recording.
    public static let authorizedRecordingIds: Set<String> = []

    public static func recordingAuthorized(_ id: String?) -> Bool {
        guard let id, !id.isEmpty else { return false }
        return authorizedRecordingIds.contains(id)
    }

    /// First sample whose playhead is past `atMs + durationMs`.
    public static func samplesPastCue(atMs: Int, durationMs: Int, sampleRate: Int) -> Int {
        let targetMs = atMs + durationMs + 1
        return Int((Double(targetMs) * Double(sampleRate) / 1000.0).rounded(.up))
    }

    public static func report(recordingId: String? = nil) throws -> HeyClickyParityReport {
        let referenceStatus = "unmeasured"
        var matrix: [HeyClickyMatrixRow] = []

        let grounding = try VoiceVisualComposerGrounding(
            targetId: "message-composer", captureRevision: 7, x: -1200, y: 40,
            width: 420, height: 52, cornerRadiusPt: 16)
        let outline = try VoiceVisualComposerFixture.outline(
            grounding: grounding, displayWidth: 1440, displayHeight: 900, originX: -1920, originY: 0, atMs: 1200)
        let deviation = VoiceVisualComposerFixture.edgeDeviationPt()
        let radiusDelta = abs(outline.cornerRadiusPt - grounding.cornerRadiusPt)
        let edgeOK = deviation.median <= HeyClickyBudgets.composerEdgeMedianPt
            && deviation.max <= HeyClickyBudgets.composerEdgeMaxPt
            && radiusDelta <= HeyClickyBudgets.cornerRadiusDeltaPt
        let passive = outline.passiveClickThrough && outline.sendsMessage == false
        matrix.append(HeyClickyMatrixRow(
            id: "hey-composer",
            capability: "Message Zeus outline hugs caller bounds and does not send",
            evidence: HeyClickyBudgets.evidence,
            budget: "declared offset median \(HeyClickyBudgets.composerEdgeMedianPt) pt, max \(HeyClickyBudgets.composerEdgeMaxPt) pt, corner radius within \(HeyClickyBudgets.cornerRadiusDeltaPt) pt",
            verdict: (edgeOK && passive) ? .withinProposedBudget : .outsideProposedBudget,
            referenceStatus: referenceStatus,
            detail: "Fixture declared offset median \(deviation.median) pt and max \(deviation.max) pt. Corner delta \(radiusDelta) pt. sendsMessage is \(outline.sendsMessage). This is not a live overlay measurement."))

        let sampleRate = VoiceVisualFakeClock.defaultSampleRate
        var clock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: "parity")
        let spans = try VoiceVisualFakeClock.spans(VoiceVisualRoadsterFixture.phrases.map { ($0.id, $0.sampleCount) })
        let events = try VoiceVisualRoadsterFixture.events(generationId: "parity")
        var onsetOK = !spans.isEmpty && spans.count == events.count
        if onsetOK {
            for pair in zip(spans, events) {
                guard let cue = pair.1.cue else { onsetOK = false; break }
                try clock.seek(to: pair.0.startSample)
                guard let error = clock.onsetErrorMs(pair.0) else { onsetOK = false; break }
                let onTime = error <= HeyClickyBudgets.cueOnsetMs
                    && cue.atMs == clock.playheadMs
                    && clock.timing(atMs: cue.atMs, durationMs: cue.durationMs) == .due(onsetErrorMs: error)
                if !onTime { onsetOK = false }
            }
        }
        matrix.append(HeyClickyMatrixRow(
            id: "hey-onset",
            capability: "Each Roadster phrase starts inside the proposed onset budget",
            evidence: "fixtureClock",
            budget: "onset error at the phrase-start sample is at most \(HeyClickyBudgets.cueOnsetMs) ms",
            verdict: onsetOK ? .withinProposedBudget : .outsideProposedBudget,
            referenceStatus: referenceStatus,
            detail: "Scored on VoiceVisualFakeClock at \(sampleRate) Hz. Not a device p95 and not a HeyClicky recording."))

        let firstCue = events.first?.cue
        let lateVerdict: HeyClickyFixtureVerdict
        let lateDetail: String
        if let firstCue {
            let lateSamples = samplesPastCue(atMs: firstCue.atMs, durationMs: firstCue.durationMs, sampleRate: sampleRate)
            try clock.seek(to: lateSamples)
            if case .late = clock.timing(atMs: firstCue.atMs, durationMs: firstCue.durationMs) {
                lateVerdict = .refused
                lateDetail = "A sample past the cue window stays late. It is not rewritten as inside the \(HeyClickyBudgets.cueOnsetMs) ms onset budget."
            } else {
                lateVerdict = .outsideProposedBudget
                lateDetail = "The fixture clock did not report the past-window sample as late."
            }
        } else {
            lateVerdict = .outsideProposedBudget
            lateDetail = "The Roadster hook has no cue to score."
        }
        matrix.append(HeyClickyMatrixRow(
            id: "hey-late",
            capability: "A cue past its window stays late",
            evidence: "fixtureClock",
            budget: "lateness is reported and is not called on time",
            verdict: lateVerdict,
            referenceStatus: referenceStatus,
            detail: lateDetail))

        clock.cancelGeneration()
        let dropped = firstCue.map { clock.timing(atMs: $0.atMs, durationMs: $0.durationMs) == .dropped } ?? false
        matrix.append(HeyClickyMatrixRow(
            id: "hey-cancel",
            capability: "A cancelled generation does not draw the cue",
            evidence: "fixtureClock",
            budget: "cancelled playhead drops the cue",
            verdict: dropped ? .refused : .outsideProposedBudget,
            referenceStatus: referenceStatus,
            detail: dropped ? "Cancel drops the cue." : "Cancel did not drop the cue."))

        let distinct = events.count > HeyClickyBudgets.shortOverlayMarks && HeyClickyBudgets.shortOverlayMarks == TalkDraw.maxMarks
        matrix.append(HeyClickyMatrixRow(
            id: "hey-mark-cap",
            capability: "The Roadster hook is not clipped to the short overlay cap",
            evidence: "fixtureClock",
            budget: "short overlay cap \(HeyClickyBudgets.shortOverlayMarks); Roadster phrase cues stay complete",
            verdict: distinct ? .withinProposedBudget : .outsideProposedBudget,
            referenceStatus: referenceStatus,
            detail: "Roadster hook has \(events.count) phrase cues. Short overlay cap is \(HeyClickyBudgets.shortOverlayMarks). This harness does not drop Roadster cues to fit that cap."))

        let authorized = recordingAuthorized(recordingId)
        let referenceDetail: String
        if recordingId == nil || recordingId?.isEmpty == true {
            referenceDetail = "No authorized reference recording was compared."
        } else if !authorized {
            referenceDetail = "Recording id was not in the authorized set. No comparison ran."
        } else {
            referenceDetail = "Recording id is authorized, and this harness does not compare pixels or audio."
        }
        matrix.append(HeyClickyMatrixRow(
            id: "hey-F38",
            capability: "Reference parity",
            evidence: "unmeasured",
            budget: "none until an authorized recording is compared by a later harness",
            verdict: .unmeasured,
            referenceStatus: referenceStatus,
            detail: referenceDetail))

        matrix.append(hold("hey-hold-soft-digests", "Soft Digests stay off", kept: !HeyClickyHolds.softDigestsAdded))
        matrix.append(hold("hey-hold-754", "Menu-bar toolkit item 754 stays unimplemented", kept: !HeyClickyHolds.menuBarToolkit754Implemented))
        matrix.append(hold("hey-hold-cap3", "Cap3 stays deleted", kept: !HeyClickyHolds.cap3Restored))
        matrix.append(hold("hey-hold-metis", "Metis stays unchanged", kept: !HeyClickyHolds.metisChanged))
        matrix.append(hold("hey-hold-remeasure", "Invent remasure stays parked", kept: !HeyClickyHolds.inventRemeasurePerformed))

        return HeyClickyParityReport(
            matrix: matrix,
            referenceStatus: referenceStatus,
            recordingAuthorized: authorized,
            measuredPass: false,
            matched: false)
    }

    private static func hold(_ id: String, _ capability: String, kept: Bool) -> HeyClickyMatrixRow {
        HeyClickyMatrixRow(
            id: id, capability: capability, evidence: "held", budget: "not in this slice",
            verdict: kept ? .held : .outsideProposedBudget, referenceStatus: "unmeasured",
            detail: kept ? "Hold kept." : "Hold broken.")
    }
}
