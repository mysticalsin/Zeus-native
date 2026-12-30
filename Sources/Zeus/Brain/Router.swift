import Foundation
import Observation
import SwiftUI
import ZeusCore

/// One-shot answers from Codex, Gemini, Cursor Agent, Grok or Ollama: the CLI runs headless,
/// its stdout streams into the answer. Claude keeps its own richer provider.
final class CLIEngineProvider: BrainProvider, @unchecked Sendable {
    let engine: RouterEngine
    let path: String
    let id: ProviderID
    let capabilities: ProviderCapabilities = [.streaming]
    private let lock = NSLock()
    private var running: [UUID: Process] = [:]
    private var gates: [UUID: CLILaunchGate] = [:]

    /// The person picked this engine for this turn's task. Gemini and Cursor Agent answer only then.
    let chosen: Bool

    init(engine: RouterEngine, path: String, chosen: Bool = false) {
        self.engine = engine
        self.path = path
        self.chosen = chosen
        id = switch engine {
        case .codex: .codexCLI
        case .gemini: .geminiCLI
        case .cursorAgent: .cursorAgent
        case .ollama: .ollama
        default: .claudeCLI
        }
    }

    func healthCheck() async -> ProviderHealth {
        guard FileManager.default.isExecutableFile(atPath: path) else { return .notInstalled }
        if engine == .gemini {
            let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini")
            let signedIn = AIConnectFlow.geminiSignedIn(
                oauthCredentialsExist: FileManager.default.fileExists(atPath: home.appendingPathComponent("oauth_creds.json").path),
                settings: try? Data(contentsOf: home.appendingPathComponent("settings.json")),
                environment: ProcessInfo.processInfo.environment,
                dotEnv: try? Data(contentsOf: home.appendingPathComponent(".env"))
            )
            return signedIn ? .ready(version: nil) : .notLoggedIn(hint: "Run `gemini` once to sign in with Google or set GEMINI_API_KEY.")
        }
        return .ready(version: nil)
    }

    func cancel(turn: UUID) async {
        let (process, gate) = lock.withLock { (running.removeValue(forKey: turn), gates.removeValue(forKey: turn)) }
        if let process, process.isRunning { CLIProcessTree.stop(process, signal: SIGINT) }
        gate?.cancel()
    }

    /// Why this turn may not go to this CLI; nil when it may. The help is read only when the answer depends on it.
    func refusal(for request: BrainRequest) async -> CLIRefusal? {
        let screen = request.carriesScreenContent
        let early = CLILaunchPolicy.refusal(engine, advertised: nil, screen: screen, chosen: chosen)
        guard early == .unchecked else { return early }
        let advertised = await CLIHelpProbe.advertised(engine, path: path)
        return CLILaunchPolicy.refusal(engine, advertised: advertised, screen: screen, chosen: chosen)
    }

    func accepts(_ request: BrainRequest) async -> Bool { await refusal(for: request) == nil }

    func providerError(_ refusal: CLIRefusal) -> ClaudeCLIProvider.ProviderError { .failed(refusal.message(engine.title)) }

