import Foundation

/// Pure policies for Windows and Dock enhancements:
/// App and Window Switcher, Window Snap zones and frame restore history,
/// Screen-edge drag-to-snap, Modifier-drag move/resize, Green-button fill without Space,
/// Fixed Space order, Focus follows mouse, Quit on close, and Quit/Close protection.
///
/// Every toggle launches off and is protected against settings import.
public enum WindowUtilitiesPolicy {
    public static let appSwitcherSettingID = "windows.appSwitcher"
    public static let appSwitcherCompactSettingID = "windows.appSwitcherCompact"
    public static let edgeSnapSettingID = "windows.edgeSnap"
    public static let modifierDragSettingID = "windows.modifierDrag"
    public static let modifierDragKeySettingID = "windows.modifierDragKey"
    public static let greenButtonMaximizeSettingID = "windows.greenButtonMaximize"
    public static let fixedSpaceOrderSettingID = "windows.fixedSpaceOrder"
    public static let focusFollowsMouseSettingID = "windows.focusFollowsMouse"
    public static let focusDelaySettingID = "windows.focusDelayMs"
    public static let quitOnCloseSettingID = "windows.quitOnClose"
    public static let quitOnCloseAppsSettingID = "windows.quitOnCloseApps"
    public static let quitProtectionSettingID = "windows.quitProtection"
    public static let quitProtectionScopeSettingID = "windows.quitProtectionScope"
    public static let quitProtectionModeSettingID = "windows.quitProtectionMode"
    public static let quitProtectionAppsSettingID = "windows.quitProtectionApps"

    public static let focusDelayChoices: [String] = ["100 ms", "200 ms", "350 ms", "500 ms"]
    public static let quitScopeChoices: [String] = ["Quit (Cmd+Q)", "Quit and Close (Cmd+Q, Cmd+W)"]
    public static let quitModeChoices: [String] = ["Hold", "Double Press", "Hold Option"]
    public static let modifierDragKeyChoices: [String] = ["Control + Option", "Command + Option", "Command + Shift"]

    public enum ModifierDragPreset: String, Equatable, Sendable, CaseIterable {
        case controlOption = "Control + Option"
        case commandOption = "Command + Option"
        case commandShift = "Command + Shift"

        public static func parse(_ choice: String) -> Self {
            Self(rawValue: choice) ?? .controlOption
        }
    }

    public enum QuitProtectionMode: Int32, Equatable, Sendable {
        case hold = 0
        case doublePress = 1
        case extraModifier = 2

        public static func parse(_ choice: String) -> Self {
            switch choice {
            case "Double Press": .doublePress
            case "Hold Option": .extraModifier
            default: .hold
            }
        }
    }

    public static func parseFocusDelayMs(_ choice: String) -> Double {
        let digits = choice.prefix(while: { $0.isNumber || $0 == "." })
        let val = Double(digits) ?? 200.0
        return min(2000.0, max(50.0, val))
    }

    public static func protectsCloseKey(scopeChoice: String) -> Bool {
        scopeChoice.contains("Cmd+W")
    }

    /// True if `bundleID`/`appName` should be guarded by Quit/Close protection.
    /// Empty filter list means all regular non-system apps are protected.
    public static func shouldProtectApp(
        bundleID: String?,
        appName: String?,
        filterRaw: String,
        ownBundleID: String
    ) -> Bool {
        if let id = bundleID, id == ownBundleID || QuitAllPolicy.alwaysProtected.contains(id) {
            return false
        }
        let configured = MouseUtilityTransform.parseExcludedApps(filterRaw)
        if configured.isEmpty { return true }
        return MouseUtilityTransform.isAppExcluded(bundleID: bundleID, appName: appName, excluded: configured)
    }

    /// True if `bundleID`/`appName` is selected for Quit-on-Close when its last window closes.
    /// Never quits core system processes or Zeus itself.
    public static func shouldQuitOnClose(
        bundleID: String?,
        appName: String?,
        configuredRaw: String,
        ownBundleID: String,
        remainingStandardWindows: Int
    ) -> Bool {
        guard remainingStandardWindows == 0 else { return false }
        guard let id = bundleID, !id.isEmpty,
              id != ownBundleID,
              !QuitAllPolicy.alwaysProtected.contains(id) else { return false }
        let selected = MouseUtilityTransform.parseExcludedApps(configuredRaw)
        guard !selected.isEmpty else { return false }
        return MouseUtilityTransform.isAppExcluded(bundleID: id, appName: appName, excluded: selected)
    }
}

