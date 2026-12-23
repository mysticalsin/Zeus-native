import Foundation
import ZeusCore

/// Runs an AI dictation mode via the fastest configured local/direct HTTP provider
/// (Ollama, Anthropic Haiku API, OpenAI mini API), falling back to the person's lean
/// safe-mode `claude` CLI login. Plain Voice mode never leaves the Mac.
enum ClaudeRewriter {
    enum Failure: Error { case notInstalled, failed(String), timedOut }

    private static let systemInstruction =
        "You are an ultra-fast dictation text formatter. Follow the user's # Instructions exactly. Output only the final text with no preamble, explanation, or markdown fences unless requested."

    /// Opens TLS/HTTP2 or warms the local Ollama model on key-down when an AI mode is active.
    @MainActor
    static func prewarmIfNeeded() {
        if RouterSettings.shared.ollamaHTTPReachable {
            Task.detached(priority: .utility) { await OpenAICompatProvider.ollama().prewarm() }
            return
        }
        if AnthropicAPIProvider.hasKey {
            AnthropicAPIProvider.prewarmIfNeeded()
            return
        }
        if let key = openAIAPIKey(), let model = ModelCap.httpModel(.openAI, tier: .fast) {
            let provider = OpenAICompatProvider.openAI(model: model, key: key)
            Task.detached(priority: .utility) { await provider.warmConnection() }
        }
    }

    /// True when the prompt holds a secret. The rewrite is then skipped and the words go in as they were heard, so a
    /// `[hidden secret]` marker is never pasted into the user's document. Only a count is recorded, never a value.
    /// (A visible badge for the ledger is not built yet.)
    static func withholds(_ prompt: String) -> Bool {
        let hidden = EgressScrubber.scrub(prompt).hiddenCount
        if hidden > 0 { EgressLedger.shared.record(hidden: hidden) }
        return hidden > 0
    }

    static func rewrite(_ prompt: String, timeout: TimeInterval = RewriterStream.timeout) async throws -> String {
        guard !withholds(prompt) else { throw Failure.failed("The text holds a secret, so it was not sent to a model.") }
        if let provider = await selectFastHTTPProvider() {
            do {
                let text = try await rewriteWithHTTP(provider: provider, prompt: prompt, timeout: min(timeout, 15))
                if !text.isEmpty { return text }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Fall through to the local safe-mode Claude CLI when direct HTTP fails.
            }
        }
        return try await rewriteWithCLI(prompt, timeout: timeout)
    }

    /// Lean CLI flags: avoids hooks, plugins, MCP connectors, and session writes that stall `claude -p` for 15-45 s.
    static func cliArguments(advertised: Set<String>?) -> [String] {
        CLILaunchPolicy.restricted(
            ModelCap.arguments(for: .claude, tier: .fast)
                + ["-p", "--output-format", "text", "--disallowedTools", "Bash,Edit,Write,WebFetch,WebSearch"],
            engine: .claude, advertised: advertised)
    }

    @MainActor
    private static func selectFastHTTPProvider() -> (any BrainProvider)? {
        if RouterSettings.shared.ollamaHTTPReachable {
            return OpenAICompatProvider.ollama()
        }
        if AnthropicAPIProvider.hasKey {
            return AnthropicAPIProvider()
        }
        if let key = openAIAPIKey(), let model = ModelCap.httpModel(.openAI, tier: .fast) {
            return OpenAICompatProvider.openAI(model: model, key: key)
        }
        return nil
    }

    nonisolated private static func openAIAPIKey() -> String? {
        if let primary = Keychain.get(AssistantAccount.Provider.openAI.account), !primary.isEmpty {
            return primary
        }
        if let legacy = Keychain.get("cloud.key.openai"), !legacy.isEmpty {
            return legacy
        }
        return nil
    }

