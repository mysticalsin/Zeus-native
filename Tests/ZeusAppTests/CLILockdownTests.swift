import Foundation
import Testing
@testable import Zeus
import ZeusCore

/// Fake executables stand in for each CLI: they print a help text, record their argv and environment, and answer.
@Suite struct CLILockdownTests {
    private struct Fake {
        let folder: URL
        var path: String { folder.appendingPathComponent("cli").path }

        init(body: String = "echo answer", help: String = "", text: String = CLIHelpFixtures.codex) throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-cli-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let script = """
            #!/bin/sh
            case "$*" in *--help*) echo x >> '\(folder.path)/probes'
            \(help.replacingOccurrences(of: "$DIR", with: folder.path))
            cat <<'HELP'
            \(text)
            HELP
            exit 0;; esac
            printf '%s\\n' "$@" > '\(folder.path)/argv'
            /usr/bin/env > '\(folder.path)/env'
            \(body.replacingOccurrences(of: "$DIR", with: folder.path))
            """
            try script.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }

        func read(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
        var probes: Int { read("probes")?.split(separator: "\n").count ?? 0 }
        func remove() { try? FileManager.default.removeItem(at: folder) }
    }

    private func answer(_ provider: BrainProvider, _ request: BrainRequest) async -> (text: String, error: String?) {
        var text = ""
        do {
            for try await event in provider.send(request) {
                if case .textDelta(let delta) = event { text += delta }
            }
        } catch {
            return (text, (error as? LocalizedError)?.errorDescription ?? "\(error)")
        }
        return (text, nil)
    }

