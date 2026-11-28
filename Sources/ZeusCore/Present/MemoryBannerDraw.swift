import Foundation

/// A spoken check of the Memory banners, and the cards drawn while Zeus answers it.
///
/// Settings can be unreadable, which puts Reset on the page. Otherwise learning may be paused.
/// A page warning can wait either way. The warning words and page titles stay unspoken.
/// Nothing is reset, learned, or dismissed.
public enum MemoryBannerAsk {
    public static let unread = "I can't read the Memory banners."
    public static let files = ["Clear", "Unread"]
    public static let holds = ["On", "Paused", "Hidden"]
    public static let pages = ["Clear", "Issue"]

    /// True for a direct ask about the banners. Learning's count and the page list are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["could", "memory", "settings", "be", "read"], ["is", "a", "memory", "page", "warning", "waiting"],
             ["memory", "banner", "settings"], ["how", "is", "the", "memory", "banner", "set"],
             ["is", "reset", "on", "the", "memory", "page"], ["is", "the", "memory", "learning", "banner", "up"]:
            return true
        default:
            return false
        }
    }

    /// A banner the page can show uses that sentence. Anything else is unread.
    public static func line(file: String, hold: String, pages: String) -> String {
        guard known(file: file, hold: hold, pages: pages) else { return unread }
        if file == "Unread" {
            return pages == "Issue"
                ? "Memory's settings could not be read, Reset is on the page, and a page warning is waiting."
                : "Memory's settings could not be read, and Reset is on the page."
        }
        let lead = hold == "Paused" ? "Learning is paused" : "Memory has no settings banner"
        let tail = pages == "Issue" ? "a page warning is waiting" : "the pages read cleanly"
        return "\(lead), and \(tail)."
    }

    public static func known(file: String, hold: String, pages: String) -> Bool {
        guard files.contains(file), holds.contains(hold), Self.pages.contains(pages) else { return false }
        if file == "Unread" { return hold == "Hidden" }
        return hold == "On" || hold == "Paused"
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

public struct MemoryBannerDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A paused line while settings are unreadable draws Can't. Otherwise Banner, then the three facts.
    public static func plan(file: String, hold: String, pages: String) -> MemoryBannerDraw {
        guard MemoryBannerAsk.known(file: file, hold: hold, pages: pages) else { return make(lines: ["Can't"]) }
        return make(lines: ["File: \(file)", "Hold: \(hold)", "Pages: \(pages)"])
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

    private static func make(lines: [String]) -> MemoryBannerDraw {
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
        return MemoryBannerDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
