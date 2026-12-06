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
    public static func drop(screenHeight: CGFloat, hardwareNotch: Bool) -> CGFloat {
        guard hardwareNotch, screenHeight.isFinite, screenHeight > 0 else { return 0 }
        let raw = (screenHeight * fraction).rounded(.toNearestOrAwayFromZero)
        return min(max(0, raw), room)
    }

    public static func drop(screenHeight: CGFloat, footprint: NotchFootprint) -> CGFloat {
        let hardware: Bool
        if case .hardware = footprint { hardware = true } else { hardware = false }
        return drop(screenHeight: screenHeight, hardwareNotch: hardware)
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

/// Which open pages wear Home's selected card surface.
///
/// Home already draws that surface on each card. Music and the trailing daily pages (Today, Music,
/// Calendar, To-do, Weather) were plain panels, so selecting them never showed the same gray card.
public enum SelectedPanelSurface {
    public static let dailyPages: [TopBarTab] = [.today, .music, .calendar, .todo, .weather]

    /// Home and the daily pages. Other tabs keep their own panel.
    public static func usesHomeGray(_ tab: TopBarTab) -> Bool {
        tab == .home || dailyPages.contains(tab)
    }

    /// The daily pages need the surface wrapped on. Home's cards already are that surface.
    public static func wrapsPage(_ tab: TopBarTab) -> Bool {
        dailyPages.contains(tab)
    }
}
