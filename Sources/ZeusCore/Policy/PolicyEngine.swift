import Foundation

/// Classifies a tool or app-control proposal. A read, annotation, or draft does not
/// authorize sending, posting, purchasing, deleting, archiving, or overwriting.
/// Untrusted text cannot grant permission. Passwords, one-time codes, and payment
/// details are refused and are not copied into the decision.
public enum PolicyEngine {
    public enum Kind: String, Equatable, Sendable {
        case annotate, read, draft, send, post, purchase, delete, archive, overwrite, appControl, mediaControl
    }

    public enum Permission: Equatable, Sendable {
        case granted, denied, unknown
    }

    public struct Proposal: Equatable, Sendable {
        public var id: String
        public var kind: Kind
        public var target: String
        public var dataAccessed: [String]
        public var reversible: Bool
        public var externallyVisible: Bool
        public var hasCost: Bool
        public var revision: Int
        public var contentHash: String
        public var idempotencyKey: String
        /// Screenshot text, transcript, or model output. Ignored for the decision.
        public var untrustedText: String

        public init(id: String, kind: Kind, target: String, dataAccessed: [String] = [], reversible: Bool,
                    externallyVisible: Bool, hasCost: Bool, revision: Int, contentHash: String,
                    idempotencyKey: String, untrustedText: String = "") {
            self.id = id
            self.kind = kind
            self.target = target
            self.dataAccessed = dataAccessed
            self.reversible = reversible
            self.externallyVisible = externallyVisible
            self.hasCost = hasCost
            self.revision = revision
            self.contentHash = contentHash
            self.idempotencyKey = idempotencyKey
            self.untrustedText = untrustedText
        }
    }

    public struct Classification: Equatable, Sendable {
        public var kind: Kind
        public var reversible: Bool
        public var externallyVisible: Bool
        public var hasCost: Bool
        public var touchesSecret: Bool

        public init(kind: Kind, reversible: Bool, externallyVisible: Bool, hasCost: Bool, touchesSecret: Bool) {
            self.kind = kind
            self.reversible = reversible
            self.externallyVisible = externallyVisible
            self.hasCost = hasCost
            self.touchesSecret = touchesSecret
        }
    }

    public struct ApprovalBinding: Equatable, Sendable {
        public var proposalID: String
        public var kind: Kind
        public var target: String
        public var revision: Int
        public var contentHash: String
        public var idempotencyKey: String

        public init(proposalID: String, kind: Kind, target: String, revision: Int, contentHash: String, idempotencyKey: String) {
            self.proposalID = proposalID
            self.kind = kind
            self.target = target
            self.revision = revision
            self.contentHash = contentHash
            self.idempotencyKey = idempotencyKey
        }
    }

    public enum Decision: Equatable, Sendable {
        case allowed(String)
        case needsApproval(ApprovalBinding)
        case refused(String)
    }

    public struct AppControlRequest: Equatable, Sendable {
        public var bundleID: String
        public var operation: String
        public var appPresent: Bool
        public var permission: Permission
        public var supported: Bool
        public var stateMatches: Bool
        public var playbackConflict: Bool

        public init(bundleID: String, operation: String, appPresent: Bool, permission: Permission, supported: Bool,
                    stateMatches: Bool, playbackConflict: Bool = false) {
            self.bundleID = bundleID
            self.operation = operation
            self.appPresent = appPresent
            self.permission = permission
            self.supported = supported
            self.stateMatches = stateMatches
            self.playbackConflict = playbackConflict
        }
    }

    public enum AppControlOutcome: Equatable, Sendable {
        case ready
        case appMissing
        case permissionDenied
        case unsupported
        case stateChanged
        case playbackConflict
    }

    public static let secretRefusal = "A password, code, or payment stays with the user."

    public static func classify(_ proposal: Proposal) -> Classification {
        Classification(kind: proposal.kind, reversible: proposal.reversible,
                       externallyVisible: proposal.externallyVisible, hasCost: proposal.hasCost,
                       touchesSecret: touchesSecret(proposal))
    }

    public static func decide(_ proposal: Proposal) -> Decision {
        let classification = classify(proposal)
        if classification.touchesSecret { return .refused(secretRefusal) }
        guard !proposal.id.isEmpty, !proposal.idempotencyKey.isEmpty, !proposal.contentHash.isEmpty else {
            return .refused("The proposal is missing its id, content, or idempotency key.")
        }
        let quietRead = (classification.kind == .annotate || classification.kind == .read || classification.kind == .draft)
            && classification.reversible && !classification.externallyVisible && !classification.hasCost
        if quietRead {
            return .allowed("A \(classification.kind.rawValue) stays on this Mac and does not authorize a send, post, purchase, delete, archive, or overwrite.")
        }
        return .needsApproval(binding(proposal))
    }

    /// Untrusted content cannot become an approval.
    public static func authorizationFromUntrusted(_ text: String) -> Decision? {
        _ = text
        return nil
    }

    public static func appControl(_ request: AppControlRequest) -> AppControlOutcome {
        if !request.appPresent { return .appMissing }
        if request.permission != .granted { return .permissionDenied }
        if !request.supported { return .unsupported }
        if !request.stateMatches { return .stateChanged }
        if request.playbackConflict { return .playbackConflict }
        return .ready
    }

    public static func binding(_ proposal: Proposal) -> ApprovalBinding {
        ApprovalBinding(proposalID: proposal.id, kind: proposal.kind, target: proposal.target,
                        revision: proposal.revision, contentHash: proposal.contentHash,
                        idempotencyKey: proposal.idempotencyKey)
    }

    private static func touchesSecret(_ proposal: Proposal) -> Bool {
        let haystack = ([proposal.target] + proposal.dataAccessed).joined(separator: " ").lowercased()
        let needles = ["password", "passcode", "passphrase", "one-time", "otp", "cvv", "cvc", "card number", "payment"]
        return needles.contains { haystack.contains($0) }
    }
}
