// Translated from OpenUltron voice_id.py _speech_seconds (Apache-2.0): the 20 ms frame energy gate.
import Foundation

/// How many seconds of a clip are actual voice. A short "yes" in a 1.5 second clip is mostly silence, and judging the
/// silence would reject the owner, so a clip with too little voice is not judged at all.
///
/// A 20 ms frame counts when its loudness is above 15% of the loudest frame and above a fixed floor. The floor is
/// Zeus's addition: without it a clip of pure room hiss counts as speech, because the loudest hiss frame is the
/// yardstick. A real voice model is the next step if this misjudges a noisy room.
public enum SpeechSeconds {
    /// Under this much voice a clip is "unjudged".
    public static let minimum = 0.8
    static let frameSeconds = 0.02
    static let relativeFloor = 0.15
    /// About -50 dBFS, RMS of a float sample.
    static let absoluteFloor = 0.003

    public static let minimumSampleRate = 8_000

    public static func seconds(samples: [Float], sampleRate: Int = 16_000) -> Double {
        guard sampleRate >= minimumSampleRate else { return 0 }
        let frameLength = max(1, Int((Double(sampleRate) * frameSeconds).rounded()))
        return Double(voicedFrames(samples: samples, frameLength: frameLength).filter { $0 }.count) * frameSeconds
    }

    /// The sample range from the first voiced frame to the end of the last one, or nil when nothing is voiced.
    public static func voicedRange(samples: [Float], sampleRate: Int = 16_000) -> Range<Int>? {
        guard sampleRate >= minimumSampleRate else { return nil }
        let frameLength = max(1, Int((Double(sampleRate) * frameSeconds).rounded()))
        let voiced = voicedFrames(samples: samples, frameLength: frameLength)
        guard let first = voiced.firstIndex(of: true), let last = voiced.lastIndex(of: true) else { return nil }
        return (first * frameLength)..<((last + 1) * frameLength)
    }

    private static func voicedFrames(samples: [Float], frameLength: Int) -> [Bool] {
        let frames = samples.count / frameLength
        guard frames > 0 else { return [] }
        var loudness = [Double](repeating: 0, count: frames)
        let invLength = 1.0 / Double(frameLength)
        for frame in 0..<frames {
            let start = frame * frameLength
            let end = start + frameLength
            var sum = 0.0
            var finite = true
            for index in start..<end {
                let value = Double(samples[index])
                guard value.isFinite else { finite = false; break }
                sum += value
            }
            guard finite else { continue }
            let mean = sum * invLength
            var squares = 0.0
            for index in start..<end {
                let centered = Double(samples[index]) - mean
                squares += centered * centered
            }
            let rms = (squares * invLength).squareRoot()
            loudness[frame] = rms.isFinite ? rms : 0
        }
        let active = loudness.filter { $0 > absoluteFloor }.sorted()
        guard !active.isEmpty else { return [Bool](repeating: false, count: frames) }
        // 95th percentile of active frames prevents a single 20 ms clap or mic bump from swallowing speech.
        let refIndex = min(active.count - 1, Int(Double(active.count - 1) * 0.95))
        let reference = active[refIndex]
        let threshold = max(relativeFloor * reference, absoluteFloor)
        return loudness.map { $0 > threshold }
    }
}
