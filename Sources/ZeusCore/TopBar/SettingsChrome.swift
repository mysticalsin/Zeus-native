import CoreGraphics
import Foundation

/// Settings, Close, and More on the open notch, and the close band of the Settings window.
///
/// Pass 2 restores the chrome that a crowded header had squeezed. The three circles stay a
/// full hit on the trailing edge, including beside the widest earbud readout. The tab capsule
/// scrolls in the room that is left. Each glyph sits on one optical row, and the focus ring
/// is drawn inside the hit so a neighbour keeps its own target.
///
/// The Settings window origin keeps Close below the notch and on the visible frame. On a
/// short display the bottom of the window may pass that frame: lifting the window to the
/// frame would put Close under the notch. On a narrow display the left edge, and Close, stay
/// on screen. The sidebar mark starts below the traffic-light band.
public enum SettingsChrome {
    /// Same diameter as `GlanceTopBar.moreSize`. The crowded header used to drop this to 28.
    public static let hit: CGFloat = 30
    public static let spacing: CGFloat = 6
    public static let gap: CGFloat = 6
    /// Open body, matching `GlanceTopBar`. The header is inset by the tab-row insets.
    public static let bodyWidth: CGFloat = 870
    public static let tabRowInset: CGFloat = 24
    public static let rowTrailing: CGFloat = 13
    public static let rowHeight: CGFloat = 34
    /// Widest earbud readout, and the narrower one shown beside the daily logos.
    public static let earbudWide: CGFloat = 148
    public static let earbudNarrow: CGFloat = 96
    /// Ink already used on the black circle. The rim is what separates it from the black capsule.
    public static let inkOpacity: CGFloat = 0.85
    public static let rimOpacity: CGFloat = 0.16
    public static let rimWidth: CGFloat = 1
    /// Drawn inside the hit, so a 6 pt gap still leaves each circle its own ring.
    public static let focusRingInset: CGFloat = 3
    public static let focusRingWidth: CGFloat = 1.5
    public static let focusRingOpacity: CGFloat = 0.9

    public static var openContentWidth: CGFloat { bodyWidth - tabRowInset - rowTrailing }

    public static var clusterWidth: CGFloat {
        let count = CGFloat(Control.allCases.count)
        return count * hit + max(0, count - 1) * spacing
    }

    public enum Command: Equatable, Sendable {
        case openSettings
        case closePanel
        case showMore
    }

    public enum Control: String, CaseIterable, Hashable, Sendable {
        case settings, close, more

        public var command: Command {
            switch self {
            case .settings: .openSettings
            case .close: .closePanel
            case .more: .showMore
            }
        }

        public var symbol: String {
            switch self {
            case .settings: "gearshape"
            case .close: "xmark"
            case .more: "ellipsis"
            }
        }

        public var title: String {
            switch self {
            case .settings: "Settings"
            case .close: "Close"
            case .more: "More"
            }
        }

        public var hint: String {
            switch self {
            case .settings: "Opens Zeus Settings."
            case .close: "Closes the notch panel."
            case .more: "Opens a menu with settings and the Zeus pointer toggle."
            }
        }

        public var identifier: String {
            switch self {
            case .settings: "notch.settings"
            case .close: "notch.close"
            case .more: "notch.more"
            }
        }

        /// Point size and a vertical nudge. Positive moves the ink down, onto the circle's centre.
        public var glyph: Glyph {
            switch self {
            case .settings: Glyph(pointSize: 13, opticalY: 0.5)
            case .close: Glyph(pointSize: 11, opticalY: 0.25)
            case .more: Glyph(pointSize: 13, opticalY: -1)
            }
        }
    }

    public struct Glyph: Equatable, Sendable {
        public var pointSize: CGFloat
        /// Positive moves the ink down.
        public var opticalY: CGFloat

        public init(pointSize: CGFloat, opticalY: CGFloat) {
            self.pointSize = pointSize
            self.opticalY = opticalY
        }
    }

    public struct Press: Equatable, Sendable {
        public var scale: CGFloat
        public var opacity: CGFloat

        public init(scale: CGFloat, opacity: CGFloat) {
            self.scale = scale
            self.opacity = opacity
        }
    }

