import CoreGraphics
import Foundation

/// The open notch is one section: the tab icons share one capsule.
///
/// Spare width becomes equal gaps. A width SwiftUI has not settled (missing, non-finite, or wider than
/// the 870 pt body) keeps the compact gap and still places every icon, including the last.
public enum TopBarOneSection {
    /// Gap used while the row is only being measured, and the floor when a real width is tighter than that.
    public static let minimumGap: CGFloat = 2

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

        /// Leading edge of the first icon through the trailing edge of the last.
        public var span: ClosedRange<CGFloat> {
            guard let first = origins.first, let last = origins.last, let slot = slotWidths.last else { return 0...0 }
            return first...(last + slot)
        }
    }

    /// A proposed width the open capsule can actually fill.
    public static func acceptsDistribution(_ proposed: CGFloat?) -> Bool {
        guard let proposed, proposed.isFinite, proposed > 0 else { return false }
        return proposed <= GlanceTopBar.bodyWidth
    }

    /// Places `slotWidths` across `proposed` points. Icons keep their widths and the gaps are equal.
    /// The first icon starts at 0. When the proposal is a real bar, the last icon ends on `proposed`.
    /// A proposal narrower than the icons scales every slot, including the last, so nothing is clipped.
    public static func distribute(slotWidths: [CGFloat], proposed: CGFloat?) -> Placement {
        let natural = slotWidths.map { max(0, $0) }
        let count = natural.count
        if count == 0 { return Placement(width: 0, gap: 0, origins: [], slotWidths: []) }
        let sum = natural.reduce(0, +)
        let offered: CGFloat? = proposed?.isFinite == true ? proposed : nil
        if !acceptsDistribution(offered) {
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
}

/// Which edge of an icon stays put while a click grows it, so the growth stays inside the capsule.
public enum TopBarGrowAnchor: String, Equatable, Sendable {
    case leading
    case center
    case trailing

    /// The first icon grows toward the next one. The last grows back into the capsule.
    /// A single icon, or an index outside the strip, stays centered.
    public static func forIndex(_ index: Int, count: Int) -> TopBarGrowAnchor {
        guard count > 1, index >= 0, index < count else { return .center }
        if index == 0 { return .leading }
        if index == count - 1 { return .trailing }
        return .center
    }

    /// Horizontal anchor in unit space: 0 is the leading edge, 1 the trailing edge.
    public var unitX: CGFloat {
        switch self {
        case .leading: 0
        case .center: 0.5
        case .trailing: 1
        }
    }
}

/// Click feedback for one icon in the section. The click grows. It does not use the shared 2% shrink.
/// Reduce Motion stays at 1. A resting icon, selected or not, stays at 1.
public enum TopBarClickGrow {
    public static let amount: CGFloat = 1.08

    public static func scale(pressed: Bool, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion, pressed else { return 1 }
        return amount
    }
}

/// The selected mark is one gray pill, including Music and the daily logos.
/// Home already draws its own cards, so the gray page wash is only the daily pages.
public enum TopBarGraySelection {
    /// Selected pill (53, 53, 55).
    public static let red = 53.0 / 255
    public static let green = 53.0 / 255
    public static let blue = 55.0 / 255

    /// Today, Music, Calendar, To-do, and Weather.
    public static let dailyPages: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Every selected tab, including Music and the daily logos, uses the gray pill.
    public static func usesGrayPill(_ tab: TopBarTab) -> Bool {
        TopBarTab.allCases.contains(tab)
    }

    /// Music and the daily pages take the gray wash. Home's cards are already that surface.
    public static func showsPageWash(_ tab: TopBarTab) -> Bool {
        dailyPages.contains(tab)
    }
}

/// How far the open section sits below the measured tab row, so a notch does not cover Home.
///
/// Glance measured the row at 38 pt, which is the hardware housing. On a display with a notch the
/// capsule and the page under it move down by about 2% of the display height. The gap between them
/// stays the measured one. The open body still starts at the top of the screen. A pill, a missing
/// height, or a non-finite height stays flush. When the drop would pass the notch window, the page
/// gives up the overflow and the drop stays.
public enum HomeUnderNotch {
    public static let fraction: CGFloat = 0.02

    public struct Fit: Equatable, Sendable {
        public var drop: CGFloat
        public var pageShrink: CGFloat
        public var panelHeight: CGFloat
        public var tabRowTop: CGFloat
        public var cardTop: CGFloat

        public init(drop: CGFloat, pageShrink: CGFloat, panelHeight: CGFloat, tabRowTop: CGFloat, cardTop: CGFloat) {
            self.drop = drop
            self.pageShrink = pageShrink
            self.panelHeight = panelHeight
            self.tabRowTop = tabRowTop
            self.cardTop = cardTop
        }
    }

    /// Hardware and a drawn housing cover the top. The slim pill does not.
    public static func notchCoversTop(_ footprint: NotchFootprint) -> Bool {
        switch footprint {
        case .hardware, .drawn: true
        case .pill: false
        }
    }

    public static func rawDrop(screenHeight: CGFloat, notchCoversTop: Bool) -> CGFloat {
        guard notchCoversTop, screenHeight.isFinite, screenHeight > 0 else { return 0 }
        return max(0, (screenHeight * fraction).rounded())
    }

    /// `approvalExtra` is the open panel's approval stack, already including its own padding.
    /// `homeStrip` is the extra Home band. Both are ignored when they do not apply.
    public static func fit(home: Bool, homeStrip: CGFloat, approvalExtra: CGFloat, screenHeight: CGFloat, notchCoversTop: Bool) -> Fit {
        let strip = home && homeStrip.isFinite ? max(0, homeStrip) : 0
        let approval = approvalExtra.isFinite ? max(0, approvalExtra) : 0
        let body = GlanceTopBar.bodyHeight(home: home, extra: strip + approval)
        let wanted = rawDrop(screenHeight: screenHeight, notchCoversTop: notchCoversTop)
        let measuredTop = GlanceTopBar.tabRowTop
        let measuredCard = GlanceTopBar.cardTop
        if wanted == 0 {
            return Fit(drop: 0, pageShrink: 0, panelHeight: body, tabRowTop: measuredTop, cardTop: measuredCard)
        }
        let pageBudget = GlanceTopBar.pageHeight(home: home) + strip
        let overflow = max(0, body + wanted - GlanceTopBar.windowHeight)
        let pageShrink = min(max(0, pageBudget), overflow)
        let drop = max(0, wanted - max(0, overflow - pageShrink))
        let panel = min(GlanceTopBar.windowHeight, body + drop - pageShrink)
        return Fit(drop: drop, pageShrink: pageShrink, panelHeight: panel,
                   tabRowTop: measuredTop + drop, cardTop: measuredCard + drop)
    }
}
