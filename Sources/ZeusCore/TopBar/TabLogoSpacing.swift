import Foundation

/// One logo after the row has kept the marks that still sit apart.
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

/// How the first two tab marks are drawn so they do not read as one glyph.
public enum FirstIconInk: String, Equatable, Sendable {
    /// Filled Home grid, and every logo after the first pair.
    case heavy
    /// Tiling's window stack, lighter so it does not sit in Home's silhouette.
    case linear
}

/// Home's launcher grid and Tiling's window stack, the first two logos on the default row.
public enum FirstTabMarks {
    public static let homeSymbol = "square.grid.2x2.fill"
    public static let tilingSymbol = "macwindow.on.rectangle"

    /// True when the pair is the grid and the window, and not two grids.
    public static func distinct(_ home: String, _ next: String) -> Bool {
        guard home == homeSymbol, next == tilingSymbol, home != next else { return false }
        let homeIsGrid = home.contains("square.grid") && home.contains("2x2")
        let nextIsWindow = next.contains("window") && !next.contains("square.grid") && !next.contains("2x2")
        return homeIsGrid && nextIsWindow
    }

    /// The second slot uses the lighter window ink. Every other slot stays heavy.
    public static func ink(symbol: String, position: Int) -> FirstIconInk {
        if position == 1, symbol == tilingSymbol { return .linear }
        return .heavy
    }
}

/// Places tab logos across the open capsule.
///
/// The gap after the first kept logo is at least `firstPairGap` (14). Every later gap is at
/// least `minimumGap` (8). Extra room is shared, and two or more logos run from the leading
/// edge to the trailing edge. One logo sits in the middle. A bar that cannot hold the first
/// logo places nothing, and a later logo is not pulled into that hole.
///
/// The selected index stays when it fits beside the logos in front of it. Tail logos are
/// dropped to make that room. Home is not dropped to make room, and a non-finite width stops
/// the row so nothing after it is pulled forward.
public enum TabLogoSpacing {
    /// Floor between every kept pair after the first.
    public static let minimumGap = 8.0
    /// Floor between the first kept logo and the second. Wider than `minimumGap`.
    public static let firstPairGap = 14.0

    public static func place(widths: [Double], bar: Double, selected: Int? = nil) -> [TabLogoSlot] {
        guard bar.isFinite, bar > 0 else { return [] }
        let kept = keep(widths: widths, bar: bar, selected: selected)
        return spread(kept: kept, widths: widths, bar: bar)
    }

    /// Width of the valid prefix at the floor gaps. An unconstrained header uses this
    /// instead of claiming the whole screen.
    public static func packedWidth(_ widths: [Double]) -> Double {
        let kept = keep(widths: widths, bar: .greatestFiniteMagnitude, selected: nil)
        let span = span(of: kept.map { widths[$0] })
        return span.isFinite ? span : 0
    }

    private static func keep(widths: [Double], bar: Double, selected: Int?) -> [Int] {
        guard let first = widths.first, first.isFinite, first > 0, first <= bar + 0.000_001 else { return [] }
        var kept: [Int] = []
        var stoppedForWidth = false
        for index in widths.indices {
            let width = widths[index]
            if !width.isFinite || width <= 0 {
                stoppedForWidth = true
                break
            }
            if fits(kept + [index], widths: widths, bar: bar) {
                kept.append(index)
            } else {
                break
            }
        }
        guard let selected, widths.indices.contains(selected), !kept.contains(selected) else { return kept }
        if stoppedForWidth, selected >= kept.count { return kept }
        let selectedWidth = widths[selected]
        guard selectedWidth.isFinite, selectedWidth > 0 else { return kept }
        if widths.prefix(selected).contains(where: { !$0.isFinite || $0 <= 0 }) { return kept }
        var room = kept.filter { $0 < selected }
        while room.count > 1, !fits(room + [selected], widths: widths, bar: bar) {
            room.removeLast()
        }
        guard fits(room + [selected], widths: widths, bar: bar) else { return kept }
        return room + [selected]
    }

    private static func fits(_ indexes: [Int], widths: [Double], bar: Double) -> Bool {
        span(of: indexes.map { widths[$0] }) <= bar + 0.000_001
    }

    private static func span(of widths: [Double]) -> Double {
        guard !widths.isEmpty else { return 0 }
        if widths.count == 1 { return widths[0] }
        return widths.reduce(0, +) + firstPairGap + minimumGap * Double(widths.count - 2)
    }

    private static func spread(kept: [Int], widths: [Double], bar: Double) -> [TabLogoSlot] {
        guard let first = kept.first else { return [] }
        let firstWidth = widths[first]
        if kept.count == 1 {
            return [TabLogoSlot(index: first, x: max(0, (bar - firstWidth) / 2), width: firstWidth)]
        }
        let content = kept.reduce(0.0) { $0 + widths[$1] }
        let gaps = kept.count - 1
        let floor = firstPairGap + minimumGap * Double(gaps - 1)
        let extra = max(0, bar - content - floor)
        let share = extra / Double(gaps)
        var x = 0.0
        return kept.enumerated().map { offset, index in
            let width = widths[index]
            let leading = offset == kept.count - 1 ? max(0, bar - width) : x
            let gap = (offset == 0 ? firstPairGap : minimumGap) + share
            x += width + gap
            return TabLogoSlot(index: index, x: leading, width: width)
        }
    }
}
