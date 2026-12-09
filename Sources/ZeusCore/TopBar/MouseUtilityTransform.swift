import Foundation

/// Pure mouse wheel, linear acceleration, side-button, and double-click debounce transforms.
///
/// Every switch launches off by default. Trackpad gestures (`isContinuous == true`) are always
/// passed through untouched so macOS native trackpad physics remain pristine.
public enum MouseUtilityTransform {
    public static let reverseWheelSettingID = "mouse.reverseWheel"
    public static let reverseHorizontalSettingID = "mouse.reverseHorizontal"
    public static let smoothScrollSettingID = "mouse.smoothScroll"
    public static let smoothSpeedSettingID = "mouse.smoothSpeed"
    public static let smoothResponseSettingID = "mouse.smoothResponse"
    public static let linearScrollSettingID = "mouse.linearScroll"
    public static let linearScrollLinesSettingID = "mouse.linearScrollLines"
    public static let sidewaysModifierSettingID = "mouse.sidewaysModifier"
    public static let linearAccelSettingID = "mouse.linearAccel"
    public static let sideButtonsSettingID = "mouse.sideButtons"
    public static let buttonShortcutsSettingID = "mouse.buttonShortcuts"
    public static let button3ActionSettingID = "mouse.button3Action"
    public static let button4ActionSettingID = "mouse.button4Action"
    public static let button5ActionSettingID = "mouse.button5Action"
    public static let buttonDragGesturesSettingID = "mouse.buttonDragGestures"
    public static let threeFingerMiddleClickSettingID = "mouse.threeFingerMiddleClick"
    public static let scrollSpeedSettingID = "mouse.scrollSpeed"
    public static let scrollZoomSettingID = "mouse.scrollZoom"
    public static let scrollZoomModifierSettingID = "mouse.scrollZoomModifier"
    public static let button3ShortcutSettingID = "mouse.button3Shortcut"
    public static let button4ShortcutSettingID = "mouse.button4Shortcut"
    public static let button5ShortcutSettingID = "mouse.button5Shortcut"
    public static let sideWheelLeftActionSettingID = "mouse.sideWheelLeftAction"
    public static let sideWheelRightActionSettingID = "mouse.sideWheelRightAction"
    public static let debounceSettingID = "mouse.debounce"
    public static let debounceWindowSettingID = "mouse.debounceMs"
    public static let excludedAppsSettingID = "mouse.excludedApps"

    public static let speedChoices: [String] = ["0.5x", "0.75x", "1x", "1.5x", "2x", "2.5x", "3x"]
    public static let responseChoices: [String] = ["Soft", "Balanced", "Snappy"]
    public static let linearLinesChoices: [String] = ["2 lines", "3 lines", "4 lines", "5 lines", "6 lines", "8 lines"]
    public static let sidewaysModifierChoices: [String] = ["Off", "Shift", "Option", "Control"]
    public static let scrollZoomModifierChoices: [String] = ["Option", "Control", "Command"]
    public static let debounceWindowChoices: [String] = ["25 ms", "45 ms", "75 ms", "100 ms"]
    public static let buttonActionChoices: [String] = [
        "Back", "Forward", "Mission Control", "App Expose",
        "Previous Space", "Next Space", "Command Bar", "Custom Shortcut", "None",
    ]
    public static let sideWheelActionChoices: [String] = [
        "None", "Back", "Forward", "Previous Space", "Next Space", "Mission Control", "App Expose", "Command Bar",
    ]

    public enum ButtonBinding: String, Equatable, Sendable, CaseIterable {
        case back = "Back"
        case forward = "Forward"
        case missionControl = "Mission Control"
        case appExpose = "App Expose"
        case previousSpace = "Previous Space"
        case nextSpace = "Next Space"
        case commandBar = "Command Bar"
        case customShortcut = "Custom Shortcut"
        case none = "None"
    }

