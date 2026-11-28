import Foundation

/// A spoken check of Transcribe a file and the history Copy button, and the cards drawn while Zeus answers it.
///
/// Transcribe a file stays on the page while dictation is ready, going, or unfinished. Copy is hidden
/// when nothing is saved, on every saved dictation when they all fit, and only on the visible rows
/// when the history is cut. The words stay unspoken. Nothing is transcribed or copied.
public enum DictationCopyAsk {
    public static let unread = "I can't read the dictation file button."
    public static let hears = ["Idle", "Live", "Fail"]
    public static let copies = ["Hidden", "All", "Cut"]

    /// True for a direct ask about those buttons. The saved count and the live phase word are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "transcribe", "a", "file", "on", "the", "dictation", "page"], ["is", "copy", "on", "the", "dictation", "history"],
             ["dictation", "file", "button", "settings"], ["how", "is", "the", "dictation", "file", "button", "set"],
             ["is", "copy", "on", "every", "saved", "dictation"], ["is", "dictation", "going", "while", "a", "file", "can", "be", "transcribed"]:
            return true
        default:
            return false
        }
    }

    /// A file button the dictation page can draw uses that sentence. Anything else is unread.
    public static func line(hear: String, copy: String) -> String {
        guard known(hear: hear, copy: copy) else { return unread }
        let lead: String
        switch hear {
        case "Live": lead = "Dictation is going, Transcribe a file is still on the page"
        case "Fail": lead = "Dictation could not finish, Transcribe a file is still on the page"
        default: lead = "Transcribe a file is on the page"
        }
        let rows: String
        switch copy {
        case "All": rows = "Copy is on every saved dictation"
        case "Cut": rows = "Copy is on the rows you can see"
        default: rows = "Copy is hidden"
        }
        return "\(lead), and \(rows)."
    }

    public static func known(hear: String, copy: String) -> Bool {
        hears.contains(hear) && copies.contains(copy)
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

public struct DictationCopyDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise File, then the two facts.
    public static func plan(hear: String, copy: String) -> DictationCopyDraw {
        guard DictationCopyAsk.known(hear: hear, copy: copy) else { return make(lines: ["Can't"]) }
        return make(lines: ["Hear: \(hear)", "Copy: \(copy)"])
    }

    /// The short line beside the bolt. The first beat says File.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "File" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "File"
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

    private static func make(lines: [String]) -> DictationCopyDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "File"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return DictationCopyDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
