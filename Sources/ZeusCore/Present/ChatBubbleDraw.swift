import Foundation

/// A spoken check of a chat message menu, and the cards drawn while Zeus answers it.
///
/// Off the transcript, Make Sticky and Save to Brain are hidden. A message with text that did not
/// fail says both. An empty line or a failed reply has no menu. The words stay unspoken.
/// Nothing is saved or stuck.
public enum ChatBubbleAsk {
    public static let unread = "I can't read the chat message menu."
    public static let sees = ["Away", "Quiet", "Some", "All"]
    public static let fails = ["Hidden", "Here"]

    /// True for a direct ask about that menu. The pin menu and the shelf file menu stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "a", "chat", "message", "menu", "say"], ["is", "make", "sticky", "on", "a", "chat", "message"],
             ["chat", "message", "menu", "settings"], ["how", "is", "the", "chat", "message", "menu", "set"],
             ["is", "save", "to", "brain", "on", "a", "chat", "message"], ["is", "a", "failed", "chat", "missing", "make", "sticky"]:
            return true
        default:
            return false
        }
    }

    /// A menu the transcript can draw uses that sentence. Anything else is unread.
    public static func line(see: String, fail: String) -> String {
        guard known(see: see, fail: fail) else { return unread }
        switch see {
        case "Away":
            return "The chat transcript is not up, so Make Sticky and Save to Brain are hidden."
        case "Quiet":
            return fail == "Here"
                ? "The messages that failed have no menu, and no message says Make Sticky."
                : "No chat message can be saved, so Make Sticky and Save to Brain are hidden."
        case "All":
            return "Every message says Make Sticky and Save to Brain."
        default:
            return fail == "Here"
                ? "Some messages say Make Sticky and Save to Brain, and a failed message has no menu."
                : "Some messages say Make Sticky and Save to Brain."
        }
    }

    public static func known(see: String, fail: String) -> Bool {
        guard sees.contains(see), fails.contains(fail) else { return false }
        if see == "Away" || see == "All" { return fail == "Hidden" }
        return true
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

public struct ChatBubbleDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Every message saved while one failed draws Can't. Otherwise Bubble, then the two facts.
    public static func plan(see: String, fail: String) -> ChatBubbleDraw {
        guard ChatBubbleAsk.known(see: see, fail: fail) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Fail: \(fail)"])
    }

    /// The short line beside the bolt. The first beat says Bubble.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Bubble" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Bubble"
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

    private static func make(lines: [String]) -> ChatBubbleDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Bubble"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ChatBubbleDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
