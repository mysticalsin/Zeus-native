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
        return config.reverseWheel ? -rawDeltaY : rawDeltaY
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
