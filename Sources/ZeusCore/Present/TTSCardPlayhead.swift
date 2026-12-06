import Foundation

/// Which card family a speech playhead is driving.
public enum TTSCardKind: String, Sendable, Equatable {
    case music
    case voice
}

/// Where a card beat's sample came from.
///
/// Alignment is a provider word or phrase mark. Sample counts are heard frames.
/// A boundary callback is a labeled best effort. Static fallback does not move
/// the playhead and does not reveal a later card.
public enum TTSCardTimingSource: String, Sendable, Equatable, Comparable {
    case staticFallback
    case boundaryCallback
    case sampleCount
    case alignment

    public static func < (lhs: TTSCardTimingSource, rhs: TTSCardTimingSource) -> Bool {
        lhs.rank < rhs.rank
    }

    private var rank: Int {
        switch self {
        case .staticFallback: return 0
        case .boundaryCallback: return 1
        case .sampleCount: return 2
        case .alignment: return 3
        }
    }
}

public enum TTSCardPlayheadError: Error, Equatable {
    case outOfRange(String)
    case conflict
    case empty
}

/// A caller-supplied sample for one card beat. A beat that is absent is not timed.
public struct TTSCardSuppliedMark: Equatable, Sendable {
    public var beat: Int
    public var sample: Int
    public var source: TTSCardTimingSource

    public init(beat: Int, sample: Int, source: TTSCardTimingSource) {
        self.beat = beat
        self.sample = sample
        self.source = source
    }
}

/// One accepted card beat on the sample playhead.
public struct TTSCardMark: Equatable, Sendable {
    public var beat: Int
    public var startSample: Int
    public var source: TTSCardTimingSource

    public init(beat: Int, startSample: Int, source: TTSCardTimingSource) {
        self.beat = beat
        self.startSample = startSample
        self.source = source
    }
}

/// A boundary reported for the generation that owns `epoch`.
public struct TTSCardBoundary: Equatable, Sendable {
    public var beat: Int
    public var sample: Int
    public var source: TTSCardTimingSource
    public var epoch: Int

    public init(beat: Int, sample: Int, source: TTSCardTimingSource, epoch: Int) {
        self.beat = beat
        self.sample = sample
        self.source = source
        self.epoch = epoch
    }
}

/// Sample playhead for a music card or a voice card.
///
/// The playhead moves when a boundary is applied, or by heard samples once the
/// audible length is known. It does not read a wall clock, and it does not
/// invent a sample for a beat that was not supplied. `ExplainBeatSchedule.gap`
/// is a different clock and does not reveal these cards.
public struct TTSCardPlayhead: Equatable, Sendable {
    public static let defaultSampleRate = 16_000

    public let kind: TTSCardKind
    public let spoken: String
    public let indexes: [Int]
    public private(set) var marks: [TTSCardMark]
    /// Heard length in samples. Nil until a player reports it.
    public private(set) var audibleSamples: Int?
    public let sampleRate: Int
    public private(set) var playhead: Int
    public private(set) var paused: Bool
    public private(set) var cancelled: Bool
    public private(set) var epoch: Int
    public private(set) var rate: Double
    public private(set) var authority: TTSCardTimingSource
    /// Playhead frozen when the generation is cancelled.
    public private(set) var frozenPlayhead: Int

