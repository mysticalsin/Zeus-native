import AppKit
import Darwin
import ZeusCore

/// Drives `BrowserAgentLoop` in Tony's own Chrome through the ZEUS extension, or (Settings, Features,
/// Browser agent, or `zeus browse --separate`) in a separate browser-use browser (`BrowserUseBackend`).
/// Each step is a short
/// one-shot to the brain the router picks (the CLI logins Tony already has: Claude, Codex, Gemini,
/// Cursor Agent, Grok, Ollama; or the Any LLM endpoint), pinned to ModelCap's fast tier. A notch
/// card shows the goal, step n/max and what it is doing, with a Stop button; Esc or saying "stop"
/// ends it too. A real step is also spoken, and the spark keeps that step's short line. Looking
/// and waiting for approval stay on the spark without a second speech. Risky steps always wait
/// for Tony's yes on their own card; the rest go through the per-site consent the indexed actions
/// already use.
@MainActor
final class BrowserAgentRunner {
    static let shared = BrowserAgentRunner()
    static let sessionID = "zeus-browser-agent"

    weak var notch: NotchController?
    var chrome: ChromeActions?
    /// Speaks and captions a line (VoiceTurnController.say).
    var say: (String) -> Void = { _ in }
    /// The short line beside the spark while a step runs.
    var showSpark: (String) -> Void = { _ in }
    /// Clears the step line when the run ends.
    var hideSpark: () -> Void = {}

    private(set) var isRunning = false
    /// Continuation captured when a run hits `.stepLimit`, cleared on next start or completion.
    private(set) var lastContinuation: BrowserAgentContinuation?
    /// Last finished run snapshot, available to save as a scrubbed value-free workflow.
    private(set) var lastCompletedRun: (goal: String, mode: BrowserAgentMode, history: [BrowserAgentRecord], modelWritten: Bool)?
    let workflowStore = BrowserAgentWorkflowStore()

    private let stopFlag = StopFlag()
    private var loopTask: Task<(BrowserAgentOutcome, BrowserAgentLoop), Never>?
    private var escMonitors: [Any] = []
    private var lastPage: BrowserAgentPage?
    private var lastChromeTarget: ChromeBridge.ActionTarget?
    private var approvedNext = false
    private var goal = ""
    /// The tab the run works in. Kept while a paused run waits for "continue".
    private var pin = BrowserAgentTabPin()
    private var research = false
    /// Set when the run switches to a tab it did not open.
    private var readForeignTab = false

