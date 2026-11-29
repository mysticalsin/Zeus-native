import Foundation

/// A spoken check of the export chips, and the cards drawn while Zeus answers it.
///
/// The format, size, quality, and follow chips are hidden until export options are open.
/// They are dim while an export is running. Follow while zoomed is on or off on its own.
/// Nothing is exported or changed.
public enum ExportChipAsk {
    public static let unread = "I can't read the export chip."
    public static let presses = ["Away", "Hidden", "Ready", "Dim"]
    public static let follows = ["Away", "Hidden", "Off", "On"]

    /// Pairs the editor can actually draw. A closed options row hides both.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Ready|Off",
        "Ready|On",
        "Dim|Off",
        "Dim|On",
    ]

    /// True for a direct ask about those chips. The export button and the saved settings stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "export", "chip", "say"],
             ["is", "the", "export", "chip", "dim"],
             ["export", "chip", "button", "settings"],
             ["how", "is", "the", "export", "chip", "button", "set"],
             ["does", "the", "export", "chip", "say", "follow", "while", "zoomed"],
             ["is", "follow", "while", "zoomed", "off"]:
            return true
        default:
            return false
        }
    }

    /// A pair the editor can show uses that sentence. Anything else is unread.
    public static func line(press: String, follow: String) -> String {
        guard known(press: press, follow: follow) else { return unread }
        switch (press, follow) {
        case ("Away", "Away"):
            return "The export chips are hidden."
        case ("Hidden", "Hidden"):
            return "The export options are closed, so the chips are hidden."
        case ("Ready", "Off"):
            return "The export chips can be pressed. Follow while zoomed is off."
        case ("Ready", "On"):
            return "The export chips can be pressed. Follow while zoomed is on."
        case ("Dim", "Off"):
            return "The export chips are dim. Follow while zoomed is off."
        default:
            return "The export chips are dim. Follow while zoomed is on."
        }
    }

    public static func known(press: String, follow: String) -> Bool {
        pairs.contains("\(press)|\(follow)")
    }

    private static func words(in text: String) -> [String] {
        var folded = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        folded = folded.replacingOccurrences(of: "how's", with: "how is")
        folded = folded.replacingOccurrences(of: "hows", with: "how is")
        folded = folded.replacingOccurrences(of: "what's", with: "what is")
        folded = folded.replacingOccurrences(of: "whats", with: "what is")
        let raw = folded.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map { String($0).replacingOccurrences(of: "'", with: "") }
        var words = raw.filter { !$0.isEmpty }
        let lead: Set<String> = ["hey", "hi", "ok", "okay", "zeus", "please", "um", "uh"]
        let tail: Set<String> = ["please", "now", "thanks"]
        while let first = words.first, lead.contains(first), words.count > 1 { words.removeFirst() }
        while let last = words.last, tail.contains(last), words.count > 1 { words.removeLast() }
        return words
    }
}

public struct ExportChipDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Zoom, then the two facts.
    public static func plan(press: String, follow: String) -> ExportChipDraw {
        guard ExportChipAsk.known(press: press, follow: follow) else { return make(lines: ["Can't"]) }
        return make(lines: ["Press: \(press)", "Follow: \(follow)"])
    }

    /// The short line beside the bolt. The first beat says Zoom.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Zoom" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Zoom"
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

    private static func make(lines: [String]) -> ExportChipDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Zoom"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ExportChipDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
