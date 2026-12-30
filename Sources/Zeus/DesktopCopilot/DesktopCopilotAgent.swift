import AppKit
import CoreGraphics
import Foundation
import Observation
import ZeusCore

/// Multi-turn visual desktop copilot coordinator implementing OpenSky's full execution model
/// natively on macOS in Swift 6.2 (adapted from saadkamal/opensky, MIT License):
/// - Local-first instant commands (zero screenshots, zero LLM calls) + 15 s scroll repeat.
/// - Local foreground Accessibility pointing (`"point to the <control>"`) with zero screenshots.
/// - Meta-conversation follow-up routing without attaching distracting desktop screenshots.
/// - Multi-provider vision + tool loop: Zeus default Brain, OpenRouter, Vercel AI Gateway,
///   OpenAI-compatible Custom Gateway, Local Ollama Vision, LM Studio, Gemini Live, OpenAI Realtime.
/// - Shared safe `desktop` tool dispatcher for live bidirectional Gemini Live & OpenAI Realtime sessions.
@MainActor
@Observable
final class DesktopCopilotAgent {
    static let shared = DesktopCopilotAgent()

    /// Said whenever Desktop Copilot is asked to act while the master switch is off.
    static let offMessage = "Desktop Copilot is off. Turn it on in Settings."

    /// A live voice session the user started earlier, without desktop tools, cannot carry out a request.
    static let liveSessionLacksToolMessage = "Live voice is already running without desktop tools. Stop it, or turn on Desktop tools in Live Voice."

    static let maxHistoryExchanges = 4
    static let maxRounds = 20

    struct LiveToolResult: Sendable {
        let output: String
        let freshJPEG: Data?
        let silent: Bool
    }

    private(set) var isRunning = false
    private(set) var statusText = "Ready"
    private(set) var lastAnswer = ""
    private(set) var history: [Exchange] = []

    /// Wired by `AppDelegate` to Zeus's primary BrainProvider.
    @ObservationIgnored var brain: BrainProvider?
    /// Injectable settings store (tests override with ephemeral UserDefaults so host defaults/Keychain stay untouched).
    @ObservationIgnored var settings: DesktopCopilotSettings = .shared
    /// Test seam: overrides network requests without touching sockets or external endpoints.
    @ObservationIgnored var httpTransportOverride: (@Sendable (URLRequest) async throws -> (Data, HTTPURLResponse))?
    /// Test seam: overrides resolved BrainProvider for `.zeusBrain` runs.
    @ObservationIgnored var brainProviderOverride: (() -> BrainProvider?)?
    /// Optional status observer (used by floating Copilot bar).
    @ObservationIgnored var onStatusChange: ((String) -> Void)?

    @ObservationIgnored private var runGeneration: UInt64 = 0
    @ObservationIgnored private var activeTask: Task<String, Never>?
    @ObservationIgnored private var seenLiveCallIDs: Set<String> = []
    @ObservationIgnored private var liveCallOrder: [String] = []
    @ObservationIgnored private var ownsGeminiLiveSession = false
    @ObservationIgnored private var ownsOpenAILiveSession = false
    @ObservationIgnored private let executor = DesktopCopilotExecutor.shared

    private init() {}

    // MARK: - Lifecycle

    /// The one place the master switch changes. Switching off also stops any run, the bar and live voice.
    func setEnabled(_ on: Bool) {
        settings.enabled = on
        if !on {
            stop()
            DesktopCopilotBarController.shared.close()
            // A live session that declared the desktop tool must not keep it, the Copilot prompt or the fast frames.
            GeminiLiveController.shared.stopIfDesktopToolAttached()
            OpenAILiveController.shared.stopIfDesktopToolAttached()
        }
    }

    /// True when Desktop Copilot would claim this transcript, so a speculative reply for it must not start.
    static func claimsTranscript(_ transcript: String, settings: DesktopCopilotSettings) -> Bool {
        guard settings.enabled else { return false }
        return DesktopLocalCommandParser.parse(transcript, language: settings.language) != nil
            || DesktopControlMap.pointTarget(transcript, language: settings.language) != nil
    }

    /// The person starts a live voice session themselves (the bar's live button). A new request from them clears
    /// a takeover or a stop the last run left, so the live tool path is not stuck on it. Nothing auto-resumes:
    /// a tool call alone never clears either, and this is skipped while a run is still in flight.
    func beginUserLiveSession() {
        guard !isRunning, !executor.isExecuting else { return }
        executor.beginUserRun()
    }

    #if DEBUG
    /// Test seam, compiled out of release builds: marks a run as in flight without starting one.
    func testingSetRunning(_ running: Bool) { isRunning = running }
    #endif

    func stop() {
        // The kill flag first: that is the acknowledgement. The run is torn down after it.
        executor.requestStop(source: .user, desktopRunActive: isRunning || executor.isExecuting)
        cancelActiveRun(stopOwnedGemini: true, stopOwnedOpenAI: true)
        updateStatus("Stopped.")
    }

    private func cancelActiveRun(stopOwnedGemini: Bool, stopOwnedOpenAI: Bool) {
        runGeneration &+= 1
        activeTask?.cancel()
        activeTask = nil
        executor.cancel()
        if stopOwnedGemini && ownsGeminiLiveSession {
            ownsGeminiLiveSession = false
            GeminiLiveController.shared.stop()
        }
        if stopOwnedOpenAI && ownsOpenAILiveSession {
            ownsOpenAILiveSession = false
            OpenAILiveController.shared.stop()
        }
        setRunActive(false)
    }

    /// The one place `isRunning` changes. The global Escape tap exists only while a run is active.
    private func setRunActive(_ active: Bool) {
        isRunning = active
        DesktopStopController.shared.runActiveChanged(active)
    }

    /// Called when a live voice session tears down: its tool calls leave guard state and a baseline frame
    /// that no run owns. Skipped only while a run of a different kind is still in flight.
    func resetStateAfterLiveSession() {
        if isRunning, !ownsGeminiLiveSession, !ownsOpenAILiveSession { return }
        executor.finishRun()
    }

    func resetConversation() {
        history.removeAll()
        seenLiveCallIDs.removeAll()
        liveCallOrder.removeAll()
        executor.resetSession()
        lastAnswer = ""
        updateStatus("Ready")
    }

    func statusDictionary() -> [String: String] {
        let settings = self.settings
        return [
            "enabled": settings.enabled ? "on" : "off",
            "state": isRunning ? "running" : "idle",
            "status": statusText,
            "connection": settings.connection.rawValue,
            "pointer_tolerance": settings.pointerTolerance.rawValue,
            "slower_mouse": settings.slowerMouseMovement ? "on" : "off",
            "share_controls": settings.shareControlNames ? "on" : "off",
            "live_desktop_tools": settings.liveToolsActive ? "on" : "off",
            "language": settings.language,
            "physical_pointer": PhysicalPointerSettings.enabled ? "on" : "off",
            "accessibility": AXIsProcessTrusted() ? "granted" : "missing",
            "screen_recording": CGPreflightScreenCaptureAccess() ? "granted" : "missing",
            "bar_visible": DesktopCopilotBarController.shared.isVisible ? "yes" : "no",
        ]
    }

    // MARK: - Local-First Instant Commands & Local AX Pointing

