import Foundation

/// A spoken check of a waiting approval, and the cards drawn while Zeus answers it.
///
/// Nothing is waiting, or a card is waiting. The card is marked danger or not, and it may be
/// counting down or able to allow the whole chat. The command, the agent, and the project stay unspoken.
/// Nothing is approved or denied.
public enum ApprovalCardAsk {
    public static let unread = "I can't read the approval card."
    public static let waits = ["None", "Waiting"]
    public static let risks = ["Hidden", "Plain", "Danger"]
    public static let extras = ["Hidden", "Buttons", "Clock", "Chat", "Both"]

    /// True for a direct ask about a waiting approval. A verdict already given is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "an", "approval", "waiting"], ["is", "the", "approval", "marked", "danger"],
             ["approval", "card", "settings"], ["how", "is", "the", "approval", "card", "set"],
             ["can", "this", "whole", "chat", "be", "allowed"], ["is", "the", "approval", "counting", "down"]:
            return true
        default:
            return false
        }
    }

    /// None hides the card. A waiting card names the danger mark and what else is on it.
    public static func line(wait: String, risk: String, extra: String) -> String {
        guard known(wait: wait, risk: risk, extra: extra) else { return unread }
        if wait == "None" { return "No approval is waiting." }
        let danger = risk == "Danger" ? "it is marked danger" : "it is not marked danger"
        return "An approval is waiting, \(danger), and \(extraLine(extra))."
    }

    public static func known(wait: String, risk: String, extra: String) -> Bool {
        switch wait {
        case "None":
            return risk == "Hidden" && extra == "Hidden"
        case "Waiting":
            return (risk == "Plain" || risk == "Danger") && ["Buttons", "Clock", "Chat", "Both"].contains(extra)
        default:
            return false
        }
    }

    private static func extraLine(_ extra: String) -> String {
        switch extra {
        case "Clock": "the card is counting down"
        case "Chat": "the card can allow this whole chat"
        case "Both": "the card is counting down, and it can allow this whole chat"
        default: "the card has Approve and Deny"
        }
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

public struct ApprovalCardDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A danger mark with nothing waiting draws Can't.
    public static func plan(wait: String, risk: String, extra: String) -> ApprovalCardDraw {
        guard ApprovalCardAsk.known(wait: wait, risk: risk, extra: extra) else { return make(lines: ["Can't"]) }
        return make(lines: ["Wait: \(wait)", "Risk: \(risk)", "Extra: \(extra)"])
    }

    /// The short line beside the bolt. The first beat says Ask.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Ask" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Ask"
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

    private static func make(lines: [String]) -> ApprovalCardDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Ask"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ApprovalCardDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
