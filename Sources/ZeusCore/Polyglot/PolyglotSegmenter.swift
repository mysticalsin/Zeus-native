import Foundation

/// Cuts a stream of 16 kHz mono audio into utterances by energy: a short run of loud frames starts
/// one, about 0.7 s of quiet ends it. While someone keeps talking it also hands out a growing
/// partial every few seconds, and it cuts a very long monologue so captions never lag.
public struct PolyglotSegmenter: Sendable {
    public struct Config: Sendable {
        public var sampleRate = 16_000
        /// 20 ms frames.
        public var frame = 320
        public var threshold: Float = 0.012
        public var startFrames = 3
        public var hangoverFrames = 35
        public var prerollFrames = 10
        public var minSpeechFrames = 15
        public var maxFrames = 750
        public var partialEveryFrames = 150
        public init() {}
    }

    /// Every event names its utterance: a partial and the final that settles it share the number,
    /// which counts up for the life of this segmenter (a long monologue cut mid-speech starts a new one).
    public enum Event: Equatable, Sendable {
        case partial(utterance: Int, samples: [Float])
        case final(utterance: Int, samples: [Float])
    }

    private let config: Config
    private var utterance = 0
    private var pending: [Float] = []
    private var speaking = false
    private var preroll: [[Float]] = []
    private var current: [Float] = []
    private var loudRun = 0
    private var silentRun = 0
    private var speechFrames = 0
    private var floor: Float = 0

    public init(config: Config = Config()) {
        var sanitized = config
        sanitized.sampleRate = max(1, config.sampleRate)
        sanitized.frame = max(1, config.frame)
        sanitized.threshold = (config.threshold.isFinite && config.threshold > 0) ? config.threshold : 0.012
        sanitized.startFrames = max(1, config.startFrames)
        sanitized.hangoverFrames = max(1, config.hangoverFrames)
        sanitized.prerollFrames = max(0, config.prerollFrames)
        sanitized.minSpeechFrames = max(1, config.minSpeechFrames)
        sanitized.maxFrames = max(1, config.maxFrames)
        sanitized.partialEveryFrames = max(1, config.partialEveryFrames)
        self.config = sanitized
    }

    public var isSpeaking: Bool { speaking }

    /// Spoken hearing. Samples are not an argument. A note is trimmed by `SegmentHeardReadout`.
    public func heard(note: String = "") -> String {
        SegmentHeardReadout.title(speaking: isSpeaking, note: note)
    }

    public mutating func feed(_ samples: [Float]) -> [Event] {
        pending.append(contentsOf: samples)
        var events: [Event] = []
        while pending.count >= config.frame {
            let frame = Array(pending.prefix(config.frame))
            pending.removeFirst(config.frame)
            step(frame, into: &events)
        }
        return events
    }

    /// The listener stopped: whatever was being said still counts.
    public mutating func flush() -> [Event] {
        var events: [Event] = []
        if speaking, speechFrames >= config.minSpeechFrames {
            events.append(.final(utterance: utterance, samples: trimmed()))
        }
        reset()
        pending.removeAll()
        return events
    }

    private func rms(_ frame: [Float]) -> Float {
        guard !frame.isEmpty else { return 0 }
        var sum = 0.0
        var finiteCount = 0
        for sample in frame where sample.isFinite {
            let value = Double(sample)
            sum += value * value
            finiteCount += 1
        }
        guard finiteCount > 0 else { return 0 }
        let root = (sum / Double(finiteCount)).squareRoot()
        guard root.isFinite else { return 0 }
        return Float(min(root, Double(Float.greatestFiniteMagnitude)))
    }

    private mutating func step(_ frame: [Float], into events: inout [Event]) {
        let level = rms(frame)
        let loud = level.isFinite && level > max(config.threshold, floor * 2.5)
        if !speaking {
            if !loud, level.isFinite { floor = floor * 0.95 + level * 0.05 }
            preroll.append(frame)
            if preroll.count > config.prerollFrames { preroll.removeFirst() }
            loudRun = loud ? loudRun + 1 : 0
            if loudRun >= config.startFrames {
                speaking = true
                utterance += 1
                current = preroll.flatMap { $0 }
                speechFrames = loudRun
                silentRun = 0
                preroll.removeAll()
            }
            return
        }
        current.append(contentsOf: frame)
        if loud {
            silentRun = 0
            speechFrames += 1
        } else {
            silentRun += 1
        }
        let frames = current.count / config.frame
        if silentRun >= config.hangoverFrames {
            if speechFrames >= config.minSpeechFrames { events.append(.final(utterance: utterance, samples: trimmed())) }
            reset()
        } else if frames >= config.maxFrames {
            events.append(.final(utterance: utterance, samples: current))
            utterance += 1
            current = []
            speechFrames = loud ? 1 : 0
            silentRun = 0
        } else if loud, frames > 0, frames % config.partialEveryFrames == 0 {
            events.append(.partial(utterance: utterance, samples: current))
        }
    }

    /// Drops the trailing silence but keeps a little tail so words do not end abruptly.
    private func trimmed() -> [Float] {
        let drop = max(silentRun - 5, 0) * config.frame
        return drop > 0 && drop < current.count ? Array(current.dropLast(drop)) : current
    }

    private mutating func reset() {
        speaking = false
        current = []
        loudRun = 0
        silentRun = 0
        speechFrames = 0
        preroll.removeAll()
    }
}

/// Spoken hearing for one polyglot segment.
///
/// Quiet stays quiet. Hearing speaks `Hearing`. Samples are not spoken. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum SegmentHeardReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Quiet when nothing is being heard. Otherwise Hearing, then the trimmed note when it is not empty.
    public static func title(speaking: Bool, note: String) -> String {
        guard speaking else { return "" }
        let extra = trimmedNote(note)
        if extra.isEmpty { return "Hearing" }
        return "Hearing \(extra)"
    }
}
