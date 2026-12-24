import AppKit
import CoreGraphics
import Observation
import ZeusCore

/// The one chat state behind both the notch Chat tab and the floating chat window, so a
/// conversation started in one is already open in the other.
@MainActor
@Observable
final class ChatModel {
    static let shared = ChatModel()

    private(set) var conversations: [ChatConversation] = []
    private(set) var currentID: UUID?
    var draft = "" {
        didSet {
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                onComposerActivity()
            }
        }
    }
    /// A finished reply. The window uses this to leave after a short idle wait.
    var onExchangeFinished: @MainActor () -> Void = {}
    /// The composer gained text. Cancels a pending idle dismiss.
    var onComposerActivity: @MainActor () -> Void = {}
    var search = ""
    private(set) var isSending = false
    /// The Chat page speaks how many chats are saved, or that Zeus is writing. Titles stay off.
    var speakChats: () -> Void = {}
    /// The conversation the in-flight answer belongs to.
    private(set) var sendingID: UUID?
    /// Remembered non-Zeus app that was frontmost just before Chat activated.
    private(set) var lastExternalAppName: String?
    /// Explicit composer toggle to attach the current screen on the next Chat message.
    var attachScreen = false
    /// Set by the app delegate; nil in snapshots and tests.
    var brain: BrainProvider?
    /// Opens (or brings forward) the floating window with the composer focused.
    var openWindow: () -> Void = {}
    /// The visual explanation store removes its linked local record with Chat.
    var onDeleteConversation: (UUID, UUID) -> Void = { _, _ in }
    private var failedVisualLinkIDs = Set<UUID>()
    /// Failed replies that hold no answer. Sending the same question again replaces that pair.
    private var unansweredReplyIDs = Set<UUID>()
    private var visualLinkProblem: String?
    var hasUnsavedVisualLinks: Bool { !failedVisualLinkIDs.isEmpty }
    var visualStoreError: String? {
        if hasUnsavedVisualLinks {
            return "Some explanation sidebar links could not be saved. Keep Zeus open and check local storage before quitting."
        }
        return visualLinkProblem
    }

    private let store: ChatStore
    private let router: RouterSettings
    private let fast: FastActions
    private var turn: UUID?
    /// The engine answering right now (may differ from `brain` when the router picked another).
    private var activeBrain: BrainProvider?
    private var activeDesktopCopilot = false
    private var sendTask: Task<Void, Never>?
    /// Unsaved new chat, kept apart so an empty one never appears in history.
    private var scratch = ChatConversation()

    /// A test's stand-in for the routed engine.
    var providerOverride: BrainProvider?

    init(store: ChatStore = .standard, router: RouterSettings = .shared, fast: FastActions = .shared) {
        self.store = store
        self.router = router
        self.fast = fast
        conversations = store.all()
        currentID = conversations.first?.id
    }

    func rememberExternalApp(name: String?) {
        guard let clean = name?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return }
        lastExternalAppName = clean
    }

    var current: ChatConversation {
        guard let currentID, let found = conversations.first(where: { $0.id == currentID }) else { return scratch }
        return found
    }

    /// An answer is being written into the chat that is open now (Stop belongs to this chat only).
    var isSendingHere: Bool { isSending && sendingID == current.id }

    /// An answer is being written, but into a different chat than the open one.
    var busyElsewhere: Bool { isSending && sendingID != current.id }

    func isSending(in id: UUID) -> Bool { isSending && sendingID == id }

    var filtered: [ChatConversation] { conversations.filter { $0.matches(search) } }

    var sections: [(section: ChatSection, conversations: [ChatConversation])] { ChatSection.group(filtered) }

    /// Switching chats leaves an in-flight answer running: it writes into its own conversation by id,
    /// so only Stop or deleting that conversation cancels it.
    func newChat() {
        scratch = ChatConversation()
        currentID = nil
        draft = ""
    }

    func select(_ id: UUID) {
        guard id != currentID else { return }
        currentID = id
    }

    func delete(_ id: UUID) {
        let visualLink = conversations.first(where: { $0.id == id })?.visualExplanationID
        if id == sendingID { stop() }
        failedVisualLinkIDs.remove(id)
        store.delete(id)
        conversations.removeAll { $0.id == id }
        if id == currentID { currentID = conversations.first?.id }
        if let visualLink { onDeleteConversation(id, visualLink) }
    }

    /// Retains a visual conversation in the existing sidebar without routing its
    /// request through the action-capable ordinary Chat send path.
    @discardableResult
    func retainVisualConversation(title: String, explanationID: UUID, conversationID: UUID) -> Bool {
        let isCurrent = current.id == conversationID
        guard var conversation = isCurrent ? current : conversations.first(where: { $0.id == conversationID }) else {
            visualLinkProblem = "The explanation's conversation is no longer available. Its sidebar link was not recreated."
            return false
        }
        if conversation.title.isEmpty {
            conversation.title = String(title.prefix(80))
        }
        conversation.visualExplanationID = explanationID
        conversation.updatedAt = Date()
        if let index = conversations.firstIndex(where: { $0.id == conversationID }) {
            conversations[index] = conversation
        } else {
            conversations.insert(conversation, at: 0)
        }
        if isCurrent { currentID = conversationID }
        do {
            try store.save(conversation)
            failedVisualLinkIDs.remove(conversationID)
            visualLinkProblem = nil
            return true
        } catch {
            failedVisualLinkIDs.insert(conversationID)
            return false
        }
    }

    /// One explicit retry per pending link, using the current conversation rather
    /// than an old snapshot. Deleting a conversation removes its retry admission.
    func retryVisualConversationLinks() {
        for id in Array(failedVisualLinkIDs) {
            guard let conversation = conversations.first(where: { $0.id == id }), conversation.visualExplanationID != nil else {
                failedVisualLinkIDs.remove(id)
                continue
            }
            do { try store.save(conversation); failedVisualLinkIDs.remove(id) }
            catch { /* Keep this exact unsaved link visible and eligible for a later retry. */ }
        }
    }

    func togglePin(_ id: UUID) {
        mutate(id) { $0.pinned.toggle() }
    }

    func rename(_ id: UUID, to title: String) {
        mutate(id) { $0.title = title }
    }

    /// Cancels the reply being written; what arrived so far stays.
    func stop() {
        let wasSending = isSending
        sendTask?.cancel()
        sendTask = nil
        // Stopped before the first word: the empty bubble says so now instead of waiting for the task to wind down.
        if let id = sendingID {
            mutate(id) { conversation in
                if let last = conversation.messages.last, last.role == .assistant,
                   last.text.isEmpty || (last.engine == "visualize" && (last.text.hasPrefix("Opening ") || last.text.hasPrefix("Refining "))) {
                    conversation.update(last.id, text: "Stopped.")
                }
            }
        }
        if let turn, let active = activeBrain ?? brain { Task { await active.cancel(turn: turn) } }
        if activeDesktopCopilot {
            activeDesktopCopilot = false
            DesktopCopilotAgent.shared.onStatusChange = nil
            DesktopCopilotAgent.shared.stop()
        }
        if VisualizePresenter.shared.isStreaming {
            VisualizePresenter.shared.stop(hide: false)
        }
        turn = nil
        sendingID = nil
        isSending = false
        if wasSending { onExchangeFinished() }
    }

    func visualizeDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        let refining = VisualizeRouter.shouldRefineActiveScene(
            text, hasActiveScene: VisualizePresenter.shared.isVisible
        )
        visualize(topic: text, refining: refining)
    }

    func visualize(topic: String, refining: Bool = false) {
        let text = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        var conversation = current
        let priorHistory = Array(conversation.exchanges().suffix(4))
        let activeSceneSummary: String? = (refining && VisualizePresenter.shared.isVisible)
            ? VisualizePresenter.shared.director.scene.contextSummary(stepIndex: VisualizePresenter.shared.director.stepIndex)
            : nil
        let engineOverride: String? = (refining && VisualizePresenter.shared.isVisible)
            ? VisualizeRouter.refinementEngineOverride(for: text, activeEngine: VisualizePresenter.shared.director.scene.header.engine)
            : nil

        let userMessage = ChatMessage(role: .user, text: text)
        let route = VisualizeRouter.route(text, override: engineOverride)
        let reply = ChatMessage(
            role: .assistant,
            text: refining ? "Refining \(route.engine.displayName)..." : "Opening \(route.engine.displayName)...",
            engine: "visualize",
            engineReason: route.engine.displayName
        )
        let wantsScreen = attachScreen
            || (FeatureSettings.talkSeeScreen() && (
                VisualizeRouter.isScreenConceptExplainAsk(text)
                || ScreenAwareness.isScreenQuestion(text)
            ))
        let screenPermitted = CGPreflightScreenCaptureAccess()

        conversation.append(userMessage)
        conversation.append(reply)
        upsert(conversation)
        draft = ""
        attachScreen = false
        let turnID = UUID()
        self.turn = turnID
        isSending = true
        sendingID = conversation.id
        let id = conversation.id
        let taskKind = RouterTask.classify(text)
        var candidates = router.brainEngineCandidates(
            task: taskKind,
            hasAnthropicKey: router.hasAnthropicKey(),
            claude: brain,
            preferAppClaude: true
        )
        let keepsLocal = taskKind == .privateLocal
            || router.choices[taskKind] == .engine(.ollama)
            || (!candidates.isEmpty && candidates.allSatisfy { RouterSettings.isLocalEngine($0.engine) })
        if wantsScreen, screenPermitted, !keepsLocal, !candidates.contains(where: { $0.provider.capabilities.contains(.images) }) {
            if let fallback = candidates.first?.provider ?? brain {
                let upgraded = Self.preferredSightedChatProvider(fallback: fallback, appClaude: brain)
                if upgraded.provider.capabilities.contains(.images) {
                    let engineID: BrainEngineID = switch upgraded.engine {
                    case "anthropic-api": .anthropicAPI
                    case "openai": .openAIAPI
                    default: .claude
                    }
                    candidates.insert((engine: engineID, id: upgraded.engine ?? "sighted", provider: upgraded.provider), at: 0)
                }
            }
        }
        let allowScreenCapture = wantsScreen
            && screenPermitted
            && (!keepsLocal || candidates.contains(where: { $0.provider.capabilities.contains(.images) }))

        let frontName = NSWorkspace.shared.frontmostApplication?.localizedName
        let externalApp: String?
        if let frontName, !frontName.isEmpty, !frontName.localizedCaseInsensitiveContains("Zeus") {
            externalApp = frontName
        } else {
            externalApp = lastExternalAppName
        }
        let windowContext = Self.chatContext(externalApp: externalApp)
        let appCandidates = candidates

        sendTask = Task { [weak self] in
            var shots: [ScreenShot] = []
            if allowScreenCapture {
                let outcome = await ScreenCapture.captureAllDetailed()
                guard !Task.isCancelled, self?.turn == turnID else { return }
                shots = Array(outcome.shots.prefix(1))
            }
            let activeTab: TabContext?
            if wantsScreen, externalApp?.localizedCaseInsensitiveContains("Chrome") == true {
                activeTab = await ChromeBridge.activeTab(elements: false)
                guard !Task.isCancelled, self?.turn == turnID else { return }
            } else {
                activeTab = nil
            }
            let context = VisualizeContext(
                appName: externalApp,
                windowContext: windowContext,
                activeTabTitle: activeTab?.title,
                activeTabURL: activeTab?.url,
                activeTabSelection: activeTab?.selection,
                activeTabExcerpt: activeTab?.extract ?? activeTab?.text,
                recentExchanges: priorHistory.suffix(3).map {
                    VisualizeContext.ExchangeSnippet(user: $0.user, assistant: $0.assistant)
                },
                activeSceneSummary: activeSceneSummary,
                hasScreenshot: !shots.isEmpty,
                screenReferenced: wantsScreen
            )
            // A plain explain ask with no override, refinement or screenshot becomes a lesson (silent from chat).
            let startsLesson = !refining && engineOverride == nil && shots.isEmpty && VisualizeRouter.isLessonAsk(text)
            let result: VisualizePresenter.PresentationResult
            if startsLesson {
                result = await VisualizePresenter.shared.presentLesson(
                    topic: text,
                    candidates: appCandidates,
                    context: context,
                    history: priorHistory
                )
            } else {
                result = await VisualizePresenter.shared.presentLive(
                    topic: text,
                    overrideEngine: engineOverride,
                    candidates: appCandidates,
                    speaker: nil,
                    speak: false,
                    context: context,
                    screenshots: shots,
                    history: priorHistory
                )
            }
            guard let self, self.turn == turnID else { return }
            let summary: String
            if Task.isCancelled {
                summary = "Stopped."
            } else if result.spoken.isEmpty {
                summary = "Opened \(result.title) (\(result.engine.displayName))."
            } else {
                summary = "**\(result.title)** (\(result.engine.displayName))\n\n\(result.spoken)"
            }
            if context.carriesScreenContent { self.mutate(id) { $0.markFromScreen(reply.id) } }
            self.mutate(id) { $0.update(reply.id, text: summary) }
            self.turn = nil
            self.sendingID = nil
            self.isSending = false
            self.onExchangeFinished()
        }
    }

    func runDesktopCopilot(goal: String) {
        let text = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        var conversation = current
        let userMessage = ChatMessage(role: .user, text: text)
        let reply = ChatMessage(role: .assistant, text: "Looking...", engine: "desktop-copilot", engineReason: "Desktop Copilot",
                                fromScreen: true)
        conversation.append(userMessage)
        conversation.append(reply)
        upsert(conversation)
        draft = ""
        attachScreen = false
        let turnID = UUID()
        self.turn = turnID
        self.activeDesktopCopilot = true
        self.isSending = true
        self.sendingID = conversation.id
        let id = conversation.id
        DesktopCopilotAgent.shared.onStatusChange = { [weak self] status in
            guard let self, self.turn == turnID else { return }
            self.mutate(id, save: false) { $0.update(reply.id, text: status) }
        }
        sendTask = Task { @MainActor [weak self] in
            let result = await DesktopCopilotAgent.shared.run(text, fromVoice: false)
            guard let self, self.turn == turnID else { return }
            DesktopCopilotAgent.shared.onStatusChange = nil
            self.activeDesktopCopilot = false
            self.mutate(id) { $0.update(reply.id, text: Task.isCancelled ? "Stopped." : result) }
            self.turn = nil
            self.sendingID = nil
            self.isSending = false
            self.onExchangeFinished()
        }
    }

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        let lower = text.lowercased()
        if lower.hasPrefix("/desktop ") || lower.hasPrefix("/sky ") {
            let prefixLen = lower.hasPrefix("/desktop ") ? 9 : 5
            let goal = String(text.dropFirst(prefixLen)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !goal.isEmpty {
                runDesktopCopilot(goal: goal)
                return
            }
        }
        if VisualizeRouter.isExplicitVisualizeAsk(text) {
            visualize(topic: text)
            return
        }
        var conversation = current
        if let last = conversation.messages.last, unansweredReplyIDs.contains(last.id),
           let asked = conversation.messages.dropLast().last, asked.role == .user, asked.text == text {
            conversation.messages.removeLast(2)
        }
        let history = conversation.exchanges()
        let userMessage = ChatMessage(role: .user, text: text)
        conversation.append(userMessage)
        if let spoken = InstantTable.spokenAnswer(for: text) {
            draft = ""
            attachScreen = false
            conversation.append(ChatMessage(role: .assistant, text: spoken, engine: "local", engineReason: "Instant"))
            upsert(conversation)
            onExchangeFinished()
            return
        }
        if case .fastCommand = InstantTable.route(text), let intent = FastIntent.parse(text) {
            switch fast.resolve(intent) {
            case .plan(let plan):
                draft = ""
                attachScreen = false
                let ack = plan.ack ?? plan.summary
                let reply = ChatMessage(role: .assistant, text: ack, engine: "local", engineReason: "Instant")
                conversation.append(reply)
                upsert(conversation)
                onExchangeFinished()
                let conversationID = conversation.id
                Task { [weak self] in
                    // The acknowledgement was said up front: a problem takes its place.
                    guard let problem = await plan.run({ }) else { return }
                    self?.mutate(conversationID) { chat in
                        guard let index = chat.messages.firstIndex(where: { $0.id == reply.id }) else { return }
                        chat.messages[index].text = problem
                        chat.messages[index].failed = true
                    }
                }
                return
            case .ask(let question):
                draft = ""
                attachScreen = false
                conversation.append(ChatMessage(role: .assistant, text: question, engine: "local", engineReason: "Instant"))
                upsert(conversation)
                onExchangeFinished()
                return
            case .pass:
                break
            }
        }
        // Plain chat never goes to Desktop Copilot: pointing and highlight phrases ("Highlight the key
        // risks in this plan") are ordinary requests. The Copilot is reached only by `/desktop` or the bar.
        let refiningVisualize = VisualizeRouter.shouldRefineActiveScene(
            text, hasActiveScene: VisualizePresenter.shared.isVisible
        )
        let canSeeScreenForExplain = (attachScreen || FeatureSettings.talkSeeScreen()) && CGPreflightScreenCaptureAccess()
        if refiningVisualize || VisualizeRouter.shouldTriggerVisualize(text, allowScreenConceptExplain: canSeeScreenForExplain) {
            visualize(topic: text, refining: refiningVisualize)
            return
        }
        let taskKind = RouterTask.classify(text)
        let wantsScreen = attachScreen
            || (FeatureSettings.talkSeeScreen() && (ScreenAwareness.isScreenQuestion(text) || BrainTurnPrep.usesFrontContext(transcript: text)))
        let screenPermitted = CGPreflightScreenCaptureAccess()
        // The router picks the engine for this kind of task (Settings › Intelligence).
        let (routed, decision) = router.provider(for: text, claude: brain)
        // `provider(for:)` falls back to Claude when the picked CLI isn't installed: label the engine that really answers.
        let picked = decision.engine
        let fellBack = picked != nil && picked != .claude && router.installed[picked!] == nil
        let answering = fellBack ? RouterEngine.claude : picked
        var selectedProvider = providerOverride ?? routed
        var replyEngine = answering?.rawValue
        var replyReason = fellBack ? "\(picked!.title) isn't installed, so Claude answered." : decision.reason
        // Only upgrade text-only cloud CLIs when attaching the screen. Never send .privateLocal or Ollama turns off-device.
        let keepsLocal = taskKind == .privateLocal || answering == .ollama || routed?.id == .ollama
        if wantsScreen, screenPermitted, !keepsLocal, let routed, !routed.capabilities.contains(.images) {
            let upgraded = Self.preferredSightedChatProvider(fallback: routed, appClaude: brain)
            selectedProvider = upgraded.provider
            if let upgradedEngine = upgraded.engine {
                replyEngine = upgradedEngine
            }
            if let upgradedReason = upgraded.reason {
                replyReason = upgradedReason
            }
        }
        // No command line engine can take this: ask whatever else is available instead of giving up.
        if picked == nil || routed == nil {
            var candidates = router.chatCandidates(task: taskKind, claude: brain)
            if wantsScreen, screenPermitted {
                candidates = candidates.filter { $0.provider.capabilities.contains(.images) }
                    + candidates.filter { !$0.provider.capabilities.contains(.images) }
            }
            let unanswered: String? = taskKind == .privateLocal ? decision.reason
                : (router.hasConnectedAI ? nil : FallbackChatProvider.setUpMessage)
            if let fallback = FallbackChatProvider(candidates: candidates, unanswered: unanswered) {
                selectedProvider = fallback
                replyEngine = candidates[0].engine
                replyReason = "No command line engine for this, so Zeus asked the next AI available."
            }
        }
        let reply = ChatMessage(role: .assistant, text: "", engine: replyEngine, engineReason: replyReason)
        guard let brain = selectedProvider else {
            let message = taskKind == .privateLocal ? decision.reason : FallbackChatProvider.setUpMessage
            let unanswered = ChatMessage(role: .assistant, text: message, failed: true)
            unansweredReplyIDs.insert(unanswered.id)
            conversation.append(unanswered)
            upsert(conversation)
            onExchangeFinished()
            return
        }
        conversation.append(reply)
        upsert(conversation)
        draft = ""
        attachScreen = false
        activeBrain = brain
        let turn = UUID()
        self.turn = turn
        isSending = true
        sendingID = conversation.id
        let frontName = NSWorkspace.shared.frontmostApplication?.localizedName
        let externalApp: String?
        if let frontName, !frontName.isEmpty, !frontName.localizedCaseInsensitiveContains("Zeus") {
            externalApp = frontName
        } else {
            externalApp = lastExternalAppName
        }
        let baseContext = Self.chatContext(externalApp: externalApp)
        let id = conversation.id
        sendTask = Task { [weak self] in
            var shots: [ScreenShot] = []
            var screenReason: ScreenSightReason?
            if wantsScreen {
                if screenPermitted {
                    let outcome = await ScreenCapture.captureAllDetailed()
                    guard !Task.isCancelled, self?.turn == turn else { return }
                    shots = outcome.shots
                    if shots.isEmpty {
                        screenReason = outcome.permissionDenied ? .permissionOff : .notCaptured
                    }
                } else {
                    screenReason = .permissionOff
                }
            }
            let activeTab: TabContext?
            if wantsScreen, externalApp?.localizedCaseInsensitiveContains("Chrome") == true {
                activeTab = await ChromeBridge.activeTab(elements: true)
                guard !Task.isCancelled, self?.turn == turn else { return }
            } else {
                activeTab = nil
            }
            let request = BrainRequest(
                turn: turn,
                transcript: text,
                screenshots: shots,
                axSummary: baseContext,
                activeTab: activeTab,
                history: history,
                systemPrompt: ChatPrompt.system,
                carriesDrawImage: !shots.isEmpty,
                screenReason: screenReason
            )
            if request.carriesScreenContent { self?.mutate(id) { $0.markFromScreen(reply.id) } }
            var parser = ZeusTagStreamParser()
            var written = ""
            func absorb(_ outputs: [ZeusTagStreamParser.Output]) {
                for case .text(let piece) in outputs { written += piece }
            }
            do {
                for try await event in brain.send(request) {
                    if Task.isCancelled { break }
                    guard case .textDelta(let delta) = event else { continue }
                    absorb(parser.feed(delta))
                    let shown = written.trimmingCharacters(in: .whitespacesAndNewlines)
                    self?.mutate(id, save: false) { $0.update(reply.id, text: shown) }
                }
                absorb(parser.finish())
                let final = written.trimmingCharacters(in: .whitespacesAndNewlines)
                if let answered = (brain as? FallbackChatProvider)?.answeredBy {
                    self?.mutate(id) { conversation in
                        guard let index = conversation.messages.firstIndex(where: { $0.id == reply.id }) else { return }
                        conversation.messages[index].engine = answered
                    }
                }
                if Task.isCancelled {
                    // Stop ends the stream quietly; before the first word that is "Stopped.", not a missing answer.
                    self?.mutate(id) { $0.update(reply.id, text: final.isEmpty ? "Stopped." : final) }
                } else {
                    if final.isEmpty { self?.unansweredReplyIDs.insert(reply.id) }
                    self?.mutate(id) { $0.update(reply.id, text: final.isEmpty ? "No answer came back." : final, failed: final.isEmpty) }
                }
            } catch {
                let partial = written.trimmingCharacters(in: .whitespacesAndNewlines)
                if Task.isCancelled {
                    self?.mutate(id) { $0.update(reply.id, text: partial.isEmpty ? "Stopped." : partial) }
                } else if partial.isEmpty {
                    if let self, self.turn == turn {
                        // What the person typed stays in the chat; the reply under it says why.
                        let why = (error as? FallbackChatProvider.NoAnswer)?.message ?? VoiceTurnController.spokenError(error)
                        self.unansweredReplyIDs.insert(reply.id)
                        self.mutate(id) { $0.update(reply.id, text: why, failed: true) }
                        if self.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            self.draft = text
                        }
                    }
                } else {
                    let cutOff = "\(partial)\n\n\(VoiceTurnController.spokenError(error))"
                    self?.mutate(id) { $0.update(reply.id, text: cutOff, failed: true) }
                }
            }
            guard let self, self.turn == turn else { return }
            self.turn = nil
            self.sendingID = nil
            self.isSending = false
            self.onExchangeFinished()
        }
    }

    private static func preferredSightedChatProvider(
        fallback: BrainProvider,
        appClaude: BrainProvider?
    ) -> (provider: BrainProvider, engine: String?, reason: String?) {
        if AnthropicAPIProvider.hasKey {
            return (AnthropicAPIProvider(), "anthropic-api", "Used Claude API so Zeus could see your screen.")
        }
        if let key = Keychain.get(AssistantAccount.Provider.openAI.account), !key.isEmpty,
           let model = ModelCap.httpModel(.openAI, tier: .fast) {
            return (OpenAICompatProvider.openAI(model: model, key: key), "openai", "Used OpenAI so Zeus could see your screen.")
        }
        if let appClaude, appClaude.capabilities.contains(.images) {
            return (appClaude, RouterEngine.claude.rawValue, "Used Claude so Zeus could see your screen.")
        }
        return (fallback, nil, nil)
    }

    private static func chatContext(externalApp: String?) -> String {
        let base = VoiceTurnController.context()
        guard let externalApp, !externalApp.isEmpty else { return base }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        if front.localizedCaseInsensitiveContains("Zeus") {
            return "\(externalApp) (behind Zeus Chat). \(base)"
        }
        return base
    }

    /// A finished exchange that happened elsewhere (a research report, say) saved as its own chat,
    /// so it shows up in the notch Chat tab and the floating window.
    func recordExchange(user: String, assistant: String, engine: String? = nil) {
        let now = Date()
        let conversation = ChatConversation(createdAt: now, messages: [
            ChatMessage(role: .user, text: user, date: now),
            // Research quotes web pages.
            ChatMessage(role: .assistant, text: assistant, date: now, engine: nil, engineReason: engine.map { "Answered by \($0)" },
                        fromScreen: true),
        ])
        conversations.insert(conversation, at: 0)
        try? store.save(conversation)
    }

    // MARK: Storage

    private func upsert(_ conversation: ChatConversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.insert(conversation, at: 0)
        }
        currentID = conversation.id
        try? store.save(conversation)
    }

    private func mutate(_ id: UUID, save: Bool = true, _ change: (inout ChatConversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
        if save { try? store.save(conversations[index]) }
    }
}

enum ChatPrompt {
    static var system: String { system(personality: .current()) }

    static func system(personality: ZeusPersonality) -> String { """
    You are ZEUS, an assistant that lives on Tony's Mac. This conversation is typed in the ZEUS \
    chat window, not spoken. Answer in text: be direct and useful, use short Markdown (bold, \
    lists, inline code) when it helps, and answer in the language Tony wrote in. When screenshots \
    of Tony's screen are attached, inspect them directly and answer about what you see; if none \
    are attached and Tony asks about his screen, say plainly that you cannot see the screen right \
    now. Do not use [POINT], [HIGHLIGHT] or [ACTION] tags in typed chat replies.

    \(ZeusPersona.instructions(for: personality))
    In chat, length follows the question; the manner stays.
    """ }
}
