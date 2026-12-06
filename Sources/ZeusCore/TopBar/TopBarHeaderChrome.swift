import CoreGraphics
import Foundation

/// Settings, Close, and More on the open notch.
///
/// The tab capsule may scroll. This cluster does not: each control keeps a hit target inside the
/// open body, after the tabs and any earbud readout. The page applies `command`.
public enum TopBarHeaderChrome {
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

    /// Constant visual chrome tokens for the trailing Settings, Close, and More circles.
    public static let rimWidth: CGFloat = 1
    public static let rimOpacity: Double = 0.16
    public static let inkOpacity: Double = 0.85
    public static let focusRingInset: CGFloat = 3
    public static let focusRingWidth: CGFloat = 1.5
    public static let focusRingOpacity: Double = 0.85

    /// The glyph, after its nudge, stays inside the hit with a margin the focus ring can use.
    public static func glyphFits(_ glyph: Glyph, hit: CGFloat = GlanceTopBar.moreSize) -> Bool {
        abs(glyph.opticalY) + glyph.pointSize / 2 <= hit / 2 - (focusRingInset + focusRingWidth)
    }

    public static func focusRingFits(hit: CGFloat = GlanceTopBar.moreSize) -> Bool {
        focusRingInset >= rimWidth && focusRingInset + focusRingWidth < hit / 2
    }

    public struct Placement: Equatable, Sendable {
        public var contentWidth: CGFloat
        public var button: CGFloat
        public var buttonSpacing: CGFloat
        public var clusterGap: CGFloat
        public var accessoryWidth: CGFloat
        /// Room the tab capsule may take before it must scroll. Never negative.
        public var capsuleMaxWidth: CGFloat
        /// Min X of each control in the content box, left to right, pinned to the trailing edge.
        public var origins: [Control: CGFloat]

        public init(contentWidth: CGFloat, button: CGFloat, buttonSpacing: CGFloat, clusterGap: CGFloat,
                    accessoryWidth: CGFloat, capsuleMaxWidth: CGFloat, origins: [Control: CGFloat]) {
            self.contentWidth = contentWidth
            self.button = button
            self.buttonSpacing = buttonSpacing
            self.clusterGap = clusterGap
            self.accessoryWidth = accessoryWidth
            self.capsuleMaxWidth = capsuleMaxWidth
            self.origins = origins
        }

        public func origin(_ control: Control) -> CGFloat { origins[control] ?? -.greatestFiniteMagnitude }
    }

    /// `contentWidth` is the open body minus the tab-row insets. `accessoryWidth` is 0 when no earbud
    /// readout is showing. The cluster sits on the trailing edge with `clusterGap` before it.
    public static func placement(contentWidth: CGFloat, button: CGFloat, buttonSpacing: CGFloat,
                                 clusterGap: CGFloat, accessoryWidth: CGFloat) -> Placement {
        let count = CGFloat(Control.allCases.count)
        let cluster = count * button + max(0, count - 1) * buttonSpacing
        let accessory = max(0, accessoryWidth)
        let gaps = clusterGap * (accessory > 0 ? 2 : 1)
        let capsuleMaxWidth = max(0, contentWidth - cluster - accessory - gaps)
        var cursor = contentWidth - button
        var origins: [Control: CGFloat] = [:]
        for control in Control.allCases.reversed() {
            origins[control] = cursor
            cursor -= button + buttonSpacing
        }
        return Placement(contentWidth: contentWidth, button: button, buttonSpacing: buttonSpacing,
                         clusterGap: clusterGap, accessoryWidth: accessory, capsuleMaxWidth: capsuleMaxWidth,
                         origins: origins)
    }

    /// Every control is fully inside the content box, at least `minimumHit` on a side, and none overlap.
    public static func controlsFit(_ placement: Placement, minimumHit: CGFloat) -> Bool {
        guard placement.button + 0.01 >= minimumHit, placement.capsuleMaxWidth > 0 else { return false }
        let width = placement.contentWidth
        var previousEnd: CGFloat = -.greatestFiniteMagnitude
        for control in Control.allCases {
            guard let origin = placement.origins[control] else { return false }
            let end = origin + placement.button
            guard origin >= -0.01, end <= width + 0.01, origin + 0.01 >= previousEnd else { return false }
            previousEnd = end + placement.buttonSpacing
        }
        return placement.origins.count == Control.allCases.count
    }
}
