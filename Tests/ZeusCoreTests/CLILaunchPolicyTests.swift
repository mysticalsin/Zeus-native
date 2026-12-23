import Foundation
import Testing
@testable import ZeusCore

/// Screen text is untrusted: a page can carry instructions aimed at a CLI. These pin what each CLI is launched with.
@Suite struct CLILaunchPolicyTests {
    static let claudeHelp = """
    Options:
      --safe-mode                           Start with all customizations disabled
      --strict-mcp-config                   Only use MCP servers from --mcp-config
      --tools <tools...>                    Built-in tools to make available
      --no-session-persistence              Don't save sessions to disk
      --setting-sources <sources>           Comma-separated list of setting sources
      --disable-slash-commands              Disable all skills and commands
      --disallowedTools, --disallowed-tools <tools...>
    """
    static let codexHelp = """
      -c, --config <key=value>
          --enable <FEATURE>
          --disable <FEATURE>
      -s, --sandbox <SANDBOX_MODE>
          --ephemeral
          --ignore-user-config
          --ignore-rules
    """
    static let geminiHelp = """
      -e, --extensions                A list of extensions to use.
          --approval-mode             [choices: "default", "auto_edit", "yolo", "plan"]
          --allowed-mcp-server-names  Allowed MCP server names  [array]
    """
    static let cursorHelp = """
      --mode <mode>                Start in the given execution mode. (choices: "plan", "ask")
      --sandbox <mode>             Explicitly enable or disable sandbox mode
      --trust                      Trust the current workspace
    """

    private func flags(_ help: String) -> Set<String> { CLILaunchPolicy.flags(inHelp: help) }

    private func pairs(_ arguments: [String], _ flag: String) -> [String] {
        arguments.indices.filter { arguments[$0] == flag && $0 + 1 < arguments.count }.map { arguments[$0 + 1] }
    }

    @Test func screenContentIsAnswerOnlyWhateverTheCallerAsked() {
        #expect(CLILaunchPolicy.level(owner: .research, carriesScreenContent: true) == .answerOnly)
        #expect(CLILaunchPolicy.level(owner: nil, carriesScreenContent: false) == .answerOnly)
        #expect(CLILaunchPolicy.level(owner: .research, carriesScreenContent: false) == .ownerSetup)
    }

    @Test func helpFlagsComeFromOptionLinesOnly() {
        let help = "  --tools <t>   see --strict-mcp-config\n                                        --safe-mode to skip\n"
        #expect(CLILaunchPolicy.flags(inHelp: help) == ["--tools"])
    }

