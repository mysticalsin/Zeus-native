import Foundation
import ZeusCore

/// What a Gemini Live or OpenAI Realtime session takes from Desktop Copilot.
/// With Desktop Copilot or its live tools off, every field equals the value the session had before
/// Desktop Copilot existed: no `desktop` tool, the plain system prompt, default silence detection and
/// the slower screen frame cadence.
struct DesktopLiveSessionProfile: Equatable {
    /// The `desktop` tool is declared to the session.
    let attachesDesktopTool: Bool
    /// Text appended to the Zeus system prompt; nil leaves the prompt unchanged.
    let desktopInstructionSuffix: String?
    let geminiSilenceDurationMs: Int?
    let geminiSlidingWindowCompression: Bool
    let geminiFrameInterval: Duration
    let openAIFrameInterval: Duration

    static let geminiIdleFrameInterval: Duration = .seconds(4)
    static let openAIIdleFrameInterval: Duration = .seconds(5)
    static let geminiToolFrameInterval: Duration = .seconds(1)
    static let openAIToolFrameInterval: Duration = .milliseconds(1500)
    static let geminiToolSilenceDurationMs = 260

    @MainActor
    static func resolve(settings: DesktopCopilotSettings, canSeeScreen: Bool) -> DesktopLiveSessionProfile {
        let toolsOn = settings.liveToolsActive
        let attaches = toolsOn && canSeeScreen
        return DesktopLiveSessionProfile(
            attachesDesktopTool: attaches,
            desktopInstructionSuffix: attaches
                ? DesktopCopilotPrompt.liveStreamInstructions(
                    languageRule: settings.languageRule,
                    customPreferences: settings.customInstructions
                )
                : nil,
            geminiSilenceDurationMs: attaches ? geminiToolSilenceDurationMs : nil,
            geminiSlidingWindowCompression: attaches,
            geminiFrameInterval: toolsOn ? geminiToolFrameInterval : geminiIdleFrameInterval,
            openAIFrameInterval: toolsOn ? openAIToolFrameInterval : openAIIdleFrameInterval
        )
    }
}