    /// A spoken turn's candidates without the CLIs that may not take it (left out, not raced and failed), and the
    /// reason to say when that leaves none.
    static func allowed(_ candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)], for request: BrainRequest)
        async -> (kept: [(engine: BrainEngineID, id: String, provider: BrainProvider)], refused: ClaudeCLIProvider.ProviderError?) {
        var kept: [(engine: BrainEngineID, id: String, provider: BrainProvider)] = []
        var refused: ClaudeCLIProvider.ProviderError?
        for candidate in candidates {
            if let cli = candidate.provider as? CLIEngineProvider, let refusal = await cli.refusal(for: request) {
                refused = cli.providerError(refusal)
            } else {
                kept.append(candidate)
            }
        }
        return (kept, refused)
    }

    /// The system prompt and recent turns folded into one prompt, since these CLIs take a
    /// single message in headless mode.
    ///
    /// QA7 round 11 caught these headless, one-shot CLIs (the fallback chain used when Claude is
    /// parked and Gemini is signed out: Codex, Gemini, Grok, Ollama, Cursor Agent) answering a new
    /// question with a repeat of the *previous* answer, a leaked "User"/"Assistant" role word, or
    /// both. The old prompt ended in a literal "User: <question>\nAssistant:" -- a textbook
    /// completion cue that invites a weaker, non-chat-tuned model to keep *completing the
    /// transcript* (writing the next "User:" turn itself, or finishing the pattern with whatever
    /// text statistically follows, which after a short reply is often the same answer again)
    /// rather than treating the last line as an instruction to obey. Framing history as a labelled
    /// past record and the real ask as an instruction in its own paragraph, with an explicit "do
    /// not" list, removes that cue; `ResponseSanitizer` stays as the floor underneath this, for
    /// whatever still slips through.
    static func prompt(for request: BrainRequest) -> String {
        var parts = [ScreenSightNote.textOnlySystemPrompt(for: request)]
        let history = request.history.suffix(6)
        if !history.isEmpty {
            var lines = ["Earlier in this same conversation, for context only -- do not repeat or continue any of it:"]
            for exchange in history {
                lines.append("- Tony asked: \(exchange.user)")
                lines.append("  You answered: \(exchange.assistant)")
            }
            parts.append(lines.joined(separator: "\n"))
        }
        parts.append("""
        Tony is asking a brand new question now. Answer only this one, from scratch, in your own \
        words. Never repeat an earlier answer verbatim, never continue the conversation yourself, \
        and never write the words "User", "Tony", "Assistant" or "ZEUS" anywhere in your reply -- \
        write nothing but the answer itself, with no labels or prefixes.

        Tony's new question: \(request.transcript)
        """)
        return parts.joined(separator: "\n\n")
    }

    /// The real failure in a CLI's stderr: CLIs print a banner (version, workdir, model, the
    /// prompt) before the error, so take the last "ERROR:"/"Error:" line, else the last line.
    static let silentLimit: TimeInterval = 30
    /// Once a CLI has started answering, this much silence means it stalled mid-stream.
    static let idleLimit: TimeInterval = 120

    /// Stops a CLI that is silent past `firstByte` seconds before its first output, or past
    /// `idleLimit` after it. Checked every second (a spoken turn's budget is 8 s); ends on its own once the process exits.
    static func watch(_ process: Process, state: CLIRunState, firstByte: TimeInterval, onTimeout: @escaping @Sendable () -> Void = {}) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            guard process.isRunning else { return }
            if state.quietFor > (state.hadOutput ? idleLimit : firstByte) {
                state.mark(timedOut: true)
                // A CLI that ignores SIGTERM is killed after a grace period, with everything it started.
                CLIProcessTree.stop(process, grace: killGrace)
                // The stream ends now, whether or not the process ever cooperates.
                onTimeout()
                return
            }
            watch(process, state: state, firstByte: firstByte, onTimeout: onTimeout)
        }
    }

    /// Seconds a timed-out CLI gets to exit on SIGTERM before SIGKILL.
    static let killGrace: TimeInterval = 3

    /// Whether a CLI exit is abnormal: killed by a signal or a nonzero status.
    nonisolated static func isAbnormalExit(status: Int32, reason: Process.TerminationReason) -> Bool {
        reason == .uncaughtSignal || status != 0
    }

    nonisolated static func errorLine(_ stderr: String) -> String {
        let lines = stderr.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let error = lines.last { $0.lowercased().hasPrefix("error") } ?? lines.last ?? ""
        let stripped = error.replacingOccurrences(of: #"^(?i)error:?\s*"#, with: "", options: .regularExpression)
        return String(stripped.prefix(200))
    }

    func send(_ original: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        // Codex, Gemini, Grok and Cursor Agent send the prompt to their cloud; only a local Ollama run skips the scrub.
        let request = engine == .ollama ? original : EgressGuard.clean(original, engine: engine.rawValue)
        return AsyncThrowingStream { continuation in
            let gate = CLILaunchGate(), turn = request.turn
            lock.withLock { gates[turn] = gate }
            continuation.onTermination = { [weak self] termination in
                if case .cancelled = termination { gate.cancel() }
                self?.lock.withLock { if self?.gates[turn] === gate { self?.gates[turn] = nil } }
            }
            // The probe can take seconds: never on the caller's actor.
            Task.detached(priority: .userInitiated) { [self] in
                if let why = await refusal(for: request) { return continuation.finish(throwing: providerError(why)) }
                let advertised = await CLIHelpProbe.advertised(engine, path: path)
                guard !gate.isCancelled else { return continuation.finish(throwing: CancellationError()) }
                launch(request, advertised: advertised, gate: gate, continuation: continuation)
            }
        }
    }

    private func launch(_ request: BrainRequest, advertised: Set<String>?, gate: CLILaunchGate,
                        continuation: AsyncThrowingStream<BrainEvent, Error>.Continuation) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        // The prompt (memory, history, question) goes in on stdin, never argv.
        process.arguments = Self.stdinArguments(engine: engine,
                                                localModel: UserDefaults.standard.string(forKey: "router.ollamaModel") ?? "llama3.2",
                                                tier: request.deep ? .deep : .fast,
                                                claudeLean: engine == .claude
                                                    ? ClaudeCLIProvider.leanArguments(voice: true, advertised: advertised) : [],
                                                advertised: advertised)
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLILocator.searchDirectories.joined(separator: ":")
        environment["ZEUS_INTERNAL"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = CLILaunchPolicy.environment(
            ClaudeSettingsSignIn.environment(environment, engine: engine), engine: engine)
        let directory = ZeusPaths.runDirectory(turn: request.turn)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        process.currentDirectoryURL = directory
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        let stdin = Pipe()
        process.standardInput = stdin
        // A CLI that says nothing for 30 s is stuck (or waiting on a login): stop it so the
        // turn can move on to the next engine instead of hanging the answer.
        let state = CLIRunState()
        let budget = CLIOutputBudget()
        let chunks = UTF8Chunks()
        let engineTitle = engine.title
        stdout.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            state.mark(output: true)
            let text = chunks.feed(data.prefix(budget.take(data.count)))
            if !text.isEmpty { continuation.yield(.textDelta(text)) }
            if budget.exceeded {
                handle.readabilityHandler = nil
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed(
                    CLIFailure.tooMuchOutput.message(engineTitle)))
                CLIProcessTree.stop(process)
            }
        }
        // stderr is drained as it arrives (only a bounded tail is kept), so a chatty CLI never
        // blocks on a full pipe mid-answer.
        let errorTail = BoundedTail()
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            errorTail.append(data)
        }
        // A spoken turn carries its own budget (8 s); other jobs keep the long limit.
        let limit = request.firstTextBudget ?? (engine == .cursorAgent ? 20 : Self.silentLimit) // Cursor prints only at the end
        process.terminationHandler = { [weak self] finished in
            // The per-turn scratch folder is not reused: remove it however the run ended.
            defer { try? FileManager.default.removeItem(at: directory) }
            stderr.fileHandleForReading.readabilityHandler = nil
            CLIProcessTree.reap(finished)
            if state.timedOut {
                _ = self?.lock.withLock { self?.running.removeValue(forKey: request.turn) }
                stdout.fileHandleForReading.readabilityHandler = nil
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed(
                    "\(self?.engine.title ?? "The engine") gave no answer in time"))
                return
            }
            stdout.fileHandleForReading.readabilityHandler = nil
            let rest = stdout.fileHandleForReading.readDataToEndOfFile()
            let tail = chunks.feed(rest.prefix(budget.take(rest.count))) + chunks.flush()
            if !tail.isEmpty { continuation.yield(.textDelta(tail)) }
            _ = self?.lock.withLock { self?.running.removeValue(forKey: request.turn) }
            if budget.exceeded {
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed(
                    CLIFailure.tooMuchOutput.message(engineTitle)))
            } else if !Self.isAbnormalExit(status: finished.terminationStatus, reason: finished.terminationReason) {
                continuation.yield(.done(nil))
                continuation.finish()
            } else {
                // Any text that already streamed stays on screen; the error marks it incomplete.
                errorTail.append(stderr.fileHandleForReading.readDataToEndOfFile())
                let failure = CLIFailure.classify(stderr: errorTail.text)
                let signalled = finished.terminationReason == .uncaughtSignal
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed(
                    failure == .failed && signalled
                        ? "\(engineTitle) was stopped before it finished, so the answer is incomplete."
                        : failure.message(engineTitle, incomplete: state.hadOutput)))
            }
        }
        do {
            try process.run()
            lock.withLock { running[request.turn] = process }
            // A raced loser or a new key press cancels the stream: stop the process with it.
            gate.onCancel { if process.isRunning { CLIProcessTree.stop(process) } }
            // Watched once it runs: the watch ends as soon as it sees a process that is not running.
            Self.watch(process, state: state, firstByte: limit) {
                stdout.fileHandleForReading.readabilityHandler = nil
                continuation.finish(throwing: ClaudeCLIProvider.ProviderError.failed("\(engineTitle) gave no answer in time"))
            }
            StdinFeeder.feed(Data(Self.prompt(for: request).utf8), to: stdin.fileHandleForWriting)
        } catch {
            continuation.finish(throwing: error)
        }
    }

    /// Headless arguments that read the prompt from stdin. Engines that need a `-p` value get a
    /// fixed stub; the stub is appended to (or replaced by) what arrives on stdin.
    ///
    /// Every launch is answer-only (`CLILaunchPolicy`), spoken or typed. A Claude turn runs exactly as the dedicated
    /// Claude path does, so it also meets the first-text budget of a race.
    static func claudeLeanArguments(voice: Bool) -> [String] { ClaudeCLIProvider.leanArguments(voice: voice) }

    static func stdinArguments(engine: RouterEngine, localModel: String, tier: ModelTier, claudeLean: [String] = [],
                               advertised: Set<String>? = nil) -> [String] {
        let cap = ModelCap.arguments(for: engine, tier: tier)
        let stub = "Answer the message provided on standard input."
        let plain: [String] = switch engine {
        case .claude: cap + ["-p"] + claudeLean
        case .codex: ["exec", "--skip-git-repo-check"] + cap + ["-"]
        case .gemini: cap + ["-p", stub]
        // Trust is for Zeus's own empty run folder only; headless Cursor will not start without it.
        case .cursorAgent: cap + ["--trust", "-p", stub, "--output-format", "text"]
        case .grok: ["-p", stub]
        case .ollama: ["run", localModel]
        }
        if engine == .claude, !claudeLean.isEmpty { return plain }
        return CLILaunchPolicy.restricted(plain, engine: engine, tier: tier, advertised: advertised)
    }
}

