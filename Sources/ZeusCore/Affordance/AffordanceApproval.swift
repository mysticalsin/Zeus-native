import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

public enum AffordanceApprovalError: Error, Equatable, Sendable {
    case missingToken
    case badSignature
    /// The token was issued for a different plan (a different step, parameter or text).
    case notIssuedForThisPlan
    /// The token was issued for the same steps aimed at another process.
    case wrongTarget
    case expired
    case alreadyUsed
}

/// What the review card's Allow press hands over: a signed claim that the user saw one plan, aimed at one
/// process, and allowed it until `expiresAt`. A bare "approved" flag would let any caller skip the card.
public struct AffordanceApprovalToken: Equatable, Sendable {
    public let planDigest: String
    public let targetPID: Int32?
    public let nonce: String
    public let expiresAt: Date
    public let signature: String

    public init(planDigest: String, targetPID: Int32?, nonce: String, expiresAt: Date, signature: String) {
        self.planDigest = planDigest
        self.targetPID = targetPID
        self.nonce = nonce
        self.expiresAt = expiresAt
        self.signature = signature
    }
}

extension AffordancePlan {
    /// SHA-256 over every step of the plan, with each field length-prefixed and every variable-length list
    /// count-prefixed so two different plans cannot produce the same text. The target process is not in it:
    /// the token carries that separately.
    public var digest: String {
        var fields = ["plan.v2", target.bundleID, String(steps.count)]
        for step in steps {
            fields.append("step")
            fields.append(String(step.tier.rawValue))
            fields.append(contentsOf: step.action.canonicalFields)
            fields.append(step.risk.riskClass.rawValue)
            fields.append(step.risk.cannotUndo ? "cannotUndo" : "undoable")
        }
        let canonical = fields.map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
        return ScriptHash.sha256Hex(canonical)
    }

    /// What the review card must show, one line per step, with every byte of every typed text, URL, name, path
    /// and parameter. Nothing is shortened: the user approves exactly this, with hidden control or bidi scalars
    /// made visible so untrusted titles cannot spoof what is displayed.
    public var reviewLines: [String] { steps.map { $0.action.reviewLine } }
}

extension AffordanceAction {
    var canonicalFields: [String] {
        switch self {
        case .fileOperation(let operation):
            switch operation {
            case .reveal(let path): return ["file.reveal", path]
            case .open(let path): return ["file.open", path]
            case .trash(let path): return ["file.trash", path]
            case .move(let from, let to): return ["file.move", from, to]
            case .createFolder(let path): return ["file.createFolder", path]
            }
        case .openURL(let url): return ["url", url]
        case .runShortcut(let name): return ["shortcut", name]
        case .appleEvent(let request):
            let keys = request.parameters.keys.sorted()
            var fields = ["appleEvent", request.bundleID, request.verb, String(keys.count)]
            for key in keys { fields += [key, request.parameters[key] ?? ""] }
            return fields
        case .menuCommand(let path, let itemID, let lazy, let enabled):
            return ["menu", String(path.count)] + path
                + [itemID == nil ? "noid" : "id", itemID ?? "-", lazy ? "lazy" : "indexed", enabled ? "enabled" : "disabled"]
        case .axAction(let elementID, let action, let value):
            return ["ax", elementID, action, value == nil ? "novalue" : "value", value ?? "-"]
        case .keyShortcut(let chord, let hint):
            return ["key", chord, String(hint.count)] + hint
        case .postToPid(let pid, let chord, let text):
            return ["pid", String(pid), chord == nil ? "nochord" : "chord", chord ?? "-", text == nil ? "notext" : "text", text ?? "-"]
        case .hid(let description): return ["hid", description]
        }
    }

