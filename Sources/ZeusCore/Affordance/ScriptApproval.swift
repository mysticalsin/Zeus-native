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
        PortableCrypto.hex(PortableCrypto.sha256(Array(source.utf8)))
        #endif
    }
}

#if !canImport(CryptoKit)
package enum PortableCrypto {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    @inline(__always)
    private static func rotr(_ value: UInt32, _ bits: UInt32) -> UInt32 {
        (value >> bits) | (value << (32 &- bits))
    }

    package static func sha256(_ message: [UInt8]) -> [UInt8] {
        var h0: UInt32 = 0x6a09e667, h1: UInt32 = 0xbb67ae85, h2: UInt32 = 0x3c6ef372, h3: UInt32 = 0xa54ff53a
        var h4: UInt32 = 0x510e527f, h5: UInt32 = 0x9b05688c, h6: UInt32 = 0x1f83d9ab, h7: UInt32 = 0x5be0cd19
        var padded = message
        let bitLength = UInt64(message.count) &* 8
        padded.append(0x80)
        while padded.count % 64 != 56 { padded.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            padded.append(UInt8(truncatingIfNeeded: bitLength >> UInt64(shift)))
        }
        var w = [UInt32](repeating: 0, count: 64)
        for chunkStart in stride(from: 0, to: padded.count, by: 64) {
            for i in 0..<16 {
                let offset = chunkStart + i * 4
                w[i] = (UInt32(padded[offset]) << 24) | (UInt32(padded[offset + 1]) << 16)
                    | (UInt32(padded[offset + 2]) << 8) | UInt32(padded[offset + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = h &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj
                h = g; g = f; f = e; e = d &+ temp1
                d = c; c = b; b = a; a = temp1 &+ temp2
            }
            h0 &+= a; h1 &+= b; h2 &+= c; h3 &+= d
            h4 &+= e; h5 &+= f; h6 &+= g; h7 &+= h
        }
        var out: [UInt8] = []
        out.reserveCapacity(32)
        for word in [h0, h1, h2, h3, h4, h5, h6, h7] {
            out.append(UInt8(truncatingIfNeeded: word >> 24))
            out.append(UInt8(truncatingIfNeeded: word >> 16))
            out.append(UInt8(truncatingIfNeeded: word >> 8))
            out.append(UInt8(truncatingIfNeeded: word))
        }
        return out
    }

    package static func hmacSHA256Hex(message: String, key: [UInt8]) -> String {
        var normalized = key.count > 64 ? sha256(key) : key
        if normalized.count < 64 {
            normalized.append(contentsOf: repeatElement(0, count: 64 - normalized.count))
        }
        let oKeyPad = normalized.map { $0 ^ 0x5c }
        let iKeyPad = normalized.map { $0 ^ 0x36 }
        return hex(sha256(oKeyPad + sha256(iKeyPad + Array(message.utf8))))
    }

    package static func randomKey32() -> [UInt8] {
        var rng = SystemRandomNumberGenerator()
        return (0..<32).map { _ in UInt8.random(in: 0...255, using: &rng) }
    }

    package static func hex(_ bytes: [UInt8]) -> String {
        bytes.map {
            let s = String($0, radix: 16)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }
}
#endif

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

/// Issues and redeems approval tokens. Only the review card's Allow path calls `issue` (it is not public); the
/// model has no way to reach it, and a token is bound to one script hash and the bundle ids of the apps the
/// script addresses, expires, and works once. The key lives in memory for
/// the process, so a token from another run or another authority never verifies.
public final class ScriptApprovalAuthority: @unchecked Sendable {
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

    /// Not public: only the review card's Allow path may mint a token (see the review gate in the app target), and a
    /// source scan in the app tests keeps every other caller out.
    package func mintAfterUserAllowed(for request: ScriptReviewRequest) throws -> ScriptApprovalToken {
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
