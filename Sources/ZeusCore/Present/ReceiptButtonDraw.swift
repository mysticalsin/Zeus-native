import Foundation

/// A spoken check of the action receipt button, and the cards drawn while Zeus answers it.
///
/// With no receipt, Undo is hidden. On the open page, or on the closed wing when nothing louder
/// is there, the button says Undo beside Note saved, File placed, Copied, or Dictated.
/// A louder wing keeps that receipt waiting. The note, the path, and the words stay unspoken.
/// Nothing is undone.
public enum ReceiptButtonAsk {
    public static let unread = "I can't read the action receipt button."
    public static let places = ["Away", "Page", "Wing", "Held"]
    public static let kinds = ["Hidden", "Note", "File", "Copy", "Said"]

    /// True for a direct ask about that button. The closed wings stay their own ask.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["what", "does", "the", "action", "receipt", "button", "say"], ["is", "undo", "on", "the", "action", "receipt"],
             ["action", "receipt", "button", "settings"], ["how", "is", "the", "action", "receipt", "button", "set"],
             ["is", "the", "action", "receipt", "on", "the", "closed", "wing"], ["is", "a", "copied", "receipt", "waiting"]:
            return true
        default:
            return false
        }
    }

    /// A receipt the notch can draw uses that sentence. Anything else is unread.
    public static func line(place: String, kind: String) -> String {
        guard known(place: place, kind: kind) else { return unread }
        if place == "Away" { return "There is no action receipt, so Undo is hidden." }
        let title = title(kind)
        switch place {
        case "Page":
            return "The page says \(title), and the button says Undo."
        case "Wing":
            return "The closed wing says \(title), and the button says Undo."
        default:
            return "A \(title) receipt is waiting, and Undo is not on screen."
        }
    }

    public static func known(place: String, kind: String) -> Bool {
        guard places.contains(place), kinds.contains(kind) else { return false }
        if place == "Away" { return kind == "Hidden" }
        return kind != "Hidden"
    }

    private static func title(_ kind: String) -> String {
        switch kind {
        case "Note": "Note saved"
        case "File": "File placed"
        case "Copy": "Copied"
        default: "Dictated"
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

public struct ReceiptButtonDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// A missing receipt with a title draws Can't. Otherwise Receipt, then the two facts.
    public static func plan(place: String, kind: String) -> ReceiptButtonDraw {
        guard ReceiptButtonAsk.known(place: place, kind: kind) else { return make(lines: ["Can't"]) }
        return make(lines: ["Place: \(place)", "Kind: \(kind)"])
    }

    /// The short line beside the bolt. The first beat says Receipt.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Receipt" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Receipt"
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

    private static func make(lines: [String]) -> ReceiptButtonDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Receipt"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ReceiptButtonDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