/// Complete 15-zone window snap layout matching `zeus-utils` Rust `SnapZone` raw values.
public enum WindowSnapZone: Int32, Equatable, Sendable, CaseIterable, Identifiable {
    case leftHalf = 1
    case rightHalf = 2
    case topHalf = 3
    case bottomHalf = 4
    case center = 5
    case topLeft = 6
    case topRight = 7
    case bottomLeft = 8
    case bottomRight = 9
    case leftThird = 10
    case centerThird = 11
    case rightThird = 12
    case leftTwoThirds = 13
    case rightTwoThirds = 14
    case fill = 15

    public var id: Int32 { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: "Left Half"
        case .rightHalf: "Right Half"
        case .topHalf: "Top Half"
        case .bottomHalf: "Bottom Half"
        case .center: "Center"
        case .topLeft: "Top Left"
        case .topRight: "Top Right"
        case .bottomLeft: "Bottom Left"
        case .bottomRight: "Bottom Right"
        case .leftThird: "Left Third"
        case .centerThird: "Center Third"
        case .rightThird: "Right Third"
        case .leftTwoThirds: "Left Two Thirds"
        case .rightTwoThirds: "Right Two Thirds"
        case .fill: "Fill Screen"
        }
    }
}

/// Bounded per-window position/size restore stack (up to 16 frames per window).
public struct WindowFrameHistory: Equatable, Sendable {
    public static let maxEntriesPerWindow = 16
    private var stacks: [String: [TileRect]] = [:]

    public init() {}

    public mutating func record(windowKey: String, frame: TileRect) {
        guard !windowKey.isEmpty, frame.width > 0, frame.height > 0 else { return }
        var stack = stacks[windowKey] ?? []
        if let last = stack.last,
           abs(last.x - frame.x) < 2, abs(last.y - frame.y) < 2,
           abs(last.width - frame.width) < 2, abs(last.height - frame.height) < 2 {
            return
        }
        stack.append(frame)
        if stack.count > Self.maxEntriesPerWindow {
            stack.removeFirst(stack.count - Self.maxEntriesPerWindow)
        }
        stacks[windowKey] = stack
    }

    public mutating func pop(windowKey: String) -> TileRect? {
        guard var stack = stacks[windowKey], let popped = stack.popLast() else { return nil }
        if stack.isEmpty {
            stacks.removeValue(forKey: windowKey)
        } else {
            stacks[windowKey] = stack
        }
        return popped
    }

    public mutating func prune(alivePIDPrefixes: Set<String>) {
        stacks = stacks.filter { key, _ in
            guard let prefix = key.split(separator: ":").first else { return false }
            return alivePIDPrefixes.contains(String(prefix))
        }
    }

    public func depth(for windowKey: String) -> Int {
        stacks[windowKey]?.count ?? 0
    }
}

/// Pure filtering and ranking for the App and Window Switcher HUD.
public enum AppWindowSwitcherPolicy {
    public struct Entry: Equatable, Sendable, Identifiable {
        public var id: String
        public var pid: Int32
        public var bundleID: String
        public var appName: String
        public var windowTitle: String
        public var displayID: UInt32
        public var displayName: String
        public var cgWindowID: UInt32
        public var isMinimized: Bool
        public var isFrontmost: Bool

        public init(
            id: String,
            pid: Int32,
            bundleID: String,
            appName: String,
            windowTitle: String,
            displayID: UInt32,
            displayName: String,
            cgWindowID: UInt32,
            isMinimized: Bool = false,
            isFrontmost: Bool = false
        ) {
            self.id = id
            self.pid = pid
            self.bundleID = bundleID
            self.appName = appName
            self.windowTitle = windowTitle
            self.displayID = displayID
            self.displayName = displayName
            self.cgWindowID = cgWindowID
            self.isMinimized = isMinimized
            self.isFrontmost = isFrontmost
        }
    }

    public static func filter(
        entries: [Entry],
        query: String,
        displayID: UInt32?
    ) -> [Entry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        return entries.filter { entry in
            if let displayID, entry.displayID != displayID { return false }
            guard !tokens.isEmpty else { return true }
            let hay = "\(entry.appName.lowercased()) \(entry.windowTitle.lowercased()) \(entry.displayName.lowercased())"
            return tokens.allSatisfy { hay.contains($0) }
        }
    }
}
