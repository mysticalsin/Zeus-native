import Foundation

/// Pure policies for keyboard chatter debounce, Super key, automatic snippet expansion,
/// and the unified feature shortcut registry (including optional macOS shortcut takeover).
///
/// Every active input feature launches off by default and is protected from settings import.
public enum KeyDebouncePolicy {
    public static let enabledSettingID = "keyboard.debounce"
    public static let windowSettingID = "keyboard.debounceMs"
    public static let windowChoices: [String] = ["25 ms", "40 ms", "60 ms", "80 ms"]
    public static let defaultWindowChoice = "40 ms"

    public static func parseMs(_ choice: String) -> Double {
        let digits = choice.prefix(while: { $0.isNumber || $0 == "." })
        let val = Double(digits) ?? 40.0
        return min(250.0, max(10.0, val))
    }
}

public enum SuperKeyPolicy {
    public static let enabledSettingID = "keyboard.superKey"
    public static let triggerSettingID = "keyboard.superKeyTrigger"
    public static let tapActionSettingID = "keyboard.superKeyTap"
    public static let tapCustomShortcutSettingID = "keyboard.superKeyTapShortcut"
    public static let excludedAppsSettingID = "keyboard.superKeyExcludedApps"

    public enum Trigger: String, Equatable, Sendable, CaseIterable {
        case capsLock = "Caps Lock"
        case rightOption = "Right Option"
        case rightCommand = "Right Command"
        case rightControl = "Right Control"
        case rightShift = "Right Shift"

        public var keyCode: UInt16 {
            switch self {
            case .capsLock: 57
            case .rightOption: 61
            case .rightCommand: 54
            case .rightControl: 62
            case .rightShift: 60
            }
        }
    }

    public enum TapAction: String, Equatable, Sendable, CaseIterable {
        case escape = "Escape"
        case commandBar = "Command Bar"
        case quickPanel = "Quick Panel"
        case customShortcut = "Custom Shortcut"
        case none = "None"
    }

    public static let triggerChoices: [String] = Trigger.allCases.map(\.rawValue)
    public static let tapActionChoices: [String] = TapAction.allCases.map(\.rawValue)
}

public enum SnippetAutoExpandPolicy {
    public static let enabledSettingID = "snippets.autoExpand"

    /// Blocks live typed expansion inside password / secure text fields.
    public static func isSecureField(role: String?, subrole: String?) -> Bool {
        if subrole == "AXSecureTextField" { return true }
        if let role, role.localizedCaseInsensitiveContains("Secure") { return true }
        return false
    }
}

/// Unified feature shortcut registry for Settings > Shortcuts and global Carbon / event-tap bindings.
public enum UtilityShortcutRegistry {
    public static let takeoverMacOSSettingID = "shortcuts.takeoverMacOS"

    public enum ActionID: String, Equatable, Sendable, CaseIterable, Identifiable {
        case commandBar
        case quickPanel
        case appSwitcher
        case outputSwitch
        case micMute
        case pastePlain
        case clipboardHistory
        case floatingShelf
        case finderNewFile
        case cleaningMode
        case fillWindow
        case snapLeftHalf
        case snapRightHalf
        case snapTopHalf
        case snapBottomHalf
        case snapCenter
        case snapTopLeft
        case snapTopRight
        case snapBottomLeft
        case snapBottomRight
        case snapLeftThird
        case snapCenterThird
        case snapRightThird
        case moveNextDisplay
        case movePrevDisplay
        case restoreWindow
        case scratchpad
        case radialMenu
        case snippetPicker
        case captureSelector
        case screenOCR
        case qrScan
        case colorPicker
        case cameraPreview

        public var id: String { rawValue }
        public var settingID: String { "shortcut.util.\(rawValue)" }

