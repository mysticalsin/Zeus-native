import Foundation

/// Where the HeyClicky bar sits while a general explanation is spoken.
///
/// The bar visits a ring, then an arrow, ink, and a card. A turn that is only speech,
/// or only a point ring, does not arm. Roadster and Tesla wording are not a separate
/// script: any explain that reaches this type uses the same stops. This does not play
/// audio or draw a window.
public struct HeyClickyExplainStop: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case ring, arrow, ink, card
    }

    public var kind: Kind
    public var phraseIndex: Int
    public var anchor: TalkDraw.Point
    /// One short line beside the bar. At most 40 characters.
    public var label: String

    public init(kind: Kind, phraseIndex: Int, anchor: TalkDraw.Point, label: String) {
        self.kind = kind
        self.phraseIndex = phraseIndex
        self.anchor = anchor
        self.label = label
    }
}

public struct HeyClickyExplainBar: Equatable, Sendable {
    /// Same beat as the existing explain schedule. Not a measured TTS duration.
    public static let gap: TimeInterval = 0.7

    public var stops: [HeyClickyExplainStop]
    public var phraseCount: Int

    public init(stops: [HeyClickyExplainStop], phraseCount: Int) {
        self.stops = stops
        self.phraseCount = phraseCount
    }

    /// Nil when the overlay cannot show a ring, an arrow, ink, and a card, or when the
    /// first frame would be only a ring. The Roadster fixture is not consulted.
    public static func plan(for turn: VoiceVisualExplainTurn) -> HeyClickyExplainBar? {
        guard !turn.phrases.isEmpty else { return nil }
        let lastPhrase = max(turn.phrases.count - 1, 0)
        var stops: [HeyClickyExplainStop] = []
        for mark in turn.overlay.marks {
            guard let kind = kind(of: mark), let anchor = anchor(of: mark) else { continue }
            let phrase = min(max(mark.at, 0), lastPhrase)
            let text = phrase < turn.phrases.count ? turn.phrases[phrase].text : ""
            stops.append(HeyClickyExplainStop(kind: kind, phraseIndex: phrase, anchor: anchor, label: shortLabel(text)))
        }
        let kinds = Set(stops.map(\.kind))
        guard kinds.isSuperset(of: [.ring, .arrow, .ink, .card]) else { return nil }
        let bar = HeyClickyExplainBar(stops: stops, phraseCount: turn.phrases.count)
        guard bar.opensBeyondARing else { return nil }
        return bar
    }

    /// The first frame has a ring and at least one other mark.
    public var opensBeyondARing: Bool {
        let opening = visibleStops(at: 0, speechArmed: true)
        return opening.contains { $0.kind == .ring } && opening.contains { $0.kind != .ring }
    }

    /// Phrases whose marks may be on screen.
    /// Phrase 0 is due immediately. With speech armed, a later phrase waits for that
    /// sentence's audio start. With speech off, each later phrase waits one `gap`.
    public func duePhrases(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = [], speechArmed: Bool = false) -> [Int] {
        let time = (elapsed.isFinite && elapsed > 0) ? elapsed : 0
        let heard = speechArmed && audioStarts.contains { $0 != nil }
        let highest = max(phraseCount - 1, stops.map(\.phraseIndex).max() ?? 0)
        var due: [Int] = []
        for phrase in 0...max(highest, 0) {
            if phrase == 0 {
                due.append(0)
                continue
            }
            if speechArmed {
                guard heard, phrase < audioStarts.count, let start = audioStarts[phrase],
                      start.isFinite, start >= 0, start <= time else { continue }
                due.append(phrase)
            } else if time + 0.000_001 >= Self.gap * Double(phrase) {
                due.append(phrase)
            }
        }
        return due
    }

    public func visibleStops(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = [], speechArmed: Bool = false) -> [HeyClickyExplainStop] {
        let due = Set(duePhrases(at: elapsed, audioStarts: audioStarts, speechArmed: speechArmed))
        return stops.filter { due.contains($0.phraseIndex) }
    }

    /// The stop the bar occupies. Within the current phrase it walks ring, arrow, ink, and card
    /// in the order those marks were built, so it does not stay on the opening ring.
    public func bolt(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = [], speechArmed: Bool = false) -> HeyClickyExplainStop? {
        let time = (elapsed.isFinite && elapsed > 0) ? elapsed : 0
        let due = Set(duePhrases(at: time, audioStarts: audioStarts, speechArmed: speechArmed))
        let visible = stops.filter { due.contains($0.phraseIndex) }
        guard let phrase = visible.map(\.phraseIndex).max() else { return nil }
        let inPhrase = visible.filter { $0.phraseIndex == phrase }
        guard !inPhrase.isEmpty else { return nil }
        let start = phraseStart(phrase, at: time, audioStarts: audioStarts, speechArmed: speechArmed)
        let end = windowEnd(phrase, start: start, audioStarts: audioStarts, speechArmed: speechArmed)
        let span = max(end - start, 0.05)
        let local = min(max(time - start, 0), span)
        let index: Int
        if local >= span - 0.000_001 {
            index = inPhrase.count - 1
        } else {
            index = min(inPhrase.count - 1, Int((local / span) * Double(inPhrase.count)))
        }
        return inPhrase[index]
    }

    /// Every stop is visible and the bar has reached the last stop of the last phrase.
    public func isSettled(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = [], speechArmed: Bool = false) -> Bool {
        let visible = visibleStops(at: elapsed, audioStarts: audioStarts, speechArmed: speechArmed)
        guard visible.count == stops.count,
              let bolt = bolt(at: elapsed, audioStarts: audioStarts, speechArmed: speechArmed) else { return false }
        let phrase = stops.map(\.phraseIndex).max() ?? 0
        guard let last = stops.last(where: { $0.phraseIndex == phrase }) else { return false }
        return bolt == last
    }

    /// One caption line, matching the bolt's 40-character limit.
    public static func shortLabel(_ raw: String) -> String {
        var current = ""
        for word in raw.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > 40 { break }
            current = next
        }
        let line = current.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? "Here" : line
    }

    private func phraseStart(_ phrase: Int, at time: TimeInterval, audioStarts: [TimeInterval?], speechArmed: Bool) -> TimeInterval {
        if speechArmed {
            if phrase < audioStarts.count, let start = audioStarts[phrase], start.isFinite, start >= 0, start <= time {
                return start
            }
            return 0
        }
        return Self.gap * Double(phrase)
    }

    private func windowEnd(_ phrase: Int, start: TimeInterval, audioStarts: [TimeInterval?], speechArmed: Bool) -> TimeInterval {
        let next = phrase + 1
        if speechArmed, next < audioStarts.count, let later = audioStarts[next], later.isFinite, later > start {
            return later
        }
        return start + Self.gap
    }

    private static func kind(of mark: TalkDraw.Mark) -> HeyClickyExplainStop.Kind? {
        switch mark.shape {
        case .ring: return .ring
        case .arrow: return .arrow
        case .ink: return .ink
        case .card: return .card
        }
    }

    private static func anchor(of mark: TalkDraw.Mark) -> TalkDraw.Point? {
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0, center.x.isFinite, center.y.isFinite else { return nil }
            return center
        case .arrow(let from, let to):
            let mid = TalkDraw.Point(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            guard mid.x.isFinite, mid.y.isFinite else { return nil }
            return mid
        case .ink(let points):
            guard let tip = points.last, tip.x.isFinite, tip.y.isFinite else { return nil }
            return tip
        case .card(let origin, _):
            guard origin.x.isFinite, origin.y.isFinite else { return nil }
            return origin
        }
    }
}
