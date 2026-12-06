import CoreGraphics
import Foundation

/// Where the open island sits on a hardware notch, and which icon a click on the capsule hits.
///
/// Glance measured the tab row at 38 pt. On a camera housing that row runs under the notch, so the
/// capsule and the page move down by about 2% of the display. The gap under the capsule stays the
/// measured one. The open body still starts at the top of the screen.
///
/// The island also has to stay inside the 470 pt window. A taller page plus an approval is already
/// near that edge, and adding the full drop would push the bottom, including its controls, past the
/// window. The clickable shape is that window: a point below it is not on the island. The page gives
/// up height first, down to `minimumPageFrame`, so the capsule can keep the clearance. When the page
/// cannot give any more, the drop yields. A display without a hardware notch, and a missing height,
/// stay flush.
public enum OpenIslandFit {
    /// About 2% of the display height.
    public static let fraction: CGFloat = 0.02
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

        public init(drop: CGFloat, panelHeight: CGFloat, pageFrameHeight: CGFloat, capsuleTop: CGFloat, pageTop: CGFloat, pageShrink: CGFloat) {
            self.drop = drop
            self.panelHeight = panelHeight
            self.pageFrameHeight = pageFrameHeight
            self.capsuleTop = capsuleTop
            self.pageTop = pageTop
            self.pageShrink = pageShrink
        }
    }

    /// The clearance before the approval and the home strip are considered. Zero without a hardware notch.
    public static func idealDrop(screenHeight: CGFloat, hardwareNotch: Bool) -> CGFloat {
        guard hardwareNotch, screenHeight.isFinite, screenHeight > 0 else { return 0 }
        let raw = (screenHeight * fraction).rounded(.toNearestOrAwayFromZero)
        let room = max(0, GlanceTopBar.windowHeight - GlanceTopBar.bodyHeight(home: false))
        return min(max(0, raw), room)
    }

    public static func measure(screenHeight: CGFloat, hardwareNotch: Bool, home: Bool, hasApproval: Bool = false,
                               approvalDetail: CGFloat = 0, homeStrip: CGFloat = 0) -> Measure {
        let detail = approvalDetail.isFinite ? max(0, approvalDetail) : 0
        let strip = home && homeStrip.isFinite ? max(0, homeStrip) : 0
        let extra = (hasApproval ? 126 + detail + 8 : 0) + strip
        let base = GlanceTopBar.bodyHeight(home: home, extra: extra)
        let pageNatural = GlanceTopBar.pageHeight(home: home) + strip
        let ideal = idealDrop(screenHeight: screenHeight, hardwareNotch: hardwareNotch)
        let overflow = max(0, base + ideal - GlanceTopBar.windowHeight)
        let shrinkRoom = max(0, pageNatural - minimumPageFrame)
        let pageShrink = min(overflow, shrinkRoom)
        let drop = max(0, ideal - (overflow - pageShrink))
        let panel = min(GlanceTopBar.windowHeight, max(0, base - pageShrink + drop))
        return Measure(
            drop: drop,
            panelHeight: panel,
            pageFrameHeight: max(0, pageNatural - pageShrink),
            capsuleTop: GlanceTopBar.tabRowTop + drop,
            pageTop: GlanceTopBar.cardTop + drop,
            pageShrink: pageShrink)
    }
}

/// Hit padding around one icon in the open capsule.
///
/// The ink is the pill. The glass above and below it, the gap between icons, and the capsule's
/// end insets are part of the hit. The gap is split in half, so a click lands on the nearer icon.
/// The first and last icons also take the inset at the ends of the capsule.
public struct IslandCapsuleOutset: Equatable, Sendable {
    public var left: CGFloat
    public var right: CGFloat
    public var top: CGFloat
    public var bottom: CGFloat

    public init(left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }
}

public enum IslandCapsuleHits {
    public static func outset(index: Int, count: Int, gap: CGFloat, horizontalInset: CGFloat, verticalInset: CGFloat) -> IslandCapsuleOutset {
        guard count > 0, index >= 0, index < count else {
            return IslandCapsuleOutset(left: 0, right: 0, top: 0, bottom: 0)
        }
        let share = max(0, gap) / 2
        let inset = max(0, horizontalInset)
        let vertical = max(0, verticalInset)
        return IslandCapsuleOutset(
            left: index == 0 ? inset : share,
            right: index == count - 1 ? inset : share,
            top: vertical,
            bottom: vertical)
    }

    /// The icon's hit rectangle. `ink` is the pill, in the capsule's coordinates.
    public static func hitRect(ink: CGRect, outset: IslandCapsuleOutset) -> CGRect {
        CGRect(
            x: ink.minX - outset.left,
            y: ink.minY - outset.top,
            width: max(0, ink.width) + outset.left + outset.right,
            height: max(0, ink.height) + outset.top + outset.bottom)
    }

    /// Which icon owns a point. The shared edge between two icons belongs to the next one.
    /// The last icon includes the capsule's trailing edge. Nil when the point is off the capsule.
    public static func owner(point: CGPoint, inks: [CGRect], gap: CGFloat, horizontalInset: CGFloat, verticalInset: CGFloat) -> Int? {
        for index in inks.indices {
            let outset = outset(index: index, count: inks.count, gap: gap, horizontalInset: horizontalInset, verticalInset: verticalInset)
            let hit = hitRect(ink: inks[index], outset: outset)
            let last = index == inks.count - 1
            let insideX = point.x >= hit.minX && (last ? point.x <= hit.maxX : point.x < hit.maxX)
            let insideY = point.y >= hit.minY && point.y <= hit.maxY
            if insideX && insideY { return index }
        }
        return nil
    }
}
