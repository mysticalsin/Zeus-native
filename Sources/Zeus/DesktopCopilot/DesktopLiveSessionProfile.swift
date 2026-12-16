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

    /// `agentOwned` is a session Desktop Copilot itself starts for the Gemini Live or OpenAI Live connection.
    @MainActor
    static func resolve(settings: DesktopCopilotSettings, canSeeScreen: Bool, agentOwned: Bool = false) -> DesktopLiveSessionProfile {
        // A session Desktop Copilot starts itself only exists to act, so it needs the tool whenever the master
        // switch is on. The live-tools switch governs the user's ordinary live voice sessions only.
        let toolsOn = settings.enabled && (agentOwned || settings.enableLiveDesktopTools)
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

    // MARK: Connect arguments (pure, so tests see exactly what a controller sends)

    struct GeminiConnection {
        let instruction: String
        let tools: [[String: Any]]?
        let silenceDurationMs: Int?
        let slidingWindowCompression: Bool
    }

    struct OpenAIConnection {
        let instructions: String
        let tools: [[String: Any]]?
        let reasoningEffort: String?
    }

    func geminiConnection(systemInstruction: String?, canSeeScreen: Bool) -> GeminiConnection {
        let instruction: String
        if let systemInstruction {
            instruction = systemInstruction
        } else if let desktopInstructionSuffix {
            instruction = ZeusPrompt.system + "\n\n" + desktopInstructionSuffix
        } else {
            instruction = canSeeScreen
                ? ZeusPrompt.system
                : ZeusPrompt.system + "\n\n" + ScreenSightNote.textOnlyLine
        }
        return GeminiConnection(
            instruction: instruction,
            tools: attachesDesktopTool ? [DesktopCopilotToolSchema.geminiLiveTool()] : nil,
            silenceDurationMs: geminiSilenceDurationMs,
            slidingWindowCompression: geminiSlidingWindowCompression
        )
    }

    /// `modelAcceptsLowReasoningEffort` is true for the realtime 2.1 models.
    func openAIConnection(systemInstruction: String?, canSeeScreen: Bool, modelAcceptsLowReasoningEffort: Bool) -> OpenAIConnection {
        let instructions: String
        if let systemInstruction {
            instructions = systemInstruction
        } else if let desktopInstructionSuffix {
            instructions = ZeusPrompt.system + "\n\n" + desktopInstructionSuffix
        } else {
            instructions = canSeeScreen
                ? ZeusPrompt.system
                : ZeusPrompt.system + "\n\n" + ScreenSightNote.textOnlyLine
        }
        return OpenAIConnection(
            instructions: instructions,
            tools: attachesDesktopTool ? [DesktopCopilotToolSchema.openAIRealtimeTool()] : nil,
            reasoningEffort: (attachesDesktopTool && modelAcceptsLowReasoningEffort) ? "low" : nil
        )
    }

    /// A running live session whose connection declared the desktop tool must end when Desktop Copilot is switched off.
    static func sessionMustStopWhenSwitchedOff(profile: DesktopLiveSessionProfile?, isRunning: Bool) -> Bool {
        isRunning && profile?.attachesDesktopTool == true
    }
}
