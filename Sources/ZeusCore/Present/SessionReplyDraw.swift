import Foundation

/// A spoken check of a session reply, and the cards drawn while Zeus answers it.
///
/// Whether a running session's reply is open, whether a reply is typed, and whether it is sending.
/// The words, the agent, and the project stay off the card. Nothing is sent.
public enum SessionReplyAsk {
    public static let unread = "I can't read the session reply."
    public static let panes = ["Open", "Hidden"]
    public static let lines = ["Empty", "Typed", "Hidden"]
    public static let sends = ["Ready", "Sending", "Hidden"]

    /// True for a direct ask about the session reply. A new chat is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "a", "session", "reply", "open"], ["is", "the", "session", "reply", "empty"],
             ["session", "reply", "settings"], ["is", "a", "reply", "typed", "for", "the", "session"],
             ["how", "is", "the", "session", "reply", "set"], ["is", "the", "session", "reply", "sending"]:
            return true
        default:
            return false
        }
    }

    /// A hidden reply has no field. An open reply is empty or typed, and ready or sending.
    public static func line(pane: String, line: String, send: String) -> String {
        guard known(pane: pane, line: line, send: send) else { return unread }
        if pane == "Hidden" { return "No session reply is open." }
        let draft = line == "Typed" ? "a reply is typed" : "the reply is empty"
        let busy = send == "Sending" ? "it is sending" : "it is not sending"
        return "A session reply is open, \(draft), and \(busy)."
    }

    public static func known(pane: String, line: String, send: String) -> Bool {
        guard panes.contains(pane), lines.contains(line), sends.contains(send) else { return false }
        if pane == "Hidden" { return line == "Hidden" && send == "Hidden" }
        return line != "Hidden" && send != "Hidden"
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

public struct SessionReplyDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A hidden reply that still shows a field, or an open reply with a hidden field, draws Can't.
    public static func plan(pane: String, line: String, send: String) -> SessionReplyDraw {
        guard SessionReplyAsk.known(pane: pane, line: line, send: send) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pane: \(pane)", "Line: \(line)", "Send: \(send)"])
    }

    /// The short line beside the bolt. The first beat says Reply.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Reply" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Reply"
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

    private static func make(lines: [String]) -> SessionReplyDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Reply"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return SessionReplyDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
