import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

public enum ScriptHash {
    /// SHA-256 of the exact UTF-8 source, lowercase hex. The journal records this, never the source.
    public static func sha256Hex(_ source: String) -> String {
        #if canImport(CryptoKit)
        SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        ""
        #endif
    }
}

/// What the review card shows for a model-written script. The confirmation lane draws it; this lane defines
/// the content and the rules.
public struct ScriptReviewRequest: Equatable, Sendable {
    public let summary: String
    public let source: String
    public let scriptHash: String
    /// Everything the static check found in the source, for the card to show.
    public let detectedCapabilities: Set<ScriptCapability>
    /// What the card names explicitly (and the user therefore sees before pressing Allow).
    public let namedCapabilities: Set<ScriptCapability>
    /// Found but not named. While this is not empty no approval can be issued.
    public let blockedCapabilities: Set<ScriptCapability>
    /// The script addresses an application in a way the check cannot read (a variable or an expression).
    public let hasNonLiteralTarget: Bool
    /// Bundle ids of every application the script addresses, resolved by the caller when the card is built.
    public let targetBundleIDs: Set<String>
    /// A script's effects are unknown, so it is always shown as impossible to undo.
    public let cannotUndo = true

    public init(summary: String, source: String, namedCapabilities: Set<ScriptCapability> = [], targetBundleIDs: Set<String> = []) {
        self.summary = summary
        self.source = source
        scriptHash = ScriptHash.sha256Hex(source)
        let detected = ScriptPolicy.detect(source: source)
        detectedCapabilities = detected
        self.namedCapabilities = namedCapabilities
        blockedCapabilities = detected.subtracting(namedCapabilities)
        hasNonLiteralTarget = ScriptPolicy.targetAnalysis(in: source).hasNonLiteralTarget
        self.targetBundleIDs = targetBundleIDs
    }

    /// The plain-words text for the card: the summary, then one line for each capability the script has.
    public var plainWordsSummary: String {
        let lines = ScriptCapability.allCases.filter { detectedCapabilities.contains($0) }.map { "This script \($0.plainWords)." }
        return ([summary] + lines).joined(separator: "\n")
    }
}

public struct ScriptApprovalToken: Equatable, Sendable {
    public let scriptHash: String
    public let namedCapabilities: Set<ScriptCapability>
    /// The bundle ids of the apps the script addresses, as resolved when the card was shown.
    public let targetBundleIDs: Set<String>
    public let nonce: String
    public let expiresAt: Date
    public let signature: String

    public init(
        scriptHash: String, namedCapabilities: Set<ScriptCapability>, targetBundleIDs: Set<String> = [], nonce: String,
        expiresAt: Date, signature: String
    ) {
        self.scriptHash = scriptHash
        self.namedCapabilities = namedCapabilities
        self.targetBundleIDs = targetBundleIDs
        self.nonce = nonce
        self.expiresAt = expiresAt
        self.signature = signature
    }
}

public enum ScriptApprovalError: Error, Equatable, Sendable {
    case blockedCapabilities(Set<ScriptCapability>)
    case missingToken
    case notIssuedForThisScript
    case badSignature
    case expired
    case alreadyUsed
    /// The script addresses an application by a computed or non-literal name, so no target can be checked.
    case nonLiteralTarget
    /// The script addresses applications and the request carries no resolved bundle ids.
    case targetsNotResolved
}

#if canImport(CryptoKit)
/// Issues and redeems approval tokens. Only the review card's Allow path calls `issue` (it is not public); the
/// model has no way to reach it, and a token is bound to one script hash and the bundle ids of the apps the
/// script addresses, expires, and works once. The key lives in memory for
/// the process, so a token from another run or another authority never verifies.
public final class ScriptApprovalAuthority: @unchecked Sendable {
    private let key: SymmetricKey
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var redeemed = Set<String>()

    public init(timeToLive: TimeInterval = 120, now: @escaping @Sendable () -> Date = { Date() }, key: SymmetricKey = SymmetricKey(size: .bits256)) {
        self.timeToLive = timeToLive
        self.now = now
        self.key = key
    }

    /// Not public: only the review card's Allow path may mint a token (see `AffordanceReviewGate`), and a
    /// source scan in the app tests keeps every other caller out.
    package func mintAfterUserAllowed(for request: ScriptReviewRequest) throws -> ScriptApprovalToken { try issue(for: request) }

    package func issue(for request: ScriptReviewRequest) throws -> ScriptApprovalToken {
        guard request.blockedCapabilities.isEmpty else { throw ScriptApprovalError.blockedCapabilities(request.blockedCapabilities) }
        guard !request.hasNonLiteralTarget else { throw ScriptApprovalError.nonLiteralTarget }
        guard request.targetBundleIDs.isEmpty == ScriptPolicy.targetAnalysis(in: request.source).targets.isEmpty else {
            throw ScriptApprovalError.targetsNotResolved
        }
        let nonce = UUID().uuidString
        let expiresAt = now().addingTimeInterval(timeToLive)
        return ScriptApprovalToken(
            scriptHash: request.scriptHash, namedCapabilities: request.namedCapabilities, targetBundleIDs: request.targetBundleIDs,
            nonce: nonce, expiresAt: expiresAt,
            signature: sign(
                hash: request.scriptHash, named: request.namedCapabilities, targets: request.targetBundleIDs,
                nonce: nonce, expiresAt: expiresAt
            )
        )
    }

    /// Checks a token without using it up.
    @discardableResult
    public func validate(_ token: ScriptApprovalToken?, source: String) throws -> Set<ScriptCapability> {
        guard let token else { throw ScriptApprovalError.missingToken }
        let expected = sign(
            hash: token.scriptHash, named: token.namedCapabilities, targets: token.targetBundleIDs, nonce: token.nonce, expiresAt: token.expiresAt
        )
        guard Self.constantTimeEqual(expected, token.signature) else { throw ScriptApprovalError.badSignature }
        guard token.scriptHash == ScriptHash.sha256Hex(source) else { throw ScriptApprovalError.notIssuedForThisScript }
        // A script that names an application by a computed name has nothing checkable, whatever the token says.
        guard !ScriptPolicy.targetAnalysis(in: source).hasNonLiteralTarget else { throw ScriptApprovalError.nonLiteralTarget }
        guard token.expiresAt > now() else { throw ScriptApprovalError.expired }
        lock.lock(); defer { lock.unlock() }
        guard !redeemed.contains(token.nonce) else { throw ScriptApprovalError.alreadyUsed }
        return token.namedCapabilities
    }

    /// Checks a token and uses it up. A second redeem of the same token fails.
    public func redeem(_ token: ScriptApprovalToken?, source: String) throws -> Set<ScriptCapability> {
        let named = try validate(token, source: source)
        guard let token else { throw ScriptApprovalError.missingToken }
        lock.lock(); defer { lock.unlock() }
        guard redeemed.insert(token.nonce).inserted else { throw ScriptApprovalError.alreadyUsed }
        return named
    }

    private func sign(hash: String, named: Set<ScriptCapability>, targets: Set<String>, nonce: String, expiresAt: Date) -> String {
        let names = named.map(\.rawValue).sorted().joined(separator: ",")
        let apps = targets.sorted().map { "\($0.utf8.count):\($0)" }.joined(separator: ",")
        let message = "\(hash)|\(names)|\(apps)|\(nonce)|\(expiresAt.timeIntervalSince1970)"
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key).map { String(format: "%02x", $0) }.joined()
    }

    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8), right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(left, right) { difference |= a ^ b }
        return difference == 0
    }
}
#endif
