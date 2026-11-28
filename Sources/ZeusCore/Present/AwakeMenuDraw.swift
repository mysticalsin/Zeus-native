import Foundation

/// A spoken check of the keep-awake menu, and the cards drawn while Zeus answers it.
///
/// The menu is hidden while a session runs. Otherwise it is for a length or until a clock time,
/// and a length chip, a hand-typed length, or a clock can be on. Nothing is started or stopped.
public enum AwakeMenuAsk {
    public static let unread = "I can't read the keep awake menu."
    public static let sees = ["Menu", "Live"]
    public static let forms = ["For", "Until", "Hidden"]
    public static let picks = ["Half", "Hour", "Two", "Four", "Eight", "Open", "Custom", "Clock", "Blank", "Hidden"]

    /// True for a direct ask about the menu. A running session stays its own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["which", "keep", "awake", "chip", "is", "on"], ["is", "keep", "awake", "set", "for", "a", "length"],
             ["keep", "awake", "menu", "settings"], ["how", "is", "the", "keep", "awake", "menu", "set"],
             ["is", "the", "keep", "awake", "length", "a", "chip"], ["is", "the", "keep", "awake", "menu", "hidden"]:
            return true
        default:
            return false
        }
    }

    /// A menu the page can show uses that sentence. Anything else is unread.
    public static func line(see: String, form: String, pick: String) -> String {
        guard known(see: see, form: form, pick: pick) else { return unread }
        if see == "Live" { return "The keep awake menu is hidden while a session is running." }
        if form == "Until" {
            return pick == "Blank"
                ? "The keep awake menu is until a clock time, and that time still needs a clock."
                : "The keep awake menu is until a clock time."
        }
        return "The keep awake menu is for a length, and \(pickLine(pick))."
    }

    public static func known(see: String, form: String, pick: String) -> Bool {
        guard sees.contains(see), forms.contains(form), picks.contains(pick) else { return false }
        switch (see, form, pick) {
        case ("Live", "Hidden", "Hidden"):
            return true
        case ("Menu", "For", "Half"), ("Menu", "For", "Hour"), ("Menu", "For", "Two"),
             ("Menu", "For", "Four"), ("Menu", "For", "Eight"), ("Menu", "For", "Open"), ("Menu", "For", "Custom"):
            return true
        case ("Menu", "Until", "Clock"), ("Menu", "Until", "Blank"):
            return true
        default:
            return false
        }
    }

    private static func pickLine(_ pick: String) -> String {
        switch pick {
        case "Half": "the 30 minute chip is on"
        case "Hour": "the 1 hour chip is on"
        case "Two": "the 2 hour chip is on"
        case "Four": "the 4 hour chip is on"
        case "Eight": "the 8 hour chip is on"
        case "Open": "the open ended chip is on"
        default: "the time is typed by hand"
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

public struct AwakeMenuDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A chip on an until menu draws Can't. Otherwise Menu, then the three facts.
    public static func plan(see: String, form: String, pick: String) -> AwakeMenuDraw {
        guard AwakeMenuAsk.known(see: see, form: form, pick: pick) else { return make(lines: ["Can't"]) }
        return make(lines: ["See: \(see)", "Form: \(form)", "Pick: \(pick)"])
    }

    /// The short line beside the bolt. The first beat says Menu.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Menu" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Menu"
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

    private static func make(lines: [String]) -> AwakeMenuDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Menu"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return AwakeMenuDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
