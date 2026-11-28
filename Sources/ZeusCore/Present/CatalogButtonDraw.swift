import Foundation

/// A spoken check of the voice catalog buttons, and the cards drawn while Zeus answers it.
///
/// Load voices is on the page when an ElevenLabs key is saved and the list is empty. A saved list
/// has no Load button. Preview, Loading, or Stop sits on an OpenAI or Gemini voice. Nothing is loaded or played.
public enum CatalogButtonAsk {
    public static let unread = "I can't read the voice preview button."
    public static let lists = ["Hidden", "Load", "Busy", "Menu"]
    public static let hears = ["Hidden", "Preview", "Loading", "Stop"]

    /// True for a direct ask about those buttons. The test voice and the chosen voice stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "voice", "preview", "button", "say"],
             ["does", "the", "voice", "preview", "button", "say", "stop"],
             ["voice", "preview", "button", "settings"],
             ["how", "is", "the", "voice", "preview", "button", "set"],
             ["does", "the", "voice", "page", "say", "load", "voices"],
             ["is", "the", "voice", "preview", "button", "loading"]:
            return true
        default:
            return false
        }
    }

    /// A pair the voice page can show uses that sentence. Anything else is unread.
    public static func line(list: String, hear: String) -> String {
        guard known(list: list, hear: hear) else { return unread }
        return "\(listWord(list)), and \(hearWord(hear))."
    }

    public static func known(list: String, hear: String) -> Bool {
        lists.contains(list) && hears.contains(hear)
    }

    private static func listWord(_ list: String) -> String {
        switch list {
        case "Load": "The button says Load voices"
        case "Busy": "Voices are loading"
        case "Menu": "The voice list is open"
        default: "Load voices is hidden"
        }
    }

    private static func hearWord(_ hear: String) -> String {
        switch hear {
        case "Preview": "a preview button says Preview"
        case "Loading": "a preview button says Loading"
        case "Stop": "a preview button says Stop"
        default: "the preview button is hidden"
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

public struct CatalogButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Pick, then the two facts.
    public static func plan(list: String, hear: String) -> CatalogButtonDraw {
        guard CatalogButtonAsk.known(list: list, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["List: \(list)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Pick.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Pick" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Pick"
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

    private static func make(lines: [String]) -> CatalogButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Pick"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return CatalogButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
