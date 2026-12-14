import Foundation

/// Bounded exponential retry policy for live TopBar feeds (Weather, Updates, Preview, Artwork).
///
/// Retries quickly while a feed has not yet loaded live data (for example right after boot,
/// wake, or offline launch), backs off smoothly under persistent failure, and resets immediately
/// when data arrives or network connectivity returns.
public struct LiveDataRetrySchedule: Equatable, Sendable {
    public let delays: [TimeInterval]
    public private(set) var consecutiveFailures: Int = 0
    public private(set) var lastSuccessAt: Date?

    public init(delays: [TimeInterval] = [2, 5, 12, 30, 60]) {
        self.delays = delays.isEmpty ? [5, 15, 60] : delays.map { max(0.5, $0) }
    }

    /// Next retry delay after a transient failure, clamped to the schedule tail.
    public mutating func recordFailure() -> TimeInterval {
        let index = min(consecutiveFailures, delays.count - 1)
        consecutiveFailures += 1
        return delays[index]
    }

    /// Resets failure backoff and records when live data last populated.
    public mutating func recordSuccess(at now: Date = Date()) {
        consecutiveFailures = 0
        lastSuccessAt = now
    }

    /// Clears failure backoff without touching `lastSuccessAt` (for wake / network-restored triggers).
    public mutating func resetBackoff() {
        consecutiveFailures = 0
    }

    /// True when the feed either has no live data yet or its last successful fetch is older than `refreshInterval`.
    public func shouldRefresh(hasData: Bool, refreshInterval: TimeInterval, now: Date = Date(), force: Bool = false) -> Bool {
        if force || !hasData { return true }
        guard let lastSuccessAt else { return true }
        return now.timeIntervalSince(lastSuccessAt) >= refreshInterval
    }
}

/// Time-bounded failure cache so transient offline/network errors never blacklist an item permanently.
public struct ExpiringFailureCache: Equatable, Sendable {
    public let ttl: TimeInterval
    private var entries: [String: Date] = [:]

    public init(ttl: TimeInterval = 30) {
        self.ttl = max(1, ttl)
    }

    public mutating func recordFailure(for key: String, at now: Date = Date()) {
        prune(at: now)
        entries[key] = now
    }

    public mutating func isSuppressed(_ key: String, at now: Date = Date()) -> Bool {
        guard let failedAt = entries[key] else { return false }
        if now.timeIntervalSince(failedAt) >= ttl {
            entries.removeValue(forKey: key)
            return false
        }
        return true
    }

    public mutating func clear(_ key: String) {
        entries.removeValue(forKey: key)
    }

    public mutating func clearAll() {
        entries.removeAll()
    }

    private mutating func prune(at now: Date) {
        entries = entries.filter { now.timeIntervalSince($0.value) < ttl }
    }
}