    /// Runs one goal (or saved workflow / step-limit continuation) to the end. nil when another run is already going.
    func start(goal rawGoal: String, speak: Bool, maxSteps: Int = BrowserAgentLoop.configuredMaxSteps,
               separate: Bool = false, modeOverride: BrowserAgentMode? = nil,
               planOverride: Bool? = nil, continuation: BrowserAgentContinuation? = nil,
               workflowName: String? = nil, saveWorkflowName: String? = nil,
               fromModel: Bool = false, research: Bool = false, personWords: String = "") async -> BrowserAgentOutcome? {
        guard !isRunning else { return nil }
        guard FeatureSettings.browserAgentEnabled() else {
            return finish(.failed("the browser agent is off. Turn it on in Settings, Features."), speak: speak)
        }

        let configuredSetting = FeatureSettings.browserAgentMode()
        let effectiveGoal: String
        let effectiveMode: BrowserAgentMode
        let effectivePlanBeforeAct: Bool
        let initialLoop: BrowserAgentLoop

        if let continuation {
            var clampedContinuation: BrowserAgentContinuation
            if configuredSetting == .ask, modeOverride == nil, continuation.mode != .ask {
                clampedContinuation = BrowserAgentContinuation(
                    goal: continuation.goal,
                    mode: .ask,
                    approvedPlan: continuation.approvedPlan,
                    history: continuation.history,
                    stepsTaken: continuation.stepsTaken,
                    lastURL: continuation.lastURL
                )
                clampedContinuation.guards = continuation.guards
            } else {
                clampedContinuation = continuation
            }
            guard let resumed = BrowserAgentLoop.resume(from: clampedContinuation, additionalSteps: maxSteps) else {
                return finish(.failed("I've already reached the \(BrowserAgentContinuation.maxTotalSteps)-step limit for this task."), speak: speak)
            }
            effectiveGoal = resumed.goal
            effectiveMode = resumed.mode
            effectivePlanBeforeAct = false
            initialLoop = resumed
        } else if let wfName = workflowName?.trimmingCharacters(in: .whitespacesAndNewlines), !wfName.isEmpty {
            guard let workflow = workflowStore.find(named: wfName) else {
                return finish(.failed("I couldn't find a saved browser workflow called \"\(wfName)\"."), speak: speak)
            }
            let extra = rawGoal.trimmingCharacters(in: .whitespacesAndNewlines)
            if let modeOverride {
                effectiveMode = modeOverride
            } else if configuredSetting == .ask {
                effectiveMode = .ask
            } else {
                effectiveMode = workflow.mode
            }
            effectivePlanBeforeAct = planOverride ?? FeatureSettings.browserAgentPlanBeforeAct()
            initialLoop = workflow.loop(extra: extra, extraIsThePersons: !fromModel, maxSteps: maxSteps,
                                        mode: effectiveMode, planBeforeAct: effectivePlanBeforeAct)
            effectiveGoal = initialLoop.goal
        } else {
            let directive = BrowserAgentDirective.parse(rawGoal)
            let cleanGoal = directive.goal.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanGoal.isEmpty else { return finish(.failed("there was no goal."), speak: speak) }
            effectiveGoal = cleanGoal
            let directiveMode = fromModel ? nil : directive.modeOverride
            if let modeOverride {
                effectiveMode = modeOverride
            } else if configuredSetting == .ask {
                effectiveMode = .ask
            } else {
                effectiveMode = directiveMode ?? configuredSetting.resolve(goal: cleanGoal)
            }
            let basePlan = planOverride ?? FeatureSettings.browserAgentPlanBeforeAct()
            effectivePlanBeforeAct = basePlan || (!fromModel && directive.forcePlan)
            initialLoop = BrowserAgentLoop(goal: effectiveGoal, maxSteps: maxSteps, mode: effectiveMode, planBeforeAct: effectivePlanBeforeAct)
        }

        let kind = Self.backendKind(forceSeparate: separate)
        guard let chrome, notch != nil else { return finish(.failed("Zeus isn't ready yet."), speak: speak) }
        if kind == .chrome {
            guard await ChromeBridge.isConnected() else {
                return finish(.failed(ChromeBridge.BridgeFailure.notConnected.errorDescription ?? "Chrome isn't connected."), speak: speak)
            }
        } else {
            // Nothing is downloaded here: Settings, Features, Browser agent has the Set up button.
            let status = await BrowserUseSetup.status()
            guard status.ready else {
                return finish(.failed("the separate browser isn't set up yet. Open Settings, Features, Browser agent and press Set up."), speak: speak)
            }
        }
        // A free auth-status check per CLI, once per launch, so a signed-out engine is skipped.
        if AIConnections.shared.signedIn.isEmpty { await AIConnections.shared.checkAllSignIns() }
        let brains = await Self.brains(for: effectiveGoal)
        guard !brains.isEmpty else {
            return finish(.failed("no AI is connected. Connect one in Settings, Integrations."), speak: speak)
        }

        isRunning = true
        stopFlag.set(false)
        self.goal = effectiveGoal
        lastPage = nil
        lastChromeTarget = nil
        approvedNext = false
        if continuation == nil {
            pin = BrowserAgentTabPin()
            self.research = research
        }
        let totalStepCap = initialLoop.maxSteps
        log("start [\(effectiveMode.title)\(effectivePlanBeforeAct ? "+plan" : "")]: \(effectiveGoal) via \(brains.map(\.name).joined(separator: " → ")) in \(kind == .chrome ? "Chrome" : "the separate browser"), max \(totalStepCap) steps")
        showCard(step: initialLoop.step, maxSteps: totalStepCap, action: kind == .chrome ? "Starting" : "Starting the separate browser")
        startEscWatch()

        var launched: BrowserUseBackend?
        if kind == .separate {
            do {
                launched = try await BrowserUseBackend.launch(allowedDomains: FeatureSettings.browserAgentAllowedDomains())
            } catch {
                stopEscWatch()
                isRunning = false
                return finish(.failed((error as? LocalizedError)?.errorDescription ?? "the separate browser didn't start."), speak: speak)
            }
        }
        // Stop pressed while the separate browser was starting: there is no loop to cancel yet, so close it now.
        if stopFlag.isSet {
            await launched?.close()
            stopEscWatch()
            isRunning = false
            return finish(.failed("you stopped it before it began."), speak: speak)
        }
        let separateBackend = launched
        // Research reads in a tab of its own, so nothing already open reaches the model or an address.
        if self.research, continuation == nil, separateBackend == nil, effectiveMode.allowsMutation {
            do { try await openOwnTab("https://www.google.com/") } catch {
                stopEscWatch()
                isRunning = false
                return finish(.failed(BrowserAgentLoop.describe(error)), speak: speak)
            }
        }

        let chain = BrainChain(brains)
        let flag = stopFlag
        var ports = BrowserAgentPorts(
            think: { prompt in try await chain.think(prompt) },
            observe: { @MainActor [weak self] in
                self?.approvedNext = false
                let page: BrowserAgentPage
                if let separateBackend {
                    page = try await separateBackend.observe()
                } else {
                    guard let self else { throw BridgeError(code: "stopped") }
                    page = try await self.look { try await Self.observeSnapshot() }
                }
                self?.lastPage = page
                return page
            },
            execute: { @MainActor [weak self] action in
                guard let self else { throw BridgeError(code: "stopped") }
                if let separateBackend { return try await separateBackend.execute(action) }
                return try await self.perform(action, chrome: chrome)
            },
            approve: { @MainActor [weak self] approval in
                await self?.approve(approval, speak: speak) ?? false
            },
            shouldStop: { flag.isSet },
            progress: { @MainActor [weak self] progress in
                self?.narrate(progress, speak: speak)
            }
        )
        ports.allowedNow = { @MainActor in chrome.consentedHosts.union(FeatureSettings.browserAgentAllowedDomains()) }
        ports.readOtherTab = { @MainActor [weak self] in separateBackend != nil || self?.readForeignTab ?? true }
        let livePorts = ports
        var configured = initialLoop
        if fromModel, continuation == nil { configured.guards.personWords = personWords }
        configured.readsPublicPagesFreely = self.research
        let startingLoop = configured
        let task = Task { () -> (BrowserAgentOutcome, BrowserAgentLoop) in
            var loop = startingLoop
            let outcome = await loop.run(livePorts)
            return (outcome, loop)
        }
        loopTask = task
        let (outcome, finishedLoop) = await task.value
        loopTask = nil
        await separateBackend?.close()
        stopEscWatch()
        isRunning = false

        let paused = outcome == .askUser(BrowserAgentLoop.pausedQuestion)
        if paused || { if case .stepLimit = outcome { true } else { false } }() {
            let snapshot = finishedLoop.continuation()
            lastContinuation = snapshot.canContinue ? snapshot : nil
        } else {
            lastContinuation = nil
        }
        if !finishedLoop.history.isEmpty {
            lastCompletedRun = (goal: finishedLoop.goal, mode: finishedLoop.mode, history: finishedLoop.history,
                                modelWritten: finishedLoop.guards.personWords != nil)
        }
        if outcome.succeeded, let saveName = saveWorkflowName?.trimmingCharacters(in: .whitespacesAndNewlines), !saveName.isEmpty {
            switch saveLastRunAsWorkflow(name: saveName) {
            case .success(let saved):
                log("saved value-free workflow \"\(saved.name)\" (\(saved.steps.count) steps)")
            case .failure(let error):
                log("workflow save refused: \(error.localizedDescription)")
            }
        }

        log("end: \(outcome.label) via \(await chain.currentName)")
        return finish(outcome, speak: speak)
    }

