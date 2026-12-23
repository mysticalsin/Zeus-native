import Foundation
import Testing

/// A new `Process` that starts an AI CLI must go through `CLILaunchPolicy`. Every launch site in the app is either
/// listed here as not an AI prompt, or sits within reach of the policy. A new file fails until someone decides.
@Suite struct CLILaunchLintTests {
    /// Files that launch something else (system tools, terminals, helpers, `--version` checks), with their launch count.
    static let notAIPrompts: [String: Int] = [
        "Zeus/App/PermissionSweepRunner.swift": 1, "Zeus/Brain/SpotlightClient.swift": 1,
        "Zeus/BrowserAgent/BrowserUseSetup.swift": 1, "Zeus/BrowserAgent/MCPStdioClient.swift": 1,
        "Zeus/DesktopCopilot/DesktopCopilotExecutor+Input.swift": 1,
        // `open`, and `ollama serve` (a local server, no prompt).
        "Zeus/Integrations/AIConnectActions.swift": 2,
        "Zeus/Integrations/Beamer/BeamerService.swift": 2, "Zeus/Intelligence/KevSidecarController.swift": 2,
        "Zeus/Intent/SpotifyPlayer.swift": 1, "Zeus/Prompter/PresenterNotesController.swift": 2,
        "Zeus/Terminal/TerminalLauncher.swift": 1, "Zeus/TopBar/CommandBarController.swift": 1,
        "Zeus/TopBar/FanControlController.swift": 2, "Zeus/TopBar/KeyboardUtilityController.swift": 3,
        "Zeus/TopBar/SystemTelemetrySampler.swift": 1, "Zeus/TopBar/TopBarProcessRunner.swift": 1,
        "Zeus/TopBar/WindowUtilitiesController.swift": 1, "Zeus/Voice/KokoroWorkerSession.swift": 1,
        "Zeus/Watch/ZeusWatchRunner.swift": 1, "ZeusCore/BoundedSubprocess.swift": 1,
        "ZeusCore/Diagnostics/FlightRecorder.swift": 1, "ZeusCore/Insomnia/InsomniaCommands.swift": 1,
    ]

    /// Every launch of an AI CLI with a prompt.
    static let aiLaunches: [String: Int] = [
        "Zeus/Brain/Providers/ClaudeCLIProvider.swift": 1, "Zeus/Brain/Providers/PersistentClaudeSession.swift": 1,
        "Zeus/Brain/Router.swift": 1, "Zeus/BrowserAgent/BrowserAgentRunner.swift": 1, "Zeus/Dictation/ClaudeRewriter.swift": 1,
    ]

    /// `--version` and status checks: no prompt, but still an AI CLI, so they get the filtered environment.
    static let checks = ["Zeus/Brain/CLILocator.swift"]

    /// What proves each prompt launch takes the policy's arguments, not only its environment.
    static let restrictedBy: [String: String] = [
        "Zeus/Brain/Providers/ClaudeCLIProvider.swift": "CLILaunchPolicy.restriction(.claude",
        "Zeus/Brain/Providers/PersistentClaudeSession.swift": "ClaudeCLIProvider.launchArguments(",
        "Zeus/Brain/Router.swift": "CLILaunchPolicy.restricted(",
        "Zeus/BrowserAgent/BrowserAgentRunner.swift": "CLILaunchPolicy.restricted(",
        "Zeus/Dictation/ClaudeRewriter.swift": "CLILaunchPolicy.restricted(",
        // Starts its CLI through `BrowserAgentRunner.oneShot`.
        "Zeus/Research/ResearchRunner.swift": "CLILaunchPolicy.restricted(",
    ]

    /// `BoundedSubprocess.run` callers, and whether what they run is an AI CLI.
    static let boundedLaunches: [String: Bool] = [
        "Zeus/Brain/CLIHelpProbe.swift": true, "Zeus/Integrations/AIConnectActions.swift": true,
        "Zeus/Affordance/ScriptRunner.swift": false, "Zeus/Affordance/ShortcutsBridge.swift": false,
        "Zeus/Voice/LocalPython.swift": false,
    ]

