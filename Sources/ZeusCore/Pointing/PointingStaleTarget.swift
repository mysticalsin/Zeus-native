import Foundation

/// Tracks whether the thing a mark points at is still where it was. Pure: the app feeds it AXObserver
/// notifications and per-beat position reads; it says what to do.
///
/// A mark whose target moved more than `driftTolerance` points, resized, was destroyed or changed
/// value is stale: hide it, try once to re-resolve, and if that fails, ask rather than guess.
public struct PointingStaleTarget: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case fresh
        case stale(Reason)
        case resolving
        case gone
    }

    public enum Reason: String, Equatable, Sendable { case moved, resized, valueChanged, destroyed }

    public enum Event: Equatable, Sendable {
        case moved, resized, valueChanged, destroyed
        /// A per-beat read of the target frame (AX points).
        case observed(x: Double, y: Double, width: Double, height: Double)
        case resolved(x: Double, y: Double, width: Double, height: Double)
        case resolveFailed
    }

    public enum Action: Equatable, Sendable {
        case none
        /// Hide the mark now, then look the target up again and send `resolved` or `resolveFailed`.
        case hideAndReResolve
        /// Hide the mark and tell the user; the string is user-facing.
        case ask(String)
        case showMark
    }

    public static let driftTolerance = 2.0

    public private(set) var phase: Phase = .fresh
    public private(set) var frame: (x: Double, y: Double, width: Double, height: Double)
    private var resolveAttempted = false

    public init(x: Double, y: Double, width: Double, height: Double) { frame = (x, y, width, height) }

    public var isFresh: Bool { phase == .fresh }

    public static func == (a: PointingStaleTarget, b: PointingStaleTarget) -> Bool {
        a.phase == b.phase && a.frame == b.frame
    }

    public mutating func send(_ event: Event) -> Action {
        switch (phase, event) {
        case (.gone, _): return .none
        case (_, .destroyed):
            phase = .gone
            return .ask("That control is gone. Hold the keys and point at it again.")
        case (.fresh, .moved): return markStale(.moved)
        case (.fresh, .resized): return markStale(.resized)
        case (.fresh, .valueChanged): return markStale(.valueChanged)
        case (.fresh, .observed(let x, let y, let w, let h)):
            guard [x, y, w, h].allSatisfy(\.isFinite) else { return markStale(.moved) }
            let drift = max(abs(x - frame.x), abs(y - frame.y), abs(w - frame.width), abs(h - frame.height))
            guard drift > Self.driftTolerance else { return .none }
            let resized = max(abs(w - frame.width), abs(h - frame.height)) > Self.driftTolerance
            return markStale(resized ? .resized : .moved)
        case (.stale, .resolved(let x, let y, let w, let h)), (.resolving, .resolved(let x, let y, let w, let h)):
            frame = (x, y, w, h); phase = .fresh; resolveAttempted = false
            return .showMark
        case (.resolving, .resolveFailed):
            phase = .gone
            return .ask("The screen changed and I lost it. Point at it again.")
        case (.stale, .resolveFailed):
            phase = .gone
            return .ask("The screen changed and I lost it. Point at it again.")
        default:
            return .none
        }
    }

    private mutating func markStale(_ reason: Reason) -> Action {
        phase = .stale(reason)
        if resolveAttempted {
            phase = .gone
            return .ask("That moved again. Point at it once more.")
        }
        resolveAttempted = true
        phase = .resolving
        return .hideAndReResolve
    }
}

extension PointingStaleTarget.Event {
    /// The Accessibility notification names the app observes. Any other name maps to nil.
    public static let observedNotifications = [
        "AXMoved", "AXWindowMoved", "AXResized", "AXWindowResized", "AXUIElementDestroyed", "AXValueChanged",
    ]

    public init?(axNotification name: String) {
        switch name {
        case "AXMoved", "AXWindowMoved": self = .moved
        case "AXResized", "AXWindowResized": self = .resized
        case "AXUIElementDestroyed": self = .destroyed
        case "AXValueChanged": self = .valueChanged
        default: return nil
        }
    }
}

extension PointingStaleTarget {
    /// Words for this mark's phase. The frame numbers are not an argument.
    /// A non-finite frame stays quiet. A note is trimmed by `PointingMarkReadout`.
    public func markReadout(note: String = "") -> String {
        PointingMarkReadout.title(
            phase: phase,
            frameReady: [frame.x, frame.y, frame.width, frame.height].allSatisfy(\.isFinite),
            note: note)
    }
}

/// Words for a mark that already has a phase.
///
/// A non-finite frame stays quiet. Fresh speaks `Here`, a lookup in progress speaks
/// `Looking`, and a mark that will not return speaks `Gone`. A stale reason speaks
/// `Moved`, `Resized`, `Changed`, or `Destroyed`. The frame numbers are not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum PointingMarkReadout {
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

    /// Empty when the frame is not finite. Otherwise the phase, then the trimmed note when it is not empty.
    public static func title(phase: PointingStaleTarget.Phase, frameReady: Bool, note: String) -> String {
        guard frameReady else { return "" }
        let head: String
        switch phase {
        case .fresh:
            head = "Here"
        case .resolving:
            head = "Looking"
        case .gone:
            head = "Gone"
        case .stale(let reason):
            switch reason {
            case .moved: head = "Moved"
            case .resized: head = "Resized"
            case .valueChanged: head = "Changed"
            case .destroyed: head = "Destroyed"
            }
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
