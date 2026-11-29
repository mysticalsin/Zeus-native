import Foundation

/// A calendar event drawn on the talk surface while Zeus says it was added.
///
/// The voice still says the full line. The screen builds it: a ring and the word
/// Calendar, then the title, then the time when there is one. A blank title is not drawn.
public struct CalendarEventDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule
    public var title: String
    public var when: String

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule, title: String, when: String) {
        self.draw = draw
        self.schedule = schedule
        self.title = title
        self.when = when
    }

    /// Nil when the title is blank.
    public static func plan(title: String, when: String) -> CalendarEventDraw? {
        guard let title = clean(title) else { return nil }
        let when = clean(when) ?? ""
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Calendar"), at: 0),
            .init(shape: .card(origin: .init(x: 920, y: 180), text: title), at: 1),
        ]
        if !when.isEmpty {
            marks.append(.init(shape: .card(origin: .init(x: 920, y: 250), text: when), at: 2))
        }
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json) else { return nil }
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CalendarEventDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes), title: title, when: when)
    }

    /// The short line beside the bolt. The first beat says Calendar, then the title, then the time.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = schedule.revealed(at: elapsed)
        guard let last = shown.last else { return "Calendar" }
        if last >= 2, !when.isEmpty { return Self.shortLine(when) }
        if last >= 1 { return Self.shortLine(title) }
        return "Calendar"
    }

    /// Where the bolt sits: the ring first, then the newest card.
    public func guideBolt(at elapsed: TimeInterval) -> TalkDraw.Point? {
        let shown = Set(schedule.revealed(at: elapsed))
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let placed = marks.filter { $0.at == beat }.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = Self.anchor(of: mark) else { return nil }
            return (Self.preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
    }

    private static func clean(_ raw: String) -> String? {
        let flat = raw.replacingOccurrences(of: "\n", with: " ")
        let trimmed = CalendarEventDrawLineBox.trimmedLine(flat)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(TalkDraw.maxTextCharacters))
    }

    private static func shortLine(_ raw: String) -> String {
        var current = ""
        for word in raw.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > 40 { break }
            current = next
        }
        let line = CalendarEventDrawLineBox.trimmedLine(current)
        if !line.isEmpty { return line }
        let trimmed = CalendarEventDrawLineBox.trimmedLine(raw)
        return trimmed.isEmpty ? "Calendar" : String(trimmed.prefix(40))
    }

    private static func preference(_ mark: TalkDraw.Mark) -> Int {
        switch mark.shape {
        case .ring: return 0
        case .arrow: return 1
        case .ink: return 2
        case .card: return 3
        }
    }

    private static func anchor(of mark: TalkDraw.Mark) -> TalkDraw.Point? {
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0, center.x.isFinite, center.y.isFinite else { return nil }
            return center
        case .arrow(let from, let to):
            let point = TalkDraw.Point(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            guard point.x.isFinite, point.y.isFinite else { return nil }
            return point
        case .ink(let points):
            return points.last
        case .card(let origin, _):
            guard origin.x.isFinite, origin.y.isFinite else { return nil }
            return origin
        }
    }
}

/// The blank check for the title and time trim in `CalendarEventDraw`.
/// This type does not read a calendar, a clock, or a screen.
public enum CalendarEventDrawLineBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a title is not drawn from that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedLine(_ raw: String) -> String {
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
}
