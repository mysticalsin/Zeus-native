import Foundation

/// Where the overlay clock last moved.
///
/// `idle` means no provider speech sample and no rendered playhead mark has
/// arrived. The overlay stays hidden. A model `atMs` is not a clock.
public enum VoiceVisualClockSource: String, Equatable, Sendable {
    case idle
    case speechSamples
    case playheadMark
}

/// Phrase audio a provider declared. Sample counts are the provider's audio, not a guess.
public struct VoiceVisualPhraseAudio: Equatable, Sendable {
    public var id: String
    public var sampleRate: Int
    public var sampleCount: Int
    /// Start of this phrase on the overlay clock, in clock samples.
    public var startSample: Int
    public init(id: String, sampleRate: Int, sampleCount: Int, startSample: Int) {
        self.id = id
        self.sampleRate = sampleRate
        self.sampleCount = sampleCount
        self.startSample = startSample
    }
}

/// A mark on the overlay clock.
///
/// `startSample` and `sampleCount` are clock samples. `rendered` is false for an
/// alignment anchor. It is true when the provider said playback had reached the mark.
public struct VoiceVisualPlayheadMark: Equatable, Sendable {
    public var phraseId: String
    public var startSample: Int
    public var sampleCount: Int
    public var rendered: Bool
    public init(phraseId: String, startSample: Int, sampleCount: Int, rendered: Bool) {
        self.phraseId = phraseId
        self.startSample = startSample
        self.sampleCount = sampleCount
        self.rendered = rendered
    }
}

/// One cue the overlay may draw, with the timing the clock actually measured.
public struct VoiceVisualOverlayCueState: Equatable, Sendable {
    public var cueId: String
    public var phraseId: String?
    public var timing: VoiceVisualCueTiming
    public init(cueId: String, phraseId: String?, timing: VoiceVisualCueTiming) {
        self.cueId = cueId
        self.phraseId = phraseId
        self.timing = timing
    }
}

/// Overlay clock for one voice-visual generation.
///
/// The playhead moves only when `deliver` receives provider speech samples or
/// `reportRendered` receives a playhead mark. Alignment marks place a phrase's
/// cues and do not move the playhead. Pause holds both inputs and keeps a cue
/// that speech already reached. Cancellation drops later cues. This type does
/// not read a wall clock, estimate words per minute, start a player, or draw a
/// window. `FixturePlaybackClock` remains the explanation-scene stub.
public struct VoiceVisualOverlayClock: Equatable, Sendable {
    public let generationId: String
    public let sampleRate: Int
    public private(set) var playhead: Int
    public private(set) var paused: Bool
    public private(set) var cancelled: Bool
    public private(set) var source: VoiceVisualClockSource
    public private(set) var phrases: [VoiceVisualPhraseAudio]
    public private(set) var marks: [VoiceVisualPlayheadMark]

    private var clock: VoiceVisualFakeClock
    private var cues: [VoiceVisualCue]
    private var anchors: [Anchor]
    private var pending: [PendingAlignment]
    private var renderedMarks: [RenderedMark]
    /// Unconverted frames left over after rounding down onto the clock rate.
    /// They belong to `pendingRate` only. A different rate does not spend them.
    private var pendingProduct: Int64
    private var pendingRate: Int

    private struct Anchor: Equatable, Sendable {
        var phraseId: String
        var rawStart: Int
        var rawCount: Int
        var absoluteStart: Int
        var clockCount: Int
    }

    private struct PendingAlignment: Equatable, Sendable {
        var phraseId: String
        var rawStart: Int
        var rawCount: Int
    }

    private struct RenderedMark: Equatable, Sendable {
        var phraseId: String
        var rawStart: Int
        var rawCount: Int
        var sampleRate: Int
        var absoluteStart: Int
        var clockCount: Int
    }

    public init(sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate, generationId: String) throws {
        let clock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        self.generationId = generationId
        self.sampleRate = clock.sampleRate
        self.playhead = 0
        self.paused = false
        self.cancelled = false
        self.source = .idle
        self.phrases = []
        self.marks = []
        self.clock = clock
        self.cues = []
        self.anchors = []
        self.pending = []
        self.renderedMarks = []
        self.pendingProduct = 0
        self.pendingRate = 0
    }

    public var playheadMs: Int { clock.playheadMs }

    public mutating func pause() {
        paused = true
        clock.pause()
    }

