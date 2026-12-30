import Foundation

/// The enrolment steps: the owner reads three lines aloud, each clip needs enough speech and a usable embedding, and
/// the voiceprint is the unit-length mean of the three. Pure: it holds embeddings only, never the audio it was shown.
public struct VoiceEnrollmentPlan: Equatable, Sendable {
    public static let clipCount = 3
    /// Read-aloud lines. Each says the wake phrase, so the print is made from the speech it will later judge.
    public static let lines = [
        "Hey Zeus, what's the weather like today?",
        "Hey Zeus, open my calendar and read what is next.",
        "Hey Zeus, set a timer for ten minutes and remind me to stretch.",
    ]

    public enum Step: Equatable, Sendable {
        case read(index: Int, of: Int, line: String)
        case complete
    }

    public enum ClipResult: Equatable, Sendable {
        case accepted
        /// Under 0.8 s of voice: read the line again.
        case tooShort
        /// The model gave nothing usable for this clip.
        case unreadable
        case alreadyComplete
    }

    public private(set) var embeddings: [[Float]] = []

    public init() {}

    public var accepted: Int { embeddings.count }

    public var step: Step {
        embeddings.count >= Self.clipCount
            ? .complete
            : .read(index: embeddings.count, of: Self.clipCount, line: Self.lines[embeddings.count])
    }

    /// Offers one recorded clip and its embedding. A refused clip leaves the step where it was.
    public mutating func offer(samples: [Float], embedding: [Float]?, sampleRate: Int = 16_000) -> ClipResult {
        guard embeddings.count < Self.clipCount else { return .alreadyComplete }
        guard SpeechSeconds.seconds(samples: samples, sampleRate: sampleRate) >= SpeechSeconds.minimum else { return .tooShort }
        guard let embedding, VoicePrint(embedding: embedding) != nil else { return .unreadable }
        embeddings.append(embedding)
        return .accepted
    }

    public enum Outcome: Equatable, Sendable {
        case incomplete
        /// A clip did not sound like the other two (it scored under 0.5 against them): not one voice, or a bad read.
        case inconsistent
        case enrolled(VoicePrint)
    }

    /// How alike each clip is to the other clips: its cosine against the unit-length mean of the rest. Nil until all
    /// clips are in, or when a score cannot be computed.
    public func selfScores() -> [Float]? {
        guard embeddings.count == Self.clipCount else { return nil }
        var scores: [Float] = []
        for index in embeddings.indices {
            let others = embeddings.enumerated().filter { $0.offset != index }.map(\.element)
            guard let mean = VoicePrint.enrolled(from: others), let score = mean.cosine(to: embeddings[index]) else { return nil }
            scores.append(score)
        }
        return scores
    }

    /// Two distinct spoken sentences never produce near-identical embeddings; a pair at or above this ceiling is rejected as a replay.
    public static let replayCeiling: Float = 0.9999

    private func containsReplay() -> Bool {
        for i in 0..<embeddings.count {
            guard let first = VoicePrint(embedding: embeddings[i]) else { return true }
            for j in (i + 1)..<embeddings.count {
                guard let score = first.cosine(to: embeddings[j]) else { return true }
                if score >= Self.replayCeiling { return true }
            }
        }
        return false
    }

    /// The result once all clips are in: the print with this owner's own threshold, or a refusal when the clips
    /// disagree or replay the same recording.
    public var outcome: Outcome {
        guard embeddings.count == Self.clipCount else { return .incomplete }
        guard !containsReplay(),
              let scores = selfScores(), scores.allSatisfy({ $0 >= VoiceIDPolicy.enrolmentFloor }),
              let print = VoicePrint.enrolled(from: embeddings, threshold: VoiceIDPolicy.calibratedThreshold(selfScores: scores))
        else { return .inconsistent }
        return .enrolled(print)
    }

    /// The voiceprint, once all clips are in and agree.
    public func finish() -> VoicePrint? {
        if case .enrolled(let print) = outcome { return print }
        return nil
    }
}
