import Foundation

/// A local answer drawn on the talk surface while the full sentence is spoken.
///
/// Questions Zeus answers without a model used to be speech only. The card shows one short
/// line of that answer. An empty answer is not drawn.
public struct LocalAnswerDraw: Equatable, Sendable {
    public static let boltLimit = 40

    public var draw: TalkDraw
    public var bolt: String
    public var guide: TalkDraw.Point

    public init(draw: TalkDraw, bolt: String, guide: TalkDraw.Point) {
        self.draw = draw
        self.bolt = bolt
        self.guide = guide
    }

    public static func plan(answer: String) -> LocalAnswerDraw? {
        guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let bolt = shortLine(answer)
        let guide = TalkDraw.Point(x: 320, y: 320)
        let marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: guide, radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: bolt), at: 0),
        ]
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json) else { return nil }
        return LocalAnswerDraw(draw: draw, bolt: bolt, guide: guide)
    }

    /// One card line, at most 40 characters, cut on a word.
    public static func shortLine(_ raw: String) -> String {
        var current = ""
        for word in raw.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > boltLimit { break }
            current = next
        }
        let line = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !line.isEmpty { return line }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Here" : String(trimmed.prefix(boltLimit))
    }

    /// Words for an answer the card can draw. The answer text is not copied.
    public static func answerReadout(answer: String, note: String = "") -> String {
        LocalAnswerReadout.title(answer: answer, note: note)
    }
}

/// Words for a local answer the card can draw.
///
/// A blank answer stays quiet. A drawn answer speaks Answer, then the trimmed note
/// when it is not empty. The answer text is not copied into the spoken line. A note
/// is trimmed to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B,
/// and U+3000 stay.
public enum LocalAnswerReadout {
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

    /// Empty when the answer is blank. Otherwise Answer, then the trimmed note when it is not empty.
    public static func title(answer: String, note: String) -> String {
        guard !trimmedNote(answer).isEmpty else { return "" }
        let extra = trimmedNote(note)
        if extra.isEmpty { return "Answer" }
        return "Answer \(extra)"
    }
}
