import CoreGraphics
import Foundation

/// The open top bar is one section. Primary tabs keep their order on the left. Calendar, Music,
/// To-do and Weather are the right-hand logos, each once, and the gaps between icons take the
/// leftover width. Music and those last four icons use Home's gray selected pill. Every icon,
/// including the last, grows when pressed.
public enum TopBarIconRow {
    /// Right-hand logos, in the order they are drawn.
    public static let rightLogos: [TopBarTab] = [.calendar, .music, .todo, .weather]
    /// The smallest gap between two icons. Extra width is shared across the gaps.
    public static let minimumGap: CGFloat = 4
    /// Pressed scale for a top-bar icon. Greater than 1 so the click grows the glyph.
    public static let clickGrow: CGFloat = 1.08

    /// One row: the visible primary tabs, then the right-hand logos. A logo that was also saved in
    /// the primary list is kept only on the right. Selecting a right-hand logo does not evict a
    /// primary tab to make room for it.
    public static func row(layout tabs: [TopBarTab], selected: TopBarTab) -> [TopBarTab] {
        let parked = Set(rightLogos)
        let primarySource = tabs.filter { !parked.contains($0) }
        let anchor = parked.contains(selected) ? (primarySource.first ?? selected) : selected
        var row = GlanceTabRow.visible(primarySource, selected: anchor)
        for logo in rightLogos where !row.contains(logo) {
            row.append(logo)
        }
        return row
    }

    /// True when every tab in `tabs` uses a different symbol.
    public static func symbolsAreDistinct(_ tabs: [TopBarTab] = TopBarTab.allCases) -> Bool {
        let symbols = tabs.map(\.symbol)
        return Set(symbols).count == symbols.count
    }

    /// Home's gray selected pill. Music shares it, and so does each of the last four icons.
    public static func sharesHomeGraySelection(_ tab: TopBarTab, row: [TopBarTab]) -> Bool {
        if tab == .home || tab == .music { return true }
        return row.suffix(4).contains(tab)
    }

    /// One entry per icon. Every entry grows, including the last.
    public static func growsOnPress(count: Int) -> [Bool] {
        guard count > 0 else { return [] }
        return Array(repeating: true, count: count)
    }

    /// The last icon grows toward the leading side so the notch outline does not clip the grow.
    public static func growAnchorTrailing(index: Int, count: Int) -> Bool {
        count > 0 && index == count - 1
    }

    /// The gap that spreads `iconWidths` across `width`. Never under `minimum`. A width that is
    /// not finite, or a row of fewer than two icons, has no gap.
    public static func gap(width: CGFloat, iconWidths: [CGFloat], minimum: CGFloat = minimumGap) -> CGFloat {
        guard iconWidths.count > 1, width.isFinite, minimum.isFinite, minimum >= 0 else { return 0 }
        guard iconWidths.allSatisfy(\.isFinite) else { return minimum }
        let gaps = CGFloat(iconWidths.count - 1)
        let room = width - iconWidths.reduce(0, +)
        guard room.isFinite else { return minimum }
        return max(minimum, room / gaps)
    }
}