    /// Resumes the previous run that stopped at `.stepLimit`.
    func continueLastRun(speak: Bool, extraSteps: Int = BrowserAgentLoop.configuredMaxSteps,
                         separate: Bool = false) async -> BrowserAgentOutcome? {
        guard !isRunning else { return nil }
        guard let continuation = lastContinuation, continuation.canContinue else {
            return finish(.failed("there's no paused browser task to continue."), speak: speak)
        }
        return await start(goal: continuation.goal, speak: speak, maxSteps: extraSteps,
                           separate: separate, continuation: continuation)
    }

    /// Saves the last completed run as a value-free workflow (typed text scrubbed to placeholders).
    @discardableResult
    func saveLastRunAsWorkflow(name: String) -> Result<BrowserAgentWorkflow, BrowserAgentWorkflowError> {
        guard let run = lastCompletedRun else { return .failure(.emptyGoal) }
        let scrubbed = BrowserAgentWorkflow.scrub(name: name, goal: run.goal, mode: run.mode, history: run.history,
                                                   modelWritten: run.modelWritten)
        switch scrubbed {
        case .failure(let error):
            return .failure(error)
        case .success(let workflow):
            do {
                _ = try workflowStore.save(workflow)
                return .success(workflow)
            } catch let error as BrowserAgentWorkflowError {
                return .failure(error)
            } catch {
                return .failure(.invalidImport(error.localizedDescription))
            }
        }
    }

