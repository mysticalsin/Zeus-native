import Foundation

/// Inputs to the lesson state machine. The presenter and narrator translate real events
/// (stage mounted, beats parsed, a line finished playing, the talk key) into these.
public enum VisualizeLessonInput: Equatable, Sendable {
    /// Begin the lesson. `introText` is spoken immediately; nil or blank skips the intro.
    case start(introText: String?)
    /// The stage is on screen and can run `seekBeat`.
    case stageReady
    /// The stage could not be shown.
    case stageFailed
    /// `count` more beats were parsed from the model stream.
    case beatsAppended(count: Int)
    /// The model stream is complete; no more beats will come.
    case beatStreamEnded
    /// The line carrying `token` finished playing (or its muted time passed).
    case beatSpeechFinished(token: Int)
    case userPaused
    case userResumed
    case userSelectedBeat(Int)
    case lessonClosed
}

public enum VisualizeLessonCommand: Equatable, Sendable {
    /// Speak the opening line. No scene lead: there is nothing to seek yet.
    case speakIntro(text: String, token: Int)
    /// Move the scene to beat `k` (reveal its parts, camera, accents). Always precedes `speak(k)`.
    case seekBeat(Int)
    /// Download, but do not play, the audio of beat `k`.
    case prefetch(Int)
    case speak(beat: Int, token: Int)
    case stopSpeech
    case pauseStage
    case finished
}

/// Pure, token-guarded state machine behind a live lesson: inputs in, commands out.
/// It owns the order of a lesson and never touches audio or SceneKit.
///
/// Each beat is `seekBeat(k)`, `prefetch(k + 1)`, `speak(k)`. The narrator waits
/// `sceneLeadSeconds` between running the seek and starting the audio, so the scene moves just
/// ahead of the words. Every spoken line carries a token; a `beatSpeechFinished` with any other
/// token (a line the user skipped or paused) is ignored.
public struct VisualizeLessonPlan: Equatable, Sendable {
    /// How far the scene moves ahead of the voice.
    public static let sceneLeadSeconds: TimeInterval = 0.12

    private enum Phase: Equatable, Sendable {
        case notStarted
        case introSpeaking
        /// The intro is over (or skipped) and the stage is not ready yet.
        case waitingForStage
        case playing(beat: Int)
        /// The previous beat is done and beat `beat` has not streamed in yet.
        case waitingForBeat(beat: Int)
        /// `resumeBeat` is nil when the pause came before any beat began.
        case paused(resumeBeat: Int?)
        case finished
        /// The lesson had finished (silent loop) and the user paused the motion.
        case finishedPaused
        /// The stage could not be shown; nothing but closing is accepted.
        case failed
        case closed
    }

    private var phase: Phase = .notStarted
    private var isStageReady = false
    private var knownBeatCount = 0
    private var hasBeatStreamEnded = false
    private var nextToken = 1
    private var currentToken: Int?

    public init() {}

    /// "Let's look at how <topic> works." or nil for a blank topic. A topic that already starts
    /// with "how " ("how a fridge works") is used as it is.
    public static func introSentence(forTopic topic: String) -> String? {
        var trimmedTopic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = trimmedTopic.last, last == "." || last == "?" || last == "!" {
            trimmedTopic.removeLast()
        }
        trimmedTopic = trimmedTopic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTopic.isEmpty else { return nil }
        if trimmedTopic.lowercased().hasPrefix("how ") {
            return "Let's look at \(trimmedTopic.lowercased())."
        }
        return "Let's look at how \(trimmedTopic) works."
    }

