import Foundation

/// One marker from a speech provider. `byteSampleOffset` is the provider's audio offset, not a wall-clock time.
public struct SpeechProviderMarker: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case word
        case sentence
        case other
    }

    public var kind: Kind
    public var byteSampleOffset: Int
    public var textLocation: Int
    public var textLength: Int

    public init(kind: Kind, byteSampleOffset: Int, textLocation: Int, textLength: Int) {
        self.kind = kind
        self.byteSampleOffset = byteSampleOffset
        self.textLocation = textLocation
        self.textLength = textLength
    }
}

/// Marker bytes collected on the synthesizer thread. Word times stay empty until the frame size is known.
public final class SpeechMarkerLog: @unchecked Sendable {
    private let lock = NSLock()
    private var markers: [SpeechProviderMarker] = []
    private var bytesPerFrame = 0
    private var sampleRate = 0.0

    public init() {}

    public func reset() {
        lock.withLock {
            markers.removeAll(keepingCapacity: true)
            bytesPerFrame = 0
            sampleRate = 0
        }
    }

    public func add(_ marker: SpeechProviderMarker) { lock.withLock { markers.append(marker) } }

    public func noteFormat(bytesPerFrame: Int, sampleRate: Double) {
        lock.withLock {
            if bytesPerFrame > 0 { self.bytesPerFrame = bytesPerFrame }
            if sampleRate.isFinite, sampleRate > 0 { self.sampleRate = sampleRate }
        }
    }

    public func wordMarks(bytesPerFrame: Int, sampleRate: Double, shift: Double = 0) -> [SpeechWordMark] {
        let snapshot = lock.withLock { markers }
        guard shift.isFinite else { return [] }
        return SpeechProviderMarkerAlignment.wordMarks(snapshot, bytesPerFrame: bytesPerFrame, sampleRate: sampleRate).map {
            SpeechWordMark(wordIndex: $0.wordIndex, time: $0.time + shift)
        }
    }

    /// Word starts from the format noted on the synthesizer thread. A missing frame size yields none.
    public func storedWordMarks() -> [SpeechWordMark] {
        let (frameBytes, rate) = lock.withLock { (bytesPerFrame, sampleRate) }
        return wordMarks(bytesPerFrame: frameBytes, sampleRate: rate)
    }
}

/// Turns provider marker byte offsets into word times. A missing frame size yields no marks.
public enum SpeechProviderMarkerAlignment {
    public static func wordMarks(_ markers: [SpeechProviderMarker], bytesPerFrame: Int, sampleRate: Double) -> [SpeechWordMark] {
        guard bytesPerFrame > 0, sampleRate.isFinite, sampleRate >= 8_000, sampleRate <= 192_000 else { return [] }
        var index = 0
        var marks: [SpeechWordMark] = []
        for marker in markers where marker.kind == .word && marker.byteSampleOffset >= 0 {
            let samples = marker.byteSampleOffset / bytesPerFrame
            marks.append(SpeechWordMark(wordIndex: index, time: Double(samples) / sampleRate))
            index += 1
        }
        return marks
    }
}

/// The generation a boundary callback must name. Pause, seek, and barge-in mint a new epoch.
public struct SpeechBoundaryTurn: Equatable, Sendable {
    public var generation: PlaybackGeneration
    public var epoch: UInt64

    public init(generation: PlaybackGeneration, epoch: UInt64) {
        self.generation = generation
        self.epoch = epoch
    }
}

/// One phrase or word boundary offered to the playback clock.
public struct SpeechBoundaryReport: Equatable, Sendable {
    public var phraseID: String
    public var edge: PhraseEdge
    public var wordIndex: Int?
    public var generation: PlaybackGeneration
    public var epoch: UInt64
    /// Provider word or phrase time, in seconds. This wins when it is finite and not past the heard samples.
    public var alignmentTime: Double?
    public var sampleIndex: Int?
    public var sampleRate: Double?
    /// A callback time with no alignment and no sample index. Labeled best-effort. It is not alignment.
    public var boundaryHint: Double?

    public init(phraseID: String, edge: PhraseEdge, wordIndex: Int? = nil, generation: PlaybackGeneration, epoch: UInt64,
                alignmentTime: Double? = nil, sampleIndex: Int? = nil, sampleRate: Double? = nil, boundaryHint: Double? = nil) {
        self.phraseID = phraseID
        self.edge = edge
        self.wordIndex = wordIndex
        self.generation = generation
        self.epoch = epoch
        self.alignmentTime = alignmentTime
        self.sampleIndex = sampleIndex
        self.sampleRate = sampleRate
        self.boundaryHint = boundaryHint
    }
}

public struct SpeechPlayheadChoice: Equatable, Sendable {
    public var time: Double
    public var quality: AlignmentQuality
    public var label: String
    /// Static fallback does not move the playhead.
    public var movesPlayhead: Bool

