// Translated from OpenUltron voice_id.py score/is_owner (Apache-2.0): the threshold and the let-through policy.
import Foundation

/// The setting that turns Voice ID on. Off by default; an imported settings file may not turn it on.
public enum VoiceIDSetting {
    public static let id = "voiceid.enabled"
    public static let defaultValue = false
}

/// What Voice ID thinks of one stretch of speech.
public enum VoiceIDVerdict: Equatable, Sendable {
    /// Sounds like the enrolled owner.
    case match
    /// Clearly someone else, or the room.
    case mismatch
    /// Not enough speech, no model, no print, or the model failed. Voice ID has no opinion.
    case unjudged
}

/// Voice ID is a filter, never an authorisation. This type holds the threshold and the two rules that follow from that:
/// the wake word fails open (only a clear mismatch is ignored, so a broken model never makes Zeus deaf) and a spoken
/// approval fails closed (only a clear match may resolve a card, so anything else leaves it for a click).
public struct VoiceIDPolicy: Equatable, Sendable {
    /// OpenUltron measured the owner at 0.36 to 0.54 and other voices near 0.1 on its own filterbank pipeline. Zeus
    /// feeds FluidAudio's Core ML WeSpeaker instead, so this is a starting value to confirm with a real voice.
    public static let defaultThreshold: Float = 0.3

    public let threshold: Float

    /// A threshold outside 0 to 1 (or not a number) falls back to the default rather than matching everyone or no one.
    public init(threshold: Float = VoiceIDPolicy.defaultThreshold) {
        self.threshold = (threshold.isFinite && threshold > 0 && threshold <= 1) ? threshold : Self.defaultThreshold
    }

    /// At or above the threshold is a match. No score is no opinion.
    public func verdict(score: Float?) -> VoiceIDVerdict {
        guard let score, score.isFinite else { return .unjudged }
        return score >= threshold ? .match : .mismatch
    }

    /// Judges one clip. It never throws and never fails towards "match": under 0.8 s of speech, no print, an embedder
    /// that throws or answers nothing, or an unusable vector are all `.unjudged`. The embedder is not called at all
    /// for a clip that is too short.
    public func judge(samples: [Float], sampleRate: Int = 16_000, print: VoicePrint?,
                      embed: ([Float]) throws -> [Float]?) -> VoiceIDVerdict {
        guard let print, SpeechSeconds.seconds(samples: samples, sampleRate: sampleRate) >= SpeechSeconds.minimum else {
            return .unjudged
        }
        guard let embedding = try? embed(samples) else { return .unjudged }
        return verdict(score: print.cosine(to: embedding))
    }

    /// Whether the wake word may fire. `nil` means Voice ID is not in play (off, or nothing enrolled): everyone is heard.
    public static func wakeAdmits(_ verdict: VoiceIDVerdict?) -> Bool {
        verdict != .mismatch
    }

    /// Whether a spoken yes may resolve a review card. `nil` means Voice ID is not in play: the old rule stands.
    public static func approvalAdmits(_ verdict: VoiceIDVerdict?) -> Bool {
        verdict == nil || verdict == .match
    }
}
