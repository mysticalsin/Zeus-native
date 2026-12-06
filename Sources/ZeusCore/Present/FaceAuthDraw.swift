import Foundation

/// A spoken check of Face ID and local authentication, and the cards drawn while Zeus answers it.
///
/// macOS has no Face ID. Zeus never stores, reads, asks for, or types a login password, and it never
/// unlocks the Mac. Unlocking stays with the system. A password, a template, and an enrollment stay
/// off the card. Nothing is read from the Keychain and nothing unlocks.
public enum FaceAuthAsk {
    public static let unread = "I can't read Face ID or local authentication."
    /// The only Face ID word this card draws. macOS has no Face ID, so the word is never On.
    public static let face = "None"
    /// Zeus does not hold a login password. Saved, a typed secret, and a template are not this word.
    public static let held = "Not stored"
    /// Unlocking stays with the Mac. Zeus is not this word.
    public static let unlock = "Mac"
    /// The owner sentences, in order: no Face ID, the login screen stays with macOS, no stored password, no unlock.
    public static let sentence = "macOS has no Face ID, and an app cannot unlock the Mac login screen by itself. Zeus never stores, reads, asks for or types the macOS login password. Zeus never unlocks the Mac. Unlocking stays with the system: password, Touch ID, Apple Watch."

    /// True for a direct ask about Face ID or local authentication. Face presence and Keep stay their own asks.
    public static func matches(_ text: String) -> Bool {
        switch words(in: text) {
        case ["is", "face", "id", "on"], ["how", "is", "face", "id"], ["does", "this", "mac", "have", "face", "id"],
             ["face", "id"], ["face", "id", "settings"], ["how", "is", "my", "face", "id"],
             ["is", "my", "face", "id", "on"], ["is", "faceid", "on"], ["how", "is", "faceid"], ["faceid"],
             ["how", "is", "local", "auth"], ["how", "is", "local", "authentication"],
             ["how", "is", "local", "auth", "set"], ["how", "is", "local", "authentication", "set"],
             ["which", "local", "auth"], ["local", "auth", "settings"], ["local", "authentication"],
             ["how", "is", "localauthentication"], ["localauthentication"],
             ["can", "zeus", "unlock", "the", "mac"], ["does", "zeus", "store", "a", "login", "password"],
             ["is", "touch", "id", "on"], ["how", "is", "touch", "id"]:
            return true
        default:
            return false
        }
    }

    /// The one known triple uses the owner sentences. Any other word, including a password, is unread.
    public static func line(face: String, held: String, unlock: String) -> String {
        guard known(face: face, held: held, unlock: unlock) else { return unread }
        return sentence
    }

    public static func known(face: String, held: String, unlock: String) -> Bool {
        face == Self.face && held == Self.held && unlock == Self.unlock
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

public struct FaceAuthDraw: Equatable, Sendable {
    public var draw: TalkDraw
    public var schedule: ExplainBeatSchedule

    public init(draw: TalkDraw, schedule: ExplainBeatSchedule) {
        self.draw = draw
        self.schedule = schedule
    }

    /// Any word that is not the known triple draws Can't. Otherwise Unlock, then Face ID, the login, and the Mac.
    /// The cards copy the known words only, so a rejected secret is not drawn.
    public static func plan(face: String, held: String, unlock: String) -> FaceAuthDraw {
        guard FaceAuthAsk.known(face: face, held: held, unlock: unlock) else { return make(lines: ["Can't"]) }
        return make(lines: ["Face ID: \(FaceAuthAsk.face)", "Login: \(FaceAuthAsk.held)", "Unlock: \(FaceAuthAsk.unlock)"])
    }

    /// The short line beside the bolt. The first beat says Unlock.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let shown = Set(schedule.revealed(at: elapsed))
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != "Unlock" else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? "Unlock"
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

    private static func make(lines: [String]) -> FaceAuthDraw {
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: "Unlock"), at: 0),
        ]
        for (index, text) in lines.enumerated() {
            let y = 180.0 + Double(index) * 70
            marks.append(.init(shape: .card(origin: .init(x: 920, y: y), text: text), at: 1 + index))
        }
        let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json)
            ?? TalkDraw(screen: 1, marks: marks)
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return FaceAuthDraw(draw: draw, schedule: ExplainBeatSchedule(indexes: indexes))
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