        public var title: String {
            switch self {
            case .commandBar: "Command Bar"
            case .quickPanel: "Quick panel"
            case .appSwitcher: "App and window switcher"
            case .outputSwitch: "Cycle audio output"
            case .micMute: "Toggle Mic Mute"
            case .pastePlain: "Paste as plain text"
            case .clipboardHistory: "Open Clipboard history"
            case .floatingShelf: "Toggle Drop Shelf"
            case .finderNewFile: "New file in Finder"
            case .cleaningMode: "Start Cleaning Lock"
            case .fillWindow: "Fill window without new Space"
            case .snapLeftHalf: "Snap window left half"
            case .snapRightHalf: "Snap window right half"
            case .snapTopHalf: "Snap window top half"
            case .snapBottomHalf: "Snap window bottom half"
            case .snapCenter: "Center window"
            case .snapTopLeft: "Snap window top-left quarter"
            case .snapTopRight: "Snap window top-right quarter"
            case .snapBottomLeft: "Snap window bottom-left quarter"
            case .snapBottomRight: "Snap window bottom-right quarter"
            case .snapLeftThird: "Snap window left third"
            case .snapCenterThird: "Snap window center third"
            case .snapRightThird: "Snap window right third"
            case .moveNextDisplay: "Move window to next display"
            case .movePrevDisplay: "Move window to previous display"
            case .restoreWindow: "Restore previous window frame"
            case .scratchpad: "Toggle Scratchpad"
            case .radialMenu: "Open Radial menu"
            case .snippetPicker: "Search and insert snippet"
            case .captureSelector: "Screen capture selector"
            case .screenOCR: "Copy text from screen (OCR)"
            case .qrScan: "Scan QR code from screen"
            case .colorPicker: "Pick color from screen"
            case .cameraPreview: "Toggle Camera preview"
            }
        }

        public var symbol: String {
            switch self {
            case .commandBar: "magnifyingglass"
            case .quickPanel: "square.grid.2x2"
            case .appSwitcher: "rectangle.stack"
            case .outputSwitch: "speaker.wave.2"
            case .micMute: "mic.slash"
            case .pastePlain: "doc.plaintext"
            case .clipboardHistory: "doc.on.clipboard"
            case .floatingShelf: "tray.full"
            case .finderNewFile: "doc.badge.plus"
            case .cleaningMode: "bubbles.and.sparkles"
            case .fillWindow: "arrow.up.left.and.arrow.down.right"
            case .snapLeftHalf: "rectangle.lefthalf.filled"
            case .snapRightHalf: "rectangle.righthalf.filled"
            case .snapTopHalf: "rectangle.tophalf.filled"
            case .snapBottomHalf: "rectangle.bottomhalf.filled"
            case .snapCenter: "rectangle.center.inset.filled"
            case .snapTopLeft: "rectangle.inset.topleft.filled"
            case .snapTopRight: "rectangle.inset.topright.filled"
            case .snapBottomLeft: "rectangle.inset.bottomleft.filled"
            case .snapBottomRight: "rectangle.inset.bottomright.filled"
            case .snapLeftThird: "rectangle.split.3x1"
            case .snapCenterThird: "rectangle.split.3x1"
            case .snapRightThird: "rectangle.split.3x1"
            case .moveNextDisplay: "display.2"
            case .movePrevDisplay: "display.2"
            case .restoreWindow: "arrow.uturn.backward"
            case .scratchpad: "square.and.pencil"
            case .radialMenu: "circle.grid.hex"
            case .snippetPicker: "text.badge.plus"
            case .captureSelector: "viewfinder"
            case .screenOCR: "text.viewfinder"
            case .qrScan: "qrcode.viewfinder"
            case .colorPicker: "eyedropper"
            case .cameraPreview: "camera"
            }
        }

