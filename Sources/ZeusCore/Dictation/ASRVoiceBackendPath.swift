import Foundation

/// The second pass of a voice utterance, after the chosen speech engine has already answered.
///
/// Apple's live words stay when they exist. A blank live transcript is decoded by Apple only.
/// A cancellation, unusable samples, or a repeat of the engine that just failed starts nothing else.
/// No cloud engine is added on this path.
public enum ASRVoiceBackendPath {
    public enum Next: Equatable, Sendable {
        /// The chosen engine's words. No second decode.
        case chosen(String)
        /// Apple's live words. No second decode. `toast` is nil when the chosen engine returned blank text.
        case live(text: String, toast: String?)
        /// Decode the samples with Apple on this Mac.
        case apple(toast: String)
        /// Do not decode and do not keep words.
        case silent
    }

    /// The only backend a failed voice turn may still ask.
    public static let appleRecovery: [TranscriptionEngineKind] = [.apple]

    /// Empty, NaN, and infinite buffers are not audio. A finite buffer, including silence, is.
    public static func samplesUsable(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return false }
        return samples.allSatisfy(\.isFinite)
    }

    /// A cancelled turn must not start the next backend.
    public static func stops(_ error: Error) -> Bool {
        error is CancellationError || Task.isCancelled
    }

    /// What may still run once `chosen` has returned or thrown.
    public static func afterChosen(
        chosen: TranscriptionEngineKind,
        outcome: DictationFallback.Outcome,
        live: String,
        cancelled: Bool,
        samplesUsable: Bool
    ) -> Next {
        switch DictationFallback.decide(chosen: chosen, outcome: outcome, live: live) {
        case .keep(let text):
            return .chosen(text)
        case .useLive(let text, let toast):
            return .live(text: text, toast: toast)
        case .retranscribe(let toast):
            guard !cancelled, samplesUsable, chosen != .apple else { return .silent }
            return .apple(toast: toast)
        case .nothing:
            return .silent
        }
    }
}
