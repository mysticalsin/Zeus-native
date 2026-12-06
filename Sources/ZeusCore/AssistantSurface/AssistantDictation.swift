import Foundation

/// Dictation into a destination, distinct from a conversation request.
/// A secure, changed, or unverified field keeps the text and offers copy.
/// Clipboard restoration is only for an explicit clipboard insertion.
public enum AssistantDictation {
    public enum Method: String, Equatable, Sendable {
        case accessibility, clipboard
    }

    /// Why a field is absent. A missing capture is not a changed field, and a
    /// captured field that is no longer focused is gone, not changed.
    public enum Absence: Equatable, Sendable {
        case none
        case missingCapture
        case missingFocus
    }

    public struct Destination: Equatable, Sendable {
        public var verified: Bool
        public var secure: Bool
        public var changed: Bool
        public var editable: Bool
        public var absence: Absence

        public init(verified: Bool, secure: Bool, changed: Bool, editable: Bool, absence: Absence = .none) {
            self.verified = verified
            self.secure = secure
            self.changed = changed
            self.editable = editable
            self.absence = absence
        }
    }

    /// `captured` is the field this turn started in. `focused` is the field focused now.
    /// `sameElement` is only read when both exist.
    public static func classify(captured: Bool, focused: Bool, sameElement: Bool, secure: Bool, editable: Bool) -> Destination {
        if !captured {
            return Destination(verified: false, secure: false, changed: false, editable: false, absence: .missingCapture)
        }
        if !focused {
            return Destination(verified: false, secure: false, changed: false, editable: false, absence: .missingFocus)
        }
        return Destination(verified: true, secure: secure, changed: !sameElement, editable: editable, absence: .none)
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
        switch destination.absence {
        case .missingCapture:
            return hold("The field this turn started in was not captured. The text was not inserted.")
        case .missingFocus:
            return hold("The focused field is gone. The text was not inserted.")
        case .none:
            break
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

/// A send the router cannot deliver. The line stays in the composer.
/// Neither the user line nor a failed assistant notice is stored.
public enum AssistantUnroutedSend {
    public struct Record: Equatable, Sendable {
        public var storeUserLine: Bool
        public var storeAssistantNotice: Bool
        public var restoreDraft: Bool
        public var notice: String

        public init(storeUserLine: Bool, storeAssistantNotice: Bool, restoreDraft: Bool, notice: String) {
            self.storeUserLine = storeUserLine
            self.storeAssistantNotice = storeAssistantNotice
            self.restoreDraft = restoreDraft
            self.notice = notice
        }
    }

    public static func record(routed: Bool, reason: String) -> Record {
        if routed {
            return Record(storeUserLine: true, storeAssistantNotice: false, restoreDraft: false, notice: "")
        }
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let notice = trimmed.isEmpty ? "Zeus is not connected. The line stays in the composer." : trimmed
        return Record(storeUserLine: false, storeAssistantNotice: false, restoreDraft: true, notice: notice)
    }
}