    /// Parsed custom keyboard shortcut for a mouse button or Super key tap (e.g. "Cmd+Shift+T", "Ctrl+Tab").
    public struct CustomShortcut: Equatable, Sendable {
        public var keyCode: UInt16
        public var modMask: UInt32

        public init(keyCode: UInt16, modMask: UInt32) {
            self.keyCode = keyCode
            self.modMask = modMask
        }

        public static func parse(_ raw: String) -> CustomShortcut? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let keyToken: String
            let modifierSlice: Substring
            if trimmed == "-" {
                keyToken = "-"
                modifierSlice = ""
            } else if trimmed.hasSuffix("+-") || trimmed.hasSuffix("--") {
                keyToken = "-"
                modifierSlice = trimmed.dropLast(2)
            } else if let sepIndex = trimmed.lastIndex(where: { $0 == "+" || $0 == "-" }) {
                keyToken = trimmed[trimmed.index(after: sepIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
                modifierSlice = trimmed[..<sepIndex]
            } else {
                keyToken = trimmed
                modifierSlice = ""
            }
            guard !keyToken.isEmpty else { return nil }
            let modTokens = modifierSlice
                .replacingOccurrences(of: "+", with: "-")
                .split(separator: "-")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var mods: UInt32 = 0
            for mod in modTokens {
                switch mod.lowercased() {
                case "shift", "⇧": mods |= 1 << 0
                case "ctrl", "control", "⌃": mods |= 1 << 1
                case "opt", "option", "alt", "⌥": mods |= 1 << 2
                case "cmd", "command", "⌘": mods |= 1 << 3
                default: return nil
                }
            }
            guard let code = keyCodeMap[keyToken.lowercased()] else { return nil }
            return CustomShortcut(keyCode: code, modMask: mods)
        }

        private static let keyCodeMap: [String: UInt16] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "enter": 36,
            "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "tab": 48, "space": 49, "delete": 51,
            "backspace": 51, "escape": 53, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126,
            "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
            "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        ]
    }

    public struct Config: Equatable, Sendable {
        public var reverseWheel: Bool
        public var reverseHorizontal: Bool
        public var smoothScroll: Bool
        public var smoothSpeed: Double
        public var smoothResponse: Double
        public var linearScroll: Bool
        public var linearLines: Double
        public var sidewaysModifierMask: UInt32
        public var scrollZoom: Bool
        public var zoomModifierMask: UInt32
        public var linearAcceleration: Bool
        public var sideButtons: Bool
        public var buttonShortcuts: Bool
        public var button3: ButtonBinding
        public var button4: ButtonBinding
        public var button5: ButtonBinding
        public var customShortcuts: [Int: CustomShortcut]
        public var sideWheelLeft: ButtonBinding
        public var sideWheelRight: ButtonBinding
        public var buttonDragGestures: Bool
        public var threeFingerMiddleClick: Bool
        public var debounceMilliseconds: Double
        public var excludedApps: Set<String>