    /// `zeus browse --separate` wins, otherwise the Settings choice.
    static func backendKind(forceSeparate: Bool, defaults: UserDefaults = .standard) -> BrowserAgentBackendKind {
        forceSeparate ? .separate : FeatureSettings.browserAgentBackend(defaults: defaults)
    }

    /// Stop button, Esc, "stop", or `zeus cancel`.
    func stop() {
        guard isRunning else { return }
        stopFlag.set(true)
        loopTask?.cancel()
    }

    /// "stop" / "cancel" while the agent runs. True when it was meant for the agent.
    func handle(transcript: String) -> Bool {
        guard isRunning else { return false }
        let words = transcript.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        let stops = ["stop", "stop it", "stop that", "cancel", "cancel that", "abort", "halt", "enough", "that's enough",
                     "stop browsing", "stop the browser", "zeus stop"]
        guard stops.contains(words) else { return false }
        stop()
        return true
    }

    /// "continue" / "keep going" right after a run stopped at its step limit.
    func handleContinue(transcript: String, speak: Bool = true) -> Bool {
        guard !isRunning, lastContinuation?.canContinue == true else { return false }
        let words = transcript.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        let resumes = ["continue", "keep going", "carry on", "go on", "continue browsing", "resume browsing", "resume"]
        guard resumes.contains(words) else { return false }
        Task { @MainActor in _ = await self.continueLastRun(speak: speak) }
        return true
    }

    // MARK: Steps

    private func perform(_ action: BrowserAgentAction, chrome: ChromeActions) async throws -> String? {
        let approved = approvedNext
        approvedNext = false
        switch action {
        case .wait(let ms):
            try? await Task.sleep(for: .milliseconds(min(max(ms, 0), BrowserAgentOp.maxWait)))
            return nil
        case .open(let url):
            try await openOwnTab(url)
            try? await Task.sleep(for: .milliseconds(900)) // capped: the next look waits for elements again
            return nil
        case .inspect(let topic):
            var params: [String: JSONValue] = ["topic": .string(topic)]
            if let target = lastChromeTarget { params["pageTarget"] = target.value }
            do {
                let value = try await ChromeBridge.call("page.inspect", params)
                return value?["summary"]?.stringValue ?? ""
            } catch let failure as ChromeBridge.BridgeFailure {
                throw BridgeError(code: failure.code, message: failure.errorDescription)
            }
        case .command(let command):
            if case .switchTab = command {
                try await switchTab(command)
                return nil
            }
            if case .clickIndex = command { pin.willClick(openTabs: Set(try await openTabs().compactMap(\.id))) }
            let label = command.elementIndex.flatMap { lastPage?.element($0)?.text }
            let text = try await chrome.agentExecute(command, label: label, approved: approved, observedTarget: lastChromeTarget)
            if command.changesPage { try? await Task.sleep(for: .milliseconds(600)) }
            return text
        }
    }

