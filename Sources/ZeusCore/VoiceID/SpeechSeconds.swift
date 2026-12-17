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

    public static func seconds(samples: [Float], sampleRate: Int = 16_000) -> Double {
        let frameLength = max(1, Int((Double(sampleRate) * frameSeconds).rounded()))
        let frames = samples.count / frameLength
        guard frames > 0 else { return 0 }
        var loudness = [Double](repeating: 0, count: frames)
        var loudest = 0.0
        for frame in 0..<frames {
            var squares = 0.0
            for index in (frame * frameLength)..<((frame + 1) * frameLength) {
                let value = Double(samples[index])
                guard value.isFinite else { squares = .infinity; break }
                squares += value * value
            }
            let rms = (squares / Double(frameLength)).squareRoot()
            loudness[frame] = rms.isFinite ? rms : 0
            loudest = max(loudest, loudness[frame])
        }
        guard loudest > absoluteFloor else { return 0 }
        let threshold = max(relativeFloor * loudest, absoluteFloor)
        return Double(loudness.filter { $0 > threshold }.count) * frameSeconds
    }
}