/// Which engine answers what: installed CLIs, per-task choices, and the live decision.
@MainActor
@Observable
final class RouterSettings {
    static let shared = RouterSettings()
    private(set) var installed: [RouterEngine: String] = [:]
    private(set) var choices: [RouterTask: RouterChoice] = [:]
    /// Last `/api/ps` probe, taken off the critical path. False until a probe sees a loaded model, so a
    /// cold Ollama never takes a race slot or delays a turn.
    private(set) var ollamaHTTPReachable = false
    private let defaults: UserDefaults
    /// What this Mac has, injectable so tests never depend on the machine they run on.
    private let detect: () -> [RouterEngine: String]
    let hasAnthropicKey: () -> Bool
    private let openAIKey: () -> String?
    /// The person's Any LLM endpoint and the key bound to it.
    let anyLLM: () -> (config: AnyLLMConfig, key: String?)?
    /// The local model server on this Mac (Ollama over HTTP).
    let localServer: () -> BrainProvider?

    /// Looks for the executables only; nothing is launched.
    nonisolated static func detectInstalled() -> [RouterEngine: String] {
        let extras: [RouterEngine: [String]] = [
            .codex: CLILocator.tools.first { $0.name == "codex" }?.extraPaths ?? [],
        ]
        return RouterEngine.installed(searchDirectories: CLILocator.searchDirectories, extraPaths: extras)
    }

