import Foundation

/// Settings > Show Zeus beside the pointer.
public enum BuddyShow: String, CaseIterable, Identifiable, Sendable {
    case always, onCall, never

    public var id: String { rawValue }
    public static let defaultsKey = "buddy.show"

    public var title: String {
        switch self {
        case .always: "Always"
        case .onCall: "When I call him"
        case .never: "Never"
        }
    }

    /// Anything unknown (or never saved) is the default: only when called.
    public static func stored(_ raw: String?) -> BuddyShow { raw.flatMap(BuddyShow.init(rawValue:)) ?? .onCall }
}

/// When the cursor buddy is on screen. With "Only when I call him" he is hidden until something
/// calls him (the talk shortcut, "Hey Zeus", a voice turn, pointing or a drive), stays while that
/// lasts, and fades out `linger` seconds after the last reason ends.
public struct BuddyVisibility: Equatable, Sendable {
    public enum Reason: String, Hashable, Sendable {
        /// The talk shortcut or the wake word, before the turn itself has started.
        case call
        /// Listening, thinking or speaking.
        case turn
        /// Flying to a spot, pointing, or flying back (drive and walkthroughs included).
        case pointing
        /// A caption of what Zeus said is still on screen.
        case caption
    }

    public static let linger: TimeInterval = 2

    public var policy: BuddyShow
    public private(set) var reasons: Set<Reason> = []
    public private(set) var lingerUntil: Date?

    public init(policy: BuddyShow = .onCall) { self.policy = policy }

    public mutating func begin(_ reason: Reason) {
        reasons.insert(reason)
        lingerUntil = nil
    }

    /// `linger` is how long the buddy stays after the last reason ends.
    /// A finished task passes `0` so the three-second dismiss is not followed by another fade.
    public mutating func end(_ reason: Reason, at now: Date, linger: TimeInterval = Self.linger) {
        guard reasons.remove(reason) != nil else { return }
        if reasons.isEmpty { lingerUntil = now.addingTimeInterval(linger) }
    }

    public func isVisible(at now: Date) -> Bool {
        switch policy {
        case .always: return true
        case .never: return false
        case .onCall:
            if !reasons.isEmpty { return true }
            return lingerUntil.map { now < $0 } ?? false
        }
    }

    /// When the buddy next needs rechecking, so the fade-out can be scheduled; nil when nothing is pending.
    public func nextChange(after now: Date) -> Date? {
        guard policy == .onCall, reasons.isEmpty, let lingerUntil, lingerUntil > now else { return nil }
        return lingerUntil
    }

    /// Words for whether the buddy is on screen. An app name is not an argument.
    /// A never policy stays quiet, the same rule `isVisible` uses for `.never`.
    public func visibilityReadout(at now: Date, note: String = "") -> String {
        let lingering = lingerUntil.map { now < $0 } ?? false
        return BuddyVisibilityReadout.title(policy: policy, called: !reasons.isEmpty, lingering: lingering, note: note)
    }
}

/// Words for whether the cursor buddy is on screen.
///
/// A never policy stays quiet. Always speaks first. A call speaks next,
/// then a linger, then a buddy that is still hidden.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum BuddyVisibilityReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the policy is never. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(policy: BuddyShow, called: Bool, lingering: Bool, note: String) -> String {
        guard policy != .never else { return "" }
        let head: String
        if policy == .always {
            head = "Always"
        } else if called {
            head = "Call"
        } else if lingering {
            head = "Linger"
        } else {
            head = "Hidden"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
