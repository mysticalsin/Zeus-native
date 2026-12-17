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

    /// The voiceprint, once all clips are in.
    public func finish() -> VoicePrint? {
        embeddings.count == Self.clipCount ? VoicePrint.enrolled(from: embeddings) : nil
    }
}
