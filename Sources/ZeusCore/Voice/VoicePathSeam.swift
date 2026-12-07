import Foundation

/// The three handoffs on one voice turn: what the recogniser heard, what the model wrote,
/// and what a voice is asked to say.
///
/// A press that replaces a turn must not let the old stop close the new microphone, the old
/// transcript reach a model, or the old reply start speaking. Each handoff drops when the turn
/// was cancelled or is no longer the current one. Blank edges are space, tab, newline, carriage
/// return, and no-break space. A zero-width space and an ideographic space stay. Other C0
/// controls and DEL are removed before the next stage sees the text.
///
/// This type does not open a microphone, call a model, read a key, or play audio.
public enum VoicePathSeam {
    public static let asrLimit = 8_000
    public static let modelLimit = 4_000
    public static let ttsLimit = 4_000

    /// How many scalars a handoff will read. The rest is ignored before the stage limit is applied.
    public static let scanCap = 16_384

    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a handoff is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    public enum Drop: String, Equatable, Sendable {
        case cancelled
        case superseded
        case empty
    }

    public enum Decision: Equatable, Sendable {
        case proceed(String)
        case drop(Drop)
    }

    /// The recogniser's transcript may enter the model only for the generation that heard it.
    public static func admitASR(transcript: String, ownedGeneration: Int, activeGeneration: Int, cancelled: Bool) -> Decision {
        admit(transcript, cancelled: cancelled, matches: ownedGeneration == activeGeneration, limit: asrLimit)
    }

    /// A model sentence may be spoken only while that turn is still the one in flight.
    /// Nil means no other turn has claimed the slot, so this one may continue.
    public static func admitModel(text: String, ownedTurn: UUID, activeTurn: UUID?, cancelled: Bool) -> Decision {
        admit(text, cancelled: cancelled, matches: activeTurn == nil || activeTurn == ownedTurn, limit: modelLimit)
    }

    /// A line may be queued for speech only while its speak epoch is still current.
    public static func admitTTS(text: String, ownedEpoch: Int, activeEpoch: Int, cancelled: Bool) -> Decision {
        admit(text, cancelled: cancelled, matches: ownedEpoch == activeEpoch, limit: ttsLimit)
    }

    public static func generationIsLive(owned: Int, active: Int, cancelled: Bool) -> Bool {
        !cancelled && owned == active
    }

    public static func turnIsLive(ownedTurn: UUID, activeTurn: UUID?, cancelled: Bool) -> Bool {
        if cancelled { return false }
        return activeTurn == nil || activeTurn == ownedTurn
    }

    /// Rendered audio may be scheduled only for the epoch that asked for it, and not after stop.
    public static func ttsMayCommit(ownedEpoch: Int, activeEpoch: Int, cancelled: Bool) -> Bool {
        !cancelled && ownedEpoch == activeEpoch
    }

    /// A stop may close only the capture session it was given.
    public static func mayStopCapture(ownedSession: Int, activeSession: Int) -> Bool {
        ownedSession == activeSession
    }

    /// A latency flush may write only the speech-to-text generation the stop claimed.
    public static func mayFlushSTT(ownedGeneration: Int, activeGeneration: Int, alreadyFlushed: Bool) -> Bool {
        !alreadyFlushed && ownedGeneration > 0 && ownedGeneration == activeGeneration
    }

    /// Removes C0 controls and DEL, except blank scalars, then trims those blanks and cuts to `limit`.
    public static func cleaned(_ raw: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        var kept: [Unicode.Scalar] = []
        kept.reserveCapacity(min(raw.unicodeScalars.count, scanCap))
        for scalar in raw.unicodeScalars {
            if kept.count >= scanCap { break }
            let value = scalar.value
            if value < 0x20 || value == 0x7F {
                if blankScalars.contains(scalar) { kept.append(scalar) }
                continue
            }
            kept.append(scalar)
        }
        let trimmed = trimmedScalars(kept)
        if trimmed.count <= limit {
            return String(String.UnicodeScalarView(trimmed))
        }
        return String(String.UnicodeScalarView(trimmedScalars(Array(trimmed.prefix(limit)))))
    }

    private static func admit(_ raw: String, cancelled: Bool, matches: Bool, limit: Int) -> Decision {
        if cancelled { return .drop(.cancelled) }
        if !matches { return .drop(.superseded) }
        let text = cleaned(raw, limit: limit)
        if text.isEmpty { return .drop(.empty) }
        return .proceed(text)
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    private static func trimmedScalars(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var start = 0
        var end = scalars.count
        while start < end, blankScalars.contains(scalars[start]) { start += 1 }
        while end > start, blankScalars.contains(scalars[end - 1]) { end -= 1 }
        return Array(scalars[start..<end])
    }
}

/// Whether a fresh Apple speech-recognition task may be opened or stored.
///
/// The decision is portable. Creating the `SFSpeech` task stays in the Apple speech input.
/// A local-model-only turn never reopens Apple recognition. A stop, a newer capture session,
/// or a newer recovery attempt cancels the task instead of installing it.
public enum AppleASRRecovery {
    /// Apple recognition may open another request for this session.
    public static func mayReopen(appleRecognition: Bool, ownedSession: Int, activeSession: Int, stopping: Bool) -> Bool {
        appleRecognition && !stopping && ownedSession == activeSession
    }

    /// The task just created may be stored only while that attempt is still the newest one.
    public static func mayInstall(
        appleRecognition: Bool,
        ownedSession: Int,
        activeSession: Int,
        stopping: Bool,
        ownedAttempt: Int,
        activeAttempt: Int
    ) -> Bool {
        mayReopen(
            appleRecognition: appleRecognition,
            ownedSession: ownedSession,
            activeSession: activeSession,
            stopping: stopping
        ) && ownedAttempt > 0 && ownedAttempt == activeAttempt
    }
}
