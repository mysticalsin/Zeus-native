import Foundation

/// A spoken check of the saved routine engines, and the cards drawn while Zeus answers it.
///
/// Zeus can choose, every routine can stay on this Mac, they can share one outside engine,
/// or the choices can be mixed. Names and prompts stay unspoken. Nothing is run.
public enum RoutineEngineAsk {
    public static let unread = "I can't read the routine engines."
    public static let files = ["Empty", "Unread", "Ready"]
    public static let picks = ["Hidden", "Auto", "Local", "Cloud", "Mixed"]
    public static let sames = ["Hidden", "One", "Several"]

    /// True for a direct ask about the engines. The schedule and the saved count are not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["which", "routine", "engine", "is", "saved"], ["do", "routines", "stay", "on", "this", "mac"],
             ["routine", "engine", "settings"], ["how", "is", "the", "routine", "engine", "set"],
             ["are", "the", "routine", "engines", "mixed"], ["does", "every", "routine", "let", "zeus", "choose"]:
            return true
        default:
            return false
        }
    }

    /// A book the page can show uses that sentence. Anything else is unread.
    public static func line(file: String, pick: String, same: String) -> String {
        guard known(file: file, pick: pick, same: same) else { return unread }
        switch file {
        case "Unread":
            return "The routine engines could not be read."
        case "Empty":
            return "No routines are saved, so there is no engine."
        default:
            switch pick {
            case "Auto":
                return "Every saved routine lets Zeus choose the engine."
            case "Local":
                return "Every saved routine stays on this Mac."
            case "Cloud":
                return same == "One"
                    ? "Every saved routine uses the same outside engine."
                    : "The saved routines use outside engines, and they are not all the same."
            default:
                return "The saved routine engines are mixed."
            }
        }
    }

    public static func known(file: String, pick: String, same: String) -> Bool {
        guard files.contains(file), picks.contains(pick), sames.contains(same) else { return false }
        switch (file, pick, same) {
        case ("Unread", "Hidden", "Hidden"), ("Empty", "Hidden", "Hidden"),
             ("Ready", "Auto", "Hidden"), ("Ready", "Local", "One"),
             ("Ready", "Cloud", "One"), ("Ready", "Cloud", "Several"),
             ("Ready", "Mixed", "Several"):
            return true
        default:
            return false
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

public struct RoutineEngineDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A mixed book of one engine draws Can't. Otherwise Engine, then the three facts.
    public static func plan(file: String, pick: String, same: String) -> RoutineEngineDraw {
        guard RoutineEngineAsk.known(file: file, pick: pick, same: same) else { return make(lines: ["Can't"]) }
        return make(lines: ["File: \(file)", "Pick: \(pick)", "Same: \(same)"])
    }

    /// The short line beside the bolt. The first beat says Engine.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Engine" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Engine"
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

    private static func make(lines: [String]) -> RoutineEngineDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Engine"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return RoutineEngineDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
