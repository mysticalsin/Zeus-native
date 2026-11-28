import Foundation

/// A spoken check of the account buttons, and the cards drawn while Zeus answers it.
///
/// Sign out is hidden until a key is saved. Then it says Sign out, or Press again.
/// Each key button says Remove, or Save. Save is dim while that field is empty.
/// Sign in stays dim. The keys stay unspoken. Nothing is saved or removed.
public enum AccountButtonAsk {
    public static let unread = "I can't read the account buttons."
    public static let faces = ["Hidden", "Out", "Press"]
    public static let keys = ["Dim", "Ready", "Mixed", "Remove"]

    /// True for a direct ask about those buttons. Who answers and the chat model stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "account", "button", "say"], ["does", "the", "account", "button", "say", "sign", "out"],
             ["account", "button", "settings"], ["how", "is", "the", "account", "button", "set"],
             ["do", "the", "key", "buttons", "say", "remove"], ["is", "sign", "out", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the account page can show uses that sentence. Anything else is unread.
    public static func line(face: String, keys: String) -> String {
        guard known(face: face, keys: keys) else { return unread }
        return "\(faceLine(face)), \(keyLine(keys)), and Sign in stays dim."
    }

    public static func known(face: String, keys: String) -> Bool {
        guard faces.contains(face), self.keys.contains(keys) else { return false }
        switch face {
        case "Hidden": return keys != "Remove"
        default: return keys == "Remove" || keys == "Mixed"
        }
    }

    private static func faceLine(_ face: String) -> String {
        switch face {
        case "Out": "The button says Sign out"
        case "Press": "The button says Press again"
        default: "Sign out is hidden"
        }
    }

    private static func keyLine(_ keys: String) -> String {
        switch keys {
        case "Remove": "and every key button says Remove"
        case "Ready": "and every key button says Save"
        case "Dim": "and every key button says Save and is dim"
        default: "and the key buttons are mixed"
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

public struct AccountButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Sign out with every Save dim draws Can't. Otherwise Account, then the two facts.
    public static func plan(face: String, keys: String) -> AccountButtonDraw {
        guard AccountButtonAsk.known(face: face, keys: keys) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Keys: \(keys)"])
    }

    /// The short line beside the bolt. The first beat says Account.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Account" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Account"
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

    private static func make(lines: [String]) -> AccountButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Account"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AccountButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
