import Foundation

/// One semantic beat on one recording. Alignment uses `beatID`, not a shared video clock.
public struct ParityAnnotation: Equatable, Sendable {
    public var beatID: String
    public var onsetSeconds: Double?

    public init(beatID: String, onsetSeconds: Double?) {
        self.beatID = beatID
        self.onsetSeconds = onsetSeconds
    }
}

public struct ParityTake: Equatable, Sendable {
    public var index: Int
    public var reference: [ParityAnnotation]
    public var zeus: [ParityAnnotation]

    public init(index: Int, reference: [ParityAnnotation], zeus: [ParityAnnotation]) {
        self.index = index
        self.reference = reference
        self.zeus = zeus
    }
}

public struct ParityStudyInput: Equatable, Sendable {
    public var authorized: Bool
    public var referenceRecordingPath: String?
    public var zeusRecordingPath: String?
    public var systemAudioConsent: Bool
    public var takes: [ParityTake]
    public var conditions: MeasurementConditions
    /// A path string is not a recording. The caller sets this only after the files were actually kept.
    public var recordingsAttested: Bool

    public init(authorized: Bool, referenceRecordingPath: String?, zeusRecordingPath: String?,
                systemAudioConsent: Bool, takes: [ParityTake], conditions: MeasurementConditions,
                recordingsAttested: Bool = false) {
        self.authorized = authorized
        self.referenceRecordingPath = referenceRecordingPath
        self.zeusRecordingPath = zeusRecordingPath
        self.systemAudioConsent = systemAudioConsent
        self.takes = takes
        self.conditions = conditions
        self.recordingsAttested = recordingsAttested
    }

    public static let none = ParityStudyInput(
        authorized: false, referenceRecordingPath: nil, zeusRecordingPath: nil, systemAudioConsent: false,
        takes: [], conditions: .notADevice, recordingsAttested: false)
}

public struct ParityBeatDelta: Equatable, Sendable {
    public var beatID: String
    public var takeIndex: Int
    /// Zeus onset minus reference onset, in seconds. Nil when either side was not annotated.
    public var deltaSeconds: Double?

    public init(beatID: String, takeIndex: Int, deltaSeconds: Double?) {
        self.beatID = beatID
        self.takeIndex = takeIndex
        self.deltaSeconds = deltaSeconds
    }
}

/// A measured comparison is still not an exact clone and not a parity claim.
public struct ParityStudyReport: Equatable, Sendable {
    public var verdict: String
    public var exactClone: Bool
    public var claimParity: Bool
    public var preliminary: Bool
    public var deltas: [ParityBeatDelta]
    public var uncertainty: String
    public var missingBeats: Int

    /// Section 9 and phase 8 share this predicate. A measured verdict that is still
    /// preliminary has not finished the comparison.
    public var comparisonRecorded: Bool {
        verdict == AssistantParityStudy.measured && !preliminary && deltas.contains { $0.deltaSeconds != nil }
    }

    public init(verdict: String, exactClone: Bool, claimParity: Bool, preliminary: Bool,
                deltas: [ParityBeatDelta], uncertainty: String, missingBeats: Int) {
        self.verdict = verdict
        self.exactClone = exactClone
        self.claimParity = claimParity
        self.preliminary = preliminary
        self.deltas = deltas
        self.uncertainty = uncertainty
        self.missingBeats = missingBeats
    }
}

public enum AssistantParityStudy {
    public static let minimumRepetitions = 10
    public static let unmeasured = "unmeasured"
    public static let measured = "measured"

    public static func study(_ input: ParityStudyInput) -> ParityStudyReport {
        if AssistantProofHost.isForbidden(hardware: input.conditions.hardware,
                                          operatingSystem: input.conditions.operatingSystem) {
            return ParityStudyReport(
                verdict: unmeasured, exactClone: false, claimParity: false, preliminary: true,
                deltas: [], uncertainty: "Totos and Mac hosts are not proof for this record.",
                missingBeats: 0)
        }
        let referencePath = recordingPath(input.referenceRecordingPath)
        let zeusPath = recordingPath(input.zeusRecordingPath)
        let pathsPresent = referencePath != nil && zeusPath != nil && referencePath != zeusPath
        if !input.systemAudioConsent && input.authorized && input.recordingsAttested
            && pathsPresent && !input.takes.isEmpty {
            return ParityStudyReport(
                verdict: unmeasured, exactClone: false, claimParity: false, preliminary: true,
                deltas: [], uncertainty: "System audio consent was not set. This harness does not capture audio and does not score a comparison without that consent.",
                missingBeats: 0)
        }
        let blocked = !input.authorized || !input.recordingsAttested
            || !pathsPresent
            || input.takes.isEmpty
            || !input.systemAudioConsent
        if blocked {
            return ParityStudyReport(
                verdict: unmeasured, exactClone: false, claimParity: false, preliminary: true,
                deltas: [], uncertainty: "No authorized reference and Zeus recordings were compared.",
                missingBeats: 0)
        }
        var deltas: [ParityBeatDelta] = []
        var missing = 0
        for take in input.takes {
            let ids = orderedBeatIDs(take)
            for id in ids {
                let reference = uniqueOnset(take.reference, id: id)
                let zeus = uniqueOnset(take.zeus, id: id)
                if let reference, let zeus, reference.isFinite, zeus.isFinite {
                    deltas.append(ParityBeatDelta(beatID: id, takeIndex: take.index, deltaSeconds: zeus - reference))
                } else {
                    missing += 1
                    deltas.append(ParityBeatDelta(beatID: id, takeIndex: take.index, deltaSeconds: nil))
                }
            }
        }
        let paired = deltas.filter { $0.deltaSeconds != nil }
        if paired.isEmpty {
            return ParityStudyReport(
                verdict: unmeasured, exactClone: false, claimParity: false, preliminary: true,
                deltas: deltas, uncertainty: "No paired semantic beat was annotated.",
                missingBeats: max(missing, input.takes.count))
        }
        let enough = input.takes.count >= minimumRepetitions && input.conditions.complete && missing == 0
        let uncertainty = """
        Measured by semantic beat. One-frame quantization, audio and video capture offset, \
        and output-device latency are not removed. A small sample is preliminary. \
        This report does not infer a private implementation.
        """
        return ParityStudyReport(
            verdict: measured, exactClone: false, claimParity: false, preliminary: !enough,
            deltas: deltas, uncertainty: uncertainty, missingBeats: missing)
    }

    /// One finite onset for the beat. A duplicate id is not a measurement.
    /// A blank id is not a beat. Leading and trailing space do not make a second beat.
    private static func uniqueOnset(_ annotations: [ParityAnnotation], id: String) -> Double? {
        let matches = annotations.filter { beatID($0.beatID) == id }
        guard matches.count == 1, let onset = matches[0].onsetSeconds, onset.isFinite, onset >= 0 else { return nil }
        return onset
    }

    private static func orderedBeatIDs(_ take: ParityTake) -> [String] {
        var seen: [String] = []
        for annotation in take.reference + take.zeus {
            let id = beatID(annotation.beatID)
            guard !id.isEmpty, !seen.contains(id) else { continue }
            seen.append(id)
        }
        return seen
    }

    private static func beatID(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A path of only space is not a recording. The same path on both sides is one file, not a comparison.
    private static func recordingPath(_ path: String?) -> String? {
        guard let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
