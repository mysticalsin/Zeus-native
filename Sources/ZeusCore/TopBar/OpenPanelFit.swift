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