    static func boundedProblems(in source: String, path: String) -> [String] {
        var found: [String] = []
        if let token = restrictedBy[path], !source.contains(token) { found.append("\(path): no \(token)") }
        if checks.contains(path), !source.contains("CLILaunchPolicy.environment(") {
            found.append("\(path): a CLI check without the policy environment")
        }
        guard source.contains("BoundedSubprocess.run(") else { return found }
        guard let isCLI = boundedLaunches[path] else { return found + ["\(path): unlisted BoundedSubprocess launch"] }
        if isCLI, !source.contains("CLILaunchPolicy.environment(") {
            found.append("\(path): a BoundedSubprocess launch without the policy environment")
        }
        return found
    }

    static func problems(in source: String, path: String) -> [String] {
        let lines = source.components(separatedBy: "\n")
        let launches = lines.indices.filter { index in
            // The cheap substring test first: the regular expression over every line took half a minute.
            guard ["Process()", "NSTask()", "posix_spawn"].contains(where: lines[index].contains) else { return false }
            let code = lines[index].components(separatedBy: "//")[0]
            return code.range(of: #"(?<![\w.])(Foundation\.)?(Process|NSTask)\(\)|posix_spawnp?\("#, options: .regularExpression) != nil
        }
        // `ClaudeFlags.probe` used to be a second launch in the provider; help probes run through BoundedSubprocess.
        if let expected = aiLaunches[path] {
            var found: [String] = []
            if launches.count != expected { found.append("\(path): \(launches.count) launches, expected \(expected)") }
            for start in launches {
                // From the launch to the first `run()` after it: a stored process is configured further down.
                let run = lines[start...].firstIndex { $0.contains(".run()") } ?? (start + 16)
                let block = lines[start...min(run, start + 80, lines.count - 1)].joined(separator: "\n")
                if !block.contains("CLILaunchPolicy.environment(") { found.append("\(path):\(start + 1) has no policy environment") }
            }
            if !source.contains("CLIProcessTree") { found.append("\(path): does not stop its process tree") }
            return found
        }
        let expected = checks.contains(path) ? 1 : notAIPrompts[path] ?? 0
        return launches.count == expected ? [] : ["\(path): \(launches.count) launches, expected \(expected)"]
    }

    @Test func everyProcessLaunchIsAccountedFor() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let names = try #require(FileManager.default.enumerator(atPath: sources.path))
        var problems: [String] = [], seen = 0
        for case let name as String in names where name.hasSuffix(".swift") {
            let source = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            problems += Self.problems(in: source, path: name) + Self.boundedProblems(in: source, path: name)
            seen += 1
        }
        #expect(seen > 100)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The one level with tools is for research on the owner's own question. No path that carries a `BrainRequest`
    /// (and so maybe screen content) may name it.
    @Test func onlyResearchAsksForWebTools() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/Zeus")
        let names = try #require(FileManager.default.enumerator(atPath: sources.path))
        var users: Set<String> = []
        for case let name as String in names where name.hasSuffix(".swift") {
            let source = try String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)
            if source.contains(".webResearch") { users.insert(name) }
        }
        #expect(users == ["Research/ResearchRunner.swift"])
    }

    @Test func theLintCatchesALaunchThatSkipsThePolicy() {
        let bad = "let p = Process()\np.executableURL = codex\ntry p.run()\n"
        #expect(!Self.problems(in: bad, path: "Zeus/New/NewRunner.swift").isEmpty)
        #expect(!Self.problems(in: bad, path: "Zeus/Brain/Router.swift").isEmpty)
        #expect(!Self.boundedProblems(in: "BoundedSubprocess.run(codex, [])", path: "Zeus/New/NewRunner.swift").isEmpty)
        #expect(!Self.boundedProblems(in: "BoundedSubprocess.run(codex, [])", path: "Zeus/Brain/CLIHelpProbe.swift").isEmpty)
        #expect(!Self.boundedProblems(in: "process.arguments = raw", path: "Zeus/Brain/Router.swift").isEmpty)
    }
}