    init(defaults: UserDefaults = .standard,
         detect: @escaping () -> [RouterEngine: String] = { RouterSettings.detectInstalled() },
         hasAnthropicKey: @escaping () -> Bool = { AnthropicAPIProvider.hasKey },
         openAIKey: @escaping () -> String? = { Keychain.get(AssistantAccount.Provider.openAI.account) },
         anyLLM: @escaping () -> (config: AnyLLMConfig, key: String?)? = {
             (AIConnections.shared.anyLLM, AIConnections.shared.anyLLMCredential())
         },
         localServer: @escaping () -> BrainProvider? = { OpenAICompatProvider.ollama() }) {
        self.defaults = defaults
        self.detect = detect
        self.hasAnthropicKey = hasAnthropicKey
        self.openAIKey = openAIKey
        self.anyLLM = anyLLM
        self.localServer = localServer
        exhausted = Self.loadExhausted(defaults)
        for task in RouterTask.allCases {
            choices[task] = RouterChoice(storageValue: defaults.string(forKey: "router.\(task.rawValue)"))
        }
        refresh()
    }

    func refresh() {
        installed = detect()
    }

    func noteOllamaHTTPReachable(_ reachable: Bool) { ollamaHTTPReachable = reachable }

    func set(_ choice: RouterChoice, for task: RouterTask) {
        choices[task] = choice
        defaults.set(choice.storageValue, forKey: "router.\(task.rawValue)")
    }

