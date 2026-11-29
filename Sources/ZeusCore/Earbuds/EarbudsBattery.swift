/// Battery numbers for one earbuds device.
/// A part counts only from 1 to 100. Zero, a gap, and anything above 100 are
/// no reading, so a missing part is never drawn as zero.
public enum EarbudsPart: Hashable, Sendable, CaseIterable {
    case left
    case right
    case `case`
    case single
}

public enum BatteryLevel: Hashable, Sendable {
    case unknown
    case fresh(Int)
    case lastKnown(Int)
}

public enum BatteryReading {
    /// 1 to 100 passes. Nil, zero, negatives, and anything above 100 do not.
    public static func valid(_ raw: Int?) -> Int? {
        guard let raw, (1 ... 100).contains(raw) else { return nil }
        return raw
    }

    /// Why this charge stayed quiet. The device name is not an argument.
    public static func canopyChargeReadout(closed: Bool, raw: Int?, age: Double, note: String) -> String {
        CanopyChargeReadout.title(closed: closed, raw: raw, age: age, note: note)
    }
}

public enum EarbudsParts {
    /// Left or right answers: left, right, and the case. Otherwise a single
    /// answer stands alone. Anything else has no battery row.
    public static func layout(answering: Set<EarbudsPart>) -> [EarbudsPart] {
        if answering.contains(.left) || answering.contains(.right) {
            return [.left, .right, .case]
        }
        if answering.contains(.single) {
            return [.single]
        }
        return []
    }
}

public struct BatteryBook: Equatable, Sendable {
    public static let lastKnownLifetime: Double = 1800

    private struct Stamp: Equatable, Sendable {
        var value: Int
        var at: Double
    }

    private var memory: [EarbudsPart: Stamp] = [:]

    public init() {}

    /// A valid part replaces its memory and stamps `now`. An invalid part
    /// changes nothing, so the previous value stays.
    public mutating func merge(_ raw: [EarbudsPart: Int?], now: Double) {
        for (part, value) in raw {
            guard let valid = BatteryReading.valid(value) else { continue }
            memory[part] = Stamp(value: valid, at: now)
        }
    }

    /// No memory is unknown. The instant of the read is fresh. Older than
    /// that, and still inside 1800 seconds, is last known. At 1800 seconds
    /// it is unknown again.
    public func level(_ part: EarbudsPart, now: Double) -> BatteryLevel {
        guard let stamp = memory[part] else { return .unknown }
        let age = now - stamp.at
        if age <= 0 { return .fresh(stamp.value) }
        if age < Self.lastKnownLifetime { return .lastKnown(stamp.value) }
        return .unknown
    }

    public func hasAnyFresh(now: Double) -> Bool {
        memory.keys.contains { part in
            if case .fresh = level(part, now: now) { return true }
            return false
        }
    }
}

/// Words for a charge the cue left quiet.
///
/// A closed route wins, then a number outside 1...100, then a stamp at or past
/// `BatteryBook.lastKnownLifetime`. `age >= BatteryBook.lastKnownLifetime` is the
/// same boundary the book uses when a stamp becomes unknown. A number from 1 to 100
/// younger than that may show, including a last-known stamp. Zero is never spoken.
/// A free reading says nothing, and the device name is not an argument. A note is
/// trimmed to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum CanopyChargeReadout {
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

    /// Empty when the charge may show. Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(closed: Bool, raw: Int?, age: Double, note: String) -> String {
        let head: String
        if closed {
            head = "Closed"
        } else if BatteryReading.valid(raw) == nil {
            head = "Quiet"
        } else if age >= BatteryBook.lastKnownLifetime {
            head = "Unknown"
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
