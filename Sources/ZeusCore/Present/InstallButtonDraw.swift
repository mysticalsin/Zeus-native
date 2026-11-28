import Foundation

/// A spoken check of the install row buttons, and the cards drawn while Zeus answers it.
///
/// Copy is on the row only when Zeus can show an install command. Docs is on whenever that row
/// is open. A closed row hides both. The command stays unspoken. Nothing is copied or opened.
public enum InstallButtonAsk {
    public static let unread = "I can't read the install row button."
    public static let copies = ["Away", "Hidden", "Shown"]
    public static let docs = ["Away", "Hidden", "Shown"]

    /// Pairs the row can actually draw. Docs is never missing while Copy is on the row.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Hidden|Hidden",
        "Hidden|Shown",
        "Shown|Shown",
    ]

    /// True for a direct ask about those buttons. Connect and Save key stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "install", "row", "button", "say"],
             ["does", "the", "install", "row", "button", "say", "copy"],
             ["install", "row", "button", "settings"],
             ["how", "is", "the", "install", "row", "button", "set"],
             ["does", "the", "install", "row", "button", "say", "docs"],
             ["is", "the", "install", "row", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the row can show uses that sentence. Anything else is unread.
    public static func line(copy: String, docs: String) -> String {
        guard known(copy: copy, docs: docs) else { return unread }
        switch (copy, docs) {
        case ("Away", "Away"):
            return "The install row buttons are hidden."
        case ("Hidden", "Hidden"):
            return "The install row is closed, so Copy and Docs are hidden."
        case ("Hidden", "Shown"):
            return "Copy is hidden, and the button says Docs."
        default:
            return "The button says Copy, and the button says Docs."
        }
    }

    public static func known(copy: String, docs: String) -> Bool {
        pairs.contains("\(copy)|\(docs)")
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

public struct InstallButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Install, then the two facts.
    public static func plan(copy: String, docs: String) -> InstallButtonDraw {
        guard InstallButtonAsk.known(copy: copy, docs: docs) else { return make(lines: ["Can't"]) }
        return make(lines: ["Copy: \(copy)", "Docs: \(docs)"])
    }

    /// The short line beside the bolt. The first beat says Install.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Install" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Install"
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

    private static func make(lines: [String]) -> InstallButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Install"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return InstallButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
