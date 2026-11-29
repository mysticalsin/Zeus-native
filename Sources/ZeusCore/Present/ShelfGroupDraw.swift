import Foundation

/// A spoken check of a shelf stack's menu, and the cards drawn while Zeus answers it.
///
/// With no stack, Open stack and Ungroup are hidden. A stack says Open stack, Save, and Ungroup.
/// Fling to is on that menu only while Fling is on. Names stay unspoken. Nothing is opened or sent.
public enum ShelfGroupAsk {
    public static let unread = "I can't read the shelf stack menu."
    public static let faces = ["None", "Here"]
    public static let sends = ["Hidden", "Off", "On"]

    /// True for a direct ask about the stack menu. Loose-file AirDrop and the stack count are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "a", "shelf", "stack", "say"], ["is", "ungroup", "on", "a", "shelf", "stack"],
             ["shelf", "stack", "button", "settings"], ["how", "is", "the", "shelf", "stack", "button", "set"],
             ["is", "fling", "to", "on", "a", "shelf", "stack"], ["is", "open", "stack", "on", "the", "shelf"]:
            return true
        default:
            return false
        }
    }

    /// A stack menu the shelf can draw uses that sentence. Anything else is unread.
    public static func line(face: String, send: String) -> String {
        guard known(face: face, send: send) else { return unread }
        if face == "None" { return "The shelf has no stack, so Open stack and Ungroup are hidden." }
        if send == "On" { return "Each stack says Open stack, Fling to, Save, and Ungroup." }
        return "Each stack says Open stack, Save, and Ungroup."
    }

    public static func known(face: String, send: String) -> Bool {
        guard faces.contains(face), sends.contains(send) else { return false }
        if face == "None" { return send == "Hidden" }
        return send == "Off" || send == "On"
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

public struct ShelfGroupDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A missing stack with Fling filled draws Can't. Otherwise Group, then the two facts.
    public static func plan(face: String, send: String) -> ShelfGroupDraw {
        guard ShelfGroupAsk.known(face: face, send: send) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Send: \(send)"])
    }

    /// The short line beside the bolt. The first beat says Group.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Group" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Group"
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

    private static func make(lines: [String]) -> ShelfGroupDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Group"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ShelfGroupDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