    /// The press the shared button style draws: a 2% scale while motion is allowed, and a dim
    /// that stays when motion is reduced. A disabled control stays full size and fades.
    public static func press(reducedMotion: Bool, enabled: Bool, pressed: Bool) -> Press {
        guard enabled else { return Press(scale: 1, opacity: 0.45) }
        guard pressed else { return Press(scale: 1, opacity: 1) }
        let scale: CGFloat = reducedMotion ? 1 : CGFloat(MotionTokens.pressScale)
        return Press(scale: scale, opacity: 0.7)
    }

    /// The glyph, after its nudge, stays inside the hit with room for the focus ring.
    public static func glyphFits(_ glyph: Glyph, hit: CGFloat = SettingsChrome.hit) -> Bool {
        abs(glyph.opticalY) + glyph.pointSize / 2 <= hit / 2 - (focusRingInset + focusRingWidth)
    }

    public static func focusRingFits(hit: CGFloat = SettingsChrome.hit) -> Bool {
        focusRingInset >= rimWidth && focusRingInset + focusRingWidth < hit / 2
    }

    public struct Cluster: Equatable, Sendable {
        public var contentWidth: CGFloat
        public var rowHeight: CGFloat
        public var hit: CGFloat
        public var spacing: CGFloat
        public var gap: CGFloat
        public var accessoryWidth: CGFloat
        /// Room the tab capsule may take before it scrolls. Never negative.
        public var capsuleMaxWidth: CGFloat
        public var frames: [Control: CGRect]

        public func frame(_ control: Control) -> CGRect { frames[control] ?? .null }
    }

    /// `accessoryWidth` is 0 when no earbud readout is showing. The circles are pinned to the
    /// trailing edge. The capsule reserves the accessory at its cap, so a longer readout cannot
    /// push a circle out.
    public static func cluster(contentWidth: CGFloat, rowHeight: CGFloat, accessoryWidth: CGFloat) -> Cluster {
        let accessory = max(0, accessoryWidth)
        let gaps = gap * (accessory > 0 ? 2 : 1)
        let capsuleMaxWidth = max(0, contentWidth - clusterWidth - accessory - gaps)
        let y = ((rowHeight - hit) / 2).rounded()
        var cursor = contentWidth - hit
        var frames: [Control: CGRect] = [:]
        for control in Control.allCases.reversed() {
            frames[control] = CGRect(x: cursor, y: y, width: hit, height: hit)
            cursor -= hit + spacing
        }
        return Cluster(contentWidth: contentWidth, rowHeight: rowHeight, hit: hit, spacing: spacing, gap: gap,
                       accessoryWidth: accessory, capsuleMaxWidth: capsuleMaxWidth, frames: frames)
    }

    /// The earbud slot is reserved only when the circles still fit beside it at full size.
    /// Otherwise the slot is omitted and the circles stay on the trailing edge.
    public static func reservedAccessory(_ requested: CGFloat, contentWidth: CGFloat) -> CGFloat {
        let accessory = max(0, requested)
        guard accessory > 0 else { return 0 }
        let needed = clusterWidth + gap + accessory + gap
        return contentWidth + 0.01 >= needed ? accessory : 0
    }

    /// Every circle is fully inside the row, at the full hit, and none overlap.
    public static func controlsFit(_ cluster: Cluster) -> Bool {
        guard cluster.hit + 0.01 >= hit, cluster.capsuleMaxWidth > 0 else { return false }
        guard cluster.frames.count == Control.allCases.count else { return false }
        var previousEnd: CGFloat = -.greatestFiniteMagnitude
        for control in Control.allCases {
            let frame = cluster.frame(control)
            let inside = frame.minX >= -0.01 && frame.maxX <= cluster.contentWidth + 0.01
                && frame.minY >= -0.01 && frame.maxY <= cluster.rowHeight + 0.01
            guard inside, frame.width + 0.01 >= hit, frame.minX + 0.01 >= previousEnd else { return false }
            previousEnd = frame.maxX + cluster.spacing
        }
        return true
    }
}

/// Where the Settings window sits, and which corner belongs to the traffic lights.
public enum SettingsWindowChrome {
    public static let buttonDiameter: CGFloat = 12
    public static let buttonSpacing: CGFloat = 8
    public static let buttonLeading: CGFloat = 18
    public static let buttonTop: CGFloat = 18
    /// Quiet air under the lights before the sidebar identity.
    public static let bandPadding: CGFloat = 10
    /// Extra points around a live traffic light that still belong to the button.
    public static let liveButtonSlop: CGFloat = 6