    private static func displaySafe(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        for scalar in raw.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator:
                out += String(format: "<U+%04X>", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    var reviewLine: String {
        switch self {
        case .fileOperation(let operation):
            switch operation {
            case .reveal(let path): return "Reveal \(Self.displaySafe(path)) in Finder"
            case .open(let path): return "Open \(Self.displaySafe(path))"
            case .trash(let path): return "Move \(Self.displaySafe(path)) to the Trash"
            case .move(let from, let to): return "Move \(Self.displaySafe(from)) to \(Self.displaySafe(to))"
            case .createFolder(let path): return "Create the folder \(Self.displaySafe(path))"
            }
        case .openURL(let url): return "Open the web address \(Self.displaySafe(url))"
        case .runShortcut(let name): return "Run your Shortcut \"\(Self.displaySafe(name))\""
        case .appleEvent(let request):
            let parameters = request.parameters.keys.sorted()
                .map { "\(Self.displaySafe($0))=\"\(Self.displaySafe(request.parameters[$0] ?? ""))\"" }
                .joined(separator: " ")
            return "Ask \(Self.displaySafe(request.bundleID)) to \(Self.displaySafe(request.verb)) \(parameters)"
                .trimmingCharacters(in: .whitespaces)
        case .menuCommand(let path, _, _, _):
            return "Choose \(path.map(Self.displaySafe).joined(separator: " > "))"
        case .axAction(let elementID, let action, let value):
            let safeID = Self.displaySafe(elementID)
            let safeAction = Self.displaySafe(action)
            return value.map { "Set \(safeID) to \"\(Self.displaySafe($0))\" (\(safeAction))" } ?? "\(safeAction) on \(safeID)"
        case .keyShortcut(let chord, _): return "Press \(Self.displaySafe(chord))"
        case .postToPid(let pid, let chord, let text):
            var parts: [String] = []
            if let chord { parts.append("press \(Self.displaySafe(chord))") }
            if let text { parts.append("type \"\(Self.displaySafe(text))\"") }
            return "In process \(pid): " + parts.joined(separator: ", then ")
        case .hid(let description): return "Pointer or key event: \(Self.displaySafe(description))"
        }
    }
}

/// Issues and redeems approval tokens for affordance plans. Only the review card's Allow path calls `mintAfterUserAllowed`
/// (it is not public, and a source scan in the app tests keeps every other caller out); a token is bound to
/// one plan digest and one process, expires after `timeToLive`, and works once. The key lives in memory for
/// the process, so a token from another run or another authority never verifies.
public final class AffordanceApprovalAuthority: @unchecked Sendable {
    #if canImport(CryptoKit)
    private let key: SymmetricKey
    #else
    private let key: [UInt8]
    #endif
    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private var redeemed = Set<String>()

    #if canImport(CryptoKit)
    public init(timeToLive: TimeInterval = 120, now: @escaping @Sendable () -> Date = { Date() }, key: SymmetricKey = SymmetricKey(size: .bits256)) {
        self.timeToLive = timeToLive
        self.now = now
        self.key = key
    }
    #else
    public init(timeToLive: TimeInterval = 120, now: @escaping @Sendable () -> Date = { Date() }) {
        self.timeToLive = timeToLive
        self.now = now
        self.key = PortableCrypto.randomKey32()
    }
    #endif

    package func mintAfterUserAllowed(for plan: AffordancePlan) -> AffordanceApprovalToken {
        let nonce = UUID().uuidString
        let expiresAt = now().addingTimeInterval(timeToLive)
        let digest = plan.digest
        return AffordanceApprovalToken(
            planDigest: digest, targetPID: plan.target.pid, nonce: nonce, expiresAt: expiresAt,
            signature: sign(digest: digest, pid: plan.target.pid, nonce: nonce, expiresAt: expiresAt)
        )
    }

    /// Checks the token against the plan and uses it up. A second redeem of the same token fails.
    public func redeem(_ token: AffordanceApprovalToken?, for plan: AffordancePlan) throws {
        guard let token else { throw AffordanceApprovalError.missingToken }
        let expected = sign(digest: token.planDigest, pid: token.targetPID, nonce: token.nonce, expiresAt: token.expiresAt)
        guard Self.constantTimeEqual(expected, token.signature) else { throw AffordanceApprovalError.badSignature }
        guard token.planDigest == plan.digest else { throw AffordanceApprovalError.notIssuedForThisPlan }
        guard token.targetPID == plan.target.pid else { throw AffordanceApprovalError.wrongTarget }
        guard token.expiresAt > now() else { throw AffordanceApprovalError.expired }
        lock.lock(); defer { lock.unlock() }
        guard redeemed.insert(token.nonce).inserted else { throw AffordanceApprovalError.alreadyUsed }
    }

    private func sign(digest: String, pid: Int32?, nonce: String, expiresAt: Date) -> String {
        let message = "\(digest)|\(pid.map(String.init) ?? "none")|\(nonce)|\(expiresAt.timeIntervalSince1970)"
        #if canImport(CryptoKit)
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key).map { String(format: "%02x", $0) }.joined()
        #else
        return PortableCrypto.hmacSHA256Hex(message: message, key: key)
        #endif
    }

    private static func constantTimeEqual(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8), right = Array(rhs.utf8)
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(left, right) { difference |= a ^ b }
        return difference == 0
    }
}