    private static func chosenEngine(_ choice: RouterChoice) -> RouterEngine? {
        if case .engine(let engine) = choice { engine } else { nil }
    }

    func decide(_ task: RouterTask) -> RouterDecision {
        var usage = ModelRouter.usage(from: UsageModel.shared.providers)
        for engine in exhaustedEngines() { usage[engine] = 1 } // out of quota: route around it
        let choice = choices[task] ?? .auto
        // Zeus never picks by itself a CLI that keeps its tools.
        let usable = CLILaunchPolicy.automatic(Set(installed.keys), chosen: Self.chosenEngine(choice))
        return ModelRouter.route(task: task, installed: usable, usage: usage, choice: choice)
    }

    // MARK: Out-of-quota engines

    /// Engines that answered "you've hit your limit", and until when Zeus routes around them.
    private var exhausted: [RouterEngine: Date] = [:] {
        didSet { defaults.set(exhausted.reduce(into: [String: Date]()) { $0[$1.key.rawValue] = $1.value }, forKey: "router.exhausted") }
    }

    private static func loadExhausted(_ defaults: UserDefaults) -> [RouterEngine: Date] {
        let saved = defaults.dictionary(forKey: "router.exhausted") as? [String: Date] ?? [:]
        return saved.reduce(into: [:]) { result, item in
            if let engine = RouterEngine(rawValue: item.key), item.value > Date() { result[engine] = item.value }
        }
    }

    /// Whether a brain error is a usage/quota limit (as opposed to a real failure).
    nonisolated static func isQuotaError(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["usage limit", "weekly limit", "hit your limit", "hit your weekly", "rate limit", "quota",
                "spend limit", "session limit", "limit reached", "429"].contains { lowered.contains($0) }
    }

    /// Whether a brain error means the CLI isn't signed in.
    nonisolated static func isSignInError(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["not logged in", "not signed in", "please log in", "please run", "login required", "unauthorized",
                "authentication", "no auth", "oauth", "api key", "401"].contains { lowered.contains($0) }
    }

    /// Whether a brain error is `CLIEngineProvider`'s own silent-for-30s timeout (`"<engine>
    /// gave no answer in time"`) rather than a real failure the CLI itself reported.
    nonisolated static func isTimeoutError(_ text: String) -> Bool {
        text.lowercased().contains("gave no answer in time")
    }

    /// Marks `engine` out of quota for six hours (CLIs reset on their own schedule; six hours keeps
    /// Zeus off it without forgetting it for days).
    func markExhausted(_ engine: RouterEngine, for interval: TimeInterval = 6 * 3600) {
        let now = Date()
        var next = exhausted.filter { $0.value > now } // prune here, never on a read
        next[engine] = now.addingTimeInterval(interval)
        exhausted = next
    }

    /// A pure read: Settings › Intelligence calls this from its view body, so it must not write
    /// observable state (expired entries are skipped here and dropped on the next `markExhausted`).
    func exhaustedEngines(now: Date = Date()) -> [RouterEngine] {
        exhausted.filter { $0.value > now }.map(\.key)
    }