    /// Attempts deterministic offline command execution or local foreground AX pointing
    /// with zero screenshots and zero LLM calls. Returns `nil` when the request needs a model.
    /// `fromVoice` is kept for callers and logs only: the review floor is identical for every source.
    func tryLocalOrPoint(_ input: String, fromVoice: Bool) async -> String? {
        guard settings.enabled else { return nil }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let language = self.settings.language
        let nowMs = DesktopCopilotExecutor.nowMs()
        // A new request from the person clears a takeover or a stop left by the last run.
        executor.beginUserRun()

        if let step = executor.localSession.match(trimmed, language: language, nowMs: nowMs) {
            VoiceLatency.shared.mark(.routeDecided)
            // Every source (typed, bar, /desktop, CLI, voice) gets the same review floor: only safe steps skip it.
            let runLocalOnly = DesktopActionGuardPolicy.runsWithoutReview(step)
            // Guard state and baseline belong to a run or to a step in flight. When neither exists they are
            // leftovers (for example from a live tool call), so clear them before this step can trip over them.
            let ownsState = isRunning || executor.isExecuting || DesktopActionReviewController.shared.isReviewing
            if !ownsState { executor.finishRun() }
            updateStatus(step.action.statusVerb)
            do {
                let output = try await executor.execute(steps: [step], localOnly: runLocalOnly) { [weak self] status in
                    self?.updateStatus(status)
                }
                if !ownsState { executor.finishRun() }
                executor.localSession.recordCompleted(step, atMs: DesktopCopilotExecutor.nowMs())
                let message = output.feedback.isEmpty ? Self.completionMessage(for: step) : output.feedback
                lastAnswer = message
                updateStatus(message)
                return message
            } catch {
                // A busy rejection means another step still owns the guard; any other end finishes this step.
                if !ownsState, (error as? DesktopExecutorError) != .busy { executor.finishRun() }
                let message = error.localizedDescription
                lastAnswer = message
                updateStatus(message)
                return message
            }
        }

        if await executor.pointLocally(trimmed, language: language) {
            VoiceLatency.shared.mark(.routeDecided)
            executor.localSession.reset()
            let message = "Pointed it out on screen."
            lastAnswer = message
            updateStatus(message)
            return message
        }

        return nil
    }

    // MARK: - Multi-Turn Desktop Copilot Run

    func run(_ input: String, fromVoice: Bool = false) async -> String {
        guard settings.enabled else { return Self.offMessage }
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Ask Zeus what to do on your desktop." }
        executor.beginUserRun()

        // A typed or bar run has no voice turn behind it, so it times itself. A voice turn keeps its own trace.
        // Ownership is the turn ID, not a flag: if a voice turn replaces this trace mid-run, this run's late
        // marks are dropped (the task-local scope) and its finish ignores the newer turn.
        let ownedTurn: String? = VoiceLatency.shared.isActive ? nil : VoiceLatency.shared.begin()
        defer { if let ownedTurn { VoiceLatency.shared.finish(turn: ownedTurn) } }
        return await VoiceLatency.$scopedTurn.withValue(ownedTurn) {
            await self.runTimed(trimmed, fromVoice: fromVoice)
        }
    }

    private func runTimed(_ trimmed: String, fromVoice: Bool) async -> String {
        // Local-first path: instant offline commands and local AX pointing never spin up a run loop.
        if !isRunning, let instant = await tryLocalOrPoint(trimmed, fromVoice: fromVoice) {
            return instant
        }

        let conn = self.settings.connection
        cancelActiveRun(stopOwnedGemini: conn != .geminiLive, stopOwnedOpenAI: conn != .openAILive)
        runGeneration &+= 1
        let gen = runGeneration
        setRunActive(true)
        updateStatus("Looking...")

        executor.onTakeover = { [weak self] in
            guard let self, self.runGeneration == gen else { return }
            self.runGeneration &+= 1
            self.activeTask?.cancel()
            self.activeTask = nil
            self.executor.cancel()
            self.setRunActive(false)
            self.lastAnswer = "Paused · You took control."
            self.updateStatus("Paused · You took control.")
        }

        let task = Task<String, Never> { @MainActor [weak self] in
            guard let self else { return "Cancelled." }
            defer {
                if self.runGeneration == gen {
                    self.executor.disarmTakeoverMonitor()
                    self.executor.finishRun()
                    self.setRunActive(false)
                    self.activeTask = nil
                }
            }
            if let instant = await self.tryLocalOrPoint(trimmed, fromVoice: fromVoice) {
                return instant
            }
            VoiceLatency.shared.mark(.routeDecided)
            let settings = self.settings
            // Meta-conversation follow-ups stay screen-free so prior corrections are never drowned out.
            if DesktopConversationRouter.isConversationOnlyFollowUp(trimmed, hasHistory: !self.history.isEmpty) {
                self.updateStatus("Thinking...")
                let reply = await self.runConversationOnly(trimmed, settings: settings, generation: gen)
                guard self.runGeneration == gen, !Task.isCancelled else { return self.statusText }
                self.recordHistory(user: trimmed, assistant: reply)
                self.lastAnswer = reply
                self.updateStatus("Done")
                return reply
            }

            // The agent routes a desktop run that will look at the screen: the only thing that asks for the frame
            // stream. A local command or a conversation-only reply never gets here, and a key press never starts it.
            // A stop or a takeover that landed while the task waited in tryLocalOrPoint already sent its
            // sessionEnd; opening a session now would leave a stream nothing will ever end.
            guard self.runGeneration == gen, !Task.isCancelled else { return self.statusText }
            self.executor.noteFrameStream(.sessionStart)

            let reply: String
            switch settings.connection {
            case .geminiLive:
                reply = await self.runViaGeminiLive(trimmed, generation: gen)
            case .openAILive:
                reply = await self.runViaOpenAILive(trimmed, generation: gen)
            case .openRouter, .vercelGateway, .customGateway:
                reply = await self.runChatCompletionsLoop(trimmed, settings: settings, generation: gen)
            case .ollamaVision:
                reply = await self.runOllamaLoop(trimmed, settings: settings, generation: gen)
            case .lmStudio:
                reply = await self.runLMStudioLoop(trimmed, settings: settings, generation: gen)
            case .zeusBrain:
                reply = await self.runZeusBrainLoop(trimmed, settings: settings, generation: gen)
            }
            guard self.runGeneration == gen, !Task.isCancelled else { return self.statusText }
            self.recordHistory(user: trimmed, assistant: reply)
            self.lastAnswer = reply
            if self.statusText == "Looking..." || self.statusText == "Thinking..." {
                self.updateStatus("Done")
            }
            return reply
        }
        activeTask = task
        return await task.value
    }

    // MARK: - Live Bidirectional Tool Dispatcher (Gemini Live & OpenAI Realtime)

