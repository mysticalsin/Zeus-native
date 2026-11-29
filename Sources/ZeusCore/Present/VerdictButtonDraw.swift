import Foundation

/// A spoken check of the approval buttons, and the cards drawn while Zeus answers it.
///
/// A plain card says Deny and Approve. Allow this whole chat sits with them only while the
/// whole chat can be trusted. A plan says Keep Planning and Approve Plan. A question says
/// Answer in Terminal, and Send Answers when more than one answer is waiting. Nothing is approved.
public enum VerdictButtonAsk {
    public static let unread = "I can't read the approval button."
    public static let kinds = ["Away", "Both", "Deny", "Plan", "Quiz", "Wait", "Send"]
    public static let chats = ["Away", "Hidden", "Shown"]

    /// Pairs the card can actually draw. Allow this whole chat sits only with Deny and Approve.
    private static let pairs: Set<String> = [
        "Away|Away",
        "Both|Hidden",
        "Both|Shown",
        "Deny|Hidden",
        "Plan|Hidden",
        "Quiz|Hidden",
        "Wait|Hidden",
        "Send|Hidden",
    ]

    /// True for a direct ask about those buttons. Whether an approval is waiting stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "approval", "button", "say"],
             ["does", "the", "approval", "button", "say", "approve"],
             ["approval", "button", "settings"],
             ["how", "is", "the", "approval", "button", "set"],
             ["does", "the", "approval", "button", "say", "allow", "this", "whole", "chat"],
             ["is", "the", "approval", "button", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A pair the card can show uses that sentence. Anything else is unread.
    public static func line(kind: String, chat: String) -> String {
        guard known(kind: kind, chat: chat) else { return unread }
        if kind == "Away" { return "The approval buttons are hidden." }
        switch kind {
        case "Both":
            return chat == "Shown"
                ? "The buttons say Deny and Approve, and the button says Allow this whole chat."
                : "The buttons say Deny and Approve. Allow this whole chat is hidden."
        case "Deny":
            return "The button says Deny. Approve is hidden."
        case "Plan":
            return "The buttons say Edit in Terminal, Keep Planning, and Approve Plan."
        case "Quiz":
            return "The button says Answer in Terminal."
        case "Wait":
            return "The button says Answer in Terminal, and Send Answers is dim."
        default:
            return "The button says Answer in Terminal, and the button says Send Answers."
        }
    }

    public static func known(kind: String, chat: String) -> Bool {
        pairs.contains("\(kind)|\(chat)")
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

public struct VerdictButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Verdict, then the two facts.
    public static func plan(kind: String, chat: String) -> VerdictButtonDraw {
        guard VerdictButtonAsk.known(kind: kind, chat: chat) else { return make(lines: ["Can't"]) }
        return make(lines: ["Kind: \(kind)", "Chat: \(chat)"])
    }

    /// The short line beside the bolt. The first beat says Verdict.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Verdict" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Verdict"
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

    private static func make(lines: [String]) -> VerdictButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Verdict"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return VerdictButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
