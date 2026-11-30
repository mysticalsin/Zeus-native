import Foundation

/// The speculative-brain pause. A partial whose phrase key has not changed must not buy another
/// `pauseMs` of waiting. The caller passes the same key `AheadBrain` will compare later.
public enum PartialPause {
    public static let pauseMs = 700

    public enum Effect: Equatable, Sendable {
        /// Nothing is armed, and this partial is empty.
        case idle
        /// The clock already running is for this same phrase.
        case keep
        /// The phrase changed. The previous wait is void and a new one starts now.
        case restart
        /// The phrase went away. Drop the wait.
        case cancel
    }

    public struct Clock: Equatable, Sendable {
        public private(set) var key = ""
        public private(set) var restarts = 0
        private var running = false

        public init() {}

        public mutating func note(_ key: String) -> Effect {
            if key.isEmpty {
                let wasRunning = running
                self.key = ""
                running = false
                return wasRunning ? .cancel : .idle
            }
            if running, key == self.key { return .keep }
            self.key = key
            running = true
            restarts += 1
            return .restart
        }

        public mutating func stop() {
            key = ""
            running = false
        }
    }

    /// Words for a pause `Clock.note` already judged. The wait is not an argument.
    /// An idle clock stays quiet. A new phrase speaks `Restart`. An empty phrase
    /// while a wait is running speaks `Cancel`. The same phrase speaks `Keep`.
    public static func pauseReadout(running: Bool, heldKey: String, nextKey: String, note: String = "") -> String {
        PartialPauseReadout.title(running: running, heldKey: heldKey, nextKey: nextKey, note: note)
    }
}

/// Words for a speculative-brain pause `Clock.note` already judged.
///
/// An idle clock stays quiet. A new phrase speaks first, then an empty phrase while a
/// wait is running, then the same phrase. The wait is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum PartialPauseReadout {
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

    /// Empty when the clock is idle. Otherwise the mark, then the trimmed note when it is not empty.
    /// Empty is the same `nextKey.isEmpty` check `Clock.note` uses. The same phrase is `running` with `nextKey == heldKey`.
    public static func title(running: Bool, heldKey: String, nextKey: String, note: String) -> String {
        let head: String
        if nextKey.isEmpty {
            guard running else { return "" }
            head = "Cancel"
        } else if running, nextKey == heldKey {
            head = "Keep"
        } else {
            head = "Restart"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