    func handleLiveToolCall(
        callID: String,
        name: String,
        argsJSON: String,
        activeTranscript: String
    ) async -> LiveToolResult {
        guard settings.enabled else {
            return LiveToolResult(output: Self.offMessage, freshJPEG: nil, silent: true)
        }
        // The agent's own live session exists to act, so the user's live-tools switch does not gate it.
        guard settings.enableLiveDesktopTools || ownsGeminiLiveSession || ownsOpenAILiveSession else {
            return LiveToolResult(output: "Desktop tools are disabled in Settings > Features > Desktop Copilot.", freshJPEG: nil, silent: false)
        }
        guard name == DesktopCopilotToolSchema.toolName else {
            return LiveToolResult(output: "Unknown tool: \(name).", freshJPEG: nil, silent: false)
        }
        if !callID.isEmpty {
            if seenLiveCallIDs.contains(callID) {
                return LiveToolResult(output: "Duplicate tool call ignored.", freshJPEG: nil, silent: true)
            }
            rememberLiveCallID(callID)
        }

        let steps: [DesktopActionStep]
        do {
            steps = try DesktopActionValidator.decodeToolArguments(argsJSON)
        } catch {
            return LiveToolResult(output: "Invalid desktop action: \(error.localizedDescription)", freshJPEG: nil, silent: false)
        }

        let language = settings.language
        if let pointQuery = DesktopControlMap.pointTarget(activeTranscript, language: language),
           steps.contains(where: { $0.action.isClick }) {
            return LiveToolResult(
                output: "The user asked to point to \(pointQuery.label), not click it. Use label, box, or line instead.",
                freshJPEG: nil,
                silent: false
            )
        }

        // The stop control listens for `execute`, and Escape needs it even when no agent run ever started.
        _ = DesktopStopController.shared

        // Reject concurrent calls BEFORE touching cachedObservation or guardState.
        guard !executor.isExecuting, !DesktopActionReviewController.shared.isReviewing else {
            return LiveToolResult(output: DesktopExecutorError.busy.localizedDescription, freshJPEG: nil, silent: false)
        }

        // Capture a fresh baseline observation (do not reuse stale frames if prior action was unverified).
        if let preFrame = await executor.capturePrimaryFrame(allowCached: !executor.guardState.unverified) {
            _ = await executor.observe(frame: preFrame, shareHints: false)
        }

        do {
            let result = try await executor.execute(steps: steps, localOnly: false) { [weak self] status in
                self?.updateStatus(status)
            }
            let fresh: DesktopCopilotExecutor.FrameSnapshot?
            if let cached = executor.takeFreshFrame() {
                fresh = cached
            } else {
                fresh = await executor.capturePrimaryFrame()
            }
            let onlyMarks = steps.allSatisfy { $0.action.isOverlayMark }
            let message = result.feedback.isEmpty ? "Done." : result.feedback
            updateStatus(onlyMarks ? "Marked on screen." : message)
            return LiveToolResult(output: message, freshJPEG: fresh?.jpegData, silent: false)
        } catch {
            let msg = error.localizedDescription
            updateStatus(msg)
            return LiveToolResult(output: msg, freshJPEG: nil, silent: false)
        }
    }

    // MARK: - Live Streaming Delegation

    private func runViaGeminiLive(_ text: String, generation gen: UInt64) async -> String {
        let controller = GeminiLiveController.shared
        if !controller.isRunning {
            let startResult = controller.start(model: VoiceSettings.shared.geminiLiveModel, withMicrophone: false, agentOwned: true)
            if case .failure(let err) = startResult {
                return err.localizedDescription
            }
            ownsGeminiLiveSession = true
            for _ in 0..<40 {
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if controller.state == .live { break }
                if controller.state == .error {
                    ownsGeminiLiveSession = false
                    return controller.statusMessage
                }
                await executor.host.sleep(milliseconds: 100)
            }
            guard controller.state == .live else {
                ownsGeminiLiveSession = false
                controller.stop()
                return "Gemini Live did not become ready in time."
            }
        }
        guard controller.activeDesktopProfile?.attachesDesktopTool == true else {
            return Self.liveSessionLacksToolMessage
        }
        let frame = await executor.capturePrimaryFrame(allowCached: true)
        if let frame {
            _ = await executor.observe(frame: frame, shareHints: false)
            let sent = controller.sendTextWithImage(text, jpeg: frame.jpegData)
            if case .failure(let err) = sent { return err.localizedDescription }
        } else {
            let sent = controller.sendText(text)
            if case .failure(let err) = sent { return err.localizedDescription }
        }
        updateStatus("Sent to Gemini Live.")
        return "Sent to Gemini Live."
    }

    private func runViaOpenAILive(_ text: String, generation gen: UInt64) async -> String {
        let controller = OpenAILiveController.shared
        if !controller.isRunning {
            let startResult = controller.start(withMicrophone: false, agentOwned: true)
            if case .failure(let err) = startResult {
                return err.localizedDescription
            }
            ownsOpenAILiveSession = true
            for _ in 0..<40 {
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if controller.state == .live { break }
                if controller.state == .error {
                    ownsOpenAILiveSession = false
                    return controller.statusMessage
                }
                await executor.host.sleep(milliseconds: 100)
            }
            guard controller.state == .live else {
                ownsOpenAILiveSession = false
                controller.stop()
                return "OpenAI Live did not become ready in time."
            }
        }
        guard controller.activeDesktopProfile?.attachesDesktopTool == true else {
            return Self.liveSessionLacksToolMessage
        }
        let frame = await executor.capturePrimaryFrame(allowCached: true)
        if let frame {
            _ = await executor.observe(frame: frame, shareHints: false)
            let sent = controller.sendTextWithImage(text, jpeg: frame.jpegData)
            if case .failure(let err) = sent { return err.localizedDescription }
        } else {
            let sent = controller.sendText(text)
            if case .failure(let err) = sent { return err.localizedDescription }
        }
        updateStatus("Sent to OpenAI Live.")
        return "Sent to OpenAI Live."
    }

    // MARK: - OpenAI-Compatible Chat Completions Tool Loop (OpenRouter / Vercel / Custom Gateway)

    private struct GatewayEndpoint {
        let url: URL
        let model: String
        let apiKey: String?
        let extraHeaders: [String: String]
    }

    private func resolveGatewayEndpoint(settings: DesktopCopilotSettings) -> Result<GatewayEndpoint, ZeusMessageError> {
        switch settings.connection {
        case .openRouter:
            guard let key = settings.resolvedOpenRouterKey(), !key.isEmpty else {
                return .failure(ZeusMessageError("Save an OpenRouter API key in Settings > Features > Desktop Copilot first."))
            }
            let model = settings.openRouterModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !model.isEmpty else { return .failure(ZeusMessageError("Enter an OpenRouter model name in Settings.")) }
            return .success(GatewayEndpoint(
                url: URL(string: "https://openrouter.ai/api/v1/chat/completions")!,
                model: model,
                apiKey: key,
                extraHeaders: ["X-Title": "Zeus"]
            ))

        case .vercelGateway:
            guard let key = settings.resolvedVercelKey(), !key.isEmpty else {
                return .failure(ZeusMessageError("Save a Vercel AI Gateway API key in Settings > Features > Desktop Copilot first."))
            }
            let model = settings.vercelModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !model.isEmpty else { return .failure(ZeusMessageError("Enter a Vercel AI Gateway model name in Settings.")) }
            return .success(GatewayEndpoint(
                url: URL(string: "https://ai-gateway.vercel.sh/v1/chat/completions")!,
                model: model,
                apiKey: key,
                extraHeaders: [:]
            ))

        case .customGateway:
            let normalized: String
            do {
                normalized = try DesktopGatewayURL.normalize(settings.customGatewayBaseURL)
            } catch {
                return .failure(ZeusMessageError(error.localizedDescription))
            }
            guard let url = URL(string: "\(normalized)/chat/completions") else {
                return .failure(ZeusMessageError("Invalid custom gateway URL."))
            }
            let model = settings.customGatewayModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !model.isEmpty else { return .failure(ZeusMessageError("Enter a model name for your OpenAI-compatible API.")) }
            return .success(GatewayEndpoint(
                url: url,
                model: model,
                apiKey: settings.resolvedCustomKey(),
                extraHeaders: [:]
            ))

        default:
            return .failure(ZeusMessageError("Unsupported gateway connection."))
        }
    }

