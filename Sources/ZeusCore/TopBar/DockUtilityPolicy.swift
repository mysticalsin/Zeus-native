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

    /// Computes a clamped preview origin in AppKit screen space so the preview strip stays inside the screen.
    public static func previewOrigin(
        anchorX: Double,
        anchorY: Double,
        panelWidth: Double,
        panelHeight: Double,
        screenFrame: DisplayDesk.Frame,
        edge: DockEdge,
        margin: Double = 14
    ) -> (x: Double, y: Double) {
        let rawX: Double
        let rawY: Double
        switch edge {
        case .bottom:
            rawX = anchorX - panelWidth / 2
            rawY = anchorY + margin
        case .left:
            rawX = anchorX + margin
            rawY = anchorY - panelHeight / 2
        case .right:
            rawX = anchorX - panelWidth - margin
            rawY = anchorY - panelHeight / 2
        }
        let minX = screenFrame.x + 8
        let maxX = max(minX, screenFrame.x + screenFrame.width - panelWidth - 8)
        let minY = screenFrame.y + 8
        let maxY = max(minY, screenFrame.y + screenFrame.height - panelHeight - 8)
        return (min(maxX, max(minX, rawX)), min(maxY, max(minY, rawY)))
    }
}
