import Foundation

/// F38 beat-compare evidence path.
///
/// A caller may supply Zeus sample-clock onsets and an authorized reference
/// recording manifest. The path records onset deltas only when that manifest
/// names a person, grants comparison, and shares beat ids with the Zeus trace.
/// A missing recording, a withheld grant, or a verdict field stays unmeasured.
/// `measuredPass` is false on every result. A delta of zero is not parity and
/// not a pass. This type does not open a file, play audio, or read the screen.
public struct VoiceVisualZeusBeat: Equatable, Sendable {
    public var id: String
    public var onsetSample: Int
    public init(id: String, onsetSample: Int) {
        self.id = id
        self.onsetSample = onsetSample
    }
}

public struct VoiceVisualReferenceBeat: Equatable, Sendable {
    public var id: String
    public var onsetMs: Int
    public init(id: String, onsetMs: Int) {
        self.id = id
        self.onsetMs = onsetMs
    }
}

public enum VoiceVisualRecordingGrant: Equatable, Sendable {
    case authorized
    case withheld
}

public struct VoiceVisualReferenceRecording: Equatable, Sendable {
    public var recordingId: String
    public var authorizedBy: String
    public var grant: VoiceVisualRecordingGrant
    public var beats: [VoiceVisualReferenceBeat]
    public init(recordingId: String, authorizedBy: String, grant: VoiceVisualRecordingGrant, beats: [VoiceVisualReferenceBeat]) {
        self.recordingId = recordingId
        self.authorizedBy = authorizedBy
        self.grant = grant
        self.beats = beats
    }
}

public struct VoiceVisualBeatDelta: Equatable, Sendable {
    public var beatId: String
    public var zeusOnsetMs: Int
    public var referenceOnsetMs: Int
    /// Zeus onset minus the reference onset. Positive means Zeus is later.
    public var deltaMs: Int
    public init(beatId: String, zeusOnsetMs: Int, referenceOnsetMs: Int, deltaMs: Int) {
        self.beatId = beatId
        self.zeusOnsetMs = zeusOnsetMs
        self.referenceOnsetMs = referenceOnsetMs
        self.deltaMs = deltaMs
    }
}

public struct VoiceVisualBeatCompareReport: Equatable, Sendable {
    public var recordingId: String
    public var authorizedBy: String
    public var rows: [VoiceVisualBeatDelta]
    public var unmatchedZeus: [String]
    public var unmatchedReference: [String]
    public let parity: String
    public var measuredPass: Bool { false }
    public init(recordingId: String, authorizedBy: String, rows: [VoiceVisualBeatDelta], unmatchedZeus: [String], unmatchedReference: [String]) {
        self.recordingId = recordingId
        self.authorizedBy = authorizedBy
        self.rows = rows
        self.unmatchedZeus = unmatchedZeus
        self.unmatchedReference = unmatchedReference
        self.parity = "unmeasured"
    }
}

public enum VoiceVisualBeatCompareVerdict: Equatable, Sendable {
    case unmeasured(reason: String)
    case deltas(VoiceVisualBeatCompareReport)

    public var parity: String { "unmeasured" }
    public var measuredPass: Bool { false }
}

public enum VoiceVisualBeatCompare {
    /// One hour. Longer marks are out of range rather than a measurement.
    public static let maxOnsetMs = 3_600_000
    private static let verdictWords: Set<String> = [
        "pass", "passed", "matched", "measured", "parity", "success", "fail", "failed",
    ]
    private static let allowedManifestKeys: Set<String> = ["recordingId", "authorizedBy", "grant", "beats"]
    private static let verdictKeys: Set<String> = [
        "status", "pass", "passed", "matched", "measured", "parity", "result", "verdict", "measuredPass",
    ]

