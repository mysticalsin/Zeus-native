import Foundation

/// What may cross from a finished utterance into the model, and from a model reply into speech.
/// A partial, a blank, a cancelled turn, a capture failure, or a turn that is no longer current
/// never reaches the next stage.
public enum VoicePipelineSeam {
    public enum ModelAdmit: Equatable, Sendable {
        /// Trimmed final words for the model.
        case send(String)
        /// The turn ended with no words. Do not call the model.
        case nothingHeard
        /// The turn was cancelled, superseded, or failed capture. Do not call the model.
        case drop
    }

    public enum SpeechAdmit: Equatable, Sendable {
        /// Sanitized words for the current turn.
        case speak(String)
        /// A stale, cancelled, or empty reply stays silent.
        case silent
    }

    /// A final transcript may enter the model only while its speech generation and run are still current.
    public static func admitToModel(
        transcript: String,
        speechGeneration: Int,
        currentSpeechGeneration: Int,
        run: UInt64,
        currentRun: UInt64,
        cancelled: Bool,
        captureFailed: Bool
    ) -> ModelAdmit {
        if cancelled || captureFailed { return .drop }
        if speechGeneration != currentSpeechGeneration || run != currentRun { return .drop }
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .nothingHeard }
        return .send(trimmed)
    }

    /// Model text may be spoken only for the turn that is still current, after the reply sanitizer.
    public static func admitToSpeech(
        text: String,
        turn: UUID,
        currentTurn: UUID?,
        cancelled: Bool
    ) -> SpeechAdmit {
        if cancelled || currentTurn != turn { return .silent }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return .silent }
        return .speak(clean)
    }
}

/// One live caption. OpenAI finals replace the utterance. Gemini chunks append, and a finished
/// chunk closes it so the next chunk cannot stick to the previous turn.
public struct LiveTranscriptAssembly: Equatable, Sendable {
    public private(set) var text = ""
    public private(set) var complete = false

    public init() {}

    /// OpenAI input transcription. A final event is the whole utterance. A partial is a delta,
    /// and a partial after a final starts the next utterance.
    public mutating func applyOpenAI(text: String, isFinal: Bool) {
        if isFinal {
            self.text = text
            complete = true
            return
        }
        if complete {
            self.text = ""
            complete = false
        }
        self.text += text
    }

    /// Gemini transcription chunks are deltas. `finishes` closes the utterance.
    public mutating func applyGeminiChunk(_ chunk: String, finishes: Bool) {
        if complete {
            text = ""
            complete = false
        }
        text += chunk
        if finishes { complete = true }
    }

    public mutating func beginUtterance() {
        text = ""
        complete = false
    }

    public mutating func closeUtterance() {
        complete = true
    }
}

/// Which realtime backend may hold the microphone. Starting one displaces the other.
public enum LiveVoiceBackend: String, Equatable, Sendable {
    case openAI
    case gemini
}

public struct LiveVoiceBackendPath: Equatable, Sendable {
    public private(set) var holder: LiveVoiceBackend?
    public private(set) var token: UInt64 = 0

    public init() {}

    /// The previous holder when it is someone else, and the token that may release this claim.
    public mutating func claim(_ next: LiveVoiceBackend) -> (displaced: LiveVoiceBackend?, token: UInt64) {
        let previous = holder
        holder = next
        token &+= 1
        let displaced = previous == next ? nil : previous
        return (displaced, token)
    }

    /// Drops the claim only when `who` still holds `token`. A newer claim is left alone.
    public mutating func release(_ who: LiveVoiceBackend, token: UInt64) {
        guard holder == who, self.token == token else { return }
        holder = nil
    }

    public func holds(_ who: LiveVoiceBackend) -> Bool { holder == who }
}

/// Process-wide lease so OpenAI Live and Gemini Live cannot both own the microphone.
public final class LiveVoiceBackendGate: @unchecked Sendable {
    public static let shared = LiveVoiceBackendGate()

    private let lock = NSLock()
    private var path = LiveVoiceBackendPath()

    public init() {}

    public func claim(_ next: LiveVoiceBackend) -> (displaced: LiveVoiceBackend?, token: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        return path.claim(next)
    }

    public func release(_ who: LiveVoiceBackend, token: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        path.release(who, token: token)
    }

    public func holds(_ who: LiveVoiceBackend) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return path.holds(who)
    }
}
