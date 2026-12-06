import Foundation

/// One logo after the row has kept the first marks that still sit apart.
public struct TabLogoSlot: Equatable, Sendable {
    /// Index in the widths that were offered, from the leading edge.
    public var index: Int
    /// Leading edge, in the same points as the bar.
    public var x: Double
    public var width: Double

    public init(index: Int, x: Double, width: Double) {
        self.index = index
        self.x = x
        self.width = width
    }
}

/// Places the first logos that stay distinct, then spreads that prefix across the full bar.
///
/// A logo is distinct when its frame does not meet the next one: the gap is at least `gap`.
/// The prefix stops at the first logo that would break that gap or run past the bar. Later
/// logos are not pulled forward in its place. Two or more kept logos run from the leading
/// edge to the trailing edge, so a short prefix does not sit in one packed cluster. One logo
/// sits in the middle of the bar. A bar that cannot hold the first logo places nothing.
public enum TabLogoBar {
    public static func place(widths: [Double], bar: Double, gap: Double) -> [TabLogoSlot] {
        guard bar.isFinite, bar > 0 else { return [] }
        let gap = gap.isFinite && gap > 0 ? gap : 0
        var kept: [(index: Int, width: Double)] = []
        var used = 0.0
        for (index, width) in widths.enumerated() {
            guard width.isFinite, width > 0 else { break }
            let next = kept.isEmpty ? width : used + gap + width
            guard next <= bar + 0.000_001 else { break }
            kept.append((index, width))
            used = next
        }
        guard let first = kept.first else { return [] }
        if kept.count == 1 {
            return [TabLogoSlot(index: first.index, x: max(0, (bar - first.width) / 2), width: first.width)]
        }
        let content = kept.reduce(0.0) { $0 + $1.width }
        let each = max(0, bar - content) / Double(kept.count - 1)
        var x = 0.0
        return kept.enumerated().map { offset, item in
            let leading = offset == kept.count - 1 ? max(0, bar - item.width) : x
            x += item.width + each
            return TabLogoSlot(index: item.index, x: leading, width: item.width)
        }
    }
}
