import Foundation

/// The bundled Classic files are a quiet two-note gesture (peak near 0.05) padded out to
/// about 1.16 seconds, most of it silence. A hold that starts listening needs that gesture
/// at the Crystal page-cue peak, without the empty tail.
public enum MurmurHoldPolish {
    /// Crystal's peak, before the Settings volume slider.
    public static let targetPeak: Float = 0.16
    /// A near-silent file is not lifted into a noise blast.
    public static let maxGain: Float = 6
    /// Samples quieter than this are the pad around the gesture, not the gesture.
    public static let audibleFloor: Float = 0.008
    public static let leadPadSeconds = 0.005
    public static let releasePadSeconds = 0.024
    public static let fadeInSeconds = 0.006
    public static let fadeOutSeconds = 0.012

    /// Trims the silent pad, fades the cut, and sets the loudest point to `targetPeak`
    /// unless that would exceed `maxGain`.
    public static func shape(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard sampleRate > 0 else { return [] }
        let finite = samples.map { $0.isFinite ? $0 : 0 }
        guard let first = finite.firstIndex(where: { abs($0) >= audibleFloor }),
              let last = finite.lastIndex(where: { abs($0) >= audibleFloor }) else { return [] }
        let start = max(0, first - frames(leadPadSeconds, rate: sampleRate))
        let end = min(finite.count - 1, last + frames(releasePadSeconds, rate: sampleRate))
        var clip = Array(finite[start...end])
        let peak = clip.map { abs($0) }.max() ?? 0
        guard peak > 0 else { return [] }
        let gain = min(maxGain, targetPeak / peak)
        let fadeIn = min(clip.count / 2, frames(fadeInSeconds, rate: sampleRate))
        let fadeOut = min(clip.count / 2, frames(fadeOutSeconds, rate: sampleRate))
        for index in clip.indices {
            var value = clip[index] * gain
            if fadeIn > 0, index < fadeIn { value *= Float(index) / Float(fadeIn) }
            let fromEnd = clip.count - 1 - index
            if fadeOut > 0, fromEnd < fadeOut { value *= Float(fromEnd) / Float(fadeOut) }
            clip[index] = value
        }
        return clip
    }

    private static func frames(_ seconds: Double, rate: Int) -> Int {
        Int((seconds * Double(rate)).rounded())
    }
}
