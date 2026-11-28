import Foundation

/// A spoken check of the About You buttons, and the cards drawn while Zeus answers it.
///
/// The footer follows the step: Not Now and Get Started, Skip or Continue, Don't Save and Save Note, or Done.
/// Back sits beside the middle steps. Show in Finder sits beside Done after a note is written.
/// The name and the folder stay unspoken. Nothing is saved or skipped.
public enum YouButtonAsk {
    public static let unread = "I can't read the about you button."
    public static let faces = ["Away", "Start", "Skip", "Go", "Dim", "Save", "Soft", "Done", "Filed"]
    public static let backs = ["Away", "Hidden", "Shown"]

    /// Pairs the flow can actually draw. Back is off the first step and the last.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Start|Hidden",
        "Skip|Shown",
        "Go|Shown",
        "Dim|Shown",
        "Save|Shown",
        "Soft|Shown",
        "Done|Hidden",
        "Filed|Hidden",
    ]

    /// True for a direct ask about those buttons. Whether a name is saved stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "about", "you", "button", "say"],
             ["does", "the", "about", "you", "button", "say", "get", "started"],
             ["about", "you", "button", "settings"],
             ["how", "is", "the", "about", "you", "button", "set"],
             ["does", "the", "about", "you", "button", "say", "save", "note"],
             ["is", "the", "about", "you", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the flow can show uses that sentence. Anything else is unread.
    public static func line(face: String, back: String) -> String {
        guard known(face: face, back: back) else { return unread }
        switch (face, back) {
        case ("Away", "Away"):
            return "The about you buttons are hidden."
        case ("Start", "Hidden"):
            return "The buttons say Not Now and Get Started, and Back is hidden."
        case ("Skip", "Shown"):
            return "The button says Skip, and Back is beside it."
        case ("Go", "Shown"):
            return "The button says Continue, and Back is beside it."
        case ("Dim", "Shown"):
            return "Continue is dim, and Back is beside it."
        case ("Save", "Shown"):
            return "The buttons say Don't Save and Save Note, and Back is beside it."
        case ("Soft", "Shown"):
            return "Don't Save is beside Back, and Save Note is dim."
        case ("Done", "Hidden"):
            return "The button says Done, and Back is hidden."
        case ("Filed", "Hidden"):
            return "The buttons say Done and Show in Finder, and Back is hidden."
        default:
            return unread
        }
    }

    public static func known(face: String, back: String) -> Bool {
        pairs.contains("\(face)|\(back)")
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

public struct YouButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise You, then the two facts.
    public static func plan(face: String, back: String) -> YouButtonDraw {
        guard YouButtonAsk.known(face: face, back: back) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Back: \(back)"])
    }

    /// The short line beside the bolt. The first beat says You.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "You" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "You"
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

    private static func make(lines: [String]) -> YouButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "You"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return YouButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
