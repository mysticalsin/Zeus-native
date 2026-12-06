import Foundation

/// One click-grow for every top-bar icon, including the last.
///
/// A click takes the mark from rest to `peak` and back to rest. The scale stays at or above 1,
/// so the icon grows. The last index uses this same curve. Reduce Motion keeps every icon at rest.
/// Settings, onboarding and other buttons keep `MotionTokens.pressScale` (the 2% shrink).
/// This type does not draw. A passing unit test is not on-screen acceptance.
public enum TopBarClickGrow {
    public static let peak = MotionTokens.iconGrowPeak
    /// Seconds from the click to the peak.
    public static let rise = MotionTokens.iconGrowRise
    /// Seconds from the peak back to rest.
    public static let settle = MotionTokens.iconGrowSettle

    public static var duration: Double { rise + settle }

    /// Settings, Close, and More. They sit after the tabs, so they are the last icons in the row.
    public static let trailingSymbols = [
        "gearshape",
        "xmark",
        "ellipsis",
    ]

    /// Every tab glyph, then the trailing controls. A repeated name is listed once.
    public static var symbols: [String] {
        var seen: [String] = []
        for name in TopBarTab.allCases.map(\.symbol) + trailingSymbols where !seen.contains(name) {
            seen.append(name)
        }
        return seen
    }

    public static func grows(_ symbol: String) -> Bool {
        symbols.contains(symbol)
    }

    /// The scale of `symbol` at `elapsed` seconds after the click.
    /// An icon that is not on the top bar stays at rest, as does Reduce Motion.
    public static func scale(symbol: String, elapsed: Double, reduceMotion: Bool) -> Double {
        guard grows(symbol) else { return 1 }
        return scale(elapsed: elapsed, reduceMotion: reduceMotion)
    }

    /// Pressed scale for the icon at `index` in a row of `count`.
    /// The last index grows on the same curve as the first. An index outside the row stays at rest.
    public static func scale(index: Int, count: Int, elapsed: Double, reduceMotion: Bool) -> Double {
        guard count > 0, index >= 0, index < count else { return 1 }
        return scale(elapsed: elapsed, reduceMotion: reduceMotion)
    }

    /// The shared curve. At 0 and after `duration` the icon is at rest.
    /// Through `rise` it grows to `peak`. Through `settle` it returns to rest and never undershoots.
    public static func scale(elapsed: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, elapsed.isFinite, elapsed >= 0 else { return 1 }
        if elapsed >= duration { return 1 }
        if elapsed <= rise {
            let t = rise > 0 ? elapsed / rise : 1
            return 1 + (peak - 1) * easeOut(t)
        }
        let span = settle > 0 ? (elapsed - rise) / settle : 1
        return peak + (1 - peak) * easeOut(span)
    }

    /// Cubic ease-out. At 0 it is 0, at 1 it is 1, and it leads a straight line.
    private static func easeOut(_ t: Double) -> Double {
        let clamped = min(1, max(0, t))
        return 1 - pow(1 - clamped, 3)
    }
}
