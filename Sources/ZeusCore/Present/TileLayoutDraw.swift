import Foundation

/// A spoken check of the tiling picture, and the cards drawn while Zeus answers it.
///
/// How many windows are tiled, and how many screens that picture covers.
/// Whether tiling is on, the gaps, and the left-out apps stay their own asks. Nothing is moved.
public enum TileLayoutAsk {
    public static let unread = "I can't read the tiling layout."

    /// True for a direct ask about the tiled picture. Turning tiling on is not this ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["how", "many", "windows", "are", "tiled"], ["how", "many", "screens", "are", "tiled"],
             ["tiling", "layout", "count", "settings"], ["are", "any", "windows", "tiled"],
             ["how", "is", "the", "tiled", "layout", "set"], ["how", "many", "tiled", "screens"]:
            return true
        default:
            return false
        }
    }

    /// Zero windows hide the screen count. A shown picture needs both counts from 1 to 99.
    public static func line(windows: String, screens: String) -> String {
        guard known(windows: windows, screens: screens), let kept = Int(windows) else { return unread }
        if kept == 0 { return "No windows are tiled." }
        guard let shown = Int(screens) else { return unread }
        let panes = kept == 1 ? "1 window is tiled" : "\(kept) windows are tiled"
        let displays = shown == 1 ? "1 screen" : "\(shown) screens"
        return "\(panes) on \(displays)."
    }

    public static func known(windows: String, screens: String) -> Bool {
        guard let kept = count(windows) else { return false }
        if kept == 0 { return screens == "None" }
        guard let shown = count(screens), (1...99).contains(shown) else { return false }
        return true
    }

    private static func count(_ value: String) -> Int? {
        guard let number = Int(value), (0...99).contains(number), String(number) == value else { return nil }
        return number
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

public struct TileLayoutDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A count outside 0 to 99, a screen count with no windows, or a hidden count with windows, draws Can't.
    public static func plan(windows: String, screens: String) -> TileLayoutDraw {
        guard TileLayoutAsk.known(windows: windows, screens: screens) else { return make(lines: ["Can't"]) }
        return make(lines: ["Windows: \(windows)", "Screens: \(screens)"])
    }

    /// The short line beside the bolt. The first beat says Layout.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Layout" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Layout"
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

    private static func make(lines: [String]) -> TileLayoutDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Layout"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return TileLayoutDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