    public init(time: Double, quality: AlignmentQuality, label: String, movesPlayhead: Bool) {
        self.time = time
        self.quality = quality
        self.label = label
        self.movesPlayhead = movesPlayhead
    }
}

public struct SpeechPlayheadAdvance: Equatable, Sendable {
    public var accepted: Bool
    public var stale: Bool
    public var playhead: Double
    public var quality: AlignmentQuality
    public var label: String
    public var generation: PlaybackGeneration
    public var state: PlaybackTransportState

    public init(accepted: Bool, stale: Bool, playhead: Double, quality: AlignmentQuality, label: String,
                generation: PlaybackGeneration, state: PlaybackTransportState) {
        self.accepted = accepted
        self.stale = stale
        self.playhead = playhead
        self.quality = quality
        self.label = label
        self.generation = generation
        self.state = state
    }
}

/// Preference for the time a boundary may write into the sample playhead.
/// Provider alignment, then sample counts, then a labeled best-effort boundary, then a static fallback.
public enum SpeechPlayheadLadder {
    public static let providerAlignment = "provider-alignment"
    public static let sampleCount = "sample-count"
    public static let bestEffortBoundary = "best-effort-boundary"
    public static let staticFallback = "static-fallback"

    public static func choose(_ report: SpeechBoundaryReport) -> SpeechPlayheadChoice {
        if let time = report.alignmentTime, time.isFinite, time >= 0 {
            let quality: AlignmentQuality = report.wordIndex == nil ? .phrase : .word
            return SpeechPlayheadChoice(time: time, quality: quality, label: providerAlignment, movesPlayhead: true)
        }
        if let index = report.sampleIndex, let rate = report.sampleRate,
           index >= 0, rate.isFinite, rate >= 8_000, rate <= 192_000 {
            return SpeechPlayheadChoice(time: Double(index) / rate, quality: .phrase, label: sampleCount, movesPlayhead: true)
        }
        if let hint = report.boundaryHint, hint.isFinite, hint >= 0 {
            return SpeechPlayheadChoice(time: hint, quality: .boundaryCallback, label: bestEffortBoundary, movesPlayhead: true)
        }
        return SpeechPlayheadChoice(time: 0, quality: .staticFallback, label: staticFallback, movesPlayhead: false)
    }
}

/// Builds the one boundary a heard sample is allowed to apply.
/// Alignment is used only for a mark at or before the heard sample. It does not run ahead of those samples.
/// When every provided mark is already behind the phrase end, the phrase end is a sample count.
public enum SpeechOutputBoundaries {
    public static func report(phraseID: String, edge: PhraseEdge, generation: PlaybackGeneration, epoch: UInt64,
                              wordMarks: [SpeechWordMark], heardFrames: Int?, sampleRate: Double,
                              phraseEndFrames: Int?, boundaryHint: Double?) -> SpeechBoundaryReport {
        let heardTime: Double? = {
            guard let heardFrames, heardFrames >= 0, sampleRate.isFinite, sampleRate >= 8_000, sampleRate <= 192_000 else { return nil }
            return Double(heardFrames) / sampleRate
        }()
        if let heardTime, let heardFrames {
            let due = wordMarks.filter { $0.time.isFinite && $0.time >= 0 && $0.time <= heardTime + 0.000_001 }
            if let mark = due.max(by: { $0.time < $1.time }) {
                let allHeard = wordMarks.allSatisfy { $0.time.isFinite && $0.time <= heardTime + 0.000_001 }
                if allHeard, let phraseEndFrames, heardFrames >= phraseEndFrames, phraseEndFrames > 0 {
                    return SpeechBoundaryReport(phraseID: phraseID, edge: .end, generation: generation, epoch: epoch,
                                                 sampleIndex: phraseEndFrames, sampleRate: sampleRate)
                }
                return SpeechBoundaryReport(phraseID: phraseID, edge: edge, wordIndex: mark.wordIndex,
                                             generation: generation, epoch: epoch, alignmentTime: mark.time,
                                             sampleIndex: heardFrames, sampleRate: sampleRate)
            }
            if wordMarks.isEmpty || due.isEmpty {
                return SpeechBoundaryReport(phraseID: phraseID, edge: edge, generation: generation, epoch: epoch,
                                             sampleIndex: heardFrames, sampleRate: sampleRate)
            }
        }
        if let hint = boundaryHint, hint.isFinite, hint >= 0 {
            return SpeechBoundaryReport(phraseID: phraseID, edge: edge, generation: generation, epoch: epoch, boundaryHint: hint)
        }
        return SpeechBoundaryReport(phraseID: phraseID, edge: edge, generation: generation, epoch: epoch)
    }
}
