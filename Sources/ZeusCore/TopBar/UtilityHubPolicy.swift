import Foundation

/// Pure Utilities Hub grouping and curated preset planner.
///
/// Toggling a group or applying a preset enables/disables only opt-in toggle keys and never
/// erases saved preferences (such as custom shortcuts, excluded apps, or priority orders).
public enum UtilityHubPolicy {
    public enum Group: String, CaseIterable, Equatable, Sendable, Identifiable {
        case windowsDock = "Windows & Dock"
        case mouseKeyboard = "Mouse & Keyboard"
        case clipboardFinder = "Clipboard & Finder"
        case soundDisplay = "Sound & Display"
        case toolsCapture = "Tools & Wallpaper"
        case notchTelemetry = "Notch & Hardware"

        public var id: String { rawValue }

        public var symbol: String {
            switch self {
            case .windowsDock: "macwindow.on.rectangle"
            case .mouseKeyboard: "computermouse"
            case .clipboardFinder: "doc.on.clipboard"
            case .soundDisplay: "speaker.wave.2"
            case .toolsCapture: "wand.and.stars"
            case .notchTelemetry: "gauge.with.dots.needle.67percent"
            }
        }

        public var toggleSettingIDs: [String] {
            switch self {
            case .windowsDock:
                return [
                    WindowUtilitiesPolicy.appSwitcherSettingID,
                    DockUtilityPolicy.previewSettingID,
                    DockUtilityPolicy.clickActionsSettingID,
                    WindowUtilitiesPolicy.greenButtonMaximizeSettingID,
                    WindowUtilitiesPolicy.edgeSnapSettingID,
                    WindowUtilitiesPolicy.modifierDragSettingID,
                    WindowUtilitiesPolicy.fixedSpaceOrderSettingID,
                    WindowUtilitiesPolicy.focusFollowsMouseSettingID,
                    WindowUtilitiesPolicy.quitOnCloseSettingID,
                    WindowUtilitiesPolicy.quitProtectionSettingID,
                ]
            case .mouseKeyboard:
                return [
                    MouseUtilityTransform.reverseWheelSettingID,
                    MouseUtilityTransform.reverseHorizontalSettingID,
                    MouseUtilityTransform.smoothScrollSettingID,
                    MouseUtilityTransform.linearScrollSettingID,
                    MouseUtilityTransform.scrollZoomSettingID,
                    MouseUtilityTransform.linearAccelSettingID,
                    MouseUtilityTransform.sideButtonsSettingID,
                    MouseUtilityTransform.buttonShortcutsSettingID,
                    MouseUtilityTransform.buttonDragGesturesSettingID,
                    MouseUtilityTransform.threeFingerMiddleClickSettingID,
                    MouseUtilityTransform.debounceSettingID,
                    KeyDebouncePolicy.enabledSettingID,
                    SuperKeyPolicy.enabledSettingID,
                    SnippetAutoExpandPolicy.enabledSettingID,
                ]
            case .clipboardFinder:
                return [
                    ClipboardAutoClearPolicy.enabledSettingID,
                    ClipboardAutoClearPolicy.cleanLinksSettingID,
                    ClipboardAutoClearPolicy.autoCleanURLsSettingID,
                    ClipboardAutoClearPolicy.clearOnSleepSettingID,
                    ClipboardAutoClearPolicy.clearOnLockSettingID,
                    ClipboardAutoClearPolicy.persistHistorySettingID,
                    FinderCutPastePolicy.settingID,
                    FinderCutPastePolicy.f2RenameSettingID,
                    FinderCutPastePolicy.pasteImageAsPNGSettingID,
                    FinderNewFilePolicy.settingID,
                    DMGInstallPolicy.settingID,
                    DMGInstallPolicy.autoWatchSettingID,
                ]
            case .soundDisplay:
                return [
                    "audio.headphoneQuiet",
                    AudioPriorityPolicy.enabledSettingID,
                    MusicLaunchBlockerPolicy.settingID,
                    SleepBluetoothPolicy.settingID,
                    DisplayDeskHardwarePolicy.cursorKeysSettingID,
                    DisplayDeskHardwarePolicy.xdrHeadroomSettingID,
                    KeepAwakeTriggersPolicy.onSelectedAppsSettingID,
                    KeepAwakeTriggersPolicy.onACPowerSettingID,
                    KeepAwakeTriggersPolicy.onExternalDisplaySettingID,
                ]
            case .toolsCapture:
                return [
                    QuickPanelPolicy.enabledSettingID,
                    FloatingShelfPolicy.nearCursorTraySettingID,
                    WallpaperPolicy.enabledSettingID,
                ]
            case .notchTelemetry:
                return [
                    NotchDownloadsPolicy.settingID,
                    NotchDownloadsPolicy.embeddedCameraSettingID,
                    NotchGesturesPolicy.enabledSettingID,
                    NotchWatchPolicy.enabledSettingID,
                    SystemTelemetryAlerts.alertsSettingID,
                ]
            }
        }
    }

