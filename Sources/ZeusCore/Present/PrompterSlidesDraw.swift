import Foundation

/// A spoken check of the prompter slides menu, and the cards drawn while Zeus answers it.
///
/// A closed window hides the menu. An open window says Follow slides, or Stop following slides
/// once a deck is on screen. Rec says Rec until a camera recording is going, then Stop recording.
/// The script stays unspoken. Nothing follows slides or starts a recording.
public enum PrompterSlidesAsk {
    public static let unread = "I can't read the prompter slides menu."
    public static let menus = ["Hidden", "Follow", "Stop"]
    public static let recs = ["Hidden", "Rec", "Live"]

    /// True for a direct ask about that menu. The play button and the setup page stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "prompter", "slides", "menu", "say"], ["is", "stop", "following", "slides", "on", "the", "prompter", "menu"],
             ["prompter", "slides", "menu", "settings"], ["how", "is", "the", "prompter", "slides", "menu", "set"],
             ["does", "the", "prompter", "rec", "button", "say", "stop"], ["is", "follow", "slides", "on", "the", "prompter", "menu"]:
            return true
        default:
            return false
        }
    }

    /// A menu the window can show uses that sentence. Anything else is unread.
    public static func line(menu: String, rec: String) -> String {
        guard known(menu: menu, rec: rec) else { return unread }
        if menu == "Hidden" { return "The prompter window is closed, so Follow slides and Rec are hidden." }
        let slides = menu == "Stop" ? "Stop following slides" : "Follow slides"
        let button = rec == "Live" ? "Stop recording" : "Rec"
        return "The menu says \(slides), and the button says \(button)."
    }

    public static func known(menu: String, rec: String) -> Bool {
        guard menus.contains(menu), recs.contains(rec) else { return false }
        if menu == "Hidden" { return rec == "Hidden" }
        return rec == "Rec" || rec == "Live"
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

public struct PrompterSlidesDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A closed window that is still recording draws Can't. Otherwise Slides, then the two facts.
    public static func plan(menu: String, rec: String) -> PrompterSlidesDraw {
        guard PrompterSlidesAsk.known(menu: menu, rec: rec) else { return make(lines: ["Can't"]) }
        return make(lines: ["Menu: \(menu)", "Rec: \(rec)"])
    }

    /// The short line beside the bolt. The first beat says Slides.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Slides" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Slides"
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

    private static func make(lines: [String]) -> PrompterSlidesDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Slides"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PrompterSlidesDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
