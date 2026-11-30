import Foundation

/// Keeps the newest sample and tells the caller to start at most one drain.
/// Later samples replace the pending one instead of each scheduling their own update.
public final class LatestValueSlot<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: Value?
    private var busy = false

    public init() {}

    /// Stores `value`. True only for the drain that should start. Further offers stay in the slot.
    public func offer(_ value: Value) -> Bool {
        lock.lock()
        pending = value
        let start = !busy
        busy = true
        lock.unlock()
        return start
    }

    /// The newest stored value, or nil when the slot is idle again.
    public func take() -> Value? {
        lock.lock()
        defer { lock.unlock() }
        guard let value = pending else {
            busy = false
            return nil
        }
        pending = nil
        return value
    }

    /// Words for a sample the slot already kept. The stored value is not an argument.
    public static func slotReadout(offered: Bool, started: Bool, note: String = "") -> String {
        LatestSlotReadout.title(offered: offered, started: started, note: note)
    }
}

/// Words for a sample the slot already kept.
///
/// A slot that was never offered stays quiet. The sample that starts the one
/// drain speaks Start. A sample kept behind a busy drain speaks Waiting.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay. The stored value is not an argument.
public enum LatestSlotReadout {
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

    /// Empty when nothing was offered. Otherwise Start or Waiting, then the trimmed note.
    public static func title(offered: Bool, started: Bool, note: String) -> String {
        guard offered else { return "" }
        let head = started ? "Start" : "Waiting"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
