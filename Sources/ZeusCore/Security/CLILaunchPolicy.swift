import Foundation

// Environment allowlist, proxy check and per-CLI flags adapted from Hover (MIT, Copyright (c) 2026 Prompt Advisers),
// src-rust/src/providers.rs at commit 10cbaa6. See NOTICES.md.

/// How an AI CLI may be launched. Screen text is untrusted (a page can carry instructions aimed at the CLI), so the
/// default is an answer and nothing else. Pure: the app reads each CLI's help and starts the process.
public enum CLILaunchPolicy {
    public enum Level: Sendable {
        /// No tools, MCP servers, user settings, hooks, plugins, slash commands or session files; read-only sandbox.
        case answerOnly
        /// Web search and fetch and nothing else, for research on the owner's own question. Only `ResearchRunner`
        /// asks for it. Nothing that carries a `BrainRequest`, and so maybe screen content, has a level to choose.
        case webResearch
    }

    static let webTools = "WebSearch,WebFetch"

    /// The `answerOnly` answer for the CLIs where no help text can change it. Nil: read the CLI's help.
    public static func fixedConfinement(_ engine: RouterEngine) -> Bool? {
        switch engine {
        case .gemini, .cursorAgent, .grok: false
        case .ollama: true
        case .claude, .codex: nil
        }
    }

    /// The options a `--help` text defines. A flag only mentioned in another option's description is not one.
    public static func flags(inHelp help: String) -> Set<String> {
        var found = Set<String>()
        for line in help.split(whereSeparator: \.isNewline) {
            guard line.prefix(while: { $0 == " " }).count <= 8 else { continue }
            var rest = line.drop(while: { $0 == " " })
            guard rest.first == "-" else { continue }
            while rest.first == "-" {
                let token = rest.prefix(while: { $0 != " " && $0 != "," && $0 != "=" })
                if token.hasPrefix("--") { found.insert(String(token)) }
                rest = rest.dropFirst(token.count)
                guard rest.first == "," else { break }
                rest = rest.dropFirst().drop(while: { $0 == " " })
            }
        }
        return found
    }

    /// The arguments that print `engine`'s flags. Nil: the CLI takes none that matter.
    public static func helpArguments(for engine: RouterEngine) -> [String]? {
        switch engine {
        case .codex: ["exec", "--help"]
        case .claude, .gemini, .cursorAgent: ["--help"]
        case .grok, .ollama: nil
        }
    }

    public struct Restriction: Equatable, Sendable {
        public var arguments: [String]
        /// True only when the CLI is known to hold to the level: no tools at all, or web tools only.
        /// Screen content goes to no CLI that is not confined.
        public var confined: Bool
    }