    /// `claimedVerdict` is accepted and ignored. A label of pass or matched is not evidence.
    public static func evaluate(
        zeus: [VoiceVisualZeusBeat],
        reference: VoiceVisualReferenceRecording?,
        sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
        claimedVerdict _: String? = nil
    ) -> VoiceVisualBeatCompareVerdict {
        guard let reference else {
            return .unmeasured(reason: "No authorized reference recording was compared.")
        }
        guard reference.grant == .authorized else {
            return .unmeasured(reason: "The recording is not authorized.")
        }
        guard validId(reference.recordingId) else {
            return .unmeasured(reason: "The recording is not authorized.")
        }
        let authorizer = reference.authorizedBy.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = authorizerProblem(authorizer) {
            return .unmeasured(reason: problem)
        }
        guard !reference.beats.isEmpty else {
            return .unmeasured(reason: "The authorized recording has no beat marks.")
        }
        guard !zeus.isEmpty else {
            return .unmeasured(reason: "The Zeus trace has no beats.")
        }
        guard (try? VoiceVisualFakeClock(sampleRate: sampleRate, generationId: "f38")) != nil else {
            return .unmeasured(reason: "The sample rate is out of range.")
        }
        guard let zeusOnsets = onsets(zeus, sampleRate: sampleRate) else {
            return .unmeasured(reason: zeusProblem(zeus, sampleRate: sampleRate))
        }
        guard let referenceOnsets = referenceOnsets(reference.beats) else {
            return .unmeasured(reason: referenceProblem(reference.beats))
        }
        var rows: [VoiceVisualBeatDelta] = []
        var unmatchedReference: [String] = []
        for beat in reference.beats {
            guard let referenceMs = referenceOnsets[beat.id], let zeusMs = zeusOnsets[beat.id] else {
                unmatchedReference.append(beat.id)
                continue
            }
            rows.append(VoiceVisualBeatDelta(beatId: beat.id, zeusOnsetMs: zeusMs, referenceOnsetMs: referenceMs, deltaMs: zeusMs - referenceMs))
        }
        let unmatchedZeus = zeus.filter { referenceOnsets[$0.id] == nil }.map(\.id)
        guard !rows.isEmpty else {
            return .unmeasured(reason: "No beat id appears in both traces.")
        }
        return .deltas(VoiceVisualBeatCompareReport(
            recordingId: reference.recordingId,
            authorizedBy: authorizer,
            rows: rows,
            unmatchedZeus: unmatchedZeus,
            unmatchedReference: unmatchedReference))
    }

    /// Reads one manifest object. A verdict field, an unknown field, or malformed JSON stays unmeasured.
    public static func evaluate(
        zeus: [VoiceVisualZeusBeat],
        manifestJSON: String,
        sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate
    ) -> VoiceVisualBeatCompareVerdict {
        switch manifest(manifestJSON) {
        case .rejected(let reason):
            return .unmeasured(reason: reason)
        case .recording(let recording):
            return evaluate(zeus: zeus, reference: recording, sampleRate: sampleRate)
        }
    }

    private enum Manifest {
        case recording(VoiceVisualReferenceRecording)
        case rejected(String)
    }

