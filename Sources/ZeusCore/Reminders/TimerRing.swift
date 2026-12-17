import Foundation

/// Decides what the timer's local notification should do each time the notch timer changes.
/// SKELETON for the review-findings round: the real rules land in the fix commit.
public struct TimerRingSync: Sendable {
    public enum Action: Equatable, Sendable {
        case schedule(after: TimeInterval, endsAt: Date, length: TimeInterval)
        case cancel
    }

    public init() {}

    public mutating func next(for timer: FocusTimer, now: Date) -> Action? { nil }
}

/// Applies `TimerRingSync` actions to a notifier, one at a time and in order.
public final class TimerRingController: @unchecked Sendable {
    public init(notifier: any TimerNotifying) {}

    public func apply(_ timer: FocusTimer, now: Date = Date()) {}

    public func idle() async {}
}