    /// The arguments that hold one CLI to `level`. `advertised` is its help's flags; nil or empty (help unreadable) keeps
    /// every flag, so an unknown CLI fails rather than running open, and is never trusted with screen content.
    public static func restriction(_ engine: RouterEngine, level: Level = .answerOnly, advertised: Set<String>?) -> Restriction {
        let known = advertised.flatMap { $0.isEmpty ? nil : $0 }
        func has(_ flag: String) -> Bool { known?.contains(flag) ?? true }
        func add(_ flag: String, _ values: [String] = []) -> [String] { has(flag) ? [flag] + values : [] }
        func all(_ flags: [String]) -> Bool { known.map { set in flags.allSatisfy(set.contains) } ?? false }
        if level == .webResearch { return webResearch(engine, known: known, answerOnly: has) }
        switch engine {
        case .claude:
            let safe = known?.contains("--safe-mode") ?? true
            func lean(_ flag: String, _ values: [String] = []) -> [String] { safe || has(flag) ? [flag] + values : [] }
            var arguments = safe ? ["--safe-mode"] : []
            arguments += lean("--strict-mcp-config")
            if safe || has("--tools") {
                arguments += ["--tools", ""]
            } else {
                arguments += add("--disallowedTools", ["Bash,Edit,Write,Read,WebFetch,WebSearch"])
            }
            arguments += lean("--no-session-persistence")
            arguments += add("--setting-sources", [""])
            arguments += add("--disable-slash-commands")
            let free = known.map { set in
                let safeMode = set.contains("--safe-mode")
                return (safeMode || set.isSuperset(of: ["--tools", "--strict-mcp-config", "--no-session-persistence", "--setting-sources"]))
            } ?? false
            return Restriction(arguments: arguments, confined: free)
        case .codex:
            var arguments = add("--sandbox", ["read-only"]) + add("--ignore-user-config") + add("--ignore-rules") + add("--ephemeral")
            arguments += ["-c", #"web_search="disabled""#, "-c", "project_doc_max_bytes=0"]
            // `--disable` fails on a CLI that does not know the feature: these are the ones that matter most.
            for feature in ["shell_tool", "unified_exec", "computer_use", "apps", "plugins", "multi_agent", "memories"] {
                arguments += add("--disable", [feature])
            }
            // An override of an unknown key is ignored, so these cannot break an older CLI.
            for feature in ["hooks", "view_image", "browser_use", "browser_use_external", "in_app_browser", "image_generation",
                            "goals", "tool_suggest", "skill_mcp_dependency_install"] {
                arguments += ["-c", "features.\(feature)=false"]
            }
            return Restriction(arguments: arguments,
                               confined: all(["--sandbox", "--ignore-user-config", "--ignore-rules", "--ephemeral", "--disable"]))
        case .gemini:
            // Plan mode is read-only but keeps its read and web tools, and user hooks still run.
            return Restriction(arguments: add("--approval-mode", ["plan"]) + add("--extensions", ["none"])
                + add("--allowed-mcp-server-names", ["zeus-none"]), confined: false)
        case .cursorAgent:
            // Ask mode is read-only but can still read files and use the owner's MCP servers.
            return Restriction(arguments: add("--mode", ["ask"]) + add("--sandbox", ["enabled"]), confined: false)
        case .grok:
            return Restriction(arguments: [], confined: false) // no flag verified
        case .ollama:
            return Restriction(arguments: [], confined: true) // `ollama run` only generates text
        }
    }

    private static func webResearch(_ engine: RouterEngine, known: Set<String>?, answerOnly has: (String) -> Bool) -> Restriction {
        func add(_ flag: String, _ values: [String] = []) -> [String] { has(flag) ? [flag] + values : [] }
        func all(_ flags: Set<String>) -> Bool { known.map { flags.isSubset(of: $0) } ?? false }
        switch engine {
        case .claude:
            // `--allowedTools` only adds permissions; `--tools` is what takes Bash and Edit away, and
            // `--strict-mcp-config` with no config what takes the servers away.
            let safe = known?.contains("--safe-mode") == true ? ["--safe-mode"] : []
            let arguments = safe + add("--strict-mcp-config") + add("--tools", [webTools]) + add("--no-session-persistence")
                + add("--setting-sources", [""]) + add("--disable-slash-commands") + add("--allowedTools", [webTools])
            return Restriction(arguments: arguments, confined: all(["--tools", "--strict-mcp-config",
                "--no-session-persistence", "--setting-sources", "--allowedTools"]))
        case .gemini:
            // Plan mode keeps Google web search (its read-only policy) and refuses writes and shell.
            return Restriction(arguments: add("--approval-mode", ["plan"]) + add("--extensions", ["none"])
                + add("--allowed-mcp-server-names", ["zeus-none"]),
                confined: all(["--approval-mode", "--extensions", "--allowed-mcp-server-names"]))
        case .codex, .cursorAgent, .grok, .ollama:
            return Restriction(arguments: [], confined: false) // no web research through these
        }
    }

    /// `arguments` (a whole headless command line) with the restrictions where that CLI reads them.
    public static func restricted(_ arguments: [String], engine: RouterEngine, level: Level = .answerOnly,
                                  tier: ModelTier = .fast, advertised: Set<String>?) -> [String] {
        let extra = restriction(engine, level: level, advertised: advertised).arguments
        switch engine {
        case .codex:
            let start = arguments.firstIndex(of: "--skip-git-repo-check").map { $0 + 1 } ?? min(1, arguments.count)
            // A quick turn is pinned to the voice model; a deep one keeps Codex's own default, with the effort cap
            // already in `arguments`. The owner's config is ignored here, so it picks neither.
            let model = tier != .fast || arguments.contains("-m") ? [] : ["-m", ModelCap.codexVoiceModel]
            return Array(arguments[..<start]) + extra + model + Array(arguments[start...])
        case .claude:
            var merged = arguments
            var index = 0
            while index < extra.count {
                let end = extra[(index + 1)...].firstIndex { $0.hasPrefix("--") } ?? extra.count
                if !merged.contains(extra[index]) { merged += extra[index..<end] }
                index = end
            }
            return merged
        case .gemini, .cursorAgent, .grok, .ollama:
            return extra + arguments
        }
    }

    // MARK: Environment

    private static let basics: Set<String> = [
        "PATH", "HOME", "USER", "LOGNAME", "SHELL", "LANG", "TMPDIR", "TERM", "ZEUS_INTERNAL", "NO_COLOR",
        // Where a CLI keeps its sign-in, and company certificate files. Paths, not secrets.
        "XDG_CONFIG_HOME", "SSL_CERT_FILE", "SSL_CERT_DIR", "NODE_EXTRA_CA_CERTS",
    ]

    private static func signInVariables(_ engine: RouterEngine, base: [String: String]) -> Set<String> {
        switch engine {
        case .claude:
            var names: Set<String> = ["ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL",
                                      "CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CONFIG_DIR",
                                      "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX"]
            if base["CLAUDE_CODE_USE_BEDROCK"] != nil {
                names.formUnion(["AWS_PROFILE", "AWS_REGION", "AWS_DEFAULT_REGION", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY",
                                 "AWS_SESSION_TOKEN", "AWS_BEARER_TOKEN_BEDROCK"])
            }
            if base["CLAUDE_CODE_USE_VERTEX"] != nil {
                names.formUnion(["CLOUD_ML_REGION", "ANTHROPIC_VERTEX_PROJECT_ID", "GOOGLE_APPLICATION_CREDENTIALS"])
            }
            return names
        case .codex: return ["OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_HOME"]
        case .gemini:
            return ["GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_APPLICATION_CREDENTIALS", "GOOGLE_CLOUD_PROJECT",
                    "GOOGLE_CLOUD_LOCATION", "GOOGLE_GENAI_USE_VERTEXAI", "GOOGLE_GENAI_USE_GCA"]
        case .cursorAgent: return ["CURSOR_API_KEY", "CURSOR_AUTH_TOKEN"]
        case .grok: return ["GROK_API_KEY", "XAI_API_KEY"]
        case .ollama: return ["OLLAMA_HOST"]
        }
    }

    /// A proxy address passes only as `scheme://host[:port]`: no user, password, path, query or fragment.
    static func isPlainProxy(_ name: String, _ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 2048,
              !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return false }
        if name.uppercased() == "NO_PROXY" {
            return value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || ".-_*:,/[] ".contains($0)) }
        }
        guard !value.contains(where: { "@\\?#% ".contains($0) }), let scheme = value.range(of: "://") else { return false }
        var address = value[scheme.upperBound...]
        if address.hasSuffix("/") { address = address.dropLast() }
        return ["http", "https", "socks5", "socks5h"].contains(value[..<scheme.lowerBound].lowercased())
            && !address.isEmpty && !address.contains("/")
    }

    /// The environment for one child, at either level: an allowlist; values are never logged.
    public static func environment(_ base: [String: String], engine: RouterEngine) -> [String: String] {
        let signIn = signInVariables(engine, base: base)
        return base.filter { name, value in
            if ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY"].contains(name.uppercased()) { return isPlainProxy(name, value) }
            return basics.contains(name) || name.hasPrefix("LC_") || signIn.contains(name)
        }
    }
}
