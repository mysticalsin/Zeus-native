import CoreGraphics
import Foundation

/// The marks in the open capsule. Every tab is a monochrome system symbol. A brand logo, or a name
/// that is a logo, is not drawn.
public enum TopBarIconMarks {
    public static let rendering = "monochrome"

    public static func isLookalike(_ symbol: String) -> Bool {
        let name = symbol.lowercased()
        if name.contains("logo") { return true }
        return name == "applelogo"
    }

    /// The symbol the capsule draws. A lookalike logo is refused and the tab falls back to a plain circle.
    public static func symbol(for tab: TopBarTab) -> String {
        let mark = tab.symbol
        return isLookalike(mark) ? "circle" : mark
    }
}

/// The open notch's icon capsule: one strip. Calendar, Music, To-do and Weather sit on the right.
/// Icons spread across the width the capsule is given.
///
/// The old row pinned a 2 pt gap and left the spare width in a spacer, so the icons sat in a cluster
/// and the daily ones were a second, tighter set. A real header width (at most the 870 pt body) divides
/// that spare width into equal gaps. An unconstrained measurement keeps the compact gap, so the row
/// still fits beside Settings, Close and More.
public enum TopBarIconStripLayout {
    /// Gap used when the strip is not being asked to fill a real bar.
    public static let minimumGap: CGFloat = 2
    /// The old clustered row, once the daily icons and earbuds shared the header.
    public static let clusteredGap: CGFloat = 2
    /// Horizontal padding inside an unselected icon. The selected pill keeps its own 12 pt padding.
    public static let iconPadding: CGFloat = 3
    /// Calendar, Music, To-do and Weather, in that order, on the trailing edge of the one capsule.
    public static let rightCluster: [TopBarTab] = [.calendar, .music, .todo, .weather]
    /// Today, then the right cluster. Today is not one of the four; it sits just ahead of them.
    public static let dailyOrder: [TopBarTab] = [.today] + rightCluster

    /// One strip. The right cluster is pulled to the trailing edge even when a saved row had it in the middle.
    /// Today, when it is showing, sits in the slot immediately before that cluster, including when a saved
    /// row had Today among the leading tabs. A tab that is already showing is not drawn twice, and a tab
    /// that is in neither list is not invented.
    public static func orderedTabs(primary: [TopBarTab], daily: [TopBarTab]) -> [TopBarTab] {
        let pinned = Set(rightCluster)
        var seen = Set<TopBarTab>()
        let leading = primary.filter { $0 != .today && !pinned.contains($0) && seen.insert($0).inserted }
        let middle = daily.filter { $0 != .today && !pinned.contains($0) && seen.insert($0).inserted }
        let today: [TopBarTab] = (primary.contains(.today) || daily.contains(.today)) && seen.insert(.today).inserted ? [.today] : []
        let trailing = rightCluster.filter { (primary.contains($0) || daily.contains($0)) && seen.insert($0).inserted }
        return leading + middle + today + trailing
    }

    /// Width of one icon before distribution. A selected icon is the pill (label included). An unselected
    /// icon is the glyph plus `iconPadding` on each side, plus a count when it has one.
    public static func slotWidth(selected: Bool, title: String, countWidth: CGFloat = 0, padding: CGFloat = iconPadding) -> CGFloat {
        if selected {
            return GlanceTopBar.selectedPillWidth(title: title, countWidth: countWidth)
        }
        return GlanceTopBar.tabIcon + 2 * padding + countWidth
    }

    /// A proposed width the open header can actually be. Anything wider is a fitting-size probe.
    public static func acceptsDistribution(proposed: CGFloat?) -> Bool {
        guard let proposed, proposed.isFinite, proposed > 0 else { return false }
        return proposed <= GlanceTopBar.bodyWidth
    }