/// The rules that keep token minting in one place. The scan reads the raw text of every source file, comments and
/// strings included: dropping comment lines would leave a hole (a `//` line inside a block comment or a
/// multi-line string is code or data, not a comment). The minting method has one unmistakable name, so the scan
/// finds a bypass in any spelling: an extension of the gate in another file, a protocol
/// existential, a typealias, a method reference, a backticked or mangled name, an implicit `self` call. The scan
/// also keeps the gate type itself and the card's test override out of every file that is not on the allowlist.
/// The allowlist is by path relative to `Sources/`, so a new file with a familiar name gets no exemption.
package enum ApprovalMintPolicy {
    private static let mintName = "mintAfterUserAllowed"
    /// The gate and the two files that declare the authorities: the only files that may contain the mint name.
    package static let allowedPaths: Set<String> = [
        "ZeusCore/Affordance/ScriptApproval.swift", "ZeusCore/Affordance/AffordanceApproval.swift",
        "Zeus/Affordance/AffordanceReviewGate.swift",
    ]
    /// The only files that may name the gate type or the presenter protocol: the gate and this policy.
    package static let gatePaths: Set<String> = ["Zeus/Affordance/AffordanceReviewGate.swift", "ZeusCore/Affordance/AffordanceApproval.swift"]
    /// The only files that may name the review card's `approvalOverride` (a test seam that answers the card): the
    /// card itself and this policy.
    package static let approvalOverridePaths: Set<String> = [
        "Zeus/DesktopCopilot/DesktopActionReviewPanel.swift", "ZeusCore/Affordance/AffordanceApproval.swift",
    ]

    /// True when the text contains the minting method's name anywhere, including inside a mangled symbol.
    package static func mintsTokens(in text: String) -> Bool {
        text.contains(mintName)
    }

    /// True when the text names the review gate type in any way, or the presenter protocol: a construction, `.init`, `.self`, a typed declaration, a typealias, a conformance. A gate built
    /// with a presenter that always says yes would mint tokens without the method name appearing at all.
    package static func buildsAGateOrPresenter(in text: String) -> Bool {
        [#"\bAffordanceReviewGate\b"#, #"\bAffordanceReviewPresenting\b"#].contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// True when the text names `approvalOverride` at all (also backticked): an assignment, a key path, an
    /// `inout` pass, a write split by a block comment. No other source file names it today.
    package static func namesApprovalOverride(in text: String) -> Bool {
        text.range(of: #"\bapprovalOverride\b"#, options: .regularExpression) != nil
    }

    /// Scan result for one source file, by its path relative to `Sources/`.
    package static func offenders(relativePath: String, text: String) -> [String] {
        var found: [String] = []
        if !allowedPaths.contains(relativePath), mintsTokens(in: text) { found.append("\(relativePath): mints a token") }
        if !gatePaths.contains(relativePath), buildsAGateOrPresenter(in: text) {
            found.append("\(relativePath): names the review gate or its presenter")
        }
        if !approvalOverridePaths.contains(relativePath), namesApprovalOverride(in: text) {
            found.append("\(relativePath): names approvalOverride, which answers the review card with no user")
        }
        return found
    }
}
