import CoreGraphics
import Foundation

/// How far the open capsule sits below the measured tab row, so a hardware notch does not cover Home.
///
/// Glance measured the row at 38 pt. On a Mac with a camera housing that row, including Home, runs under
/// the notch. The open body still starts at the top of the screen. The capsule and the page under it move
/// down by about 2% of the display height. The gap between them stays the measured one. A display without
/// a hardware notch, and a missing height, stay flush. Settings, Close and More travel with the row.
///
/// The taller page plus an approval used to add the drop on top of a stack that already filled the notch
/// window. The drop stays, and the page gives up the overflow, so the panel still ends at the window.
public enum OpenCapsuleClearance {
    /// About 2% of the display height.
    public static let fraction: CGFloat = 0.02

    public struct Fit: Equatable, Sendable {
        /// Extra space above the capsule.
        public var drop: CGFloat
        /// How much the page gives up so the panel still ends at the notch window.
        public var pageShrink: CGFloat
        /// Open panel height, including the drop and never past the notch window.
        public var panelHeight: CGFloat

        public init(drop: CGFloat, pageShrink: CGFloat, panelHeight: CGFloat) {
            self.drop = drop
            self.pageShrink = pageShrink
            self.panelHeight = panelHeight
        }
    }

    /// The approval block the open panel adds above the page. Matches the notch's approval stack.
    public static func approvalStack(hasApproval: Bool, extra: CGFloat) -> CGFloat {
        guard hasApproval, extra.isFinite else { return 0 }
        return 126 + extra + 8
    }

    public static func isHardware(_ footprint: NotchFootprint) -> Bool {
        if case .hardware = footprint { return true }
        return false
    }

    /// The uncropped drop. Zero without a hardware notch, or when the display height is missing.
    public static func rawDrop(screenHeight: CGFloat, hardwareNotch: Bool) -> CGFloat {
        guard hardwareNotch, screenHeight.isFinite, screenHeight > 0 else { return 0 }
        return max(0, (screenHeight * fraction).rounded(.toNearestOrAwayFromZero))
    }

    /// Where the capsule and the page sit, and how tall the panel is, for one open notch.
    public static func fit(home: Bool, homeStrip: CGFloat, approvalExtra: CGFloat, screenHeight: CGFloat, hardwareNotch: Bool) -> Fit {
        let wanted = rawDrop(screenHeight: screenHeight, hardwareNotch: hardwareNotch)
        let strip = home ? max(0, homeStrip) : 0
        let approval = max(0, approvalExtra)
        let body = GlanceTopBar.bodyHeight(home: home, extra: strip + approval)
        let pageBudget = GlanceTopBar.pageHeight(home: home) + strip
        let overflow = max(0, body + wanted - GlanceTopBar.windowHeight)
        let pageShrink = min(pageBudget, overflow)
        let drop = max(0, wanted - max(0, overflow - pageShrink))
        let panel = min(GlanceTopBar.windowHeight, body + drop - pageShrink)
        return Fit(drop: drop, pageShrink: pageShrink, panelHeight: panel)
    }

    /// Where the capsule starts, measured from the top of the screen.
    public static func tabRowTop(drop: CGFloat) -> CGFloat { GlanceTopBar.tabRowTop + drop }

    /// Where the page starts. The gap under the capsule stays the measured one.
    public static func cardTop(drop: CGFloat) -> CGFloat { GlanceTopBar.cardTop + drop }
}

/// Which open pages wear Home's selected card, and the chrome they share with it.
///
/// Home already draws that surface on each card, so it is not wrapped again. Music and the last four
/// daily pages (Today, Calendar, To-do, Weather, with Music among them) were plain panels. They use the
/// same fill, rim, corner and inset. The page is not clipped: clipping the daily pages cut off the
/// controls inside their own cards.
public enum SelectedPanelSurface {
    /// Today, then Calendar, Music, To-do and Weather. Music is one of the pages; the last four are the rest.
    public static let dailyPages: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Horizontal inset of a Home card, in points.
    public static let insetHorizontal: CGFloat = 15
    /// Vertical inset of a Home card, in points.
    public static let insetVertical: CGFloat = 13
    /// The daily page is not clipped to the card. Home's own cards keep the clip they already had.
    public static let clipsPage = false

    public static var cornerRadius: CGFloat { GlanceTopBar.cardRadius }

    /// Home and the daily pages. Other tabs keep their own panel.
    public static func usesHomeGray(_ tab: TopBarTab) -> Bool {
        tab == .home || dailyPages.contains(tab)
    }

    /// The daily pages need the surface wrapped on. Home's cards already are that surface.
    public static func wrapsPage(_ tab: TopBarTab) -> Bool {
        dailyPages.contains(tab)
    }
}
