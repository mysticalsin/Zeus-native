import Foundation
import Observation
import ZeusCore

/// What the notch Live strip shows (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 5): state dot, compact transcript,
/// step chip, privacy badge and Stop. The controller writes it; `LiveStripView` only reads it.
@MainActor @Observable
final class LiveStripModel {
    var isVisible = false
    /// Nil while no session runs. The strip can still be visible then, showing `notice`.
    var phase: LivePhase?
    var notice: String?
    var privacy: LivePrivacyState = .onThisMac
    var privacyLabel = "On this Mac"
    var partialTranscript = ""
    var replyLine = ""
    var stepChip: LiveStepChip?
    var approvalSecondsLeft: Int?
    /// The last three exchanges, for the hover expansion.
    var exchanges: [String] = []

    var statusWord: String {
        switch phase {
        case .listening: "Listening"
        case .preparing: "Thinking"
        case .acting: "Working"
        case .asking: "Needs you"
        case .paused: "You have control"
        case .done: "Done"
        case .error: "Something went wrong"
        case nil: notice ?? ""
        }
    }

    /// The last `words` words of `text`, for the compact transcript.
    static func tail(of text: String, words: Int) -> String {
        let parts = text.split(whereSeparator: { $0.isWhitespace })
        return parts.suffix(words).joined(separator: " ")
    }

    func rememberExchange(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        exchanges.append(trimmed)
        if exchanges.count > 3 { exchanges.removeFirst(exchanges.count - 3) }
    }

    func reset() {
        phase = nil
        partialTranscript = ""
        replyLine = ""
        stepChip = nil
        approvalSecondsLeft = nil
    }
}
