import Foundation

/// Dictation into a destination, distinct from a conversation request.
/// A secure, changed, or unverified field keeps the text and offers copy.
/// Clipboard restoration is only for an explicit clipboard insertion.
public enum AssistantDictation {
    public enum Method: String, Equatable, Sendable {
        case accessibility, clipboard
    }

    public struct Destination: Equatable, Sendable {
        public var verified: Bool
        public var secure: Bool
        public var changed: Bool
        public var editable: Bool

        public init(verified: Bool, secure: Bool, changed: Bool, editable: Bool) {
            self.verified = verified
            self.secure = secure
            self.changed = changed
            self.editable = editable
        }
    }

    public struct Decision: Equatable, Sendable {
        public var inserts: Bool
        public var retainText: Bool
        public var offerCopy: Bool
        public var restoreClipboard: Bool
        public var reason: String

        public init(inserts: Bool, retainText: Bool, offerCopy: Bool, restoreClipboard: Bool, reason: String) {
            self.inserts = inserts
            self.retainText = retainText
            self.offerCopy = offerCopy
            self.restoreClipboard = restoreClipboard
            self.reason = reason
        }
    }

    public static func decide(destination: Destination, method: Method) -> Decision {
        if destination.secure {
            return hold("That field is secure. The text stays here for you to copy.")
        }
        if destination.changed {
            return hold("The focused field changed. The text was not inserted.")
        }
        if !destination.verified {
            return hold("The destination could not be verified. The text was not inserted.")
        }
        if !destination.editable {
            return hold("That field cannot be edited. The text was not inserted.")
        }
        return Decision(inserts: true, retainText: false, offerCopy: false,
                        restoreClipboard: method == .clipboard,
                        reason: method == .clipboard
                            ? "Inserting through the clipboard and restoring what was there."
                            : "Inserting into the verified field.")
    }

    /// Talk transcripts replace the partial. They are not concatenated onto it.
    public static func replacePartial(_ partial: String, with final: String) -> String {
        final
    }

    private static func hold(_ reason: String) -> Decision {
        Decision(inserts: false, retainText: true, offerCopy: true, restoreClipboard: false, reason: reason)
    }
}

/// Typed send. The composer keeps the unsent text when the provider never accepts it,
/// unless the person has already started a newer draft.
public enum AssistantTypedComposer {
    public static func restore(current: String, submitted: String, providerAccepted: Bool) -> String {
        if providerAccepted { return current }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return current }
        return submitted
    }
}
