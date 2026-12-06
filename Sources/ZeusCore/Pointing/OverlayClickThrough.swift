import Foundation

/// Whether an overlay window takes the pointer.
///
/// The caller supplies the role. This type does not read a window, a pointer, or a clock.
/// A passive overlay never takes a click. Ink takes the pointer only while a stroke is being captured.
/// A notch takes it only where its own shape says the point is inside. None of these windows become key or main.
/// Putting back a remembered mouse flag uses this decision, so a stale "accept clicks" cannot open a hole.
public enum OverlayClickThrough {
    public enum Kind: Equatable, Sendable {
        /// Never takes the pointer.
        case passive
        /// Takes the pointer only while a stroke is being captured.
        case ink(capturing: Bool)
        /// Takes the pointer only where the notch shape says so.
        case notch(takesMouse: Bool)
    }

    public struct Decision: Equatable, Sendable {
        public var ignoresMouseEvents: Bool
        public var canBecomeKey: Bool
        public var canBecomeMain: Bool

        public init(ignoresMouseEvents: Bool, canBecomeKey: Bool, canBecomeMain: Bool) {
            self.ignoresMouseEvents = ignoresMouseEvents
            self.canBecomeKey = canBecomeKey
            self.canBecomeMain = canBecomeMain
        }
    }

    public static func decision(_ kind: Kind) -> Decision {
        let ignore: Bool
        switch kind {
        case .passive:
            ignore = true
        case .ink(let capturing):
            ignore = !capturing
        case .notch(let takesMouse):
            ignore = !takesMouse
        }
        return Decision(ignoresMouseEvents: ignore, canBecomeKey: false, canBecomeMain: false)
    }

    /// True when the overlay's own view should claim the hit. A click-through overlay returns false.
    public static func claimsPointer(_ kind: Kind) -> Bool {
        !decision(kind).ignoresMouseEvents
    }

    /// The mouse flag to put back after a sharing-type write.
    /// `remembered` is the flag a caller was about to restore. It is not returned.
    public static func restoredIgnoresMouseEvents(kind: Kind, remembered _: Bool) -> Bool {
        decision(kind).ignoresMouseEvents
    }
}
