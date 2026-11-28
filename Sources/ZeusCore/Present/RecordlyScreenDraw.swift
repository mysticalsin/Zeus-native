import Foundation

/// A spoken check of the Recordly screen, and the cards drawn while Zeus answers it.
///
/// Capture, the editor, or a finish that failed, and whether a recording is open.
/// A live recording clock, the source, and the export stay their own asks. Nothing is started.
public enum RecordlyScreenAsk {
    public static let unread = "I can't read the Recordly screen."
    public static let screens = ["Capture", "Editor", "Failed"]
    public static let reels = ["None", "Saved"]

    /// True for a direct ask about the Recordly screen. A live recording is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["which", "recordly", "screen", "is", "open"], ["is", "recordly", "in", "the", "editor"],
             ["is", "a", "recording", "open", "in", "recordly"], ["recordly", "screen", "settings"],
             ["how", "is", "the", "recordly", "screen", "set"], ["is", "the", "recordly", "editor", "open"]:
            return true
        default:
            return false
        }
    }

    /// The editor only when a recording is open. Capture and a failed finish can be either.
    public static func line(screen: String, reel: String) -> String {
        guard known(screen: screen, reel: reel) else { return unread }
        let open = reel == "Saved" ? "a recording is open" : "no recording is open"
        switch screen {
        case "Capture": return "Recordly is on the capture screen, and \(open)."
        case "Editor": return "Recordly is in the editor, and a recording is open."
        case "Failed":
            return reel == "Saved"
                ? "Recordly could not finish, and a recording is still open."
                : "Recordly could not finish, and no recording is open."
        default: return unread
        }
    }

    public static func known(screen: String, reel: String) -> Bool {
        guard screens.contains(screen), reels.contains(reel) else { return false }
        return screen != "Editor" || reel == "Saved"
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

public struct RecordlyScreenDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An editor with no recording draws Can't. Otherwise Stage, then the screen and the recording.
    public static func plan(screen: String, reel: String) -> RecordlyScreenDraw {
        guard RecordlyScreenAsk.known(screen: screen, reel: reel) else { return make(lines: ["Can't"]) }
        return make(lines: ["Screen: \(screen)", "Reel: \(reel)"])
    }

    /// The short line beside the bolt. The first beat says Stage.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Stage" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Stage"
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

    private static func make(lines: [String]) -> RecordlyScreenDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Stage"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RecordlyScreenDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