    private static func rewriteWithHTTP(provider: any BrainProvider, prompt: String, timeout: TimeInterval) async throws -> String {
        let turn = UUID()
        let request = BrainRequest(
            turn: turn,
            transcript: prompt,
            systemPrompt: systemInstruction,
            deep: false,
            firstTextBudget: timeout
        )
        return try await withTaskCancellationHandler {
            var collected = ""
            let stream = provider.send(request)
            let deadline = Date().addingTimeInterval(timeout)
            for try await event in stream {
                try Task.checkCancellation()
                if Date() >= deadline {
                    await provider.cancel(turn: turn)
                    throw Failure.timedOut
                }
                if case .textDelta(let delta) = event {
                    collected += delta
                }
            }
            return collected.trimmingCharacters(in: .whitespacesAndNewlines)
        } onCancel: {
            Task { await provider.cancel(turn: turn) }
        }
    }

    static func rewriteWithCLI(_ prompt: String, timeout: TimeInterval, path standIn: String? = nil) async throws -> String {
        guard let path = standIn ?? CLILocator.tools.first(where: { $0.name == "claude" }).flatMap(CLILocator.locate)
        else { throw Failure.notInstalled }
        // The words may be a selection from the screen, so only a claude without tools gets them.
        let advertised = await CLIHelpProbe.advertised(.claude, path: path)
        if let refusal = CLILaunchPolicy.refusal(.claude, advertised: advertised, screen: true, chosen: false) {
            throw Failure.failed(refusal.message("Claude"))
        }
        let args = cliArguments(advertised: advertised) + ClaudeSettingsSignIn.arguments()
        let running = RunningProcessBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: path)
                    process.arguments = args
                    var environment = ProcessInfo.processInfo.environment
                    environment["PATH"] = (CLILocator.searchDirectories + ["/usr/bin", "/bin"]).joined(separator: ":")
                    environment["ZEUS_INTERNAL"] = "1"
                    process.environment = CLILaunchPolicy.environment(
                        ClaudeSettingsSignIn.environment(environment, engine: .claude), engine: .claude)
                    process.currentDirectoryURL = FileManager.default.temporaryDirectory
                    let input = Pipe(), output = Pipe(), errors = Pipe()
                    process.standardInput = input
                    process.standardOutput = output
                    process.standardError = errors
                    let once = OnceFlag()
                    if !running.store(process) {
                        if once.claim() { continuation.resume(throwing: CancellationError()) }
                        return
                    }
                    defer { running.clear() }
                    do {
                        let collected = try RewriterStream.collect(stdout: output, stderr: errors, timeout: timeout) {
                            try process.run()
                            if running.isCancelled {
                                if process.isRunning { CLIProcessTree.stop(process) }
                                throw CancellationError()
                            }
                            input.fileHandleForWriting.write(Data(EgressGuard.cleanText(prompt, engine: "claude-rewrite").utf8))
                            try? input.fileHandleForWriting.close()
                            do {
                                try RewriterStream.waitUntilStopped(isRunning: { process.isRunning }, timeout: timeout) {
                                    CLIProcessTree.stop(process)
                                }
                            } catch {
                                throw Failure.timedOut
                            }
                        }
                        guard once.claim() else { return }
                        if running.isCancelled {
                            continuation.resume(throwing: CancellationError())
                        } else if process.terminationStatus == 0 {
                            let text = String(decoding: collected.stdout, as: UTF8.self)
                            continuation.resume(returning: text.trimmingCharacters(in: .whitespacesAndNewlines))
                        } else {
                            let failure = CLIFailure.classify(stderr: String(decoding: collected.stderr, as: UTF8.self))
                            continuation.resume(throwing: Failure.failed(failure.message("Claude")))
                        }
                    } catch {
                        guard once.claim() else { return }
                        continuation.resume(throwing: running.isCancelled ? CancellationError() : error)
                    }
                }
            }
        } onCancel: {
            running.cancel()
        }
    }
}

private final class RunningProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }

    func store(_ proc: Process) -> Bool {
        lock.withLock {
            if cancelled { return false }
            process = proc
            return true
        }
    }

    func clear() { lock.withLock { process = nil } }

    func cancel() {
        let proc = lock.withLock { () -> Process? in
            cancelled = true
            let current = process
            process = nil
            return current
        }
        if let proc, proc.isRunning { CLIProcessTree.stop(proc) }
    }
}

private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
}
