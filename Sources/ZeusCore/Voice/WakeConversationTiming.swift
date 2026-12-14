import Foundation

/// Timing for wake-word hands-free conversation (O20).
public enum WakeConversationTiming {
    public static let silenceAfterSpeech: TimeInterval = 90
    public static let silenceWhenEmpty: TimeInterval = 90
    public static let hardLimit: TimeInterval = 180
    /// Once speech is heard in a wake hands-free turn, finish after this brief quiet pause
    /// instead of waiting 90 seconds before sending the request.
    public static let endOfUtteranceSilenceMs: Int = 650
}
