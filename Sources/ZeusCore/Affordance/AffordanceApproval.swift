import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

public enum AffordanceApprovalError: Error, Equatable, Sendable {
    case missingToken
    case badSignature
    case notIssuedForThisPlan
    case wrongTarget
    case expired
    case alreadyUsed
}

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
    public var digest: String { "" }
    public var reviewLines: [String] { [] }
}

#if canImport(CryptoKit)
public final class AffordanceApprovalAuthority: @unchecked Sendable {
    public init(timeToLive: TimeInterval = 120, now: @escaping @Sendable () -> Date = { Date() }, key: SymmetricKey = SymmetricKey(size: .bits256)) {}
    package func issue(for plan: AffordancePlan) -> AffordanceApprovalToken {
        AffordanceApprovalToken(planDigest: plan.digest, targetPID: plan.target.pid, nonce: UUID().uuidString, expiresAt: Date.distantFuture, signature: "")
    }
    public func redeem(_ token: AffordanceApprovalToken?, for plan: AffordancePlan) throws {}
}
#endif