    public enum Preset: String, CaseIterable, Equatable, Sendable, Identifiable {
        case minimal = "Minimal"
        case windowInputPro = "Window & Input Pro"
        case systemMedia = "System & Media"
        case allUtilities = "All Safe Utilities"

        public var id: String { rawValue }

        public var subtitle: String {
            switch self {
            case .minimal:
                "Turns off optional background utility toggles while keeping your saved preferences."
            case .windowInputPro:
                "App Switcher, Dock previews, edge snap, green-button fill, smooth mouse, Finder tools, and Quick Panel."
            case .systemMedia:
                "Headphone quiet, Apple Music blocker, pointer brightness keys, Notch downloads, and machine alerts."
            case .allUtilities:
                "Turns on the everyday non-privileged utility suite (excludes Fan SMC helper and cloud uploads)."
            }
        }

        public var enabledIDs: Set<String> {
            switch self {
            case .minimal:
                return []
            case .windowInputPro:
                return [
                    WindowUtilitiesPolicy.appSwitcherSettingID,
                    DockUtilityPolicy.previewSettingID,
                    WindowUtilitiesPolicy.greenButtonMaximizeSettingID,
                    WindowUtilitiesPolicy.edgeSnapSettingID,
                    WindowUtilitiesPolicy.quitProtectionSettingID,
                    MouseUtilityTransform.smoothScrollSettingID,
                    FinderCutPastePolicy.settingID,
                    FinderCutPastePolicy.f2RenameSettingID,
                    FinderNewFilePolicy.settingID,
                    ClipboardAutoClearPolicy.autoCleanURLsSettingID,
                    QuickPanelPolicy.enabledSettingID,
                    FloatingShelfPolicy.nearCursorTraySettingID,
                ]
            case .systemMedia:
                return [
                    "audio.headphoneQuiet",
                    AudioPriorityPolicy.enabledSettingID,
                    MusicLaunchBlockerPolicy.settingID,
                    DisplayDeskHardwarePolicy.cursorKeysSettingID,
                    NotchDownloadsPolicy.settingID,
                    NotchGesturesPolicy.enabledSettingID,
                    SystemTelemetryAlerts.alertsSettingID,
                ]
            case .allUtilities:
                var set = Set<String>()
                for group in Group.allCases {
                    set.formUnion(group.toggleSettingIDs)
                }
                // Keep aggressive or special-hardware toggles explicit so presets stay safe.
                set.remove(DisplayDeskHardwarePolicy.xdrHeadroomSettingID)
                set.remove(MouseUtilityTransform.linearAccelSettingID)
                set.remove(MouseUtilityTransform.reverseWheelSettingID)
                set.remove(MouseUtilityTransform.reverseHorizontalSettingID)
                set.remove(NotchWatchPolicy.enabledSettingID)
                set.remove(WallpaperPolicy.enabledSettingID)
                return set
            }
        }
    }

    public struct Plan: Equatable, Sendable {
        public var toEnable: [String]
        public var toDisable: [String]

        public init(toEnable: [String], toDisable: [String]) {
            self.toEnable = toEnable
            self.toDisable = toDisable
        }
    }

    public static var allManagedToggleIDs: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for group in Group.allCases {
            for id in group.toggleSettingIDs where seen.insert(id).inserted {
                ordered.append(id)
            }
        }
        return ordered
    }

    /// Counts how many toggles in a group are currently on.
    public static func activeCount(in group: Group, isEnabled: (String) -> Bool) -> Int {
        group.toggleSettingIDs.filter(isEnabled).count
    }

    /// Computes exact toggles to turn on and off when applying a preset.
    public static func plan(applying preset: Preset, isEnabled: (String) -> Bool) -> Plan {
        let target = preset.enabledIDs
        var toEnable: [String] = []
        var toDisable: [String] = []
        for id in allManagedToggleIDs {
            let currentlyOn = isEnabled(id)
            let shouldBeOn = target.contains(id)
            if shouldBeOn && !currentlyOn {
                toEnable.append(id)
            } else if !shouldBeOn && currentlyOn {
                toDisable.append(id)
            }
        }
        return Plan(toEnable: toEnable, toDisable: toDisable)
    }
}