    /// Places `slotWidths` in `proposed` points. Icons keep their widths; the gaps are equal.
    /// The first icon starts at 0 and the last icon's trailing edge is the strip width, so the row
    /// fills the capsule. A proposal narrower than the icons scales every slot, including the last,
    /// so nothing is clipped off the trailing edge.
    public static func distribute(slotWidths: [CGFloat], proposed: CGFloat?) -> Placement {
        let natural = slotWidths.map { max(0, $0) }
        let count = natural.count
        if count == 0 { return Placement(width: 0, gap: 0, origins: [], slotWidths: []) }
        let sum = natural.reduce(0, +)
        // A non-finite proposal is a fitting probe (SwiftUI offers infinity while measuring). It stays
        // compact, with real origins. Returning an infinite width and an empty origin list stacked the icons.
        let offered: CGFloat? = proposed?.isFinite == true ? proposed : nil
        if !acceptsDistribution(proposed: offered) {
            if count == 1 { return Placement(width: sum, gap: 0, origins: [0], slotWidths: natural) }
            return placement(slots: natural, gap: minimumGap, width: sum + CGFloat(count - 1) * minimumGap)
        }
        let width = offered ?? sum
        if count == 1 {
            let slot = min(natural[0], width)
            return Placement(width: width, gap: 0, origins: [max(0, (width - slot) / 2)], slotWidths: [slot])
        }
        if sum <= width {
            let gap = (width - sum) / CGFloat(count - 1)
            return placement(slots: natural, gap: gap, width: width)
        }
        let scale = width / max(sum, 1)
        return placement(slots: natural.map { $0 * scale }, gap: 0, width: width)
    }

    private static func placement(slots: [CGFloat], gap: CGFloat, width: CGFloat) -> Placement {
        var origins: [CGFloat] = []
        var cursor: CGFloat = 0
        for slot in slots {
            origins.append(cursor)
            cursor += slot + gap
        }
        return Placement(width: width, gap: gap, origins: origins, slotWidths: slots)
    }

    public struct Placement: Equatable, Sendable {
        public var width: CGFloat
        public var gap: CGFloat
        public var origins: [CGFloat]
        public var slotWidths: [CGFloat]

        public init(width: CGFloat, gap: CGFloat, origins: [CGFloat], slotWidths: [CGFloat]) {
            self.width = width
            self.gap = gap
            self.origins = origins
            self.slotWidths = slotWidths
        }

        /// Leading edge of the first icon and trailing edge of the last, in the strip's coordinates.
        public var span: ClosedRange<CGFloat> {
            guard let first = origins.first, let last = origins.last, let slot = slotWidths.last else { return 0...0 }
            return first...(last + slot)
        }

        /// Hit rectangles that tile the strip. Each icon keeps its ink at `origins`, and the gap after it
        /// belongs to that icon, so a click between icons lands on one and the last icon still ends on the
        /// trailing edge.
        public var hitSlots: [(origin: CGFloat, width: CGFloat)] {
            guard !origins.isEmpty else { return [] }
            return origins.indices.map { index in
                let end = index + 1 < origins.count ? origins[index + 1] : width
                return (origins[index], max(0, end - origins[index]))
            }
        }
    }
}

/// Which edge of an icon stays put while it grows, so the growth stays inside the capsule.
public enum TopBarIconGrowAnchor: String, Equatable, Sendable {
    /// The first icon. Growth runs toward the next icon.
    case leading
    /// An icon with neighbors on both sides.
    case center
    /// The last icon. Growth runs back into the capsule, so the notch outline does not clip it.
    case trailing
}

/// Selection motion for one icon. Every index uses the same spring and the same click-grow.
/// The edge an icon grows from depends on where it sits. The click grows; it does not use the 2% press shrink.
public struct TopBarIconMotion: Equatable, Sendable {
    public var participates: Bool
    /// The pill springs. Reduce Motion still shows the selected pill, without the spring or the grow.
    public var animates: Bool
    public var spring: SpringToken
    /// The grow amount. Press and hover use it. Reduce Motion stores 1, and a resting selection does not apply it.
    public var clickGrow: CGFloat

