import Foundation

/// A spoken check of the prompter setup buttons, and the cards drawn while Zeus answers it.
///
/// While the prompter is rolling, Start and Follow my voice on the setup page are hidden.
/// On the setup page, Start is dim when the script is empty and ready when it has blocks.
/// Follow my voice is on or off on its own. The script stays unspoken. Nothing is started.
public enum PrompterStartAsk {
    public static let unread = "I can't read the prompter start button."
    public static let sees = ["Live", "Setup"]
    public static let starts = ["Hidden", "Dim", "Ready"]
    public static let hears = ["Hidden", "On", "Off"]

    /// True for a direct ask about Start. The rolling pause button and the switches list are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "prompter", "start", "button", "say"], ["is", "the", "prompter", "start", "button", "dim"],
             ["prompter", "start", "button", "settings"], ["how", "is", "the", "prompter", "start", "button", "set"],
             ["is", "follow", "my", "voice", "on", "the", "prompter", "setup"], ["are", "edit", "and", "paste", "on", "the", "prompter", "page"]:
            return true
        default:
            return false
        }
    }

    /// A setup page the prompter can draw uses that sentence. Anything else is unread.
    public static func line(see: String, start: String, hear: String) -> String {
        guard known(see: see, start: start, hear: hear) else { return unread }
        if see == "Live" { return "The prompter is rolling, so Start and Follow my voice are hidden." }
        let button = start == "Dim" ? "Start is dim" : "Start is ready"
        let voice = hear == "On" ? "Follow my voice is on" : "Follow my voice is off"
        return "\(button), and \(voice). Edit, Paste, Window, and Slides are on the page."
    }

    public static func known(see: String, start: String, hear: String) -> Bool {
        guard sees.contains(see), starts.contains(start), hears.contains(hear) else { return false }
        if see == "Live" { return start == "Hidden" && hear == "Hidden" }
        return (start == "Dim" || start == "Ready") && (hear == "On" || hear == "Off")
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

public struct PrompterStartDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Start on the rolling page with a dim word draws Can't. Otherwise Start, then the three facts.
    public static func plan(see: String, start: String, hear: String) -> PrompterStartDraw {
        guard PrompterStartAsk.known(see: see, start: start, hear: hear) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Start: \(start)", "Hear: \(hear)"])
    }

    /// The short line beside the bolt. The first beat says Start.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Start" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Start"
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

    private static func make(lines: [String]) -> PrompterStartDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Start"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return PrompterStartDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
