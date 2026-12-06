import Foundation

/// Pure policy for opt-in Dock window previews and Dock icon click actions.
///
/// Both switches launch off by default (`dock.preview`, `dock.clickActions`).
public enum DockUtilityPolicy {
    public static let previewSettingID = "dock.preview"
    public static let clickActionsSettingID = "dock.clickActions"
    public static let clickModeSettingID = "dock.clickMode"

    public enum ClickMode: String, Equatable, Sendable, CaseIterable {
        case hide = "Hide"
        case minimize = "Minimize"
        case cycle = "Cycle windows"
    }

    public enum ClickAction: String, Equatable, Sendable, CaseIterable {
        case none
        case hideOrActivate
        case minimizeAll
        case cycleWindows
        case quitApp
    }

    public enum DockEdge: Equatable, Sendable {
        case bottom
        case left
        case right
    }

    public struct WindowSummary: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var isMinimized: Bool
        public var cgWindowID: UInt32?
        public var spaceLabel: String?

        public init(
            id: String,
            title: String,
            isMinimized: Bool = false,
            cgWindowID: UInt32? = nil,
            spaceLabel: String? = nil
        ) {
            self.id = id
            self.title = title
            self.isMinimized = isMinimized
            self.cgWindowID = cgWindowID
            self.spaceLabel = spaceLabel
        }
    }

    /// Maps a mouse interaction over a Dock icon into a safe app action.
    public static func actionForDockInteraction(
        enabled: Bool,
        isMiddleClick: Bool,
        scrollDeltaY: Double,
        isAppRunning: Bool,
        isFrontmost: Bool,
        clickMode: ClickMode = .hide
    ) -> ClickAction {
        guard enabled, isAppRunning else { return .none }
        if isMiddleClick { return .quitApp }
        if scrollDeltaY < -0.5 { return .minimizeAll }
        if scrollDeltaY > 0.5 { return .hideOrActivate }
        guard isFrontmost else { return .none }
        switch clickMode {
        case .hide: return .hideOrActivate
        case .minimize: return .minimizeAll
        case .cycle: return .cycleWindows
        }
    }

    /// The preview strip in AppKit screen points. Nil when the anchor, the panel, or the monitor
    /// frame is not a finite positive rectangle that can hold the 8 pt inset.
    public struct PreviewFrame: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// A preview that stays inside the monitor. A panel larger than the screen is shrunk to the
    /// inset bounds. The origin is clamped so the whole frame remains on that monitor.
    public static func previewFrame(
        anchorX: Double,
        anchorY: Double,
        panelWidth: Double,
        panelHeight: Double,
        screenFrame: DisplayDesk.Frame,
        edge: DockEdge,
        margin: Double = 14
    ) -> PreviewFrame? {
        let inset = 8.0
        guard anchorX.isFinite, anchorY.isFinite,
              panelWidth.isFinite, panelHeight.isFinite, panelWidth > 0, panelHeight > 0,
              screenFrame.x.isFinite, screenFrame.y.isFinite,
              screenFrame.width.isFinite, screenFrame.height.isFinite,
              screenFrame.width > inset * 2, screenFrame.height > inset * 2,
              margin.isFinite, margin >= 0 else { return nil }
        let width = min(panelWidth, screenFrame.width - inset * 2)
        let height = min(panelHeight, screenFrame.height - inset * 2)
        guard width > 0, height > 0 else { return nil }
        let rawX: Double
        let rawY: Double
        switch edge {
        case .bottom:
            rawX = anchorX - width / 2
            rawY = anchorY + margin
        case .left:
            rawX = anchorX + margin
            rawY = anchorY - height / 2
        case .right:
            rawX = anchorX - width - margin
            rawY = anchorY - height / 2
        }
        let minX = screenFrame.x + inset
        let minY = screenFrame.y + inset
        let maxX = screenFrame.x + screenFrame.width - width - inset
        let maxY = screenFrame.y + screenFrame.height - height - inset
        guard rawX.isFinite, rawY.isFinite, minX.isFinite, minY.isFinite,
              maxX.isFinite, maxY.isFinite, maxX >= minX, maxY >= minY else { return nil }
        let x = min(maxX, max(minX, rawX))
        let y = min(maxY, max(minY, rawY))
        guard x.isFinite, y.isFinite,
              x >= screenFrame.x, y >= screenFrame.y,
              x + width <= screenFrame.x + screenFrame.width,
              y + height <= screenFrame.y + screenFrame.height else { return nil }
        return PreviewFrame(x: x, y: y, width: width, height: height)
    }

    /// The origin of `previewFrame`. An unusable frame returns the monitor origin when that
    /// origin is finite, otherwise zero, and never a non-finite coordinate.
    public static func previewOrigin(
        anchorX: Double,
        anchorY: Double,
        panelWidth: Double,
        panelHeight: Double,
        screenFrame: DisplayDesk.Frame,
        edge: DockEdge,
        margin: Double = 14
    ) -> (x: Double, y: Double) {
        if let frame = previewFrame(
            anchorX: anchorX, anchorY: anchorY, panelWidth: panelWidth, panelHeight: panelHeight,
            screenFrame: screenFrame, edge: edge, margin: margin
        ) {
            return (frame.x, frame.y)
        }
        return (screenFrame.x.isFinite ? screenFrame.x : 0, screenFrame.y.isFinite ? screenFrame.y : 0)
    }
}