    public init(kind: TTSCardKind, spoken: String, indexes: [Int], marks: [TTSCardSuppliedMark],
                audibleSamples: Int?, sampleRate: Int = TTSCardPlayhead.defaultSampleRate) throws {
        let trimmed = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TTSCardPlayheadError.empty }
        guard sampleRate >= 8_000, sampleRate <= 96_000 else { throw TTSCardPlayheadError.outOfRange("sampleRate") }
        if let audibleSamples {
            guard audibleSamples >= 0 else { throw TTSCardPlayheadError.outOfRange("audibleSamples") }
        }
        let beats = Array(Set(indexes)).sorted()
        guard let first = beats.first, first >= 0 else { throw TTSCardPlayheadError.empty }
        let accepted = try Self.accept(marks, beats: beats, first: first, audibleSamples: audibleSamples)
        self.kind = kind
        self.spoken = trimmed
        self.indexes = beats
        self.marks = accepted
        self.audibleSamples = audibleSamples
        self.sampleRate = sampleRate
        self.playhead = 0
        self.paused = false
        self.cancelled = false
        self.epoch = 1
        self.rate = 1
        self.frozenPlayhead = 0
        if accepted.isEmpty, audibleSamples == nil {
            self.authority = .staticFallback
        } else if let best = accepted.map(\.source).max() {
            self.authority = audibleSamples == nil ? best : max(best, .sampleCount)
        } else {
            self.authority = .sampleCount
        }
    }

    /// Alignment wins over sample counts, which win over a labeled boundary.
    /// A beat that is missing from every list stays missing. Nothing is interpolated.
    public static func choose(alignment: [TTSCardSuppliedMark], sampleCounts: [TTSCardSuppliedMark],
                              boundaries: [TTSCardSuppliedMark]) -> [TTSCardSuppliedMark] {
        var chosen: [Int: TTSCardSuppliedMark] = [:]
        func absorb(_ rows: [TTSCardSuppliedMark], source: TTSCardTimingSource) {
            for row in rows {
                guard chosen[row.beat] == nil else { continue }
                chosen[row.beat] = TTSCardSuppliedMark(beat: row.beat, sample: row.sample, source: source)
            }
        }
        absorb(alignment, source: .alignment)
        absorb(sampleCounts, source: .sampleCount)
        absorb(boundaries, source: .boundaryCallback)
        return chosen.values.sorted { $0.beat < $1.beat }
    }

    /// Records the heard length. Sample counts may then move the playhead, up to that length.
    /// Marks past the length are dropped. A static session becomes sample-counted.
    public mutating func setAudibleSamples(_ count: Int) throws {
        guard count >= 0 else { throw TTSCardPlayheadError.outOfRange("audibleSamples") }
        audibleSamples = count
        if authority == .staticFallback { authority = .sampleCount }
        if playhead > count { playhead = count }
        if cancelled, frozenPlayhead > count { frozenPlayhead = count }
        marks.removeAll { $0.startSample > count }
    }

    public mutating func pause() { paused = true }
    public mutating func resume() {
        guard !cancelled else { return }
        paused = false
    }

    /// Changes speed only. The playhead and every mark sample stay put.
    public mutating func setRate(_ next: Double) -> Bool {
        guard next.isFinite, next > 0, next <= 4 else { return false }
        rate = next
        return true
    }

    /// Heard samples. A static session, a pause, a cancel, or an unknown length stays put.
    /// The playhead never runs past the audible length.
    public mutating func advance(samples: Int) {
        guard authority != .staticFallback, !paused, !cancelled, samples > 0, let cap = audibleSamples else { return }
        let scaled = Int((Double(samples) * rate).rounded(.down))
        guard scaled > 0, playhead < cap else { return }
        let room = cap - playhead
        playhead += min(scaled, room)
    }

    /// Moves the playhead backward or forward inside the heard audio.
    /// A card whose beat starts after the new sample hides again.
    public mutating func seek(to sample: Int) -> Bool {
        guard !paused, !cancelled, sample >= 0 else { return false }
        if let cap = audibleSamples, sample > cap { return false }
        playhead = sample
        return true
    }

    /// Drops beats that have not started and rejects a later boundary from this generation.
    public mutating func cancel() {
        guard !cancelled else { return }
        cancelled = true
        paused = true
        frozenPlayhead = playhead
        epoch += 1
    }

    public mutating func bargeIn() { cancel() }

    /// Moves the playhead to a real boundary and records that beat when the source is new or stricter.
    /// A stale epoch, a pause, a cancel, a static source, or a sample past the audible length does nothing.
    @discardableResult
    public mutating func apply(_ boundary: TTSCardBoundary) -> Bool {
        guard boundary.epoch == epoch, !cancelled, !paused else { return false }
        guard boundary.source != .staticFallback else { return false }
        guard boundary.sample >= 0, indexes.contains(boundary.beat) else { return false }
        guard boundary.beat != indexes[0] else { return false }
        if let cap = audibleSamples, boundary.sample > cap { return false }
        if boundary.sample > playhead { playhead = boundary.sample }
        if authority < boundary.source || authority == .staticFallback {
            authority = boundary.source
        }
        if let index = marks.firstIndex(where: { $0.beat == boundary.beat }) {
            if marks[index].source < boundary.source {
                marks[index].startSample = boundary.sample
                marks[index].source = boundary.source
            }
        } else {
            marks.append(TTSCardMark(beat: boundary.beat, startSample: boundary.sample, source: boundary.source))
            marks.sort { $0.beat < $1.beat }
        }
        return true
    }

    /// The title beat, plus later beats whose sample the playhead has reached.
    /// A cancelled generation keeps a beat that had already started and drops the rest.
    public func revealedBeats() -> [Int] {
        let head = cancelled ? frozenPlayhead : playhead
        let cap = audibleSamples
        var shown: Set<Int> = [indexes[0]]
        for mark in marks {
            if let cap, mark.startSample > cap { continue }
            if mark.startSample <= head { shown.insert(mark.beat) }
        }
        return indexes.filter { shown.contains($0) }
    }

    public func mark(for beat: Int) -> TTSCardMark? {
        marks.first { $0.beat == beat }
    }

    private static func accept(_ rows: [TTSCardSuppliedMark], beats: [Int], first: Int,
                               audibleSamples: Int?) throws -> [TTSCardMark] {
        var seen: [Int: TTSCardMark] = [:]
        for row in rows {
            guard row.beat != first else { continue }
            guard beats.contains(row.beat), row.beat >= 0 else { throw TTSCardPlayheadError.outOfRange("beat") }
            guard row.sample >= 0 else { throw TTSCardPlayheadError.outOfRange("sample") }
            if let audibleSamples, row.sample > audibleSamples { throw TTSCardPlayheadError.outOfRange("sample") }
            guard row.source != .staticFallback else { throw TTSCardPlayheadError.outOfRange("source") }
            let mark = TTSCardMark(beat: row.beat, startSample: row.sample, source: row.source)
            if let previous = seen[row.beat] {
                guard previous == mark else { throw TTSCardPlayheadError.conflict }
                continue
            }
            seen[row.beat] = mark
        }
        let ordered = seen.values.sorted { $0.beat < $1.beat }
        var previous = -1
        for mark in ordered {
            guard mark.startSample >= previous else { throw TTSCardPlayheadError.outOfRange("order") }
            previous = mark.startSample
        }
        return ordered
    }
}