    public init(participates: Bool, animates: Bool, spring: SpringToken, clickGrow: CGFloat) {
        self.participates = participates
        self.animates = animates
        self.spring = spring
        self.clickGrow = clickGrow
    }
}

public enum TopBarIconMotionPlan {
    /// The selected pill's spring. Same token as the page / panel resize.
    public static let selectionSpring = MotionTokens.panelResize
    /// One grow for the click and the hover. Every index uses this, or 1 when motion is off.
    /// A resting selection stays at 1: the pill is the selected mark, and a permanent grow overlaps the next icon.
    public static let clickGrow: CGFloat = 1.08

    /// Press and hover grow. Reduce Motion stays at 1. Selection alone does not grow.
    public static func scale(pressed: Bool, hovered: Bool, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion, pressed || hovered else { return 1 }
        return clickGrow
    }

    /// The first icon grows inward from its leading edge, the last from its trailing edge, and the
    /// rest from their center. A single icon, or an index outside the strip, stays centered.
    public static func growAnchor(index: Int, count: Int) -> TopBarIconGrowAnchor {
        guard count > 1, index >= 0, index < count else { return .center }
        if index == 0 { return .leading }
        if index == count - 1 { return .trailing }
        return .center
    }

    public static func plan(index: Int, count: Int, reduceMotion: Bool) -> TopBarIconMotion {
        let participates = count > 0 && index >= 0 && index < count
        let animates = participates && !reduceMotion
        return TopBarIconMotion(
            participates: participates,
            animates: animates,
            spring: selectionSpring,
            clickGrow: animates ? clickGrow : 1)
    }
}

/// Settings, Close and More stay at the trailing edge. The numbers match the header's circles.
public struct TopBarHeaderChromeMetrics: Equatable, Sendable {
    public var outerGap: CGFloat
    public var circle: CGFloat
    public var circleGap: CGFloat
    public var earbudsWidth: CGFloat

    public static let earbudsCap: CGFloat = 96
    public static let earbudsCapWide: CGFloat = 148

    public init(outerGap: CGFloat, circle: CGFloat, circleGap: CGFloat, earbudsWidth: CGFloat) {
        self.outerGap = outerGap
        self.circle = circle
        self.circleGap = circleGap
        self.earbudsWidth = earbudsWidth
    }

    /// Crowded (daily tabs and earbuds) shrinks the circles the way the header already did, so the
    /// trailing hit targets stay where the close-button proof looks for them.
    public static func resolve(hasDailyTabs: Bool, hasEarbuds: Bool, earbudsWidth: CGFloat = earbudsCap) -> TopBarHeaderChromeMetrics {
        let tight = hasDailyTabs || hasEarbuds
        let crowded = hasDailyTabs && hasEarbuds
        return TopBarHeaderChromeMetrics(
            outerGap: crowded ? 4 : (tight ? 5 : 6),
            circle: crowded ? 28 : GlanceTopBar.moreSize,
            circleGap: tight ? 4 : 6,
            earbudsWidth: hasEarbuds ? earbudsWidth : 0)
    }

    /// Header width inside the open body, after the tab-row insets.
    public static var openContentWidth: CGFloat {
        GlanceTopBar.bodyWidth - GlanceTopBar.tabRowInset - GlanceTopBar.rowTrailing
    }

    /// Width left for the icon capsule once the trailing controls and the gaps around them are reserved.
    public func stripWidth(contentWidth: CGFloat) -> CGFloat {
        let circles = 3 * circle + 2 * circleGap
        let gaps = outerGap * (earbudsWidth > 0 ? 2 : 1)
        return max(0, contentWidth - circles - earbudsWidth - gaps)
    }

    /// Capsule interior, inside the glass inset, where the icons are placed.
    public func stripInnerWidth(contentWidth: CGFloat) -> CGFloat {
        max(0, stripWidth(contentWidth: contentWidth) - 2 * GlanceTopBar.capsuleInset.width)
    }
}