    public mutating func resume() {
        guard !cancelled else { return }
        paused = false
        clock.resume()
    }

    public mutating func cancel() {
        cancelled = true
        paused = true
        clock.cancelGeneration()
    }

    /// Records phrase audio, an alignment anchor, or a cue. Cancellation drops later cues.
    /// None of these move the playhead. An alignment that arrived before its phrase and
    /// does not fit that phrase is dropped, and the phrase event fails, so a retry can land.
    public mutating func apply(_ event: VoiceVisualEvent) throws {
        try rejectImpossibleAlignments(event)
        var next = self
        try next.consume(event)
        self = next
    }

    /// Advances by provider speech frames. `sampleCount` is this delivery, not a running total.
    /// A paused or cancelled clock stays put. A rate outside 8 kHz–96 kHz is refused.
    public mutating func deliver(sampleRate: Int, sampleCount: Int) throws {
        var next = self
        try next.ingestSamples(sampleRate: sampleRate, sampleCount: sampleCount)
        self = next
    }

    /// A provider playhead mark. `startSample` is an absolute position at `sampleRate`.
    /// The clock seeks forward to that sample. It does not rewind. Pause and cancel hold.
    public mutating func reportRendered(phraseId: String, startSample: Int, sampleCount: Int, sampleRate: Int) throws {
        var next = self
        try next.ingestRendered(phraseId: phraseId, startSample: startSample, sampleCount: sampleCount, sampleRate: sampleRate)
        self = next
    }

    /// Phrase ids whose mark the playhead has reached, in declaration order.
    public func revealedPhraseIds() -> [String] {
        guard source != .idle, !cancelled else { return [] }
        return phrases.compactMap { phrase in
            guard let onset = onset(phraseId: phrase.id), playhead >= onset else { return nil }
            return phrase.id
        }
    }

    /// Cues speech has reached. Waiting and dropped cues stay off the overlay.
    /// A late cue stays listed so the mark does not vanish when its window ends.
    /// Pause holds the playhead and does not hide a cue speech already reached.
    public func visibleCues() -> [VoiceVisualOverlayCueState] {
        cues.compactMap { cue in
            let timing = timing(for: cue)
            switch timing {
            case .due, .late:
                return VoiceVisualOverlayCueState(cueId: cue.cueId, phraseId: cue.phraseId, timing: timing)
            case .waiting, .dropped:
                return nil
            }
        }
    }

    public func timing(for cue: VoiceVisualCue) -> VoiceVisualCueTiming {
        if cancelled { return .dropped }
        guard source != .idle else { return .waiting }
        let past: Int
        if let phraseId = cue.phraseId {
            guard let onset = onset(phraseId: phraseId), playhead >= onset else { return .waiting }
            past = clock.playheadMs - clock.milliseconds(for: onset)
        } else {
            guard playheadMs >= cue.atMs else { return .waiting }
            past = playheadMs - cue.atMs
        }
        if past <= cue.durationMs { return .due(onsetErrorMs: past) }
        return .late(latenessMs: past - cue.durationMs)
    }

    private mutating func rejectImpossibleAlignments(_ event: VoiceVisualEvent) throws {
        guard event.generationId == generationId else { return }
        guard case .audioMetadata(let id, let rate, let count) = event.payload else { return }
        guard (8_000...96_000).contains(rate), count > 0 else { return }
        guard !phrases.contains(where: { $0.id == id }) else { return }
        let bad = pending.filter { $0.phraseId == id && !Self.fits(start: $0.rawStart, count: $0.rawCount, phraseCount: count) }
        guard !bad.isEmpty else { return }
        pending.removeAll { item in
            bad.contains { $0.phraseId == item.phraseId && $0.rawStart == item.rawStart }
        }
        throw VoiceVisualFailure.outOfRange("sampleCount")
    }

    private mutating func consume(_ event: VoiceVisualEvent) throws {
        guard event.generationId == generationId else { throw VoiceVisualFailure.staleGeneration }
        if event.type == .cancellation {
            cancel()
            return
        }
        guard !cancelled else { return }
        switch event.payload {
        case .audioMetadata(let phraseId, let rate, let count):
            try notePhrase(id: phraseId, sampleRate: rate, sampleCount: count)
        case .alignment(let phraseId, let start, let count):
            try noteAlignment(phraseId: phraseId, startSample: start, sampleCount: count)
        case .cue(let cue):
            try noteCue(cue)
        default:
            break
        }
    }