        public init(
            reverseWheel: Bool = false,
            reverseHorizontal: Bool = false,
            smoothScroll: Bool = false,
            smoothSpeed: Double = 1.0,
            smoothResponse: Double = 22.0,
            linearScroll: Bool = false,
            linearLines: Double = 3.0,
            sidewaysModifierMask: UInt32 = 0,
            scrollZoom: Bool = false,
            zoomModifierMask: UInt32 = 0,
            linearAcceleration: Bool = false,
            sideButtons: Bool = false,
            buttonShortcuts: Bool = false,
            button3: ButtonBinding = .back,
            button4: ButtonBinding = .forward,
            button5: ButtonBinding = .missionControl,
            customShortcuts: [Int: CustomShortcut] = [:],
            sideWheelLeft: ButtonBinding = .none,
            sideWheelRight: ButtonBinding = .none,
            buttonDragGestures: Bool = false,
            threeFingerMiddleClick: Bool = false,
            debounceMilliseconds: Double = 0,
            excludedApps: Set<String> = []
        ) {
            self.reverseWheel = reverseWheel
            self.reverseHorizontal = reverseHorizontal
            self.smoothScroll = smoothScroll
            self.smoothSpeed = smoothSpeed
            self.smoothResponse = smoothResponse
            self.linearScroll = linearScroll
            self.linearLines = linearLines
            self.sidewaysModifierMask = sidewaysModifierMask
            self.scrollZoom = scrollZoom
            self.zoomModifierMask = zoomModifierMask
            self.linearAcceleration = linearAcceleration
            self.sideButtons = sideButtons
            self.buttonShortcuts = buttonShortcuts
            self.button3 = button3
            self.button4 = button4
            self.button5 = button5
            self.customShortcuts = customShortcuts
            self.sideWheelLeft = sideWheelLeft
            self.sideWheelRight = sideWheelRight
            self.buttonDragGestures = buttonDragGestures
            self.threeFingerMiddleClick = threeFingerMiddleClick
            self.debounceMilliseconds = debounceMilliseconds
            self.excludedApps = excludedApps
        }

        public var needsEventTap: Bool {
            reverseWheel || reverseHorizontal || smoothScroll || linearScroll
                || abs(smoothSpeed - 1.0) > 1e-6 || sidewaysModifierMask != 0
                || scrollZoom || sideButtons || buttonShortcuts
                || buttonDragGestures || debounceMilliseconds > 0
                || threeFingerMiddleClick
        }

        public var anyActive: Bool {
            needsEventTap || linearAcceleration
        }

        public func binding(forButton button: Int) -> ButtonBinding {
            if buttonShortcuts {
                switch button {
                case 3: return button3
                case 4: return button4
                case 5: return button5
                default: return .none
                }
            }
            if sideButtons {
                switch button {
                case 3: return .back
                case 4: return .forward
                default: return .none
                }
            }
            return .none
        }
    }

    public enum SideButtonAction: Equatable, Sendable {
        case back
        case forward
        case passThrough
    }

    public static func parseSpeed(_ choice: String) -> Double {
        switch choice {
        case "0.5x": 0.5
        case "0.75x": 0.75
        case "1.5x": 1.5
        case "2x": 2.0
        case "2.5x": 2.5
        case "3x": 3.0
        default: 1.0
        }
    }

    public static func parseResponse(_ choice: String) -> Double {
        switch choice {
        case "Soft": 14.0
        case "Snappy": 34.0
        default: 22.0
        }
    }

    public static func parseLinearLines(_ choice: String) -> Double {
        let digits = choice.prefix(while: { $0.isNumber || $0 == "." })
        let val = Double(digits) ?? 3.0
        return min(12.0, max(1.0, val))
    }

    public static func parseDebounceMs(_ choice: String) -> Double {
        let digits = choice.prefix(while: { $0.isNumber || $0 == "." })
        let val = Double(digits) ?? 45.0
        return min(250.0, max(10.0, val))
    }

    /// Bitmask matching `zeus-utils` Rust `MOD_*` constants (Shift=1, Control=2, Option=4, Command=8).
    public static func parseSidewaysModifierMask(_ choice: String) -> UInt32 {
        switch choice {
        case "Shift": 1 << 0
        case "Control": 1 << 1
        case "Option": 1 << 2
        default: 0
        }
    }

    public static func parseZoomModifierMask(_ choice: String) -> UInt32 {
        switch choice {
        case "Control": 1 << 1
        case "Option": 1 << 2
        case "Command": 1 << 3
        default: 1 << 2
        }
    }

    public static func parseExcludedApps(_ raw: String) -> Set<String> {
        Set(raw.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty })
    }

    public static func isAppExcluded(bundleID: String?, appName: String?, excluded: Set<String>) -> Bool {
        guard !excluded.isEmpty else { return false }
        if let id = bundleID?.lowercased(), !id.isEmpty, excluded.contains(id) { return true }
        if let name = appName?.lowercased(), !name.isEmpty, excluded.contains(name) { return true }
        return false
    }