    private func runChatCompletionsLoop(_ prompt: String, settings: DesktopCopilotSettings, generation gen: UInt64) async -> String {
        let endpoint: GatewayEndpoint
        switch resolveGatewayEndpoint(settings: settings) {
        case .success(let ep): endpoint = ep
        case .failure(let err): return err.localizedDescription
        }

        let pointQuery = DesktopControlMap.pointTarget(prompt, language: settings.language)
        let systemPrompt = DesktopCopilotPrompt.chatToolInstructions(
            languageRule: settings.languageRule,
            customPreferences: settings.customInstructions
        )
        var messages: [[String: Any]] = [["role": "system", "content": systemPrompt]]
        for exchange in history.suffix(Self.maxHistoryExchanges) {
            messages.append(["role": "user", "content": exchange.user])
            messages.append(["role": "assistant", "content": exchange.assistant])
        }

        var usedCallIDs: Set<String> = []
        var latestFeedback: String?

        for round in 0..<Self.maxRounds {
            VoiceLatency.shared.setRound(round)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            updateStatus("Looking...")
            guard let frame = await executor.capturePrimaryFrame(allowCached: round > 0) else {
                return "Allow Screen Recording in System Settings so Zeus can see your screen."
            }
            let hints = await executor.observe(frame: frame, shareHints: settings.shareControlNames, prepareJPEG: true)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            // Drop screenshots from earlier turns so context stays bounded to the latest desktop frame.
            messages = Self.stripOldImages(from: messages)
            let userParts = Self.openAIImageUserParts(
                text: round == 0 ? prompt : (latestFeedback ?? "Here is the updated screen. Continue or finish."),
                hints: hints,
                jpeg: frame.jpegData
            )
            messages.append(["role": "user", "content": userParts])

            updateStatus("Thinking...")
            executor.armTakeoverMonitor()
            let response: ChatCompletionTurn
            do {
                response = try await sendChatCompletion(
                    endpoint: endpoint,
                    messages: messages,
                    tools: [DesktopCopilotToolSchema.chatCompletionsTool()]
                )
            } catch {
                executor.disarmTakeoverMonitor()
                return error.localizedDescription
            }
            executor.disarmTakeoverMonitor()
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            if response.toolCalls.isEmpty {
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? "Done." : text
            }

            messages.append(response.rawAssistantMessage)
            var lastActionFeedback = ""
            var onlyMarks = true
            var drewAnyMark = false

            for call in response.toolCalls {
                if !call.id.isEmpty, usedCallIDs.contains(call.id) {
                    onlyMarks = false
                    messages.append(["role": "tool", "tool_call_id": call.id, "content": "Duplicate tool call ignored."])
                    continue
                }
                if !call.id.isEmpty { usedCallIDs.insert(call.id) }
                guard call.name == DesktopCopilotToolSchema.toolName else {
                    onlyMarks = false
                    messages.append(["role": "tool", "tool_call_id": call.id, "content": "Unknown tool: \(call.name)."])
                    continue
                }
                let rawSteps: [DesktopActionStep]
                do {
                    rawSteps = try DesktopActionValidator.decodeToolArguments(call.argumentsJSON)
                } catch {
                    messages.append(["role": "tool", "tool_call_id": call.id, "content": "Invalid steps: \(error.localizedDescription)"])
                    onlyMarks = false
                    continue
                }
                let guardedSteps = await enforcePointingGuard(steps: rawSteps, pointQuery: pointQuery, frame: frame)
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if guardedSteps.contains(where: { $0.action.isOverlayMark }) { drewAnyMark = true }
                if !guardedSteps.allSatisfy({ $0.action.isOverlayMark }) { onlyMarks = false }
                do {
                    let output = try await executor.execute(steps: guardedSteps, localOnly: false) { [weak self] status in
                        self?.updateStatus(status)
                    }
                    let fb = output.feedback.isEmpty ? "Done." : output.feedback
                    lastActionFeedback = fb
                    messages.append(["role": "tool", "tool_call_id": call.id, "content": fb])
                } catch {
                    return error.localizedDescription
                }
            }

            if onlyMarks && drewAnyMark {
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Pointed it out on screen."
                    : response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            latestFeedback = lastActionFeedback
        }
        return "Paused · Reached step limit. Ask again to continue."
    }

    // MARK: - Local Ollama Vision Loop

    private func runOllamaLoop(_ prompt: String, settings: DesktopCopilotSettings, generation gen: UInt64) async -> String {
        let model = settings.ollamaVisionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DesktopCredentialValidator.isLocalOllamaModel(model) else {
            return "Choose a local Ollama vision model (cloud-tagged Ollama models are blocked)."
        }
        guard let showURL = URL(string: "http://127.0.0.1:11434/api/show"),
              let chatURL = URL(string: "http://127.0.0.1:11434/api/chat") else {
            return "Invalid local Ollama endpoint."
        }
        // Verify local vision capability and reject remote proxied models.
        do {
            var showReq = URLRequest(url: showURL, timeoutInterval: 10)
            showReq.httpMethod = "POST"
            showReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            showReq.httpBody = try JSONSerialization.data(withJSONObject: ["model": model])
            let (data, resp) = try await performHTTP(showReq)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            guard (200...299).contains(resp.statusCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "Ollama model \(model) is not available locally. Pull a local vision model first."
            }
            if obj["remote_host"] != nil || obj["remote_model"] != nil {
                return "Ollama model \(model) points to a remote host and is blocked in local vision mode."
            }
            let caps = (obj["capabilities"] as? [String]) ?? []
            if !caps.isEmpty, !caps.contains("vision") {
                return "Ollama model \(model) does not advertise vision capability."
            }
        } catch {
            return "Could not reach local Ollama at http://127.0.0.1:11434 (\(error.localizedDescription))."
        }

        let pointQuery = DesktopControlMap.pointTarget(prompt, language: settings.language)
        let systemPrompt = DesktopCopilotPrompt.localVisionInstructions(
            includeSchemaJSON: false,
            languageRule: settings.languageRule,
            customPreferences: settings.customInstructions
        )

        var priorTurns: [[String: Any]] = []
        for exchange in history.suffix(Self.maxHistoryExchanges) {
            priorTurns.append(["role": "user", "content": exchange.user])
            priorTurns.append(["role": "assistant", "content": exchange.assistant])
        }

        var latestFeedback: String?
        for round in 0..<Self.maxRounds {
            VoiceLatency.shared.setRound(round)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            updateStatus("Looking...")
            guard let frame = await executor.capturePrimaryFrame(allowCached: round > 0) else {
                return "Allow Screen Recording in System Settings so Zeus can see your screen."
            }
            let hints = await executor.observe(frame: frame, shareHints: settings.shareControlNames, prepareJPEG: true)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            updateStatus("Thinking...")
            executor.armTakeoverMonitor()
            let rawReply: String
            do {
                if let pointQuery, round == 0 {
                    let body: [String: Any] = [
                        "model": model,
                        "stream": false,
                        "think": false,
                        "options": ["temperature": 0, "num_predict": 80],
                        "messages": [[
                            "role": "user",
                            "content": DesktopCopilotPrompt.localVisionPointingPrompt(target: pointQuery.label),
                            "images": [frame.jpegData.base64EncodedString()],
                        ]],
                    ]
                    rawReply = try await sendOllamaChat(url: chatURL, body: body)
                } else {
                    var msgs: [[String: Any]] = [["role": "system", "content": systemPrompt]]
                    msgs.append(contentsOf: priorTurns)
                    let userLine = [round == 0 ? prompt : (latestFeedback ?? "Inspect the new screen and continue or finish."), hints]
                        .filter { !$0.isEmpty }
                        .joined(separator: "\n")
                    msgs.append([
                        "role": "user",
                        "content": userLine,
                        "images": [frame.jpegData.base64EncodedString()],
                    ])
                    let body: [String: Any] = [
                        "model": model,
                        "stream": false,
                        "think": false,
                        "format": DesktopCopilotToolSchema.ollamaStructuredFormat(),
                        "options": ["temperature": 0, "num_predict": 384],
                        "messages": msgs,
                    ]
                    rawReply = try await sendOllamaChat(url: chatURL, body: body)
                }
            } catch {
                executor.disarmTakeoverMonitor()
                return error.localizedDescription
            }
            executor.disarmTakeoverMonitor()
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            if let pointQuery, round == 0 {
                return await finishLocalPointing(rawReply: rawReply, pointQuery: pointQuery, frame: frame)
            }

            let parsed: DesktopActionValidator.StructuredReply
            if let direct = try? DesktopActionValidator.decodeStructuredReply(rawReply) {
                parsed = direct
            } else {
                // One-shot schema correction retry.
                let retryBody: [String: Any] = [
                    "model": model,
                    "stream": false,
                    "think": false,
                    "format": DesktopCopilotToolSchema.ollamaStructuredFormat(),
                    "options": ["temperature": 0, "num_predict": 384],
                    "messages": [
                        ["role": "system", "content": systemPrompt],
                        ["role": "assistant", "content": rawReply],
                        ["role": "user", "content": "Return valid JSON only matching {\"answer\":\"...\",\"steps\":[...]}."],
                    ],
                ]
                executor.armTakeoverMonitor()
                let retried = try? await sendOllamaChat(url: chatURL, body: retryBody)
                executor.disarmTakeoverMonitor()
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if let retried, let fixed = try? DesktopActionValidator.decodeStructuredReply(retried) {
                    parsed = fixed
                } else {
                    let clean = rawReply.trimmingCharacters(in: .whitespacesAndNewlines)
                    return clean.isEmpty ? "Could not parse local vision reply." : clean
                }
            }

            if parsed.steps.isEmpty {
                let text = parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? "Done." : text
            }
            let guardedSteps = await enforcePointingGuard(steps: parsed.steps, pointQuery: pointQuery, frame: frame)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            do {
                let output = try await executor.execute(steps: guardedSteps, localOnly: false) { [weak self] status in
                    self?.updateStatus(status)
                }
                if guardedSteps.allSatisfy({ $0.action.isOverlayMark }) {
                    return parsed.answer.isEmpty ? "Pointed it out on screen." : parsed.answer
                }
                if !parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                latestFeedback = output.feedback.isEmpty ? "Action completed. Check the updated screen." : output.feedback
            } catch {
                return error.localizedDescription
            }
        }
        return "Paused · Reached step limit. Ask again to continue."
    }

    // MARK: - LM Studio / Local OpenAI-Compatible Server Loop

    private func runLMStudioLoop(_ prompt: String, settings: DesktopCopilotSettings, generation gen: UInt64) async -> String {
        let normalized: String
        do {
            normalized = try DesktopGatewayURL.normalize(settings.lmStudioBaseURL)
        } catch {
            return error.localizedDescription
        }
        guard let url = URL(string: "\(normalized)/chat/completions") else {
            return "Invalid LM Studio URL."
        }
        let model = settings.lmStudioModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            return "Enter the loaded LM Studio vision model name in Settings > Features > Desktop Copilot."
        }
        let pointQuery = DesktopControlMap.pointTarget(prompt, language: settings.language)
        let systemPrompt = DesktopCopilotPrompt.localVisionInstructions(
            includeSchemaJSON: true,
            languageRule: settings.languageRule,
            customPreferences: settings.customInstructions
        )
        let endpoint = GatewayEndpoint(url: url, model: model, apiKey: nil, extraHeaders: [:])
        var latestFeedback: String?

        for round in 0..<Self.maxRounds {
            VoiceLatency.shared.setRound(round)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            updateStatus("Looking...")
            guard let frame = await executor.capturePrimaryFrame(allowCached: round > 0) else {
                return "Allow Screen Recording in System Settings so Zeus can see your screen."
            }
            let hints = await executor.observe(frame: frame, shareHints: settings.shareControlNames, prepareJPEG: true)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            updateStatus("Thinking...")
            executor.armTakeoverMonitor()
            let rawText: String
            do {
                if let pointQuery, round == 0 {
                    let msgs: [[String: Any]] = [[
                        "role": "user",
                        "content": Self.openAIImageUserParts(
                            text: DesktopCopilotPrompt.localVisionPointingPrompt(target: pointQuery.label),
                            hints: "",
                            jpeg: frame.jpegData
                        ),
                    ]]
                    rawText = try await sendChatCompletion(
                        endpoint: endpoint,
                        messages: msgs,
                        tools: nil,
                        temperature: 0,
                        maxTokens: 80,
                        disableThinking: true
                    ).content
                } else {
                    var msgs: [[String: Any]] = [["role": "system", "content": systemPrompt]]
                    for exchange in history.suffix(Self.maxHistoryExchanges) {
                        msgs.append(["role": "user", "content": exchange.user])
                        msgs.append(["role": "assistant", "content": exchange.assistant])
                    }
                    msgs.append([
                        "role": "user",
                        "content": Self.openAIImageUserParts(
                            text: round == 0 ? prompt : (latestFeedback ?? "Inspect the updated screen and continue or finish."),
                            hints: hints,
                            jpeg: frame.jpegData
                        ),
                    ])
                    rawText = try await sendChatCompletion(
                        endpoint: endpoint,
                        messages: msgs,
                        tools: nil,
                        temperature: 0,
                        maxTokens: 384,
                        disableThinking: true
                    ).content
                }
            } catch {
                executor.disarmTakeoverMonitor()
                return error.localizedDescription
            }
            executor.disarmTakeoverMonitor()
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            if let pointQuery, round == 0 {
                return await finishLocalPointing(rawReply: rawText, pointQuery: pointQuery, frame: frame)
            }

            let parsed: DesktopActionValidator.StructuredReply
            if let direct = try? DesktopActionValidator.decodeStructuredReply(rawText) {
                parsed = direct
            } else {
                let retryMsgs: [[String: Any]] = [
                    ["role": "system", "content": systemPrompt],
                    ["role": "assistant", "content": rawText],
                    ["role": "user", "content": "Return valid JSON only matching {\"answer\":\"...\",\"steps\":[...]}."],
                ]
                executor.armTakeoverMonitor()
                let retried = try? await sendChatCompletion(
                    endpoint: endpoint,
                    messages: retryMsgs,
                    tools: nil,
                    temperature: 0,
                    maxTokens: 384,
                    disableThinking: true
                ).content
                executor.disarmTakeoverMonitor()
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if let retried, let fixed = try? DesktopActionValidator.decodeStructuredReply(retried) {
                    parsed = fixed
                } else {
                    let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    return clean.isEmpty ? "Could not parse local vision reply." : clean
                }
            }

            if parsed.steps.isEmpty {
                let text = parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? "Done." : text
            }
            let guardedSteps = await enforcePointingGuard(steps: parsed.steps, pointQuery: pointQuery, frame: frame)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            do {
                let output = try await executor.execute(steps: guardedSteps, localOnly: false) { [weak self] status in
                    self?.updateStatus(status)
                }
                if guardedSteps.allSatisfy({ $0.action.isOverlayMark }) {
                    return parsed.answer.isEmpty ? "Pointed it out on screen." : parsed.answer
                }
                if !parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                latestFeedback = output.feedback.isEmpty ? "Action completed. Check the updated screen." : output.feedback
            } catch {
                return error.localizedDescription
            }
        }
        return "Paused · Reached step limit. Ask again to continue."
    }