/// Caption and bolt for the cards a playhead has already reached.
public enum TTSCardPlayheadSync {
    public static func caption(draw: TalkDraw, revealed: [Int], title: String) -> String {
        let shown = Set(revealed)
        let cards = draw.marks.compactMap { mark -> (Int, String)? in
            guard shown.contains(mark.at), case .card(_, let text) = mark.shape, text != title else { return nil }
            return (mark.at, text)
        }
        return cards.max { $0.0 < $1.0 }?.1 ?? title
    }

    public static func bolt(draw: TalkDraw, revealed: [Int]) -> TalkDraw.Point? {
        let shown = Set(revealed)
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let placed = marks.filter { $0.at == beat }.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = anchor(of: mark) else { return nil }
            return (preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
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

extension MusicCardDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Music")
    }

    public func playheadBolt(on sync: TTSCardPlayhead) -> TalkDraw.Point? {
        TTSCardPlayheadSync.bolt(draw: draw, revealed: sync.revealedBeats())
    }
}

extension VoiceChoiceDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Voice")
    }

    public func playheadBolt(on sync: TTSCardPlayhead) -> TalkDraw.Point? {
        TTSCardPlayheadSync.bolt(draw: draw, revealed: sync.revealedBeats())
    }
}

extension VoiceCuesDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Voice")
    }
}

extension VoiceGlowDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Glow")
    }
}

extension VoiceStyleDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Tone")
    }
}

extension VoiceKeyDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Keys")
    }
}

extension VoiceTuneDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Tune")
    }
}

extension VoiceDesignDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Design")
    }
}

extension VoiceTryDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Try")
    }
}

extension CloudVoiceDraw {
    public func playheadCaption(on sync: TTSCardPlayhead) -> String {
        TTSCardPlayheadSync.caption(draw: draw, revealed: sync.revealedBeats(), title: "Cast")
    }
}
