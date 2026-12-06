import Foundation

/// Pass 2 for the Command-hold Murmur cue.
///
/// `StartClassic.m4a` and `StopClassic.m4a` are a quiet two-note gesture (peaks about
/// 0.052 and 0.044) padded out to 1.16 seconds. Crystal, the default page cue, peaks
/// at about 0.16 and lasts 0.26 seconds. A hold trims the pad, drops a DC bias, fades
/// the cut, and sets the loudest point to that Crystal peak unless the lift would
/// exceed `maxGain`. Anything past `maxSeconds` is the tail, not a longer chime.
public enum MurmurHoldPolish {
    /// Crystal's peak on `dictation_crystal_start.wav`, before the Settings volume slider.
    public static let targetPeak: Float = 0.16
    /// A near-silent file is not lifted into a noise blast.
    public static let maxGain: Float = 6
    /// Samples quieter than this are the pad around the gesture, not the gesture.
    public static let audibleFloor: Float = 0.008
    public static let leadPadSeconds = 0.004
    public static let releasePadSeconds = 0.020
    public static let fadeInSeconds = 0.004
    public static let fadeOutSeconds = 0.010
    /// The audible Classic gesture is about 0.18 seconds. A longer result would cover speech.
    public static let maxSeconds = 0.28

    /// Trims the silent pad, removes a constant bias, fades the cut, and levels the peak.
    public static func shape(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard sampleRate > 0 else { return [] }
        let finite = samples.map { $0.isFinite ? $0 : 0 }
        guard let first = finite.firstIndex(where: { abs($0) >= audibleFloor }),
              let last = finite.lastIndex(where: { abs($0) >= audibleFloor }) else { return [] }
        let start = max(0, first - frames(leadPadSeconds, rate: sampleRate))
        let end = min(finite.count - 1, last + frames(releasePadSeconds, rate: sampleRate))
        var clip = Array(finite[start...end])
        let cap = frames(maxSeconds, rate: sampleRate)
        if clip.count > cap { clip.removeSubrange(cap...) }
        let mean = clip.reduce(Float(0), +) / Float(clip.count)
        for index in clip.indices { clip[index] -= mean }
        let peak = clip.map { abs($0) }.max() ?? 0
        // A constant bias collapses to dust. It is not a cue.
        guard peak >= audibleFloor else { return [] }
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
