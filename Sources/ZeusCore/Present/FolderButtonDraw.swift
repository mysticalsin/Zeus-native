import Foundation

/// A spoken check of the research and Scribe buttons, and the cards drawn while Zeus answers it.
///
/// Choose is always on the research card. Default sits beside it once a folder is chosen.
/// Allow is on the Scribe card only when the microphone is holding an automatic start.
/// A folder path stays unspoken. Nothing is chosen or requested.
public enum FolderButtonAsk {
    public static let unread = "I can't read the research button."
    public static let saves = ["Only", "Both"]
    public static let allows = ["Hidden", "Shown"]

    /// True for a direct ask about those buttons. Research depth and when a meeting starts stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "research", "button", "say"],
             ["does", "the", "research", "button", "say", "default"],
             ["research", "button", "settings"],
             ["how", "is", "the", "research", "button", "set"],
             ["is", "allow", "on", "the", "scribe", "card"],
             ["does", "the", "research", "page", "say", "choose"]:
            return true
        default:
            return false
        }
    }

    /// A pair the features page can show uses that sentence. Anything else is unread.
    public static func line(save: String, allow: String) -> String {
        guard known(save: save, allow: allow) else { return unread }
        let first = save == "Both" ? "The buttons say Choose and Default" : "The button says Choose, and Default is hidden"
        let second = allow == "Shown" ? "Allow is on the Scribe card" : "Allow is hidden"
        return "\(first), and \(second)."
    }

    public static func known(save: String, allow: String) -> Bool {
        saves.contains(save) && allows.contains(allow)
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

public struct FolderButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Folder, then the two facts.
    public static func plan(save: String, allow: String) -> FolderButtonDraw {
        guard FolderButtonAsk.known(save: save, allow: allow) else { return make(lines: ["Can't"]) }
        return make(lines: ["Save: \(save)", "Allow: \(allow)"])
    }

    /// The short line beside the bolt. The first beat says Folder.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Folder" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Folder"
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

    private static func make(lines: [String]) -> FolderButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Folder"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return FolderButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
