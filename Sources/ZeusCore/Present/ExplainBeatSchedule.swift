import Foundation

/// When each explain beat becomes visible. Time zero shows only the first beat.
///
/// This gap is wall time. Music and voice cards that carry a `TTSCardPlayhead`
/// do not use it. A 0.7 s sleep is not a speech sample.
public struct ExplainBeatSchedule: Equatable, Sendable {
    public static let gap: TimeInterval = 0.7

    public var indexes: [Int]

    public init(indexes: [Int]) {
        let unique = Array(Set(indexes)).sorted()
        self.indexes = unique.isEmpty ? [0] : unique
    }

    /// Beats whose start time is at or before `elapsed`. Later beats stay hidden.
    /// A negative or non-finite time stays on the first beat.
    public func revealed(at elapsed: TimeInterval) -> [Int] {
        guard elapsed.isFinite, elapsed > 0 else {
            return Array(indexes.prefix(1))
        }
        let raw = elapsed / Self.gap
        if !raw.isFinite || raw >= Double(indexes.count) {
            return indexes
        }
        let steps = Int(raw.rounded(.down))
        let count = min(indexes.count, steps + 1)
        return Array(indexes.prefix(max(count, 1)))
    }
}