    private func gone(_ pid: pid_t) async -> Bool {
        for _ in 0..<80 {
            if kill(pid, 0) != 0 { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        kill(pid, SIGKILL)
        return false
    }

    private func grandchild(_ fake: Fake) async -> pid_t? {
        for _ in 0..<200 {
            if let text = fake.read("pid"), let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) { return pid }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return nil
    }

    @Test func codexLaunchesAnswerOnlyWithAFilteredEnvironment() async throws {
        let fake = try Fake()
        defer { fake.remove() }
        let name = "ZEUS_TEST_SECRET_\(UInt32.random(in: 0...UInt32.max))"
        setenv(name, UUID().uuidString, 1)
        defer { unsetenv(name) }
        let result = await answer(CLIEngineProvider(engine: .codex, path: fake.path),
                                  BrainRequest(transcript: "hi", systemPrompt: "s"))
        #expect(result.error == nil && result.text.contains("answer"))
        let argv = (fake.read("argv") ?? "").components(separatedBy: "\n")
        for flag in ["--sandbox", "read-only", "--ignore-user-config", "--ignore-rules", "--ephemeral", "shell_tool", "-"] {
            #expect(argv.contains(flag), "\(flag)")
        }
        let environment = fake.read("env") ?? ""
        #expect(environment.contains("ZEUS_INTERNAL=1") && !environment.contains(name))
    }

    @Test func anEngineThatKeepsItsToolsNeverGetsScreenContent() async throws {
        for engine in [RouterEngine.gemini, .cursorAgent, .grok] {
            let fake = try Fake()
            defer { fake.remove() }
            let result = await answer(CLIEngineProvider(engine: engine, path: fake.path),
                                      BrainRequest(transcript: "hi", systemPrompt: "s", carriesScreenContent: true))
            #expect(result.error != nil, "\(engine)")
            #expect(fake.read("argv") == nil, "\(engine) was launched")
        }
    }

    @Test func cancelStopsEverythingTheCLIStarted() async throws {
        let fake = try Fake(body: "sleep 60 &\necho $! > $DIR/pid\nwait")
        defer { fake.remove() }
        let provider = CLIEngineProvider(engine: .codex, path: fake.path)
        let request = BrainRequest(transcript: "hi", systemPrompt: "s")
        let turn = Task { await answer(provider, request) }
        let pid = try #require(await grandchild(fake))
        await provider.cancel(turn: request.turn)
        #expect(await gone(pid))
        turn.cancel()
    }

    @Test func aFloodOfOutputIsStoppedAtFourMegabytes() async throws {
        let fake = try Fake(body: "head -c 6000000 /dev/zero | tr '\\0' 'a'")
        defer { fake.remove() }
        let result = await answer(CLIEngineProvider(engine: .codex, path: fake.path),
                                  BrainRequest(transcript: "hi", systemPrompt: "s"))
        #expect(result.text.utf8.count <= 4 * 1024 * 1024)
        #expect(result.error != nil)
    }

    @Test func theCLIsOwnErrorTextIsNeverRepeated() async throws {
        let private_ = "private-\(UUID().uuidString)"
        let fake = try Fake(body: "echo 'error: not logged in \(private_)' >&2\nexit 1")
        defer { fake.remove() }
        let result = await answer(CLIEngineProvider(engine: .codex, path: fake.path),
                                  BrainRequest(transcript: "hi", systemPrompt: "s"))
        #expect(result.error?.contains("not signed in") == true)
        #expect(result.error?.contains(private_) == false)
    }

    @Test func aBrowserAgentStepKillsItsTreeAndFiltersItsEnvironment() async throws {
        let fake = try Fake(body: "sleep 60 &\necho $! > $DIR/pid\nwait")
        defer { fake.remove() }
        let name = "ZEUS_TEST_SECRET_\(UInt32.random(in: 0...UInt32.max))"
        setenv(name, UUID().uuidString, 1)
        defer { unsetenv(name) }
        let run = Task { try await BrowserAgentRunner.oneShot(path: fake.path, arguments: ["x"], engine: .codex, timeout: 30) }
        let pid = try #require(await grandchild(fake))
        run.cancel()
        #expect(await gone(pid))
        _ = try? await run.value
        #expect(fake.read("env")?.contains(name) == false)
    }

    private let screen = BrainRequest(transcript: "hi", systemPrompt: "s", carriesScreenContent: true)

    /// The help stays unprinted until a job on the main actor opens the gate, and that job is queued behind this
    /// test: it can only run if waiting for the probe suspends. A blocking wait ends in the probe's timeout instead.
    /// No clock decides the result, so other suites holding the main actor only delay it.
    @MainActor @Test func aSlowHelpProbeLeavesTheMainActorFreeAndRunsOnce() async throws {
        let fake = try Fake(help: "while [ ! -f $DIR/go ]; do sleep 0.05; done")
        defer { fake.remove() }
        let provider = CLIEngineProvider(engine: .codex, path: fake.path), path = fake.path, request = screen
        // The warmer starts the probe; the turn below joins it. The long timeout only ends a broken run.
        let warmer = Task.detached { _ = await CLIHelpProbe.advertised(.codex, path: path, timeout: 120) }
        for _ in 0..<6000 where fake.probes == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(fake.probes == 1)
        let gate = fake.folder.appendingPathComponent("go").path
        let release = Task { @MainActor in _ = FileManager.default.createFile(atPath: gate, contents: nil) }
        let accepted = await provider.accepts(request)
        await release.value
        await warmer.value
        #expect(accepted)
        #expect(fake.probes == 1)
    }

    @Test func noHelpProbeRunsWhereTheAnswerCannotChange() async throws {
        let fake = try Fake()
        defer { fake.remove() }
        for engine in [RouterEngine.gemini, .cursorAgent, .grok] {
            let accepted = await CLIEngineProvider(engine: engine, path: fake.path).accepts(screen)
            #expect(!accepted)
        }
        let local = await CLIEngineProvider(engine: .ollama, path: fake.path).accepts(screen)
        #expect(local)
        #expect(fake.probes == 0)
    }

    /// A help that hangs until the test creates `ready`. A loaded Mac may kill it before its first line runs, so
    /// nothing here depends on how far it got: only on the gate.
    private static let gatedHelp = "[ -f $DIR/ready ] || exec sleep 60"

    private func open(_ fake: Fake) {
        _ = FileManager.default.createFile(atPath: fake.folder.appendingPathComponent("ready").path, contents: nil)
    }

    @Test func aProbeThatTimedOutIsAskedAgainOnTheNextTurn() async throws {
        let fake = try Fake(help: Self.gatedHelp)
        defer { fake.remove() }
        let first = await CLIHelpProbe.advertised(.codex, path: fake.path, timeout: 0.5)
        open(fake)
        let second = await CLIHelpProbe.advertised(.codex, path: fake.path, timeout: 60)
        #expect(first == nil)
        #expect(second?.contains("--sandbox") == true)
    }

    @Test func aCheckThatFailedSaysSoRatherThanBlamingTheCLI() async throws {
        let fake = try Fake(help: "exit 1")
        defer { fake.remove() }
        let result = await answer(CLIEngineProvider(engine: .codex, path: fake.path), screen)
        #expect(result.error?.contains("couldn't check") == true)
        #expect(fake.read("argv") == nil)
    }

    private let plain = BrainRequest(transcript: "hi", systemPrompt: "s")
    private static let claudeAnswer = #"printf '%s\n' '{"type":"result","is_error":false}'"#

    private func fakeClaude(help: String = CLIHelpFixtures.claude) throws -> Fake {
        try Fake(body: "cat > '$DIR/stdin'\n" + Self.claudeAnswer, text: help)
    }

    @Test func everyClaudeLaunchIsWithoutToolsOrUserSettings() async throws {
        let fake = try fakeClaude()
        defer { fake.remove() }
        let result = await answer(ClaudeCLIProvider(executable: fake.path), plain)
        #expect(result.error == nil)
        let argv = (fake.read("argv") ?? "").components(separatedBy: "\n")
        for flag in ["--safe-mode", "--strict-mcp-config", "--tools", "--no-session-persistence", "--setting-sources"] {
            #expect(argv.contains(flag), "\(flag)")
        }
    }

    @Test func anOutOfDateClaudeOrCodexIsNotStartedEvenForAPlainQuestion() async throws {
        let old = try fakeClaude(help: "      --strict-mcp-config    Only")
        defer { old.remove() }
        let claude = await answer(ClaudeCLIProvider(executable: old.path), plain)
        let codex = await answer(CLIEngineProvider(engine: .codex, path: old.path), plain)
        for result in [claude, codex] { #expect(result.error?.contains("Update this tool") == true) }
        #expect(old.read("argv") == nil)
    }

    @Test func geminiAndGrokAreNotStartedUnlessChosenForAPlainQuestion() async throws {
        let fake = try Fake(text: CLIHelpFixtures.gemini)
        defer { fake.remove() }
        for (engine, chosen) in [(RouterEngine.gemini, false), (.cursorAgent, false), (.grok, true)] {
            let result = await answer(CLIEngineProvider(engine: engine, path: fake.path, chosen: chosen), plain)
            #expect(result.error != nil, "\(engine)")
        }
        #expect(fake.read("argv") == nil)
        let chosen = await answer(CLIEngineProvider(engine: .gemini, path: fake.path, chosen: true), plain)
        #expect(chosen.error == nil && fake.read("argv") != nil)
    }

    @Test func voiceRoutingLeavesOutAnEngineThatMayNotAnswer() async throws {
        let fake = try Fake()
        defer { fake.remove() }
        let gemini = CLIEngineProvider(engine: .gemini, path: fake.path, chosen: true)
        let codex = CLIEngineProvider(engine: .codex, path: fake.path)
        let candidates: [(engine: BrainEngineID, id: String, provider: BrainProvider)] = [
            (.gemini, "gemini", gemini), (.codex, "codex", codex)]
        let routed = await CLIEngineProvider.allowed(candidates, for: screen)
        #expect(routed.kept.map(\.id) == ["codex"])
        #expect(routed.refused?.errorDescription?.contains("with its tools off") == true)
    }

    @Test func theRewriterStartsNoClaudeThatKeepsItsTools() async throws {
        let old = try fakeClaude(help: "      --strict-mcp-config    Only")
        defer { old.remove() }
        await #expect(throws: (any Error).self) {
            try await ClaudeRewriter.rewriteWithCLI("words", timeout: 5, path: old.path)
        }
        #expect(old.read("argv") == nil)
    }

    @Test func theBrowserAgentSkipsACLIThatKeepsItsTools() async throws {
        let old = try fakeClaude(help: "      --strict-mcp-config    Only")
        let good = try fakeClaude()
        defer { old.remove(); good.remove() }
        #expect(await BrowserAgentRunner.stepFlags(.claude, path: old.path) == nil)
        #expect(await BrowserAgentRunner.stepFlags(.gemini, path: good.path) == nil)
        #expect(await BrowserAgentRunner.stepFlags(.claude, path: good.path)?.contains("--tools") == true)
    }

    @Test func researchStartsNothingItCannotHoldToWebToolsAndKeepsTheQuestionOutOfArgv() async throws {
        let old = try fakeClaude(help: "      --strict-mcp-config    Only")
        let good = try fakeClaude()
        defer { old.remove(); good.remove() }
        let refused = await ResearchRunner.webArguments(engine: .claude, path: old.path, depth: .quick)
        #expect(refused.arguments == nil && refused.problem != nil)
        let allowed = await ResearchRunner.webArguments(engine: .claude, path: good.path, depth: .quick)
        #expect(allowed.arguments?.contains("WebSearch,WebFetch") == true)
    }

    @Test func aBrowserAgentStepReadsItsPromptFromStdin() async throws {
        let fake = try Fake(body: "cat > '$DIR/stdin'\necho ok")
        defer { fake.remove() }
        _ = try await BrowserAgentRunner.oneShot(path: fake.path, arguments: ["-"], engine: .codex, timeout: 30,
                                                 input: "page text")
        #expect(fake.read("stdin") == "page text")
    }

    @Test func aSymlinkedCLIIsProbedAgainWhenItsTargetChanges() async throws {
        let fake = try Fake()
        defer { fake.remove() }
        let link = fake.folder.appendingPathComponent("link").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: fake.path)
        _ = await CLIHelpProbe.advertised(.codex, path: link)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: fake.path)
        _ = await CLIHelpProbe.advertised(.codex, path: link)
        #expect(fake.probes == 2)
    }