    private func openOwnTab(_ url: String) async throws {
        let result = try await bridged("tab.open", ["url": .string(url)])
        if let id = result?["tabId"]?.numberValue { pin.agentMoved(to: Int(id)) }
    }

    /// Another tab holds something the person did not hand to this run, so it is asked for first.
    private func switchTab(_ command: BrowserCommand) async throws {
        let found = try await bridged("tab.find", command.bridgeParams)
        guard let number = found?["tabId"]?.numberValue ?? found?["id"]?.numberValue else {
            throw BridgeError(code: "not_found", message: "I couldn't find that tab.")
        }
        let id = Int(number)
        let foreign = !pin.owns(id)
        readForeignTab = false
        if foreign {
            let name = String((found?["title"]?.stringValue ?? "another").prefix(60))
            let approval = BrowserAgentApproval(summary: "read the \u{201C}\(name)\u{201D} tab", reason: "this task didn't start there",
                                                host: found?["url"]?.stringValue.map(BrowserAgentHosts.host) ?? "")
            guard await approve(approval, speak: false) else { throw BridgeError(code: "declined", message: "Okay, I left it.") }
            approvedNext = false
        }
        _ = try await bridged("tab.switch", ["tabId": .number(Double(id))])
        readForeignTab = foreign
        pin.agentMoved(to: id)
    }

    private func openTabs() async throws -> [(id: Int?, opener: Int?)] {
        let list = try await bridged("tabs.list", [:])
        return (list?.arrayValue ?? []).map { tab in
            (tab["id"]?.numberValue.map { Int($0) }, tab["openerTabId"]?.numberValue.map { Int($0) })
        }
    }

    /// One look at the tab in front, held to the run's own tab before anything reads it.
    func look(_ observe: () async throws -> (page: BrowserAgentPage, target: ChromeBridge.ActionTarget?)) async throws -> BrowserAgentPage {
        let snapshot = try await observe()
        try await holdPin(active: snapshot.target?.tabID)
        lastChromeTarget = snapshot.target
        return snapshot.page
    }

    /// Throws when the tab in front is one the person picked.
    private func holdPin(active: Int?) async throws {
        var opener: Int?
        if let active, active != pin.pinned, pin.pinned != nil {
            opener = try await openTabs().first { $0.id == active }?.opener
        }
        guard pin.accepts(active: active, opener: opener) else { throw BridgeError(code: BrowserAgentTabPin.switchedCode) }
    }

    private func bridged(_ type: String, _ params: [String: JSONValue]) async throws -> JSONValue? {
        do { return try await ChromeBridge.call(type, params) } catch let failure as ChromeBridge.BridgeFailure {
            throw BridgeError(code: failure.code, message: failure.errorDescription)
        }
    }

    /// The active tab with its numbered elements. A page still loading gets two more short looks.
    static func observe() async throws -> BrowserAgentPage {
        try await observeSnapshot().page
    }

    private static func observeSnapshot() async throws -> (page: BrowserAgentPage, target: ChromeBridge.ActionTarget?) {
        var snapshot: (context: TabContext, target: ChromeBridge.ActionTarget?)?
        for attempt in 0..<3 {
            snapshot = await ChromeBridge.activeTabSnapshot(timeout: 3, elements: true)
            if snapshot?.context.elements?.isEmpty == false { break }
            if attempt < 2 { try? await Task.sleep(for: .milliseconds(500)) }
        }
        guard let snapshot else { throw BridgeError(code: BridgeError.notConnected, message: ChromeBridge.BridgeFailure.notConnected.errorDescription) }
        let tab = snapshot.context
        return (BrowserAgentPage(url: tab.url, title: tab.title, state: tab.elementsState, elements: tab.elements ?? []), snapshot.target)
    }

    /// Risky steps: Tony's yes on their own card, whatever the autonomy setting.
    private func approve(_ approval: BrowserAgentApproval, speak: Bool) async -> Bool {
        guard let notch else { return false }
        updateSession(status: .needsYou)
        if speak { say(ZeusVoiceLines.line(for: .approval, context: ["agent": "The browser agent"])) }
        let verdict = await notch.requestApproval(agent: "Zeus", project: approval.host, tool: "Browser agent",
                                                  command: "\(approval.summary) (\(approval.reason))", risk: .high,
                                                  timeout: .seconds(90), onTimeout: .deny)
        updateSession(status: .working)
        let allowed = verdict == .allow
        approvedNext = allowed && approval.reason != BrowserAgentLoop.planApprovalReason
        return allowed
    }

