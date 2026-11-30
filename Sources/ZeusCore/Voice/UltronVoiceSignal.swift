import Foundation

/// A subtle metallic texture for already-synthesized speech. This is amplitude modulation,
/// not pitch shifting. Multiplication keeps pauses silent instead of adding a free-running tone.
public enum UltronVoiceSignal {
    public static func process(_ samples: [Float], intensity: Float, sampleRate: Double, sampleOffset: Double = 0) -> [Float] {
        guard intensity.isFinite, intensity > 0.01, sampleRate.isFinite, sampleRate > 0,
              sampleOffset.isFinite, sampleOffset >= 0 else { return samples }
        let amount = min(intensity, 1)
        let depth = 0.08 * amount
        let gain = 0.92 + 0.08 * amount
        // Frequency is in hertz so 24 kHz and 48 kHz providers get the same texture.
        let phaseStep = 2 * Double.pi * 580 / sampleRate
        guard phaseStep.isFinite else { return samples }
        return samples.enumerated().map { index, sample in
            guard sample.isFinite else { return 0 }
            // A stream carries its absolute sample offset between chunks. Add as Double so a
            // long-running stream never overflows an integer frame counter.
            let phase = (sampleOffset + Double(index)) * phaseStep
            guard phase.isFinite else { return max(-1, min(1, sample)) }
            let modulation = 1 + depth * Float(sin(phase))
            return max(-1, min(1, sample * modulation * gain))
        }
    }

    /// Words for a texture decision `process` already made. The samples are not an argument.
    /// A non-finite intensity or sample rate stays quiet. A weak intensity speaks `Off`.
    /// A dead rate or a bad offset speaks `Plain`. A reading that will modulate speaks `Textured`.
    public static func signalReadout(intensity: Float, sampleRate: Double, sampleOffset: Double = 0, note: String = "") -> String {
        UltronVoiceSignalReadout.title(intensity: intensity, sampleRate: sampleRate, sampleOffset: sampleOffset, note: note)
    }
}

/// Words for a texture decision already made.
///
/// A non-finite intensity or sample rate stays quiet. A weak intensity speaks first, then a dead
/// rate or a bad offset, then a reading that will modulate. The samples are not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum UltronVoiceSignalReadout {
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

    /// Empty when the intensity or the sample rate is not finite. Otherwise the decision, then the trimmed note.
    public static func title(intensity: Float, sampleRate: Double, sampleOffset: Double, note: String) -> String {
        guard intensity.isFinite, sampleRate.isFinite else { return "" }
        let head: String
        if intensity <= 0.01 {
            head = "Off"
        } else if sampleRate <= 0 || !sampleOffset.isFinite || sampleOffset < 0 {
            head = "Plain"
        } else {
            head = "Textured"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
