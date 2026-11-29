import Foundation

/// A spoken check of the Polyglot banners, and the cards drawn while Zeus answers it.
///
/// A language pack can be clear, needed, or downloading. A notice can be absent, plain, or able to open Settings.
/// The language names and the notice words stay unspoken. Nothing is downloaded or started.
public enum PolyglotBannerAsk {
    public static let unread = "I can't read the Polyglot banners."
    public static let packs = ["Clear", "Needed", "Loading"]
    public static let notes = ["None", "Plain", "Settings"]

    /// True for a direct ask about the banners. Live translation and the setup stay off this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["does", "polyglot", "need", "a", "language", "pack"], ["is", "polyglot", "downloading", "a", "language", "pack"],
             ["polyglot", "banner", "settings"], ["how", "is", "the", "polyglot", "banner", "set"],
             ["does", "polyglot", "have", "a", "notice"], ["can", "the", "polyglot", "notice", "open", "settings"]:
            return true
        default:
            return false
        }
    }

    /// A known pack banner and a known notice use that sentence. Anything else is unread.
    public static func line(pack: String, note: String) -> String {
        guard known(pack: pack, note: note) else { return unread }
        switch (pack, note) {
        case ("Clear", "None"):
            return "Polyglot has no banner."
        case ("Needed", "None"):
            return "Polyglot needs a language pack."
        case ("Loading", "None"):
            return "Polyglot is downloading a language pack."
        case ("Clear", "Plain"):
            return "Polyglot has a notice."
        case ("Needed", "Plain"):
            return "Polyglot needs a language pack, and it has a notice."
        case ("Loading", "Plain"):
            return "Polyglot is downloading a language pack, and it has a notice."
        case ("Clear", "Settings"):
            return "Polyglot has a notice, and it can open Settings."
        case ("Needed", "Settings"):
            return "Polyglot needs a language pack, and the notice can open Settings."
        default:
            return "Polyglot is downloading a language pack, and the notice can open Settings."
        }
    }

    public static func known(pack: String, note: String) -> Bool {
        packs.contains(pack) && notes.contains(note)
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

public struct PolyglotBannerDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown banner draws Can't. Otherwise Banner, then the pack and the notice.
    public static func plan(pack: String, note: String) -> PolyglotBannerDraw {
        guard PolyglotBannerAsk.known(pack: pack, note: note) else { return make(lines: ["Can't"]) }
        return make(lines: ["Pack: \(pack)", "Note: \(note)"])
    }

    /// The short line beside the bolt. The first beat says Banner.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Banner" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Banner"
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

    private static func make(lines: [String]) -> PolyglotBannerDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Banner"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PolyglotBannerDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