    private mutating func notePhrase(id: String, sampleRate: Int, sampleCount: Int) throws {
        try requireId(id, name: "phraseId")
        guard (8_000...96_000).contains(sampleRate) else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        guard sampleCount > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        if let existing = phrases.first(where: { $0.id == id }) {
            guard existing.sampleRate == sampleRate, existing.sampleCount == sampleCount else {
                throw VoiceVisualFailure.conflictingDuplicate
            }
            return
        }
        let clockCount = try Self.scaled(sampleCount, rate: sampleRate, clockRate: self.sampleRate)
        guard clockCount > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        let start = try nextPhraseStart()
        guard start <= Int.max - clockCount else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        var placed: [Anchor] = []
        for item in pending where item.phraseId == id {
            placed.append(try makeAnchor(item, phraseStart: start, phraseRate: sampleRate, phraseCount: sampleCount))
        }
        pending.removeAll { $0.phraseId == id }
        phrases.append(VoiceVisualPhraseAudio(id: id, sampleRate: sampleRate, sampleCount: sampleCount, startSample: start))
        anchors.append(contentsOf: placed)
        publishMarks()
    }

    private func nextPhraseStart() throws -> Int {
        guard let last = phrases.last else { return 0 }
        let count = try Self.scaled(last.sampleCount, rate: last.sampleRate, clockRate: sampleRate)
        guard last.startSample <= Int.max - count else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        return last.startSample + count
    }

    private mutating func noteAlignment(phraseId: String, startSample: Int, sampleCount: Int) throws {
        try requireId(phraseId, name: "phraseId")
        guard startSample >= 0, sampleCount > 0, startSample <= Int.max - sampleCount else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        if let existing = anchors.first(where: { $0.phraseId == phraseId && $0.rawStart == startSample }) {
            guard existing.rawCount == sampleCount else { throw VoiceVisualFailure.conflictingDuplicate }
            return
        }
        if let existing = pending.first(where: { $0.phraseId == phraseId && $0.rawStart == startSample }) {
            guard existing.rawCount == sampleCount else { throw VoiceVisualFailure.conflictingDuplicate }
            return
        }
        let item = PendingAlignment(phraseId: phraseId, rawStart: startSample, rawCount: sampleCount)
        guard let phrase = phrases.first(where: { $0.id == phraseId }) else {
            pending.append(item)
            return
        }
        guard Self.fits(start: item.rawStart, count: item.rawCount, phraseCount: phrase.sampleCount) else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        anchors.append(try makeAnchor(item, phraseStart: phrase.startSample, phraseRate: phrase.sampleRate, phraseCount: phrase.sampleCount))
        publishMarks()
    }

    private func makeAnchor(_ item: PendingAlignment, phraseStart: Int, phraseRate: Int, phraseCount: Int) throws -> Anchor {
        guard Self.fits(start: item.rawStart, count: item.rawCount, phraseCount: phraseCount) else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        let absolute = phraseStart + (try Self.scaled(item.rawStart, rate: phraseRate, clockRate: sampleRate))
        let clockCount = try Self.scaled(item.rawCount, rate: phraseRate, clockRate: sampleRate)
        guard clockCount > 0, absolute <= Int.max - clockCount else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        return Anchor(phraseId: item.phraseId, rawStart: item.rawStart, rawCount: item.rawCount,
                      absoluteStart: absolute, clockCount: clockCount)
    }

    private mutating func noteCue(_ cue: VoiceVisualCue) throws {
        try requireId(cue.cueId, name: "cueId")
        if let phraseId = cue.phraseId { try requireId(phraseId, name: "phraseId") }
        if let existing = cues.first(where: { $0.cueId == cue.cueId }) {
            guard existing == cue else { throw VoiceVisualFailure.conflictingDuplicate }
            return
        }
        guard cues.count < VoiceVisualLimits.maxObjects else { throw VoiceVisualFailure.oversized("cues") }
        cues.append(cue)
    }

    private mutating func ingestSamples(sampleRate: Int, sampleCount: Int) throws {
        guard sampleCount >= 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        guard sampleCount > 0 else { return }
        guard (8_000...96_000).contains(sampleRate) else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        guard !paused, !cancelled else { return }
        let whole = try takeScaled(count: sampleCount, rate: sampleRate)
        guard whole > 0 else { return }
        guard playhead <= Int.max - whole else { throw VoiceVisualFailure.outOfRange("playhead") }
        try clock.seek(to: playhead + whole)
        playhead = clock.playhead
        source = .speechSamples
    }

