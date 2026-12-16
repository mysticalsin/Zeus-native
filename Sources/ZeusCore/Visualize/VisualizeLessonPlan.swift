import Foundation

public enum VisualizeLessonInput: Equatable, Sendable {
    case start(introText: String?)
    case stageReady
    case stageFailed
    case beatsAppended(count: Int)
    case beatStreamEnded
    case beatSpeechFinished(token: Int)
    case userPaused
    case userResumed
    case userSelectedBeat(Int)
    case lessonClosed
}

public enum VisualizeLessonCommand: Equatable, Sendable {
    case speakIntro(text: String, token: Int)
    case seekBeat(Int)
    case prefetch(Int)
    case speak(beat: Int, token: Int)
    case stopSpeech
    case pauseStage
    case finished
}

/// STUB (fail-first): the interface only; the state machine is not implemented yet.
public struct VisualizeLessonPlan: Equatable, Sendable {
    public static let sceneLeadSeconds: TimeInterval = 0

    public init() {}

    public static func introSentence(forTopic topic: String) -> String? { nil }

    public mutating func handle(_ input: VisualizeLessonInput) -> [VisualizeLessonCommand] { [] }
}