    private static func manifest(_ json: String) -> Manifest {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .rejected("The recording manifest is not readable.")
        }
        let keys = Set(object.keys)
        if !keys.isDisjoint(with: verdictKeys) {
            return .rejected("A verdict field cannot authorize a measurement.")
        }
        guard keys == allowedManifestKeys else {
            return .rejected("The recording manifest is not readable.")
        }
        guard let recordingId = object["recordingId"] as? String,
              let authorizedBy = object["authorizedBy"] as? String,
              let grantName = object["grant"] as? String,
              let beatValues = object["beats"] as? [Any] else {
            return .rejected("The recording manifest is not readable.")
        }
        let grant: VoiceVisualRecordingGrant
        switch grantName {
        case "authorized": grant = .authorized
        case "withheld": grant = .withheld
        default: return .rejected("The recording manifest is not readable.")
        }
        var beats: [VoiceVisualReferenceBeat] = []
        for value in beatValues {
            guard let item = value as? [String: Any], Set(item.keys) == ["id", "onsetMs"],
                  let id = item["id"] as? String, let onset = integer(item["onsetMs"]) else {
                return .rejected("The recording manifest is not readable.")
            }
            beats.append(VoiceVisualReferenceBeat(id: id, onsetMs: onset))
        }
        return .recording(VoiceVisualReferenceRecording(recordingId: recordingId, authorizedBy: authorizedBy, grant: grant, beats: beats))
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let value, !(value is Bool), let number = value as? NSNumber else { return nil }
        let text = number.stringValue
        guard let parsed = Int(text), String(parsed) == text else { return nil }
        return parsed
    }

    private static func validId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= VoiceVisualLimits.maxIdLength && !id.contains(where: \.isWhitespace)
    }

    private static func authorizerProblem(_ name: String) -> String? {
        if name.isEmpty || name.count > VoiceVisualLimits.maxTextLength {
            return "The recording is not authorized."
        }
        if verdictWords.contains(name.lowercased()) {
            return "The recording manifest names a verdict instead of a person."
        }
        return nil
    }

    private static func onsets(_ beats: [VoiceVisualZeusBeat], sampleRate: Int) -> [String: Int]? {
        var onsets: [String: Int] = [:]
        onsets.reserveCapacity(beats.count)
        for beat in beats {
            guard validId(beat.id), onsets[beat.id] == nil else { return nil }
            guard let ms = milliseconds(samples: beat.onsetSample, sampleRate: sampleRate) else { return nil }
            onsets[beat.id] = ms
        }
        return onsets
    }

    private static func referenceOnsets(_ beats: [VoiceVisualReferenceBeat]) -> [String: Int]? {
        var onsets: [String: Int] = [:]
        onsets.reserveCapacity(beats.count)
        for beat in beats {
            guard validId(beat.id), onsets[beat.id] == nil else { return nil }
            guard beat.onsetMs >= 0, beat.onsetMs <= maxOnsetMs else { return nil }
            onsets[beat.id] = beat.onsetMs
        }
        return onsets
    }

    private static func milliseconds(samples: Int, sampleRate: Int) -> Int? {
        guard samples >= 0, sampleRate > 0, samples <= sampleRate * 3_600 else { return nil }
        let clock = try? VoiceVisualFakeClock(sampleRate: sampleRate, generationId: "f38")
        guard let clock else { return nil }
        let ms = clock.milliseconds(for: samples)
        guard ms >= 0, ms <= maxOnsetMs else { return nil }
        return ms
    }

    private static func zeusProblem(_ beats: [VoiceVisualZeusBeat], sampleRate: Int) -> String {
        var seen = Set<String>()
        for beat in beats {
            if !validId(beat.id) { return "A beat id is not usable." }
            if !seen.insert(beat.id).inserted { return "A beat id is duplicated." }
            if milliseconds(samples: beat.onsetSample, sampleRate: sampleRate) == nil {
                return "A beat onset is out of range."
            }
        }
        return "A beat onset is out of range."
    }

    private static func referenceProblem(_ beats: [VoiceVisualReferenceBeat]) -> String {
        var seen = Set<String>()
        for beat in beats {
            if !validId(beat.id) { return "A beat id is not usable." }
            if !seen.insert(beat.id).inserted { return "A beat id is duplicated." }
            if beat.onsetMs < 0 || beat.onsetMs > maxOnsetMs {
                return "A beat onset is out of range."
            }
        }
        return "A beat onset is out of range."
    }
}

/// Checkout evaluation for F38. The bundled list is empty. Names in that list
/// are not a measurement, and this function does not read them as a pass.
public enum VoiceVisualF38Evidence {
    public static let featureId = "F38"
    public static let bundledRecordingIds: [String] = []

    public static func checkoutVerdict() -> VoiceVisualBeatCompareVerdict {
        VoiceVisualBeatCompare.evaluate(zeus: [], reference: nil)
    }
}
