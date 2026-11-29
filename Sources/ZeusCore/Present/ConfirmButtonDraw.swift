import Foundation

/// A spoken check of the speaker confirm buttons, and the cards drawn while Zeus answers it.
///
/// Confirm and Not them are on a speaker that still needs a yes. Accept is on a suggested name.
/// The two can be on together. Names stay unspoken. Nothing is confirmed or accepted.
public enum ConfirmButtonAsk {
    public static let unread = "I can't read the confirm button."
    public static let faces = ["Hidden", "Shown"]

    /// True for a direct ask about those buttons. The name editor stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "confirm", "button", "say"],
             ["is", "not", "them", "on", "a", "speaker"],
             ["confirm", "button", "settings"],
             ["how", "is", "the", "confirm", "button", "set"],
             ["is", "accept", "on", "a", "speaker", "row"],
             ["is", "confirm", "hidden", "on", "the", "speaker", "list"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the speaker list can show uses that sentence. Anything else is unread.
    public static func line(confirm: String, accept: String) -> String {
        guard known(confirm: confirm, accept: accept) else { return unread }
        switch (confirm, accept) {
        case ("Hidden", "Hidden"):
            return "Confirm is hidden, and Accept is hidden."
        case ("Shown", "Hidden"):
            return "The button says Confirm, and Not them is beside it. Accept is hidden."
        case ("Hidden", "Shown"):
            return "Confirm is hidden, and a speaker row says Accept."
        default:
            return "The button says Confirm, and Not them is beside it. A speaker row says Accept."
        }
    }

    public static func known(confirm: String, accept: String) -> Bool {
        faces.contains(confirm) && faces.contains(accept)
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

public struct ConfirmButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Confirm, then the two facts.
    public static func plan(confirm: String, accept: String) -> ConfirmButtonDraw {
        guard ConfirmButtonAsk.known(confirm: confirm, accept: accept) else { return make(lines: ["Can't"]) }
        return make(lines: ["Confirm: \(confirm)", "Accept: \(accept)"])
    }

    /// The short line beside the bolt. The first beat says Confirm.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Confirm" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Confirm"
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

    private static func make(lines: [String]) -> ConfirmButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Confirm"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ConfirmButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
