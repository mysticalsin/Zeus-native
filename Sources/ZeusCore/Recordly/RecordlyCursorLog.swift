import CoreGraphics
import Foundation

public struct RecordlyCursorSample: Equatable, Codable, Sendable {
    public var time: Double
    public var x: Double
    public var y: Double
    public var clicked: Bool

    public init(time: Double, point: CGPoint, clicked: Bool = false) {
        self.time = time
        self.x = point.x
        self.y = point.y
        self.clicked = clicked
    }

    public var point: CGPoint { CGPoint(x: x, y: y) }
}

/// Logs pointer samples during capture (global AppKit space, y up).
public enum RecordlyCursorLog {
    public static func append(_ samples: inout [RecordlyCursorSample], time: Double, point: CGPoint, clicked: Bool) {
        if let last = samples.last, last.time == time, last.point == point, last.clicked == clicked { return }
        let next = RecordlyCursorSample(time: time, point: point, clicked: clicked)
        // A still pointer is kept as the start and the end of its run; interpolation is unchanged.
        if !clicked, samples.count >= 2 {
            let last = samples[samples.count - 1], before = samples[samples.count - 2]
            if !last.clicked, !before.clicked, last.point == point, before.point == point {
                samples[samples.count - 1] = next
                return
            }
        }
        samples.append(next)
    }

    public static func clicks(in samples: [RecordlyCursorSample]) -> [RecordlyCursorSample] {
        samples.filter(\.clicked)
    }

    /// Words for a sample `append` already considered. The capture path is not an argument.
    /// A sample that matches the last one stays quiet, the same gate `append` uses.
    public static func cursorReadout(repeated: Bool, clicked: Bool, note: String = "") -> String {
        CursorLogReadout.title(repeated: repeated, clicked: clicked, note: note)
    }
}

/// Words for a pointer sample the cursor log already considered.
///
/// A sample that matches the last one stays quiet. A click speaks before a move.
/// The capture path is not an argument. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum CursorLogReadout {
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

    /// Empty when the sample matches the last one. Otherwise the click or the move, then the trimmed note when it is not empty.
    public static func title(repeated: Bool, clicked: Bool, note: String) -> String {
        guard !repeated else { return "" }
        let head = clicked ? "Click" : "Move"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
