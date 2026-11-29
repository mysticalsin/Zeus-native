import Foundation

/// A spoken check of the Beamer card buttons, and the cards drawn while Zeus answers it.
///
/// The card says Install Beamer, Start Beamer with Open window beside it, or Machines panel.
/// Allow sits on the page only while Beamer needs Accessibility. Switch to is ready, dim, or
/// hidden, and only once Beamer is ready. Machine names stay unspoken. Nothing is installed or started.
public enum BeamButtonAsk {
    public static let unread = "I can't read the Beamer card button."
    public static let leads = ["Install", "Soft", "Start", "Held", "Ask", "Wait", "Panel", "Quiet"]
    public static let swaps = ["Hidden", "Shown", "Dim"]

    /// True for a direct ask about that card. The pause button and the Continuity tab stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "beamer", "card", "button", "say"],
             ["does", "the", "beamer", "card", "say", "install", "beamer"],
             ["beamer", "card", "button", "settings"],
             ["how", "is", "the", "beamer", "card", "button", "set"],
             ["is", "switch", "to", "on", "the", "beamer", "card"],
             ["is", "the", "beamer", "card", "button", "dim"]:
            return true
        default:
            return false
        }
    }

    /// A button pair the Beamer card can show uses that sentence. Anything else is unread.
    public static func line(lead: String, swap: String) -> String {
        guard known(lead: lead, swap: swap) else { return unread }
        switch lead {
        case "Install": return "The Beamer card says Install Beamer."
        case "Soft": return "The Beamer card says Install Beamer, and it is dim."
        case "Start": return "The Beamer card says Start Beamer, and Open window is beside it."
        case "Held": return "The Beamer card says Start Beamer, and Open window is beside it, and both are dim."
        case "Ask": return "The Beamer card says Machines panel, and Allow is on the page."
        case "Wait": return "The Beamer card says Machines panel, and it is dim, and Allow is on the page."
        case "Panel":
            return swap == "Shown"
                ? "The Beamer card says Machines panel, and Switch to is ready."
                : "The Beamer card says Machines panel, and Switch to is hidden."
        default:
            return swap == "Dim"
                ? "The Beamer card says Machines panel, and it is dim, and Switch to is dim."
                : "The Beamer card says Machines panel, and it is dim, and Switch to is hidden."
        }
    }

    public static func known(lead: String, swap: String) -> Bool {
        guard leads.contains(lead), swaps.contains(swap) else { return false }
        switch lead {
        case "Panel": return swap == "Hidden" || swap == "Shown"
        case "Quiet": return swap == "Hidden" || swap == "Dim"
        default: return swap == "Hidden"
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

public struct BeamButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Beam, then the two facts.
    public static func plan(lead: String, swap: String) -> BeamButtonDraw {
        guard BeamButtonAsk.known(lead: lead, swap: swap) else { return make(lines: ["Can't"]) }
        return make(lines: ["Lead: \(lead)", "Swap: \(swap)"])
    }

    /// The short line beside the bolt. The first beat says Beam.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Beam" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Beam"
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

    private static func make(lines: [String]) -> BeamButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Beam"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return BeamButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
