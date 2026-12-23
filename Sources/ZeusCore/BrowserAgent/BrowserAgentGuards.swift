import Foundation

/// The tab a run works in.
public struct BrowserAgentTabPin: Sendable, Equatable {
    public static let switchedCode = "user_switched"
    public private(set) var pinned: Int?

    public init() {}

    public func owns(_ tab: Int) -> Bool { false }
    public mutating func willClick(openTabs: Set<Int>) {}
    public mutating func agentMoved(to tab: Int) {}
    public mutating func accepts(active: Int?, opener: Int?) -> Bool { true }
}