        public var choices: [String] {
            switch self {
            case .commandBar: ["Off", "Option-Space", "Control-Space", "Control-Option-K", "Command-Space (takeover)"]
            case .quickPanel: ["Off", "Control-Command-V", "Option-Command-V"]
            case .appSwitcher: ["Off", "Option-Tab", "Control-Tab", "Command-Tab (takeover)"]
            case .outputSwitch: ["Off", "Control-Option-O", "Option-Command-O"]
            case .micMute: ["Off", "Control-Option-M", "Option-Command-M", "Shift-Command-M"]
            case .pastePlain: ["Off", "Option-Shift-Command-V", "Control-Shift-V"]
            case .clipboardHistory: ["Off", "Shift-Command-V", "Control-Option-V"]
            case .floatingShelf: ["Off", "Control-Option-D", "Option-Command-D"]
            case .finderNewFile: ["Off", "Control-Option-Command-N", "Option-Shift-N"]
            case .cleaningMode: ["Off", "Control-Option-L", "Control-Option-Command-L"]
            case .fillWindow: ["Off", "Control-Option-Return", "Control-Option-F"]
            case .snapLeftHalf: ["Off", "Control-Option-Left", "Control-Option-H"]
            case .snapRightHalf: ["Off", "Control-Option-Right", "Control-Option-L"]
            case .snapTopHalf: ["Off", "Control-Option-Up", "Control-Option-K"]
            case .snapBottomHalf: ["Off", "Control-Option-Down", "Control-Option-J"]
            case .snapCenter: ["Off", "Control-Option-C", "Control-Option-E"]
            case .snapTopLeft: ["Off", "Control-Option-U", "Control-Option-1"]
            case .snapTopRight: ["Off", "Control-Option-I", "Control-Option-2"]
            case .snapBottomLeft: ["Off", "Control-Option-J", "Control-Option-3"]
            case .snapBottomRight: ["Off", "Control-Option-K", "Control-Option-4"]
            case .snapLeftThird: ["Off", "Control-Option-D", "Control-Option-5"]
            case .snapCenterThird: ["Off", "Control-Option-E", "Control-Option-6"]
            case .snapRightThird: ["Off", "Control-Option-G", "Control-Option-7"]
            case .moveNextDisplay: ["Off", "Control-Option-Command-Right", "Control-Option-Right"]
            case .movePrevDisplay: ["Off", "Control-Option-Command-Left", "Control-Option-Left"]
            case .restoreWindow: ["Off", "Control-Option-Delete", "Control-Option-R"]
            case .scratchpad: ["Off", "Control-Option-N", "Option-Command-N"]
            case .radialMenu: ["Off", "Control-Option-G", "Option-Command-R"]
            case .snippetPicker: ["Off", "Control-Option-S", "Option-Command-S"]
            case .captureSelector: ["Off", "Control-Shift-4", "Shift-Command-4 (takeover)"]
            case .screenOCR: ["Off", "Control-Option-T", "Shift-Command-2"]
            case .qrScan: ["Off", "Control-Option-Q", "Shift-Command-Q"]
            case .colorPicker: ["Off", "Control-Option-C", "Shift-Command-C"]
            case .cameraPreview: ["Off", "Control-Option-P", "Option-Command-P"]
            }
        }
    }

    /// Parsed macOS virtual keyCode + modifier mask (`MOD_SHIFT=1, MOD_CONTROL=2, MOD_OPTION=4, MOD_COMMAND=8`).
    public struct Binding: Equatable, Sendable {
        public var keyCode: UInt32
        public var modMask: UInt32
        public var requiresTakeover: Bool

        public init(keyCode: UInt32, modMask: UInt32, requiresTakeover: Bool = false) {
            self.keyCode = keyCode
            self.modMask = modMask
            self.requiresTakeover = requiresTakeover
        }
    }

    public static let modShift: UInt32 = 1 << 0
    public static let modControl: UInt32 = 1 << 1
    public static let modOption: UInt32 = 1 << 2
    public static let modCommand: UInt32 = 1 << 3

    /// Parses a catalog choice into a virtual keyCode + modifier mask, or `nil` when Off.
    public static func parseBinding(_ choice: String) -> Binding? {
        let trimmed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "Off" else { return nil }
        let takeover = trimmed.contains("(takeover)")
        let clean = trimmed.replacingOccurrences(of: " (takeover)", with: "")
        let parts = clean.split(separator: "-").map(String.init)
        guard let keyName = parts.last else { return nil }
        var mods: UInt32 = 0
        for mod in parts.dropLast() {
            switch mod {
            case "Shift": mods |= modShift
            case "Control": mods |= modControl
            case "Option": mods |= modOption
            case "Command": mods |= modCommand
            default: break
            }
        }
        guard mods != 0, let code = keyCode(for: keyName) else { return nil }
        return Binding(keyCode: code, modMask: mods, requiresTakeover: takeover)
    }

    private static func keyCode(for name: String) -> UInt32? {
        switch name {
        case "Space": 49
        case "Tab": 48
        case "Return": 36
        case "Delete": 51
        case "Left": 123
        case "Right": 124
        case "Down": 125
        case "Up": 126
        case "1": 18
        case "2": 19
        case "3": 20
        case "4": 21
        case "5": 23
        case "6": 22
        case "7": 26
        case "8": 28
        case "9": 25
        case "0": 29
        case "A": 0
        case "B": 11
        case "C": 8
        case "D": 2
        case "E": 14
        case "F": 3
        case "G": 5
        case "H": 4
        case "I": 34
        case "J": 38
        case "K": 40
        case "L": 37
        case "M": 46
        case "N": 45
        case "O": 31
        case "P": 35
        case "Q": 12
        case "R": 15
        case "S": 1
        case "T": 17
        case "U": 32
        case "V": 9
        case "W": 13
        case "X": 7
        case "Y": 16
        case "Z": 6
        default: nil
        }
    }
}
