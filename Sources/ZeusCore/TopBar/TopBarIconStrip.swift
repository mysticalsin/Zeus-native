import CoreGraphics
import Foundation

/// The open notch's icon capsule: one strip, icons spread across the width it is given.
///
/// The old row pinned a 2 pt gap and left the spare width in a spacer, so the logos sat in a
/// cluster. A real header width (at most the 870 pt body) divides that spare width into equal
/// gaps. An unconstrained measurement (a fitting-size probe with no width, or a huge proposed
/// width) keeps the compact gap, so the row still fits beside Settings, Close and More.
public enum TopBarIconStripLayout {
    /// Gap used when the strip is not being asked to fill a real bar. Matches the old crowded row.
    public static let minimumGap: CGFloat = 2
    /// The old clustered row: 2 pt once daily tabs and earbuds shared the header.
    public static let clusteredGap: CGFloat = 2
    /// Horizontal padding inside an unselected icon. The selected pill keeps its own 12 pt padding.
    public static let iconPadding: CGFloat = 3
    /// Today, Music, Calendar, To-do and Weather, in the order they join the single capsule.
    public static let dailyOrder: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Primary tabs, then daily tabs that are not already in the primary row. One strip, no second capsule.
    public static func orderedTabs(primary: [TopBarTab], daily: [TopBarTab]) -> [TopBarTab] {
        var seen = Set<TopBarTab>()
        return (primary + daily).filter { seen.insert($0).inserted }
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
    /// fills the capsule instead of sitting in a cluster. A proposal narrower than the icons scales
    /// every slot, including the last, so nothing is clipped off the trailing edge.
    public static func distribute(slotWidths: [CGFloat], proposed: CGFloat?) -> Placement {
        let natural = slotWidths.map { $0.isFinite ? max(0, $0) : 0 }
        let count = natural.count
        if count == 0 { return Placement(width: 0, gap: 0, origins: [], slotWidths: []) }
        let sum = natural.reduce(0, +)
        // A positive-infinity proposal is the stack asking for a maximum. Report that the strip can grow;
        // .nan and -.infinity fall through to the compact placement so SwiftUI Layout never gets NaN.
        if let proposed, proposed == .infinity {
            return Placement(width: proposed, gap: minimumGap, origins: [], slotWidths: natural)
        }
        if !acceptsDistribution(proposed: proposed) {
            if count == 1 { return Placement(width: sum, gap: 0, origins: [0], slotWidths: natural) }
            return placement(slots: natural, gap: minimumGap, width: sum + CGFloat(count - 1) * minimumGap)
        }
        let width = proposed ?? sum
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
        /// belongs to that icon, so a click between logos lands on one and the last icon still ends on the
        /// trailing edge instead of being clipped.
        public var hitSlots: [(origin: CGFloat, width: CGFloat)] {
            guard !origins.isEmpty else { return [] }
            return origins.indices.map { index in
                let end = index + 1 < origins.count ? origins[index + 1] : width
                return (origins[index], max(0, end - origins[index]))
            }
        }
    }
}

/// Selection motion for one icon in the strip. Index 0 and the last index are the same plan:
/// there is no cutoff after the first few logos.
public struct TopBarIconMotion: Equatable, Sendable {
    public var participates: Bool
    /// The pill springs. Reduce Motion still shows the selected pill, without the spring.
    public var animates: Bool
    public var spring: SpringToken
    /// Press scale shared with `MotionTokens.pressScale` (the header's press style).
    public var pressScale: Double

    public init(participates: Bool, animates: Bool, spring: SpringToken, pressScale: Double) {
        self.participates = participates
        self.animates = animates
        self.spring = spring
        self.pressScale = pressScale
    }
}

public enum TopBarIconMotionPlan {
    /// The selected pill's spring. Same token as `Motion.page` / panel resize.
    public static let selectionSpring = MotionTokens.panelResize
    /// Glyph scale for hover and for the selected icon. Every index uses this, or 1 when motion is off.
    public static let emphasisScale: CGFloat = 1.08

    public static func plan(index: Int, count: Int, reduceMotion: Bool) -> TopBarIconMotion {
        let participates = count > 0 && index >= 0 && index < count
        return TopBarIconMotion(
            participates: participates,
            animates: participates && !reduceMotion,
            spring: selectionSpring,
            pressScale: reduceMotion || !participates ? 1 : MotionTokens.pressScale)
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
