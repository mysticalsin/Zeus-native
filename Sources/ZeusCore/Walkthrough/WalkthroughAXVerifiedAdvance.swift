import Foundation

/// Whether a fresh accessibility read can advance one walkthrough step.
///
/// The app supplies the read. This type does not call Accessibility, capture the screen,
/// move the pointer, or store a click receipt. A dwell, a speech-length estimate, and a
/// pointer with no read stay put. The same label on another display stays put.
/// A portable test of these facts is not a measured multi-display end-to-end pass.
public enum WalkthroughAXVerifiedAdvance {
    public struct Ground: Equatable, Sendable {
        public var label: String
        public var role: String
        public var windowID: String
        public var captureRevision: Int
        public var displayID: Int

        public init(label: String, role: String, windowID: String, captureRevision: Int, displayID: Int) {
            self.label = label
            self.role = role
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.displayID = displayID
        }
    }

    /// One control from a snapshot the app already took. `exact` is false for a partial label.
    public struct Read: Equatable, Sendable {
        public var label: String
        public var role: String
        public var windowID: String
        public var captureRevision: Int
        public var displayID: Int
        public var enabled: Bool
        public var secure: Bool
        public var exact: Bool

        public init(label: String, role: String, windowID: String, captureRevision: Int, displayID: Int,
                    enabled: Bool, secure: Bool, exact: Bool) {
            self.label = label
            self.role = role
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.displayID = displayID
            self.enabled = enabled
            self.secure = secure
            self.exact = exact
        }
    }

    public enum NonRead: String, Equatable, Sendable {
        case pointerOnly
        case dwellElapsed
        case speechEstimateElapsed
    }

    public enum Verdict: Equatable, Sendable {
        case advance
        case stay(String)
    }

    public static let noRead = "No accessibility read named that control."
    public static let otherDisplay = "That click was on another display. The step stays here."
    public static let clickNotOnADisplay = "That click was not on a display. The step stays here."
    public static let displayGone = "That display is gone. The step stays here."
    public static let controlElsewhere = "That control is on another display. The step stays here."
    public static let ambiguous = "More than one control matches. The step stays here."
    public static let hidden = "That field is hidden. The step stays here."
    public static let stale = "The capture is stale. The step stays here."
    public static let windowChanged = "The window changed. The step stays here."

    /// A clock or a pointer is not an accessibility read and does not invent a receipt.
    public static func refuse(_ kind: NonRead) -> Verdict {
        _ = kind
        return .stay(noRead)
    }

    public static func decide(ground: Ground, reads: [Read], clickDisplay: Int?, displaysPresent: Set<Int>) -> Verdict {
        guard displaysPresent.contains(ground.displayID) else { return .stay(displayGone) }
        guard let clickDisplay else { return .stay(clickNotOnADisplay) }
        guard clickDisplay == ground.displayID else { return .stay(otherDisplay) }

        let namedHere = reads.filter {
            $0.displayID == ground.displayID && $0.exact && sameLabel($0.label, ground.label)
        }
        let fresh = namedHere.filter { $0.captureRevision > ground.captureRevision }
        let usable = fresh.filter {
            $0.enabled && !$0.secure && $0.role == ground.role && $0.windowID == ground.windowID
        }
        if usable.count == 1 { return .advance }
        if usable.count > 1 { return .stay(ambiguous) }
        if fresh.contains(where: \.secure) { return .stay(hidden) }
        if !namedHere.isEmpty && fresh.isEmpty { return .stay(stale) }
        if fresh.contains(where: { $0.windowID != ground.windowID }) { return .stay(windowChanged) }
        if reads.contains(where: { $0.displayID != ground.displayID && sameLabel($0.label, ground.label) }) {
            return .stay(controlElsewhere)
        }
        return .stay(noRead)
    }

    private static func sameLabel(_ have: String, _ need: String) -> Bool {
        let left = have.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = need.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !left.isEmpty, !right.isEmpty, !left.contains("\n"), !right.contains("\n") else { return false }
        return left.compare(right, options: .caseInsensitive) == .orderedSame
    }
}
