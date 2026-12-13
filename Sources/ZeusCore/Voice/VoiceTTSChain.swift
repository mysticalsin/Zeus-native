import Foundation

/// Active provider order for one utterance (K4), skipping paused engines.
public enum VoiceTTSChain {
    public static func providers(
        chosen: VoiceTTSProvider,
        availability: VoiceProviderFallback.Availability,
        isPaused: (VoiceTTSProvider) -> Bool
    ) -> [VoiceTTSProvider] {
        VoiceProviderFallback.chain(chosen: chosen, availability: availability)
            .filter { !isPaused($0) }
    }

    public static let firstAudioTimeout: TimeInterval = 4

    public enum FailureReason: Equatable, Sendable {
        case http401
        case quota
        case timeout
        case missingModel
        case offline
        case other(String)
    }
}
