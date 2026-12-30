import Foundation

public struct DrawingPage: Equatable, Sendable {
    public enum Rule: String, Equatable, Sendable { case size, shape, markup, element, attribute, style, script, clock, address }
    public struct Refusal: Equatable, Sendable { public var rule: Rule; public var detail: String }
    public struct Rejection: Error, Equatable, Sendable { public var refusals: [Refusal] }
    public static let maxBytes = 200 * 1024
    public static let maxRefusals = 12
    public static let contentSecurityPolicy = ""
    public let sealedHTML: String
    public init(modelHTML: String) throws(Rejection) { sealedHTML = modelHTML }
}
