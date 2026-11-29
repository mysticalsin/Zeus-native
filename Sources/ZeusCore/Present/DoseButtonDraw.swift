import Foundation

/// A spoken check of the dictation pill buttons, and the cards drawn while Zeus answers it.
///
/// Cancel and Finish are on the pill only while it is listening. While it transcribes, writes,
/// finishes, or fails, those buttons are hidden. A hidden pill hides them too.
/// Nothing is cancelled or finished.
public enum DoseButtonAsk {
    public static let unread = "I can't read the dictation pill button."
    public static let sees = ["Away", "Up"]
    public static let marks = ["Away", "Live", "Spin", "Write", "Done", "Fail"]

    /// Pairs the pill can actually draw. Cancel and Finish need a visible pill that is listening.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Up|Live",
        "Up|Spin",
        "Up|Write",
        "Up|Done",
        "Up|Fail",
    ]

    /// True for a direct ask about those buttons. Whether dictation is listening stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "dictation", "pill", "button", "say"],
             ["does", "the", "dictation", "pill", "button", "say", "finish"],
             ["dictation", "pill", "button", "settings"],
             ["how", "is", "the", "dictation", "pill", "button", "set"],
             ["is", "cancel", "on", "the", "dictation", "pill"],
             ["is", "the", "dictation", "pill", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the pill can show uses that sentence. Anything else is unread.
    public static func line(see: String, mark: String) -> String {
        guard known(see: see, mark: mark) else { return unread }
        switch mark {
        case "Away":
            return "The dictation pill is hidden, so Cancel and Finish are hidden."
        case "Live":
            return "The buttons say Cancel and Finish."
        case "Spin":
            return "The dictation pill says Transcribing, and Cancel and Finish are hidden."
        case "Write":
            return "The dictation pill says Writing, and Cancel and Finish are hidden."
        case "Done":
            return "The dictation pill says Written, and Cancel and Finish are hidden."
        default:
            return "The dictation pill says it failed, and Cancel and Finish are hidden."
        }
    }

    public static func known(see: String, mark: String) -> Bool {
        pairs.contains("\(see)|\(mark)")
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

public struct DoseButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Dose, then the two facts.
    public static func plan(see: String, mark: String) -> DoseButtonDraw {
        guard DoseButtonAsk.known(see: see, mark: mark) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Mark: \(mark)"])
    }

    /// The short line beside the bolt. The first beat says Dose.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Dose" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Dose"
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

    private static func make(lines: [String]) -> DoseButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Dose"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DoseButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
