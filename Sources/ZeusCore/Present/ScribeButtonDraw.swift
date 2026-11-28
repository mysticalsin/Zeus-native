import Foundation

/// A spoken check of the Scribe notice buttons, and the cards drawn while Zeus answers it.
///
/// With no notice, the buttons are hidden. The front notice says Retry save and Discard meeting,
/// Keep meeting and Discard meeting, Try again and Dismiss, or Dismiss alone. Another notice may
/// be waiting behind it. The warning words stay unspoken. Nothing is dismissed, retried, or discarded.
public enum ScribeButtonAsk {
    public static let unread = "I can't read the Scribe notice buttons."
    public static let faces = ["Clear", "Up"]
    public static let acts = ["Hidden", "Save", "Ask", "Retry", "Close"]
    public static let mores = ["Hidden", "Only", "Waiting"]

    /// True for a direct ask about those buttons. The notice kind is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "scribe", "notice", "button", "say"], ["is", "dismiss", "on", "the", "scribe", "notice"],
             ["scribe", "notice", "button", "settings"], ["how", "is", "the", "scribe", "notice", "button", "set"],
             ["does", "the", "scribe", "notice", "say", "try", "again"], ["does", "the", "scribe", "notice", "say", "keep", "meeting"]:
            return true
        default:
            return false
        }
    }

    /// A notice the page can show uses that sentence. Anything else is unread.
    public static func line(face: String, act: String, more: String) -> String {
        guard known(face: face, act: act, more: more) else { return unread }
        if face == "Clear" { return "Scribe has no storage notice, so those buttons are hidden." }
        let buttons: String
        switch act {
        case "Save": buttons = "The notice says Retry save and Discard meeting"
        case "Ask": buttons = "The notice says Keep meeting and Discard meeting"
        case "Retry": buttons = "The notice says Try again and Dismiss"
        default: buttons = "The notice says Dismiss"
        }
        if more == "Waiting" { return "\(buttons), and another notice is waiting." }
        return "\(buttons)."
    }

    public static func known(face: String, act: String, more: String) -> Bool {
        guard faces.contains(face), acts.contains(act), mores.contains(more) else { return false }
        if face == "Clear" { return act == "Hidden" && more == "Hidden" }
        return (act == "Save" || act == "Ask" || act == "Retry" || act == "Close") && (more == "Only" || more == "Waiting")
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

public struct ScribeButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Buttons on a clear page with an action draw Can't. Otherwise Buttons, then the three facts.
    public static func plan(face: String, act: String, more: String) -> ScribeButtonDraw {
        guard ScribeButtonAsk.known(face: face, act: act, more: more) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face: \(face)", "Act: \(act)", "More: \(more)"])
    }

    /// The short line beside the bolt. The first beat says Buttons.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Buttons" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Buttons"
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

    private static func make(lines: [String]) -> ScribeButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Buttons"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ScribeButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
