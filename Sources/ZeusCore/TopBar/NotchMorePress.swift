import Foundation

/// The notch More button opens an `NSMenu` tracking loop.
///
/// AXPress returns -25204 (cannot complete) when that loop runs inside the press,
/// so VoiceOver and a QA driver never see the menu as a finished action. Showing
/// the menu on the next turn lets the press return, and the menu still appears.
public enum NotchMorePress {
    public static let cannotComplete: Int32 = -25204

    public static func showsOnNextTurn(blockingError: Int32 = cannotComplete) -> Bool {
        blockingError == cannotComplete
    }
}