    // MARK: Card and voice

    /// The notch card names the step. A real step is spoken, and the spark keeps the short line.
    private func narrate(_ progress: BrowserAgentProgress, speak: Bool) {
        showCard(step: progress.step, maxSteps: progress.maxSteps, action: progress.action)
        let beat = BrowserAgentStepBeat.make(step: progress.step, maxSteps: progress.maxSteps, action: progress.action)
        if speak, let spoken = beat.spoken { say(spoken) }
        showSpark(beat.bolt)
    }

    private func showCard(step: Int, maxSteps: Int, action: String) {
        guard let notch else { return }
        let project = "step \(step)/\(maxSteps) · \(goal.count > 48 ? String(goal.prefix(47)) + "…" : goal)"
        if let index = notch.model.sessions.firstIndex(where: { $0.id == Self.sessionID }) {
            notch.model.sessions[index].project = project
            notch.model.sessions[index].task = action
            notch.model.sessions[index].status = .working
        } else {
            notch.model.stopHandlers[Self.sessionID] = { BrowserAgentRunner.shared.stop() }
            notch.startSession(id: Self.sessionID, agent: "Browser agent", project: project, task: action)
        }
    }

    private func updateSession(status: NotchModel.Status) {
        guard let notch, let index = notch.model.sessions.firstIndex(where: { $0.id == Self.sessionID }) else { return }
        notch.model.sessions[index].status = status
    }

    @discardableResult
    private func finish(_ outcome: BrowserAgentOutcome, speak: Bool) -> BrowserAgentOutcome {
        let spoken: String = {
            if case .done(let answer) = outcome, answer.isEmpty { return ZeusVoiceLines.line(for: .ackDone) }
            return outcome.spokenText
        }()
        if let notch, notch.model.sessions.contains(where: { $0.id == Self.sessionID }) {
            notch.update(sessionID: Self.sessionID, status: outcome.succeeded ? .done : .idle,
                         task: outcome.succeeded ? "Done" : "Stopped: \(outcome.label)")
            notch.model.stopHandlers[Self.sessionID] = nil
            Task { @MainActor [weak notch] in
                try? await Task.sleep(for: .seconds(6))
                guard !BrowserAgentRunner.shared.isRunning else { return }
                notch?.removeSession(id: Self.sessionID)
            }
        }
        AvatarStatus.shared.flash(outcome.succeeded ? .done : .error, for: 2)
        hideSpark()
        if speak { say(spoken) }
        return outcome
    }

    // MARK: Esc

