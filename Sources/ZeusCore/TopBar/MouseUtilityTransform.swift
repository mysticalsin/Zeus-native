import Foundation

/// Pure mouse wheel, linear acceleration, side-button, and double-click debounce transforms.
///
/// Every switch launches off by default. Trackpad gestures (`isContinuous == true`) are always
/// passed through untouched so macOS native trackpad physics remain pristine.
public enum MouseUtilityTransform {
    public static let reverseWheelSettingID = "mouse.reverseWheel"
    public static let smoothScrollSettingID = "mouse.smoothScroll"
    public static let linearAccelSettingID = "mouse.linearAccel"
    public static let sideButtonsSettingID = "mouse.sideButtons"
    public static let debounceSettingID = "mouse.debounce"

    public struct Config: Equatable, Sendable {
        public var reverseWheel: Bool
        public var smoothScroll: Bool
        public var linearAcceleration: Bool
        public var sideButtons: Bool
        public var debounceMilliseconds: Double

        public init(
            reverseWheel: Bool = false,
            smoothScroll: Bool = false,
            linearAcceleration: Bool = false,
            sideButtons: Bool = false,
            debounceMilliseconds: Double = 0
        ) {
            self.reverseWheel = reverseWheel
            self.smoothScroll = smoothScroll
            self.linearAcceleration = linearAcceleration
            self.sideButtons = sideButtons
            self.debounceMilliseconds = debounceMilliseconds
        }

        public var anyActive: Bool {
            reverseWheel || smoothScroll || linearAcceleration || sideButtons || debounceMilliseconds > 0
        }
    }

    public enum SideButtonAction: Equatable, Sendable {
        case back
        case forward
        case passThrough
    }

    /// Transforms a scroll-wheel delta for an external notched mouse (`isContinuous == false`).
    /// Trackpads (`isContinuous == true`) are returned unchanged.
    public static func scrollDelta(
        rawDeltaY: Double,
        isContinuous: Bool,
        config: Config
    ) -> Double {
        guard !isContinuous, rawDeltaY.isFinite else { return rawDeltaY }
        var delta = rawDeltaY
        if config.reverseWheel { delta = -delta }
        if config.smoothScroll { delta *= 1.35 }
        return delta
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
