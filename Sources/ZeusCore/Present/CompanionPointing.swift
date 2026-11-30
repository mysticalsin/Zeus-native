import Foundation

/// Geometry that must move together when the pointed-at display changes layout. Keeping the
/// eventual pointing target beside the flight prevents a correct landing followed by a stale jump.
public struct CompanionPointingGeometry: Equatable, Sendable {
    public var flight: CompanionFlight?
    public var target: CGPoint?
    public var position: CGPoint
    public var ringFrame: CGRect?
    public var strikeCenter: CGPoint

    public init(flight: CompanionFlight?, target: CGPoint?, position: CGPoint,
                ringFrame: CGRect?, strikeCenter: CGPoint) {
        self.flight = flight
        self.target = target
        self.position = position
        self.ringFrame = ringFrame
        self.strikeCenter = strikeCenter
    }

    /// Nil means the target's display is gone or cannot be identified: abandon pointing instead
    /// of drawing its label/ring on an unrelated replacement display.
    public func rebased(from old: [DisplayMap], to new: [DisplayMap]) -> Self? {
        guard let anchor = target ?? flight?.to,
              let display = old.first(where: { $0.frame.contains(anchor) }),
              let delta = DisplayRebase.shift(of: display.id, from: old, to: new) else { return nil }
        func shifted(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x + delta.x, y: point.y + delta.y)
        }
        return Self(flight: flight?.shifted(by: delta), target: target.map(shifted),
                    position: shifted(position),
                    ringFrame: ringFrame?.offsetBy(dx: delta.x, dy: delta.y),
                    strikeCenter: shifted(strikeCenter))
    }
}

/// The real pointing label's reveal state. Reduce Motion reveals all text on arrival or on the
/// next update if the setting changes mid-label; the reading hold is owned by the controller.
public struct CompanionPointingLabel: Equatable, Sendable {
    public let text: String
    public private(set) var visibleCount: Int
    public private(set) var nextCharacterAt: TimeInterval

    public init(text: String, beganAt: TimeInterval, reduceMotion: Bool) {
        self.text = text
        visibleCount = reduceMotion ? text.count : 0
        nextCharacterAt = beganAt + 0.12
    }

    public var visibleText: String { String(text.prefix(visibleCount)) }
    public var isComplete: Bool { visibleCount >= text.count }

    public mutating func advance(at now: TimeInterval, reduceMotion: Bool, characterDelay: TimeInterval) {
        guard !isComplete else { return }
        if reduceMotion {
            visibleCount = text.count
        } else if now >= nextCharacterAt {
            visibleCount += 1
            nextCharacterAt = now + characterDelay
        }
    }

    /// How far this label has revealed. The label words are not an argument.
    public func labelReadout(note: String = "") -> String {
        PointingLabelReadout.title(
            hasWords: !text.isEmpty,
            revealed: visibleCount > 0,
            complete: isComplete,
            note: note
        )
    }
}

/// Words for how far a pointing label has revealed.
///
/// A label with no words stays quiet. A label that has not shown a character stays quiet.
/// A partial reveal speaks `Reading`. A finished label speaks `Shown`. The label words
/// are not an argument. A note is trimmed to space, tab, newline, carriage return, and
/// U+00A0. U+200B, U+000B, and U+3000 stay.
public enum PointingLabelReadout {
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

    /// Empty when the label has no words or has not revealed a character.
    /// Otherwise the stage, then the trimmed note when it is not empty.
    public static func title(hasWords: Bool, revealed: Bool, complete: Bool, note: String) -> String {
        guard hasWords, revealed else { return "" }
        let head = complete ? "Shown" : "Reading"
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
