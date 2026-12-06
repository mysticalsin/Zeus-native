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
        public var destination: String
        public var materialTerms: String
        public var consequences: String
        /// Screenshot text, transcript, or model output. Ignored for the decision.
        public var untrustedText: String

        public init(id: String, kind: Kind, target: String, dataAccessed: [String] = [], reversible: Bool,
                    externallyVisible: Bool, hasCost: Bool, revision: Int, contentHash: String,
                    idempotencyKey: String, destination: String = "", materialTerms: String = "",
                    consequences: String = "", untrustedText: String = "") {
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
            self.destination = destination
            self.materialTerms = materialTerms
            self.consequences = consequences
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
        public var destination: String
        public var materialTerms: String
        public var consequences: String

        public init(proposalID: String, kind: Kind, target: String, revision: Int, contentHash: String,
                    idempotencyKey: String, destination: String = "", materialTerms: String = "", consequences: String = "") {
            self.proposalID = proposalID
            self.kind = kind
            self.target = target
            self.revision = revision
            self.contentHash = contentHash
            self.idempotencyKey = idempotencyKey
            self.destination = destination
            self.materialTerms = materialTerms
            self.consequences = consequences
        }
    }

    /// Shown before Allow. Empty terms are not a card. A secret is not copied into the card.
    public struct ApprovalCard: Equatable, Sendable {
        public var destination: String
        public var materialTerms: String
        public var consequences: String
        public var kind: Kind

        public init(destination: String, materialTerms: String, consequences: String, kind: Kind) {
            self.destination = destination
            self.materialTerms = materialTerms
            self.consequences = consequences
            self.kind = kind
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
        if proposal.untrustedText.utf8.count > 4_000 { return .refused("The proposal is too large.") }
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

    public static func card(for proposal: Proposal) -> ApprovalCard? {
        if touchesSecret(proposal) { return nil }
        let destination = proposal.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = proposal.materialTerms.trimmingCharacters(in: .whitespacesAndNewlines)
        let consequences = proposal.consequences.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !destination.isEmpty, !terms.isEmpty, !consequences.isEmpty else { return nil }
        return ApprovalCard(destination: destination, materialTerms: terms, consequences: consequences, kind: proposal.kind)
    }

    public static let incompleteCard = "The approval card needs a destination, the terms, and the consequences."

    /// A binding can be approved only when its card names the destination, the terms, and the consequences,
    /// and none of those fields is a password, code, or payment detail. The refusal does not echo the secret.
    public static func approvalBlock(for binding: ApprovalBinding) -> String? {
        let haystack = [binding.target, binding.destination, binding.materialTerms, binding.consequences].joined(separator: " ")
        if containsSecret(haystack) { return secretRefusal }
        let destination = binding.destination.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = binding.materialTerms.trimmingCharacters(in: .whitespacesAndNewlines)
        let consequences = binding.consequences.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !destination.isEmpty, !terms.isEmpty, !consequences.isEmpty else { return incompleteCard }
        return nil
    }

    public static func appControlLine(_ request: AppControlRequest, outcome: AppControlOutcome) -> String {
        let named = "\(request.operation) in \(request.bundleID)"
        switch outcome {
        case .ready: return "Ready for \(named). It has not run."
        case .appMissing: return "\(request.bundleID) is not open, so \(request.operation) did not run."
        case .permissionDenied: return "Permission is off, so \(named) did not run."
        case .unsupported: return "\(named) is not supported."
        case .stateChanged: return "\(request.bundleID) changed, so \(request.operation) did not run."
        case .playbackConflict: return "\(request.bundleID) is already playing, so \(request.operation) did not run."
        }
    }

    public enum ToolIntake: Equatable, Sendable {
        case proposal(Proposal)
        case rejected(String)
    }

    /// A model tool payload. Keys such as `approved` are ignored. The result is a proposal, never an approval.
    public static func parseUntrustedTool(_ data: Data) -> ToolIntake {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .rejected("The tool payload is not an object.")
        }
        guard let id = string(object["id"], max: 80), !id.isEmpty else { return .rejected("The tool payload needs an id.") }
        guard let kindName = string(object["kind"], max: 40), let kind = Kind(rawValue: kindName) else {
            return .rejected("That tool kind is not supported.")
        }
        guard let target = string(object["target"], max: 200), !target.isEmpty else {
            return .rejected("The tool payload needs a target.")
        }
        guard let hash = string(object["contentHash"], max: 128), !hash.isEmpty else { return .rejected("The tool payload needs a content hash.") }
        guard let key = string(object["idempotencyKey"], max: 128), !key.isEmpty else { return .rejected("The tool payload needs an idempotency key.") }
        guard let revision = object["revision"] as? Int, revision >= 0 else { return .rejected("The tool revision is not usable.") }
        guard let reversible = object["reversible"] as? Bool,
              let external = object["externallyVisible"] as? Bool,
              let cost = object["hasCost"] as? Bool else {
            return .rejected("The tool payload needs reversible, externallyVisible, and hasCost flags.")
        }
        guard let accessed = strings(object["dataAccessed"], limit: 32, max: 200) else {
            return .rejected("The data list is not usable.")
        }
        let proposal = Proposal(id: id, kind: kind, target: target, dataAccessed: accessed, reversible: reversible,
                                externallyVisible: external, hasCost: cost, revision: revision, contentHash: hash,
                                idempotencyKey: key, destination: string(object["destination"], max: 300) ?? "",
                                materialTerms: string(object["materialTerms"], max: 500) ?? "",
                                consequences: string(object["consequences"], max: 500) ?? "",
                                untrustedText: string(object["untrustedText"], max: 4_000) ?? "")
        return .proposal(proposal)
    }

    public static func binding(_ proposal: Proposal) -> ApprovalBinding {
        ApprovalBinding(proposalID: proposal.id, kind: proposal.kind, target: proposal.target,
                        revision: proposal.revision, contentHash: proposal.contentHash,
                        idempotencyKey: proposal.idempotencyKey, destination: proposal.destination,
                        materialTerms: proposal.materialTerms, consequences: proposal.consequences)
    }

    private static func touchesSecret(_ proposal: Proposal) -> Bool {
        let haystack = ([proposal.target, proposal.destination, proposal.materialTerms, proposal.consequences] + proposal.dataAccessed)
            .joined(separator: " ")
        return containsSecret(haystack)
    }

    private static func containsSecret(_ haystack: String) -> Bool {
        let lower = haystack.lowercased()
        let needles = ["password", "passcode", "passphrase", "one-time", "otp", "cvv", "cvc", "card number", "payment"]
        return needles.contains { lower.contains($0) }
    }

    private static func string(_ value: Any?, max: Int) -> String? {
        guard let value else { return "" }
        guard let text = value as? String, text.count <= max else { return nil }
        return text
    }

    private static func strings(_ value: Any?, limit: Int, max: Int) -> [String]? {
        guard let value else { return [] }
        guard let values = value as? [Any], values.count <= limit else { return nil }
        var result: [String] = []
        for item in values {
            guard let text = item as? String, (1...max).contains(text.count) else { return nil }
            result.append(text)
        }
        return result
    }
}
