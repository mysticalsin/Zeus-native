import Foundation

/// How many secrets Zeus hid on their way out. Counts only: no value, kind or position is ever kept.
/// A privacy badge or a log line reads `badge`; nothing else about the hidden text exists after scrubbing.
public final class EgressLedger: @unchecked Sendable {
    public static let shared = EgressLedger()

    private let lock = NSLock()
    private var totalHidden = 0
    private var lastRequestHidden = 0

    public init() {}

    /// Notes one outgoing request and how many items were hidden in it.
    public func record(hidden: Int) {
        lock.lock(); defer { lock.unlock() }
        let count = max(0, hidden)
        totalHidden += count
        lastRequestHidden = count
    }

    /// Hidden since launch.
    public var total: Int { lock.lock(); defer { lock.unlock() }; return totalHidden }
    /// Hidden in the most recent request.
    public var lastRequest: Int { lock.lock(); defer { lock.unlock() }; return lastRequestHidden }

    /// The privacy line to show, or nil when nothing was hidden.
    public static func badge(hidden: Int) -> String? {
        switch hidden {
        case ..<1: return nil
        case 1: return "1 secret hidden from the cloud"
        default: return "\(hidden) secrets hidden from the cloud"
        }
    }

    public var badge: String? { Self.badge(hidden: total) }
}