    @Test func claudeAnswerOnlyHasNoToolsSettingsOrSessions() {
        let claude = CLILaunchPolicy.restriction(.claude, advertised: flags(Self.claudeHelp))
        #expect(claude.toolFree)
        #expect(claude.arguments == ["--safe-mode", "--strict-mcp-config", "--tools", "", "--no-session-persistence",
                                     "--setting-sources", "", "--disable-slash-commands"])
    }

    @Test func aClaudeThatCannotDropItsToolsIsNotToolFree() {
        let old = CLILaunchPolicy.restriction(.claude, advertised: ["--strict-mcp-config", "--disallowedTools"])
        #expect(!old.toolFree)
        #expect(old.arguments.contains("--disallowedTools"))
        #expect(!old.arguments.contains("--tools"))
    }

    @Test func codexAnswerOnlyIsReadOnlyWithoutUserConfigOrTools() {
        let codex = CLILaunchPolicy.restriction(.codex, advertised: flags(Self.codexHelp))
        #expect(codex.toolFree)
        #expect(pairs(codex.arguments, "--sandbox") == ["read-only"])
        for flag in ["--ignore-user-config", "--ignore-rules", "--ephemeral"] { #expect(codex.arguments.contains(flag)) }
        #expect(pairs(codex.arguments, "-c").contains(#"web_search="disabled""#))
        #expect(pairs(codex.arguments, "-c").contains("features.view_image=false"))
        for feature in ["shell_tool", "unified_exec", "computer_use", "apps", "plugins", "multi_agent", "memories"] {
            #expect(pairs(codex.arguments, "--disable").contains(feature))
        }
    }

    @Test func geminiCursorAndGrokAreRestrictedButNeverToolFree() {
        let gemini = CLILaunchPolicy.restriction(.gemini, advertised: flags(Self.geminiHelp))
        #expect(!gemini.toolFree)
        #expect(gemini.arguments == ["--approval-mode", "plan", "--extensions", "none", "--allowed-mcp-server-names", "zeus-none"])
        let cursor = CLILaunchPolicy.restriction(.cursorAgent, advertised: flags(Self.cursorHelp))
        #expect(!cursor.toolFree)
        #expect(cursor.arguments == ["--mode", "ask", "--sandbox", "enabled"])
        #expect(!CLILaunchPolicy.restriction(.grok, advertised: ["--anything"]).toolFree)
        #expect(CLILaunchPolicy.restriction(.ollama, advertised: nil).toolFree)
    }

    @Test func anUnreadableHelpKeepsEveryFlagAndTrustsNothing() {
        let codex = CLILaunchPolicy.restriction(.codex, advertised: nil)
        #expect(!codex.toolFree)
        #expect(codex.arguments.contains("--ignore-user-config"))
        #expect(CLILaunchPolicy.restriction(.claude, advertised: nil).arguments.contains("--tools"))
        #expect(!CLILaunchPolicy.restriction(.claude, advertised: []).toolFree)
    }

    @Test func restrictionsSitWhereEachCLIReadsThem() {
        let codex = CLILaunchPolicy.restricted(["exec", "--skip-git-repo-check", "p"], engine: .codex, advertised: nil)
        #expect(codex.first == "exec" && codex.last == "p" && codex.contains("--sandbox"))
        let claude = CLILaunchPolicy.restricted(["-p", "p"], engine: .claude, advertised: nil)
        #expect(claude.starts(with: ["-p", "p"]) && claude.contains("--tools"))
        let cursor = CLILaunchPolicy.restricted(["--trust", "-p", "p"], engine: .cursorAgent, advertised: nil)
        #expect(cursor.first == "--mode" && cursor.last == "p")
    }

    @Test func anAnswerOnlyChildGetsOnlyAllowedVariables() {
        let secret = ["synthetic", UUID().uuidString].joined(separator: "-")
        let base = [
            "PATH": "/bin", "HOME": "/h", "LC_CTYPE": "UTF-8", "TMPDIR": "/t", "ZEUS_INTERNAL": "1",
            "AWS_SECRET_ACCESS_KEY": secret, "GITHUB_TOKEN": secret, "SSH_AUTH_SOCK": secret, "DYLD_INSERT_LIBRARIES": secret,
            "OPENAI_API_KEY": secret, "ANTHROPIC_API_KEY": secret,
            "HTTPS_PROXY": "http://127.0.0.1:8888", "http_proxy": "http://user:\(secret)@proxy:80", "NO_PROXY": "localhost",
        ]
        let codex = CLILaunchPolicy.environment(base, engine: .codex, level: .answerOnly)
        #expect(Set(codex.keys) == ["PATH", "HOME", "LC_CTYPE", "TMPDIR", "ZEUS_INTERNAL", "OPENAI_API_KEY",
                                    "HTTPS_PROXY", "NO_PROXY"])
        let claude = CLILaunchPolicy.environment(base, engine: .claude, level: .answerOnly)
        #expect(claude["ANTHROPIC_API_KEY"] == secret && claude["OPENAI_API_KEY"] == nil && claude["AWS_SECRET_ACCESS_KEY"] == nil)
        #expect(CLILaunchPolicy.environment(base, engine: .claude, level: .ownerSetup) == base)
    }

    @Test func bedrockCredentialsReachClaudeOnlyWhenBedrockIsOn() {
        let base = ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_PROFILE": "p", "AWS_REGION": "r"]
        #expect(CLILaunchPolicy.environment(base, engine: .claude, level: .answerOnly) == base)
        #expect(CLILaunchPolicy.environment(["AWS_PROFILE": "p"], engine: .claude, level: .answerOnly).isEmpty)
    }

    @Test func everyKindOfScreenContentMarksTheRequest() {
        let shot = ScreenShot(jpegData: Data([1]), label: "s", pixelWidth: 1, pixelHeight: 1, displayFrame: .zero)
        func request(_ transcript: String = "hi", shots: [ScreenShot] = [], ax: String? = nil, tab: TabContext? = nil,
                     system: String = "s", flag: Bool = false) -> BrainRequest {
            BrainRequest(transcript: transcript, screenshots: shots, axSummary: ax, activeTab: tab, systemPrompt: system,
                         carriesScreenContent: flag)
        }
        let envelope = UntrustedEnvelope.wrap("page", source: "web page").text
        #expect(!request().carriesScreenContent)
        #expect(!request(ax: "Safari. Local time: noon.").carriesScreenContent)
        #expect(!request(system: UntrustedEnvelope.rule).carriesScreenContent)
        #expect(request(shots: [shot]).carriesScreenContent)
        #expect(request(ax: "Safari.\n[button] Pay").carriesScreenContent)
        #expect(request(tab: TabContext(url: "u", title: "t")).carriesScreenContent)
        #expect(request(envelope).carriesScreenContent)
        #expect(request(system: envelope).carriesScreenContent)
        #expect(request(flag: true).carriesScreenContent)
        // Dropping the pixels for a text-only engine does not drop the mark.
        #expect(request(shots: [shot]).with(screenshots: []).carriesScreenContent)
        #expect(request(flag: true).egressScrubbed().request.carriesScreenContent)
    }

    @Test func failuresAreFixedSentencesByKind() {
        let cases: [(String, CLIFailure)] = [
            ("Error: Not logged in. Please run /login", .notSignedIn),
            ("ERROR: You've hit your usage limit", .rateLimited),
            ("error: stream disconnected before completion", .offline),
            ("Error: request timed out", .timedOut),
            ("error: unexpected argument '--sandbox' found", .unsupportedFlag),
            ("Error: something odd happened", .failed),
        ]
        for (text, expected) in cases { #expect(CLIFailure.classify(stderr: text) == expected, "\(text)") }
        let secret = ["private", "prompt", UUID().uuidString].joined(separator: "-")
        for kind in CLIFailure.allCases {
            let message = kind.message("Codex")
            #expect(message.hasPrefix("Codex") && !message.contains(secret))
        }
        // Codex logs the request on stderr: only its error lines are read.
        #expect(CLIFailure.classify(stderr: "user: why is my quota gone\nerror: boom") == .failed)
        #expect(CLIFailure.classify(stderr: "", result: "API Error: 429 rate limit") == .rateLimited)
        // Digits inside an id are not a status code: this once read as "usage limit".
        #expect(CLIFailure.classify(stderr: "error: not logged in req-A429-4010") == .notSignedIn)
        #expect(CLIFailure.classify(stderr: "error: request 5429f failed") == .failed)
    }
}