    @Test func theTalkKeyDoesNotRetryAProbeThatTimedOut() async throws {
        let fake = try Fake(help: Self.gatedHelp)
        defer { fake.remove() }
        let first = await CLIHelpProbe.advertised(.codex, path: fake.path, timeout: 0.5, warming: true)
        open(fake)
        // The help would answer now, so nil means the key press did not ask.
        let second = await CLIHelpProbe.advertised(.codex, path: fake.path, timeout: 60, warming: true)
        #expect(first == nil && second == nil)
        #expect(await CLIHelpProbe.advertised(.codex, path: fake.path, timeout: 60) != nil) // a turn still asks
    }

    @Test func anApiKeyHelperReachesClaudeThroughASettingsFileAndNeverArgv() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-signin-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let secret = "helper-\(UUID().uuidString)"
        try Data(#"{"apiKeyHelper":"\#(secret)","hooks":{"x":[]}}"#.utf8)
            .write(to: folder.appendingPathComponent("settings.json"))
        let arguments = ClaudeSettingsSignIn.arguments(base: ["CLAUDE_CONFIG_DIR": folder.path], directory: folder)
        #expect(arguments.first == "--settings" && !arguments.joined().contains(secret))
        let file = try #require(arguments.last)
        let written = try String(contentsOfFile: file, encoding: .utf8)
        #expect(written.contains(secret) && !written.contains("hooks"))
        let mode = try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
}

private enum CLIHelpFixtures {
    static let claude = """
      --safe-mode
      --strict-mcp-config
      --tools <tools...>
      --no-session-persistence
      --setting-sources <sources>
      --disable-slash-commands
      --allowedTools <tools...>
    """
    static let gemini = """
      -e, --extensions
          --approval-mode
          --allowed-mcp-server-names
    """
    static let codex = """
      -c, --config <key=value>
          --disable <FEATURE>
      -s, --sandbox <SANDBOX_MODE>
          --ephemeral
          --ignore-user-config
          --ignore-rules
    """
}
