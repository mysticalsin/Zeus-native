import Foundation

/// Log-safe key presence checks for TTS providers (K2). Never log key material.
public enum VoiceProviderKeychain {
    public static let service = "com.zeus.app"

    public static func logLine(present: Bool) -> String {
        present ? "key present" : "key missing"
    }

    public static func accounts(for provider: VoiceTTSProvider) -> [String] {
        switch provider {
        case .elevenLabs: ["elevenlabs.api-key"]
        case .chatterbox: ["chatterbox.api-key"]
        case .openAICompatible: ["openai-tts.api-key"]
        case .gemini: ["gemini-tts.api-key"]
        case .googleCloud: ["google-cloud-tts.api-key"]
        case .kokoro: []
        }
    }

    /// Words for the voice row. A closed row and a local engine stay quiet, so a note is not spoken.
    /// The key itself is not an argument.
    public static func keyReadout(provider: VoiceTTSProvider, armed: Bool, present: Bool, paused: Bool, note: String = "") -> String {
        VoiceKeyReadout.title(armed: armed, needsKey: provider.needsKey, present: present, paused: paused, note: note)
    }
}

/// Words for the voice key row.
///
/// A closed row stays quiet. A local engine stays quiet, so a note is not spoken.
/// A paused cloud voice speaks first, then a saved key, then a missing key.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay. The key is not an argument.
public enum VoiceKeyReadout {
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

    /// Empty when the row is closed or the engine keeps its voice on this Mac.
    /// Otherwise the ending, then the trimmed note when it is not empty.
    public static func title(armed: Bool, needsKey: Bool, present: Bool, paused: Bool, note: String) -> String {
        guard armed, needsKey else { return "" }
        let head: String
        if paused {
            head = "Paused"
        } else if present {
            head = "Ready"
        } else {
            head = "Needs key"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
