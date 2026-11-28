import Foundation

/// A spoken check of the agent connect buttons, and the cards drawn while Zeus answers it.
///
/// Claude Code and Codex each say Install, Sign in, Connect, or Repair, or the row is working.
/// Check again sits beside each one. Nothing is installed or connected.
public enum HookButtonAsk {
    public static let unread = "I can't read the agent connect button."
    public static let faces = ["Away", "Install", "Sign", "Connect", "Repair", "Busy"]

    /// True for a direct ask about those buttons. The install row and which agents are offered stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "agent", "connect", "button", "say"],
             ["does", "the", "claude", "agent", "button", "say", "install"],
             ["agent", "connect", "button", "settings"],
             ["how", "is", "the", "agent", "connect", "button", "set"],
             ["does", "the", "codex", "agent", "button", "say", "sign", "in"],
             ["is", "the", "agent", "connect", "button", "working"]:
            return true
        default:
            return false
        }
    }

    /// A pair the agents card can show uses that sentence. Anything else is unread.
    public static func line(claude: String, codex: String) -> String {
        guard known(claude: claude, codex: codex) else { return unread }
        if claude == "Away" { return "The agent connect buttons are hidden." }
        let first = clause("Claude", claude)
        let head = first.prefix(1).uppercased() + first.dropFirst()
        return "\(head), and \(clause("Codex", codex)). Check again is beside each."
    }

    public static func known(claude: String, codex: String) -> Bool {
        if claude == "Away" || codex == "Away" { return claude == "Away" && codex == "Away" }
        return faces.contains(claude) && faces.contains(codex)
    }

    private static func clause(_ name: String, _ face: String) -> String {
        switch face {
        case "Busy": "the \(name) button is working"
        case "Sign": "the \(name) button says Sign in"
        case "Install": "the \(name) button says Install"
        case "Repair": "the \(name) button says Repair"
        default: "the \(name) button says Connect"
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

public struct HookButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// An unknown pair draws Can't. Otherwise Hook, then the two facts.
    public static func plan(claude: String, codex: String) -> HookButtonDraw {
        guard HookButtonAsk.known(claude: claude, codex: codex) else { return make(lines: ["Can't"]) }
        return make(lines: ["Claude: \(claude)", "Codex: \(codex)"])
    }

    /// The short line beside the bolt. The first beat says Hook.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Hook" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Hook"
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

    private static func make(lines: [String]) -> HookButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Hook"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return HookButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
