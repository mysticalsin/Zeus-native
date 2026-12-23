import Foundation
import Testing
@testable import Zeus
import ZeusCore

/// Fake executables stand in for each CLI: they print a help text, record their argv and environment, and answer.
@Suite struct CLILockdownTests {
    private struct Fake {
        let folder: URL
        var path: String { folder.appendingPathComponent("cli").path }

        init(body: String = "echo answer") throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-cli-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let script = """
            #!/bin/sh
            case "$*" in *--help*) cat <<'HELP'
            \(CLIHelpFixtures.codex)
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

    @Test func everyClaudeLaunchIsWithoutToolsOrUserSettings() {
        for voice in [true, false] {
            let arguments = ClaudeCLIProvider.launchArguments(base: "s", deep: false, voice: voice)
            guard ClaudeFlags.advertised?.contains("--tools") ?? true else { return }
            #expect(arguments.contains("--tools") && arguments.contains("--strict-mcp-config"))
            #expect(arguments.contains("--no-session-persistence"))
        }
        #expect(ClaudeRewriter.cliArguments(advertised: nil).contains("--tools"))
    }
}

private enum CLIHelpFixtures {
    static let codex = """
      -c, --config <key=value>
          --disable <FEATURE>
      -s, --sandbox <SANDBOX_MODE>
          --ephemeral
          --ignore-user-config
          --ignore-rules
    """
}
