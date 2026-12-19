import Foundation

/// Binds a spoken yes, no, or open to the card that was on screen when listening started.
public enum SpokenApprovalCapture {
    /// The card id to keep. A blank id is the same as no card.
    public static func atSpeechStart(displayedCardID: String?) -> String? {
        guard let displayedCardID else { return nil }
        let trimmed = SpokenApprovalCaptureBox.trimmedCardID(displayedCardID)
        guard !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// Whether that spoken answer may resolve the card on screen now.
    ///
    /// `voice` is what Voice ID thought of the speaker. `nil` means Voice ID is not in play (off, or nothing
    /// enrolled) and the rule is exactly the one above. Once it is in play only a match may resolve the card: a
    /// mismatch or an unjudged clip (too short, no model, a failed model) leaves the card for a click.
    public static func applies(capturedCardID: String?, displayedCardID: String?, voice: VoiceIDVerdict? = nil) -> Bool {
        guard let capturedCardID, let displayedCardID, capturedCardID == displayedCardID else { return false }
        return VoiceIDPolicy.approvalAdmits(voice)
    }
}