    /// The provider for a prompt, with the decision (for the answer's badge).
    func provider(for prompt: String, claude: BrainProvider?) -> (BrainProvider?, RouterDecision) {
        let decision = decide(RouterTask.classify(prompt))
        guard let engine = decision.engine else { return (nil, decision) }
        if engine == .claude { return (claude, decision) }
        guard let path = installed[engine] else { return (claude, decision) }
        let chosen = Self.chosenEngine(choices[RouterTask.classify(prompt)] ?? .auto) == engine
        return (CLIEngineProvider(engine: engine, path: path, chosen: chosen), decision)
    }

    /// Every brain that can answer typed chat when no command line engine was picked, best first:
    /// keys and command line tools, the app's own provider, the Any LLM endpoint, then the local model
    /// server. A private task, or a choice of Ollama, keeps only Ollama on this Mac.
    func chatCandidates(task: RouterTask, claude: BrainProvider?) -> [(engine: String, provider: BrainProvider)] {
        let choseLocal = choices[task] == .engine(.ollama)
        let localOnly = task == .privateLocal || choseLocal
        var result = brainEngineCandidates(task: task, hasAnthropicKey: hasAnthropicKey(), claude: claude, preferAppClaude: true)
            .filter { $0.engine != .ollamaHTTP && (!localOnly || Self.isLocalEngine($0.engine)) }
            .map { (engine: $0.id, provider: $0.provider) }
        if !localOnly, let endpoint = anyLLM(), let provider = OpenAICompatProvider.anyLLM(endpoint.config, key: endpoint.key) {
            result.append((engine: "any-llm", provider: provider))
        }
        if let local = localServer() {
            result.insert((engine: RouterEngine.ollama.rawValue, provider: local), at: choseLocal ? 0 : result.count)
        }
        return result
    }

    /// Whether the person has connected anything at all. The local server and the app's own provider
    /// are always offered, so neither counts.
    var hasConnectedAI: Bool {
        !installed.isEmpty || hasAnthropicKey() || openAIKey()?.isEmpty == false || anyLLM()?.config.isComplete == true
    }

    /// Engines that run on this Mac; nothing leaves it.
    nonisolated static func isLocalEngine(_ id: BrainEngineID) -> Bool { id == .ollamaHTTP || id == .ollama }

    /// The healthy engines a task may use, after its privacy rule and the person's explicit
    /// choice. Private tasks keep only local engines. A chosen engine that isn't available
    /// falls back to the rest (still privacy-filtered), as `ModelRouter.route` does.
    nonisolated static func allowedEngines(_ ids: [BrainEngineID], task: RouterTask, choice: RouterChoice) -> [BrainEngineID] {
        if task == .privateLocal { return ids.filter(isLocalEngine) }
        guard case .engine(let chosen) = choice else { return ids }
        let wanted: Set<BrainEngineID> = chosen == .ollama
            ? [.ollamaHTTP, .ollama]
            : Set(BrainEngineID(rawValue: chosen.rawValue).map { [$0] } ?? [])
        let picked = ids.filter { wanted.contains($0) }
        return picked.isEmpty ? ids : picked
    }

    /// Fastest healthy brains for one voice turn, restricted by the task's privacy and provider
    /// choice before any provider (and so any request) exists. The first two are raced.
    /// `claude` is the app's own Claude provider, offered when the `claude` CLI isn't otherwise listed.
    func brainCandidates(task: RouterTask, hasAnthropicKey: Bool, claude: BrainProvider? = nil,
                         preferAppClaude: Bool = false) -> [(id: String, provider: BrainProvider)] {
        brainEngineCandidates(task: task, hasAnthropicKey: hasAnthropicKey, claude: claude,
                              preferAppClaude: preferAppClaude).map { ($0.id, $0.provider) }
    }