    private mutating func ingestRendered(phraseId: String, startSample: Int, sampleCount: Int, sampleRate: Int) throws {
        try requireId(phraseId, name: "phraseId")
        guard startSample >= 0, sampleCount > 0, startSample <= Int.max - sampleCount else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        guard (8_000...96_000).contains(sampleRate) else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        let absolute = try Self.scaled(startSample, rate: sampleRate, clockRate: self.sampleRate)
        let length = try Self.scaled(sampleCount, rate: sampleRate, clockRate: self.sampleRate)
        guard length > 0 else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        if let existing = renderedMarks.first(where: { $0.phraseId == phraseId && $0.rawStart == startSample && $0.sampleRate == sampleRate }) {
            guard existing.rawCount == sampleCount else { throw VoiceVisualFailure.conflictingDuplicate }
        } else {
            renderedMarks.append(RenderedMark(phraseId: phraseId, rawStart: startSample, rawCount: sampleCount,
                                              sampleRate: sampleRate, absoluteStart: absolute, clockCount: length))
            publishMarks()
        }
        guard !paused, !cancelled else { return }
        source = .playheadMark
        guard absolute > playhead else { return }
        pendingProduct = 0
        pendingRate = 0
        try clock.seek(to: absolute)
        playhead = clock.playhead
    }

    private mutating func takeScaled(count: Int, rate: Int) throws -> Int {
        if pendingRate != rate {
            pendingProduct = 0
            pendingRate = rate
        }
        let clockRate = Int64(sampleRate)
        guard clockRate > 0, Int64(count) <= (Int64.max - pendingProduct) / clockRate else {
            throw VoiceVisualFailure.outOfRange("sampleCount")
        }
        let product = pendingProduct + Int64(count) * clockRate
        let whole = product / Int64(rate)
        guard whole <= Int64(Int.max) else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        pendingProduct = product % Int64(rate)
        return Int(whole)
    }

    private func onset(phraseId: String) -> Int? {
        let placed = anchors.filter { $0.phraseId == phraseId }.map(\.absoluteStart)
        if let earliest = placed.min() { return earliest }
        if let phrase = phrases.first(where: { $0.id == phraseId }) { return phrase.startSample }
        let reported = renderedMarks.filter { $0.phraseId == phraseId }.map(\.absoluteStart)
        return reported.min()
    }

    private mutating func publishMarks() {
        var next: [VoiceVisualPlayheadMark] = []
        next.reserveCapacity(anchors.count + renderedMarks.count)
        for anchor in anchors {
            next.append(VoiceVisualPlayheadMark(phraseId: anchor.phraseId, startSample: anchor.absoluteStart,
                                                sampleCount: anchor.clockCount, rendered: false))
        }
        for mark in renderedMarks {
            next.append(VoiceVisualPlayheadMark(phraseId: mark.phraseId, startSample: mark.absoluteStart,
                                                sampleCount: mark.clockCount, rendered: true))
        }
        marks = next
    }

    private static func fits(start: Int, count: Int, phraseCount: Int) -> Bool {
        count > 0 && phraseCount >= count && start <= phraseCount - count
    }

    private static func scaled(_ count: Int, rate: Int, clockRate: Int) throws -> Int {
        guard count > 0 else { return 0 }
        guard (8_000...96_000).contains(rate), clockRate > 0 else { throw VoiceVisualFailure.outOfRange("sampleRate") }
        let clock = Int64(clockRate)
        guard Int64(count) <= Int64.max / clock else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        let whole = Int64(count) * clock / Int64(rate)
        guard whole <= Int64(Int.max) else { throw VoiceVisualFailure.outOfRange("sampleCount") }
        return Int(whole)
    }

    private func requireId(_ raw: String, name: String) throws {
        guard !raw.isEmpty, raw.count <= VoiceVisualLimits.maxIdLength else {
            throw VoiceVisualFailure.missingField(name)
        }
        let folded = raw.lowercased()
        if folded.contains("://") || folded.contains("javascript:") || folded.contains("<script") || raw.contains("\u{0000}") {
            throw VoiceVisualFailure.executableContent
        }
    }
}
