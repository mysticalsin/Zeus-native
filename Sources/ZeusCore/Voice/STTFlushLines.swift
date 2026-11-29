import Foundation

/// Tip-exact `stt-latency` and `stt-failure` details for voice.log.
///
/// The packaged flush writes both lines for any generation above zero.
/// A cancel during open used to refuse the write, so a cold run and five warm
/// runs left voice.log with neither line. Generation zero is still not a turn.
public enum STTFlushLines {
    public static let talkHold = "talk-hold"
    public static let murmurTap = "murmur-tap"
    public static let latencyStage = "stt-latency"
    public static let failureStage = "stt-failure"

    /// `none` when text landed or this turn was not counting Apple text.
    /// `aborted` when the turn was cancelled. `no_text` when it ended empty.
    public static func failureWord(cancelled: Bool, textLanded: Bool) -> String {
        if cancelled { return "aborted" }
        if textLanded { return "none" }
        return "no_text"
    }

    /// Both voice.log details, or nil when no turn was armed.
    /// `cancelled` does not suppress the lines. It only chooses the failure word
    /// when the caller passes that word in `failure`.
    public static func details(generation: Int, cancelled: Bool, path: String,
                               keyDown: String = "0", captureStart: String = "-",
                               speechStart: String = "-", silenceDetected: String = "-",
                               endpointFired: String = "-", modelReady: String = "-",
                               firstPartial: String = "-", finalTranscript: String = "-",
                               deliveredToUI: String = "-", failure: String,
                               attempts: Int, failedTurns: Int) -> [STTVoiceLogLine]? {
        guard generation > 0 else { return nil }
        _ = cancelled
        let latency = [
            "path=\(path) key_down=\(keyDown)",
            "capture: capture_start=\(captureStart)",
            "vad: speech_start=\(speechStart) silence_detected=\(silenceDetected) endpoint_fired=\(endpointFired)",
            "asr: model_ready=\(modelReady) first_partial=\(firstPartial) final_transcript=\(finalTranscript)",
            "delivery: delivered_to_ui=\(deliveredToUI)",
            "failure=\(failure)",
        ].joined(separator: " | ")
        let rate = attempts > 0 ? Double(failedTurns) / Double(attempts) : 0
        let failureLine = "failure_rate path=\(path) attempts=\(attempts) failed_turns=\(failedTurns) rate=\(String(format: "%.3f", rate))"
        return [
            STTVoiceLogLine(stage: latencyStage, detail: latency),
            STTVoiceLogLine(stage: failureStage, detail: failureLine),
        ]
    }

    /// Words for a turn the flush already counted. The path is not an argument.
    /// Generation zero stays quiet, the same gate `details` uses.
    public static func flushReadout(generation: Int, cancelled: Bool, textLanded: Bool, note: String = "") -> String {
        FlushLineReadout.title(generation: generation, cancelled: cancelled, textLanded: textLanded, note: note)
    }
}

public struct STTVoiceLogLine: Equatable, Sendable {
    public let stage: String
    public let detail: String

    public init(stage: String, detail: String) {
        self.stage = stage
        self.detail = detail
    }
}

/// Words for a turn the flush already counted.
///
/// Generation zero stays quiet. A cancelled turn speaks first, then a turn whose
/// text landed, then an empty turn. The path is not an argument. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum FlushLineReadout {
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

    /// Empty when no turn was armed. Otherwise the ending, then the trimmed note when it is not empty.
    public static func title(generation: Int, cancelled: Bool, textLanded: Bool, note: String) -> String {
        guard generation > 0 else { return "" }
        let head: String
        if cancelled {
            head = "Aborted"
        } else if textLanded {
            head = "Heard"
        } else {
            head = "No text"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
