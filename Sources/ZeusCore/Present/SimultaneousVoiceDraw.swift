import Foundation

/// Which marks of one spoken explanation are allowed on screen.
///
/// The opening mark can be up while the first sentence is still being prepared, so speech and
/// drawing share the turn. Each later mark waits for that sentence's audio start. Wall time
/// cannot pull a later mark ahead of speech. A stopped turn is retired: a late audio start from
/// that generation does not write the next turn's clock and does not admit a mark.
///
/// This is not an audio device clock. A test calls `noteAudioStart` and `noteElapsed`. Live
/// provider playback was not run, and a measurement here is not a hardware percentile.
public struct SimultaneousVoiceDraw: Equatable, Sendable {
    /// Same spacing the silent explain schedule uses. A spoken turn does not use it for later marks.
    public static let gap: TimeInterval = 0.7

    public private(set) var generation: UInt64 = 0
    public private(set) var sentenceCount = 0
    public private(set) var speak = false
    public private(set) var isRetired = false
    public private(set) var beats: [Int] = []
    public private(set) var audioStarts: [TimeInterval?] = []
    public private(set) var revealedMarks: [Int] = []

    public init() {}

    public var isComplete: Bool { !beats.isEmpty && revealedMarks.count == beats.count }

    /// Starts a turn. The previous generation, if any, can no longer admit marks.
    public mutating func begin(sentenceCount: Int, speak: Bool, beats: [Int]) {
        generation &+= 1
        if generation == 0 { generation = 1 }
        let count = max(sentenceCount, 1)
        self.sentenceCount = count
        self.speak = speak
        isRetired = false
        var included = Set<Int>()
        var ordered: [Int] = []
        for beat in beats.sorted() where beat >= 0 && beat < count && included.insert(beat).inserted {
            ordered.append(beat)
        }
        self.beats = ordered.isEmpty ? [0] : ordered
        audioStarts = Array(repeating: nil, count: count)
        revealedMarks = []
    }

    /// Drops this generation. Later audio starts for it are ignored.
    public mutating func retire() {
        isRetired = true
    }

    /// Audio for sentence `index` on `generation`. Nil when this turn must ignore the event.
    /// An empty array was accepted and admitted nothing new. The first finite, non-negative time
    /// for an index wins. Marks stay in beat order: a later sentence stored early waits.
    public mutating func noteAudioStart(generation: UInt64, index: Int, at time: TimeInterval) -> [Int]? {
        guard !isRetired, generation == self.generation, speak else { return nil }
        guard index >= 0, index < sentenceCount, time.isFinite, time >= 0 else { return nil }
        if audioStarts[index] == nil {
            audioStarts[index] = time
        }
        return drain(through: nil)
    }

    /// Silent turns follow `gap`. A spoken turn may show the opening mark and nothing after it.
    /// Once any sentence has an audio start, elapsed time admits nothing more.
    public mutating func noteElapsed(_ elapsed: TimeInterval) -> [Int] {
        guard !isRetired, elapsed.isFinite else { return [] }
        if speak {
            guard revealedMarks.isEmpty, !audioStarts.contains(where: { $0 != nil }), let opening = beats.first else { return [] }
            revealedMarks.append(opening)
            return [opening]
        }
        return admitSilent(due: dueCount(at: elapsed))
    }

    /// The marks visible at `elapsed`. A spoken turn keeps the opening mark, then each later
    /// beat whose audio start is at or before `elapsed`. A silent turn uses the gap schedule
    /// and ignores audio starts. A non-finite time stays on the opening mark.
    public static func marksVisible(at elapsed: TimeInterval, audioStarts: [TimeInterval?], speechArmed: Bool, beats: [Int]) -> [Int] {
        var gate = SimultaneousVoiceDraw()
        let highestBeat = beats.max() ?? 0
        let count = max(highestBeat + 1, audioStarts.count, 1)
        gate.begin(sentenceCount: count, speak: speechArmed, beats: beats)
        if speechArmed {
            _ = gate.noteElapsed(0)
            let limit = elapsed.isFinite ? max(elapsed, 0) : 0
            let generation = gate.generation
            for (index, start) in audioStarts.enumerated() {
                guard let start, start.isFinite, start >= 0, start <= limit else { continue }
                _ = gate.noteAudioStart(generation: generation, index: index, at: start)
            }
            return gate.revealedMarks
        }
        _ = gate.noteElapsed(elapsed.isFinite ? elapsed : 0)
        return gate.revealedMarks
    }

    /// `explainAudioStarts` is at least `minimum` long so a pen index stays in range.
    public func paddedStarts(minimum: Int) -> [TimeInterval?] {
        guard audioStarts.count < minimum else { return audioStarts }
        return audioStarts + Array(repeating: nil, count: minimum - audioStarts.count)
    }

    private mutating func drain(through elapsed: TimeInterval?) -> [Int] {
        var fresh: [Int] = []
        var cursor = revealedMarks.count
        while cursor < beats.count {
            let beat = beats[cursor]
            guard beat >= 0, beat < audioStarts.count, let start = audioStarts[beat], start.isFinite else { break }
            if let elapsed, start > elapsed { break }
            revealedMarks.append(beat)
            fresh.append(beat)
            cursor += 1
        }
        return fresh
    }

    private mutating func admitSilent(due: Int) -> [Int] {
        let count = min(max(due, 0), beats.count)
        guard beats.prefix(revealedMarks.count).elementsEqual(revealedMarks) else { return [] }
        let fresh = Array(beats.prefix(count).dropFirst(revealedMarks.count))
        revealedMarks.append(contentsOf: fresh)
        return fresh
    }

    private func dueCount(at elapsed: TimeInterval) -> Int {
        guard !beats.isEmpty else { return 0 }
        guard elapsed.isFinite, elapsed > 0 else { return 1 }
        let raw = elapsed / Self.gap
        if !raw.isFinite || raw >= Double(beats.count) { return beats.count }
        let steps = Int(raw.rounded(.down))
        return min(beats.count, max(steps + 1, 1))
    }
}
