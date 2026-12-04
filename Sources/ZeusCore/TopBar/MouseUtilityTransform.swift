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
    public static let debounceSettingID = "mouse.debounce"
    public static let debounceWindowSettingID = "mouse.debounceMs"
    public static let excludedAppsSettingID = "mouse.excludedApps"

    public static let speedChoices: [String] = ["0.5x", "0.75x", "1x", "1.5x", "2x"]
    public static let responseChoices: [String] = ["Soft", "Balanced", "Snappy"]
    public static let linearLinesChoices: [String] = ["2 lines", "3 lines", "4 lines", "5 lines", "6 lines", "8 lines"]
    public static let sidewaysModifierChoices: [String] = ["Off", "Shift", "Option", "Control"]
    public static let debounceWindowChoices: [String] = ["25 ms", "45 ms", "75 ms", "100 ms"]
    public static let buttonActionChoices: [String] = [
        "Back", "Forward", "Mission Control", "App Expose",
        "Previous Space", "Next Space", "Command Bar", "None",
    ]

    public enum ButtonBinding: String, Equatable, Sendable, CaseIterable {
        case back = "Back"
        case forward = "Forward"
        case missionControl = "Mission Control"
        case appExpose = "App Expose"
        case previousSpace = "Previous Space"
        case nextSpace = "Next Space"
        case commandBar = "Command Bar"
        case none = "None"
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
        public var linearAcceleration: Bool
        public var sideButtons: Bool
        public var buttonShortcuts: Bool
        public var button3: ButtonBinding
        public var button4: ButtonBinding
        public var button5: ButtonBinding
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
            linearAcceleration: Bool = false,
            sideButtons: Bool = false,
            buttonShortcuts: Bool = false,
            button3: ButtonBinding = .back,
            button4: ButtonBinding = .forward,
            button5: ButtonBinding = .missionControl,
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
            self.linearAcceleration = linearAcceleration
            self.sideButtons = sideButtons
            self.buttonShortcuts = buttonShortcuts
            self.button3 = button3
            self.button4 = button4
            self.button5 = button5
            self.buttonDragGestures = buttonDragGestures
            self.threeFingerMiddleClick = threeFingerMiddleClick
            self.debounceMilliseconds = debounceMilliseconds
            self.excludedApps = excludedApps
        }

        public var needsEventTap: Bool {
            reverseWheel || reverseHorizontal || smoothScroll || linearScroll
                || sidewaysModifierMask != 0 || sideButtons || buttonShortcuts
                || buttonDragGestures || debounceMilliseconds > 0
        }

        public var anyActive: Bool {
            needsEventTap || linearAcceleration || threeFingerMiddleClick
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
        return config.reverseWheel ? -value : value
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