    // MARK: - Zeus Default Sighted Brain Loop

    private func runZeusBrainLoop(_ prompt: String, settings: DesktopCopilotSettings, generation gen: UInt64) async -> String {
        guard let provider = resolveSightedZeusBrain() else {
            return "Connect an AI model with vision in Settings (Anthropic, OpenAI, Claude, OpenRouter, or Ollama Vision) first."
        }
        let pointQuery = DesktopControlMap.pointTarget(prompt, language: settings.language)
        let systemPrompt = DesktopCopilotPrompt.localVisionInstructions(
            includeSchemaJSON: true,
            languageRule: settings.languageRule,
            customPreferences: settings.customInstructions
        )
        var latestFeedback: String?

        for round in 0..<Self.maxRounds {
            VoiceLatency.shared.setRound(round)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            updateStatus("Looking...")
            guard let frame = await executor.capturePrimaryFrame(allowCached: round > 0) else {
                return "Allow Screen Recording in System Settings so Zeus can see your screen."
            }
            let hints = await executor.observe(frame: frame, shareHints: settings.shareControlNames, prepareJPEG: true)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            let shot = ScreenShot(
                jpegData: frame.jpegData,
                label: "primary display",
                pixelWidth: frame.width,
                pixelHeight: frame.height,
                displayFrame: CGRect(x: frame.displayBounds.x, y: frame.displayBounds.y, width: frame.displayBounds.width, height: frame.displayBounds.height)
            )
            let userText: String
            if let pointQuery, round == 0 {
                userText = DesktopCopilotPrompt.localVisionPointingPrompt(target: pointQuery.label)
            } else {
                let turnPrompt = round == 0 ? prompt : "Previous tool feedback: \(latestFeedback ?? "Done.")\nInspect the updated screen and continue or return your final answer."
                userText = hints.isEmpty ? turnPrompt : "\(turnPrompt)\n\n\(hints)"
            }

            let req = BrainRequest(
                transcript: userText,
                screenshots: [shot],
                history: Array(history.suffix(Self.maxHistoryExchanges)),
                systemPrompt: pointQuery != nil && round == 0 ? DesktopCopilotPrompt.baseInstructions : systemPrompt,
                carriesDrawImage: true,
                maxTokens: pointQuery != nil && round == 0 ? 80 : 512,
                carriesScreenContent: true
            )

            updateStatus("Thinking...")
            executor.armTakeoverMonitor()
            let rawText: String
            do {
                rawText = try await collectBrainReply(provider: provider, request: req)
            } catch {
                executor.disarmTakeoverMonitor()
                return VoiceTurnController.spokenError(error)
            }
            executor.disarmTakeoverMonitor()
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }

            if let pointQuery, round == 0 {
                if let directSteps = try? DesktopActionValidator.decodePointingMarker(rawText, target: pointQuery.label) {
                    return await finishPointSteps(directSteps, pointQuery: pointQuery, frame: frame)
                }
            }

            let parsed: DesktopActionValidator.StructuredReply
            if let direct = try? DesktopActionValidator.decodeStructuredReply(rawText) {
                parsed = direct
            } else if rawText.contains("{") && rawText.contains("steps") {
                // One-shot schema correction when the model attempted JSON.
                let retryReq = BrainRequest(
                    transcript: "Your previous reply was not valid JSON:\n\(rawText)\n\nReturn ONLY valid JSON matching {\"answer\":\"...\",\"steps\":[...]}.",
                    screenshots: [],
                    history: [],
                    systemPrompt: systemPrompt,
                    maxTokens: 512,
                    carriesScreenContent: true
                )
                executor.armTakeoverMonitor()
                let retried = try? await collectBrainReply(provider: provider, request: retryReq)
                executor.disarmTakeoverMonitor()
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                if let retried, let fixed = try? DesktopActionValidator.decodeStructuredReply(retried) {
                    parsed = fixed
                } else {
                    let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    return clean.isEmpty ? "No answer came back." : clean
                }
            } else {
                let clean = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? "No answer came back." : clean
            }

            if parsed.steps.isEmpty {
                let text = parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? "Done." : text
            }
            let guardedSteps = await enforcePointingGuard(steps: parsed.steps, pointQuery: pointQuery, frame: frame)
            guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
            do {
                let output = try await executor.execute(steps: guardedSteps, localOnly: false) { [weak self] status in
                    self?.updateStatus(status)
                }
                if guardedSteps.allSatisfy({ $0.action.isOverlayMark }) {
                    return parsed.answer.isEmpty ? "Pointed it out on screen." : parsed.answer
                }
                if !parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return parsed.answer.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                latestFeedback = output.feedback.isEmpty ? "Action completed. Check the updated screen." : output.feedback
            } catch {
                return error.localizedDescription
            }
        }
        return "Paused · Reached step limit. Ask again to continue."
    }

    // MARK: - Conversation-Only Follow-Up (No Screenshots / No Tools)

    private func runConversationOnly(_ prompt: String, settings: DesktopCopilotSettings, generation gen: UInt64) async -> String {
        switch settings.connection {
        case .openRouter, .vercelGateway, .customGateway:
            guard case .success(let endpoint) = resolveGatewayEndpoint(settings: settings) else {
                return "Configure your Desktop Copilot connection in Settings first."
            }
            var msgs: [[String: Any]] = [["role": "system", "content": DesktopCopilotPrompt.conversationOnlyInstructions]]
            for ex in history.suffix(Self.maxHistoryExchanges) {
                msgs.append(["role": "user", "content": ex.user])
                msgs.append(["role": "assistant", "content": ex.assistant])
            }
            msgs.append(["role": "user", "content": prompt])
            do {
                let res = try await sendChatCompletion(endpoint: endpoint, messages: msgs, tools: nil)
                guard runGeneration == gen, !Task.isCancelled else { return "Cancelled." }
                return res.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                return error.localizedDescription
            }

        case .ollamaVision:
            let model = settings.ollamaVisionModel.trimmingCharacters(in: .whitespacesAndNewlines)
            guard DesktopCredentialValidator.isLocalOllamaModel(model),
                  let chatURL = URL(string: "http://127.0.0.1:11434/api/chat") else {
                return "Choose a local Ollama model in Settings."
            }
            var msgs: [[String: Any]] = [["role": "system", "content": DesktopCopilotPrompt.conversationOnlyInstructions]]
            for ex in history.suffix(Self.maxHistoryExchanges) {
                msgs.append(["role": "user", "content": ex.user])
                msgs.append(["role": "assistant", "content": ex.assistant])
            }
            msgs.append(["role": "user", "content": prompt])
            let body: [String: Any] = ["model": model, "stream": false, "think": false, "messages": msgs]
            do {
                return try await sendOllamaChat(url: chatURL, body: body)
            } catch {
                return error.localizedDescription
            }

        case .lmStudio:
            guard let normalized = try? DesktopGatewayURL.normalize(settings.lmStudioBaseURL),
                  let url = URL(string: "\(normalized)/chat/completions") else {
                return "Check your LM Studio URL in Settings."
            }
            let endpoint = GatewayEndpoint(url: url, model: settings.lmStudioModel, apiKey: nil, extraHeaders: [:])
            var msgs: [[String: Any]] = [["role": "system", "content": DesktopCopilotPrompt.conversationOnlyInstructions]]
            for ex in history.suffix(Self.maxHistoryExchanges) {
                msgs.append(["role": "user", "content": ex.user])
                msgs.append(["role": "assistant", "content": ex.assistant])
            }
            msgs.append(["role": "user", "content": prompt])
            do {
                return try await sendChatCompletion(endpoint: endpoint, messages: msgs, tools: nil, disableThinking: true).content
            } catch {
                return error.localizedDescription
            }

        case .geminiLive:
            if GeminiLiveController.shared.isRunning {
                let sent = GeminiLiveController.shared.sendText(prompt)
                if case .failure(let err) = sent { return err.localizedDescription }
                return "Sent to Gemini Live."
            }
            return "Start Gemini Live to continue the conversation."

        case .openAILive:
            if OpenAILiveController.shared.isRunning {
                let sent = OpenAILiveController.shared.sendText(prompt)
                if case .failure(let err) = sent { return err.localizedDescription }
                return "Sent to OpenAI Live."
            }
            return "Start OpenAI Live to continue the conversation."

        case .zeusBrain:
            guard let provider = resolveSightedZeusBrain() ?? brain else {
                return "No AI model is connected right now."
            }
            let req = BrainRequest(
                transcript: prompt,
                screenshots: [],
                history: Array(history.suffix(Self.maxHistoryExchanges)),
                systemPrompt: DesktopCopilotPrompt.conversationOnlyInstructions,
                carriesScreenContent: true // earlier exchanges quote what was on screen
            )
            do {
                let text = try await collectBrainReply(provider: provider, request: req)
                return text.isEmpty ? "No answer came back." : text
            } catch {
                return VoiceTurnController.spokenError(error)
            }
        }
    }

    // MARK: - Pointing Safety & Vision OCR Refinement

    private func finishLocalPointing(
        rawReply: String,
        pointQuery: DesktopPointQuery,
        frame: DesktopCopilotExecutor.FrameSnapshot
    ) async -> String {
        if let steps = try? DesktopActionValidator.decodePointingMarker(rawReply, target: pointQuery.label) {
            return await finishPointSteps(steps, pointQuery: pointQuery, frame: frame)
        }
        // Fallback: if OCR finds an unambiguous exact line on the screenshot, point directly to it.
        if let ocrPt = await executor.findPointByOCR(frame: frame, target: pointQuery.label) {
            let step = DesktopActionStep(action: .label, x: ocrPt.x, y: ocrPt.y, text: pointQuery.label)
            _ = try? await executor.execute(steps: [step], localOnly: true)
            return "Pointed it out on screen."
        }
        return "Could not locate \(pointQuery.label) on screen."
    }

    private func finishPointSteps(
        _ steps: [DesktopActionStep],
        pointQuery: DesktopPointQuery,
        frame: DesktopCopilotExecutor.FrameSnapshot
    ) async -> String {
        var finalSteps = steps
        if let ocrPt = await executor.findPointByOCR(frame: frame, target: pointQuery.label), !finalSteps.isEmpty {
            finalSteps[0].x = ocrPt.x
            finalSteps[0].y = ocrPt.y
        }
        do {
            _ = try await executor.execute(steps: finalSteps, localOnly: true)
            return "Pointed it out on screen."
        } catch {
            return error.localizedDescription
        }
    }

    /// Blocks clicks on `"point to ..."` requests and converts them into safe overlay `label` marks
    /// (optionally refined by local Vision OCR).
    private func enforcePointingGuard(
        steps: [DesktopActionStep],
        pointQuery: DesktopPointQuery?,
        frame: DesktopCopilotExecutor.FrameSnapshot
    ) async -> [DesktopActionStep] {
        guard let pointQuery else { return steps }
        let ocrPoint = await executor.findPointByOCR(frame: frame, target: pointQuery.label)
        return steps.map { step in
            if step.action.isClick {
                return DesktopActionStep(
                    action: .label,
                    x: ocrPoint?.x ?? step.x ?? 500,
                    y: ocrPoint?.y ?? step.y ?? 400,
                    text: pointQuery.label
                )
            }
            if step.action == .label, let ocrPoint {
                var refined = step
                refined.x = ocrPoint.x
                refined.y = ocrPoint.y
                return refined
            }
            return step
        }
    }

    // MARK: - HTTP & Brain Helpers

    private struct ChatToolCall {
        let id: String
        let name: String
        let argumentsJSON: String
    }

    private struct ChatCompletionTurn {
        let content: String
        let toolCalls: [ChatToolCall]
        let rawAssistantMessage: [String: Any]
    }

    private func sendChatCompletion(
        endpoint: GatewayEndpoint,
        messages: [[String: Any]],
        tools: [[String: Any]]?,
        temperature: Double? = nil,
        maxTokens: Int? = nil,
        disableThinking: Bool = false
    ) async throws -> ChatCompletionTurn {
        // A local gateway (LM Studio on loopback) keeps the text on this Mac.
        let messages = AnyLLMEndpointPolicy.isLoopback(endpoint.url.host ?? "") ? messages
            : EgressGuard.cleanChatMessages(messages, engine: "desktop-copilot")
        var body: [String: Any] = [
            "model": endpoint.model,
            "messages": messages,
        ]
        if let tools, !tools.isEmpty {
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        if let temperature { body["temperature"] = temperature }
        if let maxTokens { body["max_tokens"] = maxTokens }
        if disableThinking {
            body["chat_template_kwargs"] = ["enable_thinking": false]
        }

        var req = URLRequest(url: endpoint.url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = endpoint.apiKey, !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        for (header, value) in endpoint.extraHeaders {
            req.setValue(value, forHTTPHeaderField: header)
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await performHTTP(req)
        guard (200...299).contains(response.statusCode) else {
            let serverMsg = Self.extractErrorMessage(from: data) ?? "HTTP \(response.statusCode)"
            throw ZeusMessageError("Desktop Copilot request failed: \(serverMsg)")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw ZeusMessageError("Unexpected response from model gateway.")
        }

        let content: String
        if let text = message["content"] as? String {
            content = text
        } else if let parts = message["content"] as? [[String: Any]] {
            content = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        } else {
            content = ""
        }

        var parsedCalls: [ChatToolCall] = []
        if let rawCalls = message["tool_calls"] as? [[String: Any]] {
            for entry in rawCalls {
                let id = (entry["id"] as? String) ?? UUID().uuidString
                if let fn = entry["function"] as? [String: Any],
                   let name = fn["name"] as? String {
                    let args: String
                    if let str = fn["arguments"] as? String {
                        args = str
                    } else if let dict = fn["arguments"] as? [String: Any],
                              let d = try? JSONSerialization.data(withJSONObject: dict) {
                        args = String(decoding: d, as: UTF8.self)
                    } else {
                        args = "{}"
                    }
                    parsedCalls.append(ChatToolCall(id: id, name: name, argumentsJSON: args))
                }
            }
        }
        return ChatCompletionTurn(content: content, toolCalls: parsedCalls, rawAssistantMessage: message)
    }

    private func sendOllamaChat(url: URL, body: [String: Any]) async throws -> String {
        var req = URLRequest(url: url, timeoutInterval: 90)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await performHTTP(req)
        guard (200...299).contains(response.statusCode) else {
            let serverMsg = Self.extractErrorMessage(from: data) ?? "HTTP \(response.statusCode)"
            throw ZeusMessageError("Ollama request failed: \(serverMsg)")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = root["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw ZeusMessageError("Unexpected response from local Ollama.")
        }
        return content
    }

    /// A loopback gateway gets the unscrubbed body, so it must never be redirected off this Mac: that call goes through
    /// the transport that returns a redirect as a response. Any other endpoint was scrubbed and uses the shared session.
    nonisolated static func liveTransport(_ request: URLRequest) async throws -> (Data, URLResponse) {
        if AnyLLMEndpointPolicy.isLoopback(request.url?.host ?? "") {
            return try await AnyLLMHTTPTransport.data(for: request)
        }
        return try await URLSession.shared.data(for: request)
    }

    private func performHTTP(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        executor.counters.modelCalls += 1
        executor.counters.bytesUploaded += request.httpBody?.count ?? 0
        if let override = httpTransportOverride {
            let result = try await override(request)
            VoiceLatency.shared.mark(.modelReply)
            return result
        }
        let (data, resp) = try await Self.liveTransport(request)
        guard let http = resp as? HTTPURLResponse else {
            throw ZeusMessageError("Invalid network response.")
        }
        VoiceLatency.shared.mark(.modelReply)
        return (data, http)
    }

    private func resolveSightedZeusBrain() -> BrainProvider? {
        if let override = brainProviderOverride {
            return override()
        }
        #if DEBUG
        if let scripted = executor.host.modelProviderOverride() {
            return scripted
        }
        #endif
        if AnthropicAPIProvider.hasKey {
            return AnthropicAPIProvider()
        }
        if let key = Keychain.get(AssistantAccount.Provider.openAI.account), !key.isEmpty,
           let model = ModelCap.httpModel(.openAI, tier: .fast) {
            return OpenAICompatProvider.openAI(model: model, key: key)
        }
        if let brain, brain.capabilities.contains(.images) {
            return brain
        }
        return nil
    }

    private func collectBrainReply(provider: BrainProvider, request: BrainRequest) async throws -> String {
        let turnID = request.turn
        executor.counters.modelCalls += 1
        executor.counters.bytesUploaded += request.screenshots.reduce(0) { $0 + $1.jpegData.count }
            + request.transcript.utf8.count + request.systemPrompt.utf8.count
        return try await withTaskCancellationHandler {
            var output = ""
            var sawFirstLine = false
            for try await event in provider.send(request) {
                if Task.isCancelled { break }
                if case .textDelta(let piece) = event {
                    output += piece
                    if !sawFirstLine, piece.contains("\n") {
                        sawFirstLine = true
                        VoiceLatency.shared.mark(.modelFirstLine)
                    }
                }
            }
            VoiceLatency.shared.mark(.modelReply)
            return output.trimmingCharacters(in: .whitespacesAndNewlines)
        } onCancel: {
            Task { await provider.cancel(turn: turnID) }
        }
    }

    // MARK: - Utilities

    private func updateStatus(_ text: String) {
        statusText = text
        onStatusChange?(text)
    }

    func recordHistory(user: String, assistant: String) {
        let u = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let a = assistant.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty, !a.isEmpty else { return }
        history.append(Exchange(user: u, assistant: a, fromScreen: true)) // every exchange here saw the screen
        if history.count > Self.maxHistoryExchanges {
            history.removeFirst(history.count - Self.maxHistoryExchanges)
        }
    }

    private func rememberLiveCallID(_ id: String) {
        seenLiveCallIDs.insert(id)
        liveCallOrder.append(id)
        if liveCallOrder.count > 128 {
            let removed = liveCallOrder.removeFirst()
            seenLiveCallIDs.remove(removed)
        }
    }

    private static func openAIImageUserParts(text: String, hints: String, jpeg: Data) -> [[String: Any]] {
        var parts: [[String: Any]] = []
        let combined = hints.isEmpty ? text : "\(text)\n\n\(hints)"
        parts.append(["type": "text", "text": combined])
        if !jpeg.isEmpty {
            parts.append([
                "type": "image_url",
                "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"],
            ])
        }
        return parts
    }

    private static func stripOldImages(from messages: [[String: Any]]) -> [[String: Any]] {
        messages.map { msg in
            guard msg["role"] as? String == "user",
                  let parts = msg["content"] as? [[String: Any]] else {
                return msg
            }
            let textOnly = parts.filter { ($0["type"] as? String) != "image_url" }
            var copy = msg
            copy["content"] = textOnly.isEmpty ? [["type": "text", "text": "[previous screenshot omitted]"]] : textOnly
            return copy
        }
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let err = root["error"] as? [String: Any], let msg = err["message"] as? String, !msg.isEmpty {
            return msg
        }
        if let err = root["error"] as? String, !err.isEmpty { return err }
        return nil
    }

    private static func completionMessage(for step: DesktopActionStep) -> String {
        switch step.action {
        case .open: "Opened \(step.text ?? "app")."
        case .scroll: (step.dy ?? 0) < 0 ? "Scrolled up." : "Scrolled down."
        case .press: "Pressed \(step.text ?? "shortcut")."
        case .type: "Typed text."
        case .label: "Marked on screen."
        case .box, .line: "Highlighted on screen."
        case .copyRegion: "Screenshot copied."
        case .record: "Recording saved."
        case .click, .doubleClick, .rightClick: "Clicked."
        case .drag: "Dragged."
        case .move: "Moved pointer."
        case .wait: "Waited."
        }
    }
}