    public static var bandHeight: CGFloat { buttonTop + buttonDiameter + bandPadding }

    /// The sidebar mark. Both sit below `bandHeight`. The window draws these same numbers.
    public static let mascotX: CGFloat = 26
    public static let mascotY: CGFloat = 48
    public static let mascotSide: CGFloat = 48
    public static let wordmarkX: CGFloat = 90
    public static let wordmarkY: CGFloat = 51

    public static var mascotFrame: CGRect {
        CGRect(x: mascotX, y: mascotY, width: mascotSide, height: mascotSide)
    }

    public static var closeFrame: CGRect {
        CGRect(x: buttonLeading, y: buttonTop, width: buttonDiameter, height: buttonDiameter)
    }

    /// Close, minimize, and zoom, top-left origin, y down. Empty when the window cannot hold them.
    public static func buttonFrames(in size: CGSize) -> [CGRect] {
        let needed = buttonLeading + 3 * buttonDiameter + 2 * buttonSpacing
        guard size.width + 0.01 >= needed, size.height + 0.01 >= buttonTop + buttonDiameter else { return [] }
        return (0..<3).map { index in
            let x = buttonLeading + CGFloat(index) * (buttonDiameter + buttonSpacing)
            return CGRect(x: x, y: buttonTop, width: buttonDiameter, height: buttonDiameter)
        }
    }

    public static func yields(point: CGPoint, frames: [CGRect], slop: CGFloat = 4) -> Bool {
        frames.contains { frame in
            frame.insetBy(dx: -slop, dy: -slop).contains(point)
        }
    }

    /// `viewPoint` is AppKit (origin bottom-left). The reserved frames are top-left, y down.
    public static func yields(viewPoint: CGPoint, viewSize: CGSize, slop: CGFloat = 4) -> Bool {
        let flipped = CGPoint(x: viewPoint.x, y: viewSize.height - viewPoint.y)
        return yields(point: flipped, frames: buttonFrames(in: viewSize), slop: slop)
    }

    public static func intersectsClose(_ rect: CGRect, slop: CGFloat = 4) -> Bool {
        rect.intersects(closeFrame.insetBy(dx: -slop, dy: -slop))
    }

    public static func identityClearsBand(originY: CGFloat) -> Bool {
        originY + 0.01 >= bandHeight
    }

    public static func clearance(topOffset: CGFloat, notchBand: CGFloat) -> CGFloat {
        max(18, topOffset + notchBand + 12)
    }

    /// Centres the window when it fits. A window wider than the screen keeps its left edge,
    /// and Close, on the visible frame. The top never crosses the notch clearance. The bottom
    /// may, on a short display.
    public static func origin(size: CGSize, visible: CGRect, topOffset: CGFloat, notchBand: CGFloat) -> CGPoint {
        let safeTop = visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand)
        let rawX = visible.minX + (visible.width - size.width) / 2
        let minX = visible.minX
        let maxX = max(minX, visible.maxX - size.width)
        var x = min(max(rawX, minX), maxX).rounded()
        x = min(max(x, minX), maxX)
        let centeredY = (visible.minY + (max(0, safeTop - visible.minY) - size.height) / 2).rounded()
        let maxYOrigin = safeTop - size.height
        let y = min(centeredY, maxYOrigin).rounded(.down)
        return CGPoint(x: x, y: y)
    }

    /// Close is reachable when its own rect is on the visible frame and on or below the notch
    /// clearance. The window's top edge is not the test: the button is inset from it.
    public static func closeIsReachable(origin: CGPoint, windowSize: CGSize, visible: CGRect,
                                        topOffset: CGFloat, notchBand: CGFloat) -> Bool {
        let frame = closeFrame
        let buttonTop = origin.y + windowSize.height - frame.minY
        let buttonBottom = buttonTop - frame.height
        let buttonLeading = origin.x + frame.minX
        let buttonTrailing = buttonLeading + frame.width
        let safeTop = visible.maxY - clearance(topOffset: topOffset, notchBand: notchBand)
        return buttonTop <= safeTop + 0.01
            && buttonBottom >= visible.minY - 0.01
            && buttonTop <= visible.maxY + 0.01
            && buttonLeading >= visible.minX - 0.01
            && buttonTrailing <= visible.maxX + 0.01
    }
}