    private func startEscWatch() {
        let handler: (NSEvent) -> Void = { event in
            if event.keyCode == 53 { MainActor.assumeIsolated { BrowserAgentRunner.shared.stop() } }
        }
        if AccessibilityGate.trusted, let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: handler) {
            escMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { handler($0); return $0 }) {
            escMonitors.append(local)
        }
    }

    private func stopEscWatch() {
        escMonitors.forEach(NSEvent.removeMonitor)
        escMonitors.removeAll()
    }

    private func log(_ message: String) { NSLog("[ZEUS] browser agent: %@", message) }

    // MARK: Brains

    struct Brain: Sendable {
        let name: String
        let call: @Sendable (BrowserAgentPrompt) async throws -> String
    }

    /// The router's choice for the goal first, then the other installed engines for that kind of
    /// task (never a cloud one for a private goal), then the Any LLM endpoint. A CLI found signed
    /// out in Settings is skipped. Every launch uses ModelCap's fast tier.
    static func brains(for goal: String) async -> [Brain] {
        let router = RouterSettings.shared
        let task = RouterTask.classify(goal)
        let decision = router.decide(task)
        var order: [RouterEngine] = decision.engine.map { [$0] } ?? []
        order += task.ranking.filter { !order.contains($0) && decision.skipped[$0] == nil }
        let signedIn = AIConnections.shared.signedIn
        let localModel = UserDefaults.standard.string(forKey: "router.ollamaModel") ?? "llama3.2"
        var brains: [Brain] = []
        for engine in order {
            guard let path = router.installed[engine], CLILaunchPolicy.fixedConfinement(engine) != false else { continue }
            if let provider = AIProvider.allCases.first(where: { $0.routerEngine == engine }), signedIn[provider] == false { continue }
            // Every step's prompt holds page content, so a CLI that keeps its tools is skipped.
            guard let advertised = await stepFlags(engine, path: path) else { continue }
            brains.append(Brain(name: engine.title) { prompt in
                let arguments = BrowserAgentBrainLaunch.arguments(engine: engine, localModel: localModel)
                    + (engine == .claude ? ClaudeSettingsSignIn.arguments() : [])
                return try await oneShot(path: path,
                                         arguments: CLILaunchPolicy.restricted(arguments, engine: engine, advertised: advertised),
                                         engine: engine, input: prompt.combined)
            })
        }
        let connections = AIConnections.shared
        let config = connections.anyLLM
        if task != .privateLocal, config.isComplete, AIConnectFlow.endpointModelProblem(config.model) == nil,
           UserDefaults.standard.bool(forKey: connections.enabledKey(.anyLLM)) {
            let key = connections.anyLLMCredential()
            brains.append(Brain(name: "Any LLM") { prompt in
                guard let request = config.request(prompt: prompt.user, key: key, system: prompt.system) else {
                    throw BridgeError(code: "failed", message: "The Any LLM endpoint isn't set up.")
                }
                let (data, response) = try await AnyLLMHTTPTransport.data(for: request)
                guard (response as? HTTPURLResponse)?.statusCode ?? 0 < 300, let answer = AnyLLMConfig.answer(from: data) else {
                    throw BridgeError(code: "failed", message: "The Any LLM endpoint didn't answer.")
                }
                return answer
            })
        }
        return brains
    }

    /// The flags to restrict a browser step with, or nil when `engine` may not see a page. Ollama has none to read.
    nonisolated static func stepFlags(_ engine: RouterEngine, path: String) async -> Set<String>? {
        if CLILaunchPolicy.fixedConfinement(engine) == true { return [] }
        guard CLILaunchPolicy.fixedConfinement(engine) == nil,
              let advertised = await CLIHelpProbe.advertised(engine, path: path),
              CLILaunchPolicy.refusal(engine, advertised: advertised, screen: true, chosen: false) == nil else { return nil }
        return advertised
    }

    /// One headless CLI answer, killed with everything it started after `timeout` or when the run stops. The caller
    /// passes arguments already restricted by `CLILaunchPolicy`; the environment is filtered here.
    nonisolated static func oneShot(path: String, arguments: [String], engine: RouterEngine,
                                    timeout: TimeInterval = 60, input: String? = nil) async throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLILocator.searchDirectories.joined(separator: ":")
        environment["ZEUS_INTERNAL"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = CLILaunchPolicy.environment(
            ClaudeSettingsSignIn.environment(environment, engine: engine), engine: engine)
        let directory = ZeusPaths.runDirectory(turn: UUID())
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        process.currentDirectoryURL = directory
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        // The prompt holds page text or the owner's question: stdin, never argv.
        let stdin = input.map { _ in Pipe() }
        if let stdin { process.standardInput = stdin } else { process.standardInput = FileHandle.nullDevice }
        defer { try? FileManager.default.removeItem(at: directory) }

        final class PipeDrain: @unchecked Sendable {
            private static var maxBytes: Int { CLIProcessTree.outputLimit }
            private let lock = NSLock()
            private let handle: FileHandle
            private var data = Data()
            private var finished = false
            /// stderr keeps its end, where the failure is; stdout keeps its start.
            private let keepsTail: Bool

            init(handle: FileHandle, keepsTail: Bool = false) {
                self.handle = handle
                self.keepsTail = keepsTail
            }

            private func keep(_ more: Data) {
                if keepsTail {
                    data.append(more)
                    if data.count > 16_384 { data = Data(data.suffix(16_384)) }
                } else if data.count < Self.maxBytes {
                    data.append(more.prefix(Self.maxBytes - data.count))
                }
            }

            func start() {
                handle.readabilityHandler = { [weak self] _ in self?.readChunk() }
            }

            private func readChunk() {
                lock.withLock {
                    guard !finished else { return }
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        keep(chunk)
                    }
                }
            }

            func finish() -> Data {
                lock.withLock {
                    finished = true
                    handle.readabilityHandler = nil
                    let tail = handle.readDataToEndOfFile()
                    if !tail.isEmpty { keep(tail) }
                    return data
                }
            }

            func cancel() {
                lock.withLock {
                    finished = true
                    handle.readabilityHandler = nil
                }
            }
        }

        final class LaunchState: @unchecked Sendable {
            private let lock = NSLock()
            private var cancelled = false
            private var launched = false

            func markLaunchedIfNotCancelled() -> Bool {
                lock.withLock {
                    guard !cancelled else { return false }
                    launched = true
                    return true
                }
            }

            func markCancelled() -> Bool {
                lock.withLock {
                    cancelled = true
                    return launched
                }
            }
        }

        let stdoutDrain = PipeDrain(handle: stdout.fileHandleForReading)
        let stderrDrain = PipeDrain(handle: stderr.fileHandleForReading, keepsTail: true)
        let launchState = LaunchState()

        @Sendable func terminateWithFallback(_ proc: Process) {
            guard proc.isRunning else { return }
            CLIProcessTree.stop(proc, grace: 2)
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                if Task.isCancelled || !launchState.markLaunchedIfNotCancelled() {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                stdoutDrain.start()
                stderrDrain.start()
                process.terminationHandler = { finished in
                    CLIProcessTree.reap(finished)
                    let output = String(decoding: stdoutDrain.finish(), as: UTF8.self)
                    let errors = String(decoding: stderrDrain.finish(), as: UTF8.self)
                    if finished.terminationStatus == 0, !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continuation.resume(returning: output)
                    } else {
                        // The CLI's own text can repeat the page it was given: matched, never shown. Claude says
                        // why on stdout, in a short sentence; anything long there is an answer.
                        let failure = CLIFailure.classify(stderr: errors, result: output.utf8.count < 1000 ? output : nil)
                        let timedOut = failure == .failed && finished.terminationReason == .uncaughtSignal
                        continuation.resume(throwing: BridgeError(code: "brain_failed",
                            message: (timedOut ? CLIFailure.timedOut : failure).message(engine.title)))
                    }
                }
                do { try process.run() } catch {
                    process.terminationHandler = nil
                    stdoutDrain.cancel()
                    stderrDrain.cancel()
                    continuation.resume(throwing: error)
                    return
                }
                if let input, let stdin { StdinFeeder.feed(Data(input.utf8), to: stdin.fileHandleForWriting) }
                if Task.isCancelled {
                    terminateWithFallback(process)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    terminateWithFallback(process)
                }
            }
        } onCancel: {
            if launchState.markCancelled() {
                terminateWithFallback(process)
            }
        }
    }
}

/// Tries the brains in order until one answers; after the first answer it sticks with that one.
actor BrainChain {
    private let brains: [BrowserAgentRunner.Brain]
    private var current = 0
    private var settled = false

    init(_ brains: [BrowserAgentRunner.Brain]) { self.brains = brains }

    var currentName: String { brains.indices.contains(current) ? brains[current].name : "none" }

    func think(_ prompt: BrowserAgentPrompt) async throws -> String {
        let prompt = prompt.egressScrubbed()
        while true {
            let brain = brains[current]
            do {
                let reply = try await brain.call(prompt)
                settled = true
                return reply
            } catch {
                if Task.isCancelled || settled || current + 1 >= brains.count { throw error }
                NSLog("[ZEUS] browser agent: %@ failed (%@), trying %@", brain.name, String(describing: error), brains[current + 1].name)
                current += 1
            }
        }
    }
}

/// Set from the main actor, read by the loop between steps.
final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set(_ newValue: Bool) { lock.withLock { value = newValue } }
}