    public mutating func handle(_ input: VisualizeLessonInput) -> [VisualizeLessonCommand] {
        if phase == .closed { return [] }
        if phase == .failed {
            guard case .lessonClosed = input else { return [] }
        }

        switch input {
        case .start(let introText):
            guard phase == .notStarted else { return [] }
            let trimmedIntroText = introText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmedIntroText.isEmpty else {
                phase = .waitingForStage
                return isStageReady ? beginBeat(0) : []
            }
            phase = .introSpeaking
            return [.speakIntro(text: trimmedIntroText, token: issueToken())]

        case .stageReady:
            guard !isStageReady else { return [] }
            isStageReady = true
            switch phase {
            case .introSpeaking:
                // Let the intro finish; have beat 0's audio ready for when it does.
                return knownBeatCount > 0 ? [.prefetch(0)] : []
            case .waitingForStage:
                return beginBeat(0)
            default:
                return []
            }

        case .stageFailed:
            isStageReady = false
            phase = .failed
            currentToken = nil
            return [.stopSpeech, .finished]

        case .beatsAppended(let count):
            guard count > 0, !hasBeatStreamEnded else { return [] }
            let beatCountBefore = knownBeatCount
            let (sum, overflow) = knownBeatCount.addingReportingOverflow(count)
            knownBeatCount = overflow ? Int.max : sum
            switch phase {
            case .introSpeaking:
                return isStageReady && beatCountBefore == 0 ? [.prefetch(0)] : []
            case .playing(let playingBeat):
                // Only the beat right after the one speaking is worth downloading early.
                guard playingBeat < Int.max else { return [] }
                let nextBeat = playingBeat + 1
                return beatCountBefore <= nextBeat && nextBeat < knownBeatCount ? [.prefetch(nextBeat)] : []
            case .waitingForBeat(let waitingBeat):
                return beginBeat(waitingBeat)
            default:
                return []
            }

        case .beatStreamEnded:
            guard !hasBeatStreamEnded else { return [] }
            hasBeatStreamEnded = true
            if case .waitingForBeat = phase {
                phase = .finished
                return [.finished]
            }
            return []

        case .beatSpeechFinished(let finishedToken):
            guard finishedToken == currentToken else { return [] }
            switch phase {
            case .introSpeaking:
                currentToken = nil
                if isStageReady { return beginBeat(0) }
                phase = .waitingForStage
                return []
            case .playing(let beat):
                if beat < Int.max, beat + 1 < knownBeatCount {
                    return beginBeat(beat + 1)
                }
                currentToken = nil
                if !hasBeatStreamEnded, beat < Int.max {
                    // The model has not sent the next beat yet. Stop (this clears the beat's
                    // labels) and play it the moment it arrives.
                    phase = .waitingForBeat(beat: beat + 1)
                    return [.stopSpeech]
                }
                phase = .finished
                return [.finished]
            default:
                return []
            }

        case .userPaused:
            switch phase {
            case .introSpeaking, .waitingForStage:
                phase = .paused(resumeBeat: nil)
            case .playing(let beat), .waitingForBeat(let beat):
                phase = .paused(resumeBeat: beat)
            case .finished:
                // Nothing is speaking; only the silent motion loop stops.
                phase = .finishedPaused
                return [.pauseStage]
            default:
                return []
            }
            currentToken = nil
            return [.stopSpeech, .pauseStage]

        case .userResumed:
            switch phase {
            case .paused(let resumeBeat):
                if let resumeBeat { return beginBeat(resumeBeat) }
                if isStageReady { return beginBeat(0) }
                phase = .waitingForStage
                return []
            case .finishedPaused:
                // Back to the silent loop; replaying is selecting beat 0.
                phase = .finished
                return []
            default:
                return []
            }

        case .userSelectedBeat(let selectedBeat):
            guard phase != .notStarted, isStageReady, (0..<knownBeatCount).contains(selectedBeat) else { return [] }
            switch phase {
            case .paused:
                // Look at the beat, stay paused; resume plays from it.
                phase = .paused(resumeBeat: selectedBeat)
                return [.seekBeat(selectedBeat)]
            case .finishedPaused:
                return [.seekBeat(selectedBeat)]
            default:
                return [.stopSpeech] + beginBeat(selectedBeat)
            }

        case .lessonClosed:
            phase = .closed
            currentToken = nil
            return [.stopSpeech]
        }
    }

    private mutating func beginBeat(_ beat: Int) -> [VisualizeLessonCommand] {
        if beat >= knownBeatCount {
            if hasBeatStreamEnded {
                phase = .finished
                currentToken = nil
                return [.finished]
            }
            phase = .waitingForBeat(beat: beat)
            return []
        }
        phase = .playing(beat: beat)
        var commands: [VisualizeLessonCommand] = [.seekBeat(beat)]
        if beat < Int.max, beat + 1 < knownBeatCount {
            commands.append(.prefetch(beat + 1))
        }
        commands.append(.speak(beat: beat, token: issueToken()))
        return commands
    }

    private mutating func issueToken() -> Int {
        let issuedToken = nextToken
        nextToken = nextToken == Int.max ? 1 : nextToken + 1
        currentToken = issuedToken
        return issuedToken
    }
}
