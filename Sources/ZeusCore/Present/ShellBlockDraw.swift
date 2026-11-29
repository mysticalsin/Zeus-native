import Foundation

/// A shell command Zeus will not run, drawn while it says so.
///
/// The voice still says the full line. The screen builds Blocked, then the command.
/// A command the person declined stays on its own card.
public struct ShellBlockDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule
    public var command: String

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule, command: String) {
        self.draw = draw
        self.schedule = schedule
        self.command = command
    }

    /// Nil unless the line is one of the blocked-shell notices.
    public static func from(line: String) -> ShellBlockDraw? {
        let flat = ShellBlockDrawLineBox.trimmedLine(line.replacingOccurrences(of: "\n", with: " "))
        let command: String
        switch flat {
        case "rm is blocked": command = "rm"
        case "sudo is blocked": command = "sudo"
        case "dd is blocked": command = "dd"
        case "diskutil is blocked": command = "diskutil"
        case "shutdown is blocked": command = "shutdown"
        case "git push is blocked": command = "git push"
        default: return nil
        }
        let marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Blocked"), at: 0),
            .init(shape: .card(origin: .init(x: 920, y: 180), text: command), at: 1),
        ]
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json) else { return nil }
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShellBlockDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes), command: command)
    }

    /// The short line beside the bolt. The first beat says Blocked. The command follows.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = schedule.revealed(at: elapsed)
        guard let last = shown.last, last >= 1 else { return "Blocked" }
        return command
    }

    /// Where the bolt sits: the ring first, then the command card.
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

/// The blank check for the line trim in `ShellBlockDraw.from`.
/// This type does not read a screen, a shell, or a clock.
public enum ShellBlockDrawLineBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a line is not asked of that set.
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
