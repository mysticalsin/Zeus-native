import Foundation

/// A spoken check of the script preview, and the cards drawn while Zeus answers it.
///
/// How many blocks the script has, and whether the idle preview fits every one.
/// While the prompter is open, every block is on screen. The words and the cues stay their own asks.
/// Nothing starts rolling.
public enum ScriptPreviewAsk {
    public static let unread = "I can't read the script preview."
    public static let screens = ["Preview", "Full"]
    public static let fits = ["All", "Some"]
    /// The idle preview draws at most this many blocks.
    public static let shown = 12

    /// True for a direct ask about the preview. The word count is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "blocks", "are", "in", "the", "script"], ["does", "the", "script", "preview", "fit"],
             ["script", "block", "settings"], ["is", "the", "script", "preview", "cut", "off"],
             ["how", "is", "the", "script", "preview", "set"], ["are", "there", "more", "script", "blocks", "than", "the", "preview"]:
            return true
        default:
            return false
        }
    }

    /// An idle preview fits at most twelve blocks. An open prompter keeps every block on screen.
    public static func line(screen: String, blocks: String, fit: String) -> String {
        guard known(screen: screen, blocks: blocks, fit: fit), let count = Int(blocks) else { return unread }
        if screen == "Full" {
            if count == 0 { return "The full script is on screen, and it has no blocks." }
            if count == 1 { return "The full script is on screen, and it has 1 block." }
            return "The full script is on screen, and it has \(count) blocks."
        }
        if count == 0 { return "The script preview has no blocks." }
        if fit == "All" {
            return count == 1 ? "The script preview has 1 block, and it fits." : "The script preview has \(count) blocks, and all of them fit."
        }
        return "The script has \(count) blocks, and the preview fits \(shown) of them."
    }

    public static func known(screen: String, blocks: String, fit: String) -> Bool {
        guard screens.contains(screen), fits.contains(fit), let count = number(blocks) else { return false }
        if screen == "Full" { return fit == "All" }
        return count > shown ? fit == "Some" : fit == "All"
    }

    private static func number(_ value: String) -> Int? {
        guard let number = Int(value), (0...999).contains(number), String(number) == value else { return nil }
        return number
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

public struct ScriptPreviewDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A fit that does not match the screen draws Can't.
    public static func plan(screen: String, blocks: String, fit: String) -> ScriptPreviewDraw {
        guard ScriptPreviewAsk.known(screen: screen, blocks: blocks, fit: fit) else { return make(lines: ["Can't"]) }
        return make(lines: ["Screen: \(screen)", "Blocks: \(blocks)", "Fit: \(fit)"])
    }

    /// The short line beside the bolt. The first beat says Script.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Script" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Script"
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

    private static func make(lines: [String]) -> ScriptPreviewDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Script"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScriptPreviewDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
