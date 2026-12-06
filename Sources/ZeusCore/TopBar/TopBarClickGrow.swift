import Foundation

/// One click-grow for every top-bar icon.
///
/// A click takes the mark from rest to `peak` and back to rest. The scale stays at or above 1,
/// so the icon grows. Reduce Motion keeps it at rest. Settings, onboarding and other buttons
/// keep the shared 2% press shrink; this curve is only the top-bar icons.
public enum TopBarClickGrow {
    /// Larger than 1. Every icon uses this same peak.
    public static let peak: Double = 1.15
    /// Seconds from the click to the peak.
    public static let rise: Double = 0.09
    /// Seconds from the peak back to rest.
    public static let settle: Double = 0.18

    public static var duration: Double { rise + settle }

    /// Controls drawn beside the tabs: Settings, Close, More, the editor add and remove,
    /// the output mark, and the month arrows.
    public static let chromeSymbols = [
        "gearshape",
        "xmark",
        "ellipsis",
        "plus",
        "hifispeaker.and.homepod.fill",
        "chevron.left",
        "chevron.right",
    ]

    /// Every tab glyph, then the chrome controls. A repeated name is listed once.
    public static var symbols: [String] {
        var seen: [String] = []
        for name in TopBarTab.allCases.map(\.symbol) + chromeSymbols where !seen.contains(name) {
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

    /// The shared curve. At 0 and after `duration` the icon is at rest.
    /// Through `rise` it grows to `peak`. Through `settle` it returns to rest and never undershoots.
    public static func scale(elapsed: Double, reduceMotion: Bool) -> Double {
        guard !reduceMotion, elapsed.isFinite, elapsed >= 0 else { return 1 }
        if elapsed >= duration { return 1 }
        if elapsed <= rise {
            let t = rise > 0 ? elapsed / rise : 1
            let eased = 1 - pow(1 - t, 3)
            return 1 + (peak - 1) * eased
        }
        let span = settle > 0 ? (elapsed - rise) / settle : 1
        let eased = 1 - pow(1 - span, 3)
        return peak + (1 - peak) * eased
    }
}