    /// Same list with each entry's engine, so a spoken turn can pick its fast tier by engine and not by display id
    /// (`"ollama"` names both the local HTTP server and the CLI).
    /// `preferAppClaude` hands the `claude` entry to the app's own provider even when the CLI is installed:
    /// the app provider sends screenshots, the plain CLI engine feeds text on stdin only.
    func brainEngineCandidates(task: RouterTask, hasAnthropicKey: Bool, claude: BrainProvider? = nil,
                               preferAppClaude: Bool = false)
        -> [(engine: BrainEngineID, id: String, provider: BrainProvider)] {
        let openAI = openAIKey().map { !$0.isEmpty } ?? false
        let choice = choices[task] ?? .auto
        let chosen = Self.chosenEngine(choice)
        var ordered = BrainRoute.order(hasAnthropicKey: hasAnthropicKey, hasOpenAIKey: openAI,
                                       installed: CLILaunchPolicy.automatic(Set(installed.keys), chosen: chosen),
                                       exhausted: Set(exhaustedEngines()))
        if claude != nil, !exhaustedEngines().contains(.claude), !ordered.contains(.claude) { ordered.append(.claude) }
        let ids = Self.allowedEngines(ordered, task: task, choice: choice)
        return ids.compactMap { id -> (engine: BrainEngineID, id: String, provider: BrainProvider)? in
            if id == .claude, Self.appClaudeServes(cliInstalled: installed[.claude] != nil, preferAppClaude: preferAppClaude),
               let claude { return (id, "claude", claude) }
            return candidate(for: id, chosen: chosen).map { (id, $0.id, $0.provider) }
        }
    }

    nonisolated static func appClaudeServes(cliInstalled: Bool, preferAppClaude: Bool) -> Bool {
        !cliInstalled || preferAppClaude
    }

    /// Auto routing for callers with no prompt yet (nothing is sent). Prefer the task-aware form.
    func brainCandidates(hasAnthropicKey: Bool) -> [(id: String, provider: BrainProvider)] {
        brainCandidates(task: .quickAnswer, hasAnthropicKey: hasAnthropicKey)
    }

    private func candidate(for id: BrainEngineID, chosen: RouterEngine?) -> (id: String, provider: BrainProvider)? {
        switch id {
        case .ollamaHTTP:
            guard ollamaHTTPReachable else { return nil }
            return ("ollama", OpenAICompatProvider.ollama())
        case .anthropicAPI:
            return ("anthropic-api", AnthropicAPIProvider())
        case .openAIAPI:
            guard let key = openAIKey(), !key.isEmpty,
                  let model = ModelCap.httpModel(.openAI, tier: .fast) else { return nil }
            return ("openai", OpenAICompatProvider.openAI(model: model, key: key))
        case .codex, .gemini, .claude, .ollama, .grok, .cursorAgent:
            guard let engine = RouterEngine(rawValue: id.rawValue), let path = installed[engine] else { return nil }
            return (engine.rawValue, CLIEngineProvider(engine: engine, path: path, chosen: engine == chosen))
        }
    }
}

/// The engine's name under a reply; the tooltip says why the router chose it.
struct RouterEngineBadge: View {
    let engine: RouterEngine
    let reason: String?

    var body: some View {
        Text(engine.title)
            .font(TopBarStyle.label(9.5, .semibold))
            .foregroundStyle(engine.isLocal ? Theme.leaf : Theme.cloudSecondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Theme.storm, in: Capsule())
            .overlay(Capsule().strokeBorder(TopBarStyle.tileStroke))
            .help(reason ?? engine.title)
            .accessibilityLabel("Answered by \(engine.title)")
            .accessibilityHint(reason ?? "")
    }
}

/// Shared flags between a CLI's output handler, its silence timer and its exit handler.
final class CLIRunState: @unchecked Sendable {
    private let lock = NSLock()
    private var output = false, timeout = false
    private var last = Date()
    var hadOutput: Bool { lock.withLock { output } }
    var timedOut: Bool { lock.withLock { timeout } }
    /// Seconds since the run started or since it last produced output.
    var quietFor: TimeInterval { lock.withLock { Date().timeIntervalSince(last) } }
    func mark(output value: Bool) { lock.withLock { output = value; last = Date() } }
    func mark(timedOut value: Bool) { lock.withLock { timeout = value } }
}

/// The last few KB of a CLI's stderr, kept while it runs so the pipe never fills.
final class BoundedTail: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()
    private let limit = 16_384
    func append(_ more: Data) {
        guard !more.isEmpty else { return }
        lock.withLock {
            data.append(more)
            if data.count > limit { data = Data(data.suffix(limit)) }
        }
    }
    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}