    /// Transforms a scroll-wheel delta for an external notched mouse (`isContinuous == false`).
    /// Trackpads (`isContinuous == true`) are returned unchanged.
    public static func scrollDelta(
        rawDeltaY: Double,
        isContinuous: Bool,
        config: Config
    ) -> Double {
        guard !isContinuous, rawDeltaY.isFinite else { return rawDeltaY }
        var value = rawDeltaY
        if config.linearScroll, abs(value) > 0 {
            value = (value > 0 ? 1.0 : -1.0) * config.linearLines
        }
        if config.reverseWheel {
            value = -value
        }
        if !config.smoothScroll, abs(config.smoothSpeed - 1.0) > 1e-6 {
            value *= min(4.0, max(0.25, config.smoothSpeed))
        }
        return value
    }

    /// Real temporal smooth-scroll interpolator that converts discrete notched wheel steps into
    /// continuous eased pixel deltas over ~120 ms, resetting immediately on direction reversal.
    public struct SmoothScrollAnimator: Equatable, Sendable {
        public var remainingPixels: Double = 0
        /// Pixels per notched wheel tick when converting discrete steps into smooth motion.
        public static let pixelsPerNotch: Double = 36.0
        /// Exponential decay rate (~120 ms settle time).
        public static let decayRate: Double = 22.0
        /// Threshold below which remaining momentum snaps to zero.
        public static let stopEpsilon: Double = 0.25

        public init() {}

        public var isActive: Bool {
            abs(remainingPixels) >= Self.stopEpsilon
        }

        /// Adds a notched wheel impulse (already direction-adjusted). Reversing direction cancels residual momentum.
        public mutating func addImpulse(pixels: Double, reduceMotion: Bool = false) -> Double? {
            guard pixels.isFinite, abs(pixels) > 0 else { return nil }
            if reduceMotion {
                remainingPixels = 0
                return pixels
            }
            if (remainingPixels > 0 && pixels < 0) || (remainingPixels < 0 && pixels > 0) {
                remainingPixels = 0
            }
            remainingPixels = max(-1800, min(1800, remainingPixels + pixels))
            return nil
        }

        /// Advances the animator by `dt` seconds and returns the eased pixel delta to emit on this frame.
        public mutating func step(dt: Double) -> Double {
            guard dt.isFinite, dt > 0, isActive else {
                remainingPixels = 0
                return 0
            }
            let clampedDT = min(dt, 0.05)
            let fraction = 1.0 - exp(-Self.decayRate * clampedDT)
            let delta = remainingPixels * fraction
            remainingPixels -= delta
            if abs(remainingPixels) < Self.stopEpsilon {
                let tail = remainingPixels
                remainingPixels = 0
                return delta + tail
            }
            return delta
        }

        public mutating func reset() {
            remainingPixels = 0
        }
    }

    /// Maps external mouse side buttons (button 3 = Back, button 4 = Forward) when enabled.
    public static func sideButtonAction(buttonNumber: Int, enabled: Bool) -> SideButtonAction {
        guard enabled else { return .passThrough }
        switch buttonNumber {
        case 3: return .back
        case 4: return .forward
        default: return .passThrough
        }
    }

    /// True when a mouse-down arrived inside the bounce window after the previous click and should be dropped.
    public static func shouldDebounceClick(
        previousTimestamp: TimeInterval?,
        nowTimestamp: TimeInterval,
        debounceMilliseconds: Double
    ) -> Bool {
        guard debounceMilliseconds > 0, debounceMilliseconds.isFinite, let previousTimestamp else { return false }
        let elapsedMs = (nowTimestamp - previousTimestamp) * 1000
        return elapsedMs >= 0 && elapsedMs < debounceMilliseconds
    }
}
