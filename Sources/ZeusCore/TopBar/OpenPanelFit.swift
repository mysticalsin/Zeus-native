import CoreGraphics
import Foundation

/// How far the open capsule sits below the measured tab row, so a hardware notch does not cover it.
///
/// Glance measured the row at 38 pt, flush with a 38 pt test bar. On a real camera housing that row
/// runs under the notch. The open body still starts at the top of the screen; only the capsule and
/// the page under it move. Settings, Close and More stay outside the capsule and travel with the row.
public enum OpenCapsuleClearance {
    /// About 2% of the display height.
    public static let fraction: CGFloat = 0.02

    /// Room under the taller page before the open body would leave the notch window.
    public static var room: CGFloat {
        max(0, GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false))
    }

    /// The extra drop, in points. Zero without a hardware notch, or when the display height is missing.
    public static func drop(screenHeight: CGFloat, hardwareNotch: Bool, reservedHeight: CGFloat = GlanceTopBar.bodyHeight(home: false)) -> CGFloat {
        guard hardwareNotch, screenHeight.isFinite, screenHeight > 0 else { return 0 }
        let available = max(0, GlanceTopBar.windowHeight - max(0, reservedHeight.isFinite ? reservedHeight : 0))
        let raw = (screenHeight * fraction).rounded(.toNearestOrAwayFromZero)
        return min(max(0, raw), min(room, available))
    }

    public static func drop(screenHeight: CGFloat, footprint: NotchFootprint, reservedHeight: CGFloat = GlanceTopBar.bodyHeight(home: false)) -> CGFloat {
        let hardware: Bool
        if case .hardware = footprint { hardware = true } else { hardware = false }
        return drop(screenHeight: screenHeight, hardwareNotch: hardware, reservedHeight: reservedHeight)
    }

    /// The tall page can shrink to this and still show its footer. Home's own page is shorter and is left alone.
    public static let minimumPageFrame: CGFloat = 180

    public struct Measure: Equatable, Sendable {
        /// How far the capsule and the page move down from the measured row.
        public var drop: CGFloat
        /// The open body, from the top of the screen. Never taller than the notch window.
        public var panelHeight: CGFloat
        /// The page frame after it has given up space for the drop.
        public var pageFrameHeight: CGFloat
        /// The capsule's top, from the top of the screen.
        public var capsuleTop: CGFloat
        /// The page's top. The gap under the capsule is the measured one.
        public var pageTop: CGFloat
        /// How much of the page was given up so the capsule could keep its drop.
        public var pageShrink: CGFloat

        public init(drop: CGFloat, panelHeight: CGFloat, pageFrameHeight: CGFloat,
                    capsuleTop: CGFloat, pageTop: CGFloat, pageShrink: CGFloat) {
            self.drop = drop
            self.panelHeight = panelHeight
            self.pageFrameHeight = pageFrameHeight
            self.capsuleTop = capsuleTop
            self.pageTop = pageTop
            self.pageShrink = pageShrink
        }
    }

    /// Fits the open island inside the 470 pt window on a hardware notch: the page gives up height
    /// first (down to `minimumPageFrame`) so the capsule keeps its clearance; only then does the drop yield.
    public static func measure(screenHeight: CGFloat, hardwareNotch: Bool, home: Bool, hasApproval: Bool = false,
                               approvalDetail: CGFloat = 0, homeStrip: CGFloat = 0) -> Measure {
        let detail = approvalDetail.isFinite ? max(0, approvalDetail) : 0
        let strip = home && homeStrip.isFinite ? max(0, homeStrip) : 0
        let extra = (hasApproval ? 126 + detail + 8 : 0) + strip
        let base = GlanceTopBar.bodyHeight(home: home, extra: extra)
        let pageNatural = GlanceTopBar.pageHeight(home: home) + strip
        let ideal = drop(screenHeight: screenHeight, hardwareNotch: hardwareNotch)
        let overflow = max(0, base + ideal - GlanceTopBar.windowHeight)
        let shrinkRoom = max(0, pageNatural - minimumPageFrame)
        let pageShrink = min(overflow, shrinkRoom)
        let fittedDrop = max(0, ideal - (overflow - pageShrink))
        let panel = min(GlanceTopBar.windowHeight, max(0, base - pageShrink + fittedDrop))
        return Measure(
            drop: fittedDrop,
            panelHeight: panel,
            pageFrameHeight: max(0, pageNatural - pageShrink),
            capsuleTop: GlanceTopBar.tabRowTop + fittedDrop,
            pageTop: GlanceTopBar.cardTop + fittedDrop,
            pageShrink: pageShrink)
    }

    public static func measure(screenHeight: CGFloat, footprint: NotchFootprint?, home: Bool, hasApproval: Bool = false,
                               approvalDetail: CGFloat = 0, homeStrip: CGFloat = 0) -> Measure {
        let hardware: Bool
        if case .hardware = footprint { hardware = true } else { hardware = false }
        return measure(screenHeight: screenHeight, hardwareNotch: hardware, home: home,
                       hasApproval: hasApproval, approvalDetail: approvalDetail, homeStrip: homeStrip)
    }

    /// Where the capsule starts, measured from the top of the screen.
    public static func tabRowTop(screenHeight: CGFloat, hardwareNotch: Bool) -> CGFloat {
        GlanceTopBar.tabRowTop + drop(screenHeight: screenHeight, hardwareNotch: hardwareNotch)
    }

    /// Where the page starts. The gap under the capsule stays the measured one.
    public static func cardTop(screenHeight: CGFloat, hardwareNotch: Bool) -> CGFloat {
        GlanceTopBar.cardTop + drop(screenHeight: screenHeight, hardwareNotch: hardwareNotch)
    }
}

/// Selected-tab pill parity for Home and the trailing daily tabs (Today, Music, Calendar, To-do, Weather).
///
/// Previously only primary tabs rendered through the selected gray pill, while daily quick tabs used a
/// bare icon button with no pill or label. All five daily tabs now render via `StripIconButton` with
/// Home's gray pill (`GlanceTint.pill`), while keeping each page's own unclipped layout (no unpadded
/// outer card wrapper that would double-box Calendar/Today or clip Music/To-do/Weather).
public enum SelectedPanelSurface {
    public static let dailyPages: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Home and the trailing daily tabs all share the unified selected gray pill in the top bar.
    public static func usesHomeGray(_ tab: TopBarTab) -> Bool {
        tab == .home || dailyPages.contains(tab)
    }

    /// Daily pages draw their own tiles/layouts directly and are never wrapped in an unpadded card.
    public static func wrapsPage(_ tab: TopBarTab) -> Bool {
        false
    }
}
