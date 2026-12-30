import Foundation

/// Cuts the wake listener's buffer down to the wake phrase. The buffer also holds room audio from before the phrase
/// and silence after it, and judging that would score the room. Pure.
public enum VoiceIDTrim {
    /// Kept on each side of the voiced stretch, so the first and last syllable are not clipped.
    public static let padSeconds = 0.15

    /// `samples[windowStart...]` from the start of the recognition window, cut to its voiced stretch plus a pad. A nil
    /// `windowStart` (not known) trims silence only; one outside the clip is clamped. Nothing voiced gives nothing.
    public static func window(samples: [Float], windowStart: Int?, sampleRate: Int = 16_000) -> [Float] {
        guard !samples.isEmpty, sampleRate >= SpeechSeconds.minimumSampleRate else { return [] }
        let begin = min(max(windowStart ?? 0, 0), samples.count)
        let pad = Int((padSeconds * Double(sampleRate)).rounded())
        let slice = Array(samples[begin...])
        guard let voiced = SpeechSeconds.voicedRange(samples: slice, sampleRate: sampleRate) else { return [] }
        var low = max(voiced.lowerBound - pad, 0)
        var high = min(voiced.upperBound + pad, slice.count)
        let target = min(sampleRate, slice.count)
        if high - low < target {
            let deficit = target - (high - low)
            let growLeft = min(deficit / 2, low)
            low -= growLeft
            let growRight = min(deficit - growLeft, slice.count - high)
            high += growRight
            let remaining = target - (high - low)
            if remaining > 0 { low = max(0, low - remaining) }
        }
        return Array(slice[low..<high])
    }
}
