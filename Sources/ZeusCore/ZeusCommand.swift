import Foundation

/// A request from the `zeus` CLI to the running app: one JSON line on the same Unix socket
/// that `zeus-hook` uses. `kind` tells it apart from agent hook events.
public struct ZeusCommand: Codable, Equatable, Sendable {
    public enum Op: String, Codable, Sendable, CaseIterable {
        case ask, listen, say, stop, status, tasks, cancel, todo, browse, desktop, code, research, term, voice, stt, utility, settings, debug
    }

    public static let kindValue = "zeus.command"

    public var kind: String = ZeusCommand.kindValue
    public var v: Int = 1
    public let id: String
    public let op: Op
    public let text: String?
    /// More thinking for this turn (the brain runs with a higher effort).
    public let deep: Bool
    /// Speak the answer aloud as well as returning it.
    public let speak: Bool
    /// `listen` / `stt listen`: how long to listen.
    public let seconds: Double?
    /// `code` and `term`: the project to work in (`--in`), by name or path.
    public let project: String?
    /// `code`: which coding agent (`--tool claude|codex|gemini|cursor-agent`); nil is Tony's preferred one.
    public let tool: String?
    /// `browse` only: use the separate browser-use browser instead of Tony's Chrome (`--separate`).
    /// nil, not false, when off, so an older app reads the same line.
    public let separate: Bool?
    /// `browse` only: explicit execution mode (`ask`, `act`, `dev`), nil when omitted.
    public let browseMode: String?
    /// `browse` only: require a plan approval before acting (`--plan`). nil when off.
    public let browsePlan: Bool?
    /// `browse` only: resume the last run that stopped at the step limit (`--continue`). nil when off.
    public let browseContinue: Bool?
    /// `browse` only: run a saved value-free workflow by name (`--workflow <name>`).
    public let browseWorkflow: String?
    /// `browse` only: save the completed run as a value-free workflow (`--save-workflow <name>`).
    public let browseSaveWorkflow: String?

    public init(id: String = UUID().uuidString, op: Op, text: String? = nil, deep: Bool = false,
                speak: Bool = true, seconds: Double? = nil, project: String? = nil, tool: String? = nil, separate: Bool = false,
                browseMode: String? = nil, browsePlan: Bool = false, browseContinue: Bool = false,
                browseWorkflow: String? = nil, browseSaveWorkflow: String? = nil) {
        self.id = id
        self.op = op
        self.text = text
        self.deep = deep
        self.speak = speak
        self.seconds = seconds
        self.project = project
        self.tool = tool
        self.separate = separate ? true : nil
        self.browseMode = browseMode
        self.browsePlan = browsePlan ? true : nil
        self.browseContinue = browseContinue ? true : nil
        self.browseWorkflow = browseWorkflow
        self.browseSaveWorkflow = browseSaveWorkflow
    }

    /// True when a socket line is a CLI command rather than an agent hook event.
    public static func isCommand(_ line: Data) -> Bool {
        struct Probe: Decodable { let kind: String? }
        return (try? JSONDecoder().decode(Probe.self, from: line))?.kind == kindValue
    }
}

public struct ZeusTaskInfo: Codable, Equatable, Sendable {
    public let id: String
    public let op: String
    public let text: String
    public var state: String
    public let started: Date

    public init(id: String, op: String, text: String, state: String, started: Date) {
        self.id = id
        self.op = op
        self.text = text
        self.state = state
        self.started = started
    }
}

public struct ZeusCommandReply: Codable, Equatable, Sendable {
    public let id: String
    public let ok: Bool
    public var text: String
    public var actions: [String]
    public var problems: [String]
    public var tasks: [ZeusTaskInfo]
    public var status: [String: String]

    public init(id: String, ok: Bool, text: String, actions: [String] = [], problems: [String] = [],
                tasks: [ZeusTaskInfo] = [], status: [String: String] = [:]) {
        self.id = id
        self.ok = ok
        self.text = text
        self.actions = actions
        self.problems = problems
        self.tasks = tasks
        self.status = status
    }
}

public enum ZeusCLIError: Error, Equatable {
    case usage(String)

    public var message: String {
        switch self { case .usage(let text): text }
    }
}

public struct ZeusCLIInvocation: Equatable, Sendable {
    /// nil means print the help.
    public let command: ZeusCommand?
    public let json: Bool
    public let timeout: TimeInterval
}

/// Argument parsing and output for the `zeus` CLI, kept here so it is unit tested.
public enum ZeusCLI {
    public static let usage = """
    zeus: talk to ZEUS from the terminal. ZEUS must be running.

      zeus "open my zeus repo in Finder"   ask ZEUS to do something (same brain and actions as voice)
      zeus ask "<request>"                 the same, for requests that start with a command word
      zeus browse "<goal>" [--separate] [--mode ask|act|dev] [--plan] [--continue] [--workflow <name>] [--save-workflow <name>]
                                           work through a website on its own in your Chrome, step by step
                                           (--separate: in the separate browser-use browser instead)
      zeus desktop "<cmd|goal>|status|stop|bar"
                                           control your Mac desktop locally or via vision/live model with review guards
      zeus code "<task>" [--in <project>] [--tool gemini]  start a coding agent in a terminal, in that project
      zeus research "<question>" [--deep]  search the web, speak a short answer, save the full report
      zeus term [<project>]                open a terminal (in that project)
      zeus listen [--seconds N]            start a voice turn now, as if the talk key were held (6 s)
      zeus say "<text>"                    speak text with ZEUS's current voice
      zeus stop                            stop active speech or Gemini Live voice right now
      zeus voice status                    show active TTS provider, voice, Gemini 3.8 model & factors
      zeus voice set [options]             set TTS provider/voice/model/tone/pace/accent/style/inline-tags/live-model
      zeus voice speak "<text>" [options]  speak text with optional Gemini 3.8 voice/tone/pace/accent/style override
      zeus voice render "<text>" --out <p> render TTS audio to a WAV file
      zeus voice studio <subcommand>       list, search, design, remix, use, or delete Gemini 3.8 voices
      zeus voice live <start|stop|send|status>  control Gemini 3.8 Live bidirectional voice session
      zeus stt status                      show active STT engine, preferred engine, language, smart cleanup & ready engines
      zeus stt listen [--seconds N] [opts] capture mic speech and return only the transcript
      zeus stt file <audio-path> [opts]    transcribe an audio file with Zeus's STT engine and return text
      zeus stt set [options]               set STT engine, language, voice-turn routing, or Gemini smart cleanup
      zeus stt download [engine]           download/prepare a local STT engine (default: configured engine, e.g. whisperkit)
      zeus utility <list|action ...>       run Zeus Mac utilities (dark-mode, keep-awake, mic-mute, ocr, ports, notch...)
      zeus settings <list|get|set ...>     read or update non-privileged Zeus preferences (brain, voice, dictation)
      zeus status                          is ZEUS up, which brain and voice, what is running
      zeus tasks                           recent CLI tasks
      zeus cancel <id|all>                 cancel a running task
      zeus todo add "<to-do>"              add a to-do ("call Anna tomorrow" sets the due date)
      zeus todo list                       the open to-dos
      zeus todo done <n|words>             tick one off (number from the list, or words from it)
      zeus todo remove <n|words>           delete one
      zeus mcp                             run the stdio MCP server for Gemini CLI & MCP clients
      zeus memory-mcp                      run the stdio Memory vault MCP server
      zeus license <verify|activate|deactivate|device>  check or manage a Zeus license key
      zeus stt-latency                     benchmark local STT latency
      zeus debug <subcommand>              internal test hooks (\(DebugSubcommandCatalog.list))
      zeus insomnia-guard [--verbose]      lid-closed backstop (launchd runs it): restores sleep if Zeus is gone

    Options: --json (raw reply), --deep (more thinking), --quiet (don't speak the answer)
    Exit codes: 0 ok, 1 ZEUS answered with a failure, 2 usage error, 3 ZEUS isn't running.
    """

    /// The longest `zeus listen --seconds` accepted (an hour); "inf" and huge values are refused.
    public static let maxListenSeconds: Double = 3600

    private static let passthroughFlagOps: Set<String> = ["debug", "voice", "stt", "utility", "settings"]

    public static func parse(_ arguments: [String], id: String = UUID().uuidString) throws -> ZeusCLIInvocation {
        var json = false, deep = false, quiet = false, separate = false
        var browsePlan = false, browseContinue = false
        var browseMode: String?, browseWorkflow: String?, browseSaveWorkflow: String?
        var seconds: Double?
        var project: String?, tool: String?
        var words: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            let isPassthrough = (words.first.map { passthroughFlagOps.contains($0) } ?? false)
                || (arguments.first.map { passthroughFlagOps.contains($0) } ?? false)
            switch argument {
            case "--json": json = true
            case "--deep": deep = true
            case "--quiet", "-q": quiet = true
            case "--separate": separate = true
            case "--plan" where !isPassthrough: browsePlan = true
            case "--continue" where !isPassthrough: browseContinue = true
            case "--mode" where !isPassthrough:
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    throw ZeusCLIError.usage("--mode takes ask, act, or dev")
                }
                let rawMode = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard ["ask", "act", "dev"].contains(rawMode) else {
                    throw ZeusCLIError.usage("--mode takes ask, act, or dev")
                }
                browseMode = rawMode
                index += 1
            case "--workflow" where !isPassthrough, "--save-workflow" where !isPassthrough:
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    throw ZeusCLIError.usage("\(argument) needs a workflow name")
                }
                let name = arguments[index + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else {
                    throw ZeusCLIError.usage("\(argument) needs a workflow name")
                }
                if argument == "--workflow" { browseWorkflow = name } else { browseSaveWorkflow = name }
                index += 1
            case "--seconds":
                guard index + 1 < arguments.count, let value = Double(arguments[index + 1]),
                      value > 0, value.isFinite, value <= maxListenSeconds else {
                    throw ZeusCLIError.usage("--seconds needs a number of seconds, up to \(Int(maxListenSeconds))")
                }
                seconds = value
                index += 1
            case "--in", "--tool":
                guard index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") else {
                    throw ZeusCLIError.usage("\(argument) needs a value")
                }
                if argument == "--in" { project = arguments[index + 1] } else { tool = arguments[index + 1] }
                index += 1
            case "-h", "--help":
                return ZeusCLIInvocation(command: nil, json: json, timeout: 0)
            case "--":
                words += arguments[(index + 1)...]
                index = arguments.count
                continue
            default:
                if argument.hasPrefix("--") {
                    if let firstWord = words.first, passthroughFlagOps.contains(firstWord) {
                        words.append(argument)
                    } else if let firstArg = arguments.first, passthroughFlagOps.contains(firstArg) {
                        words.append(argument)
                    } else {
                        throw ZeusCLIError.usage("unknown option \(argument)")
                    }
                } else {
                    words.append(argument)
                }
            }
            index += 1
        }
        guard let first = words.first else { return ZeusCLIInvocation(command: nil, json: json, timeout: 0) }
        if first == "help" { return ZeusCLIInvocation(command: nil, json: json, timeout: 0) }

        let op: ZeusCommand.Op
        let rest: [String]
        if let named = ZeusCommand.Op(rawValue: first) {
            op = named
            rest = Array(words.dropFirst())
        } else {
            op = .ask
            rest = words
        }
        let text = ZeusCommandBox.trimmedText(rest.joined(separator: " "))
        switch op {
        case .ask, .say:
            if text.isEmpty { throw ZeusCLIError.usage("\(op.rawValue) needs some text") }
        case .browse:
            if text.isEmpty && !browseContinue && browseWorkflow == nil {
                throw ZeusCLIError.usage("browse needs a goal, --continue, or --workflow <name>, e.g. zeus browse \"find the cheapest USB-C cable on amazon.fr\"")
            }
        case .desktop:
            if text.isEmpty {
                throw ZeusCLIError.usage("desktop needs a command, goal, status, stop, or bar (e.g. zeus desktop \"scroll down\")")
            }
        case .code:
            if text.isEmpty { throw ZeusCLIError.usage("code needs a task, e.g. zeus code \"fix the failing tests\" --in zeus") }
            if let tool, CodingTool.named(tool) == nil {
                throw ZeusCLIError.usage("--tool takes claude, codex, gemini or cursor-agent")
            }
        case .research:
            if text.isEmpty { throw ZeusCLIError.usage("research needs a question, e.g. zeus research \"how do solid-state batteries work\" --deep") }
        case .term:
            if project != nil, !text.isEmpty { throw ZeusCLIError.usage("term takes one project, either as an argument or with --in") }
        case .cancel:
            if text.isEmpty { throw ZeusCLIError.usage("cancel needs a task id (from zeus tasks) or all") }
        case .voice:
            let sub = rest.first?.lowercased() ?? ""
            guard ["status", "set", "speak", "render", "studio", "live"].contains(sub) else {
                throw ZeusCLIError.usage("voice takes status, set, speak, render, studio, or live")
            }
        case .stt:
            let sub = rest.first?.lowercased() ?? ""
            guard ["status", "listen", "file", "set", "download"].contains(sub) else {
                throw ZeusCLIError.usage("stt takes status, listen, file <path>, set, or download [engine]")
            }
            if sub == "file", rest.count < 2 {
                throw ZeusCLIError.usage("stt file needs an audio path")
            }
        case .utility:
            if text.isEmpty { throw ZeusCLIError.usage("utility needs list or an action name (e.g. dark-mode, keep-awake, ocr, ports, notch)") }
        case .settings:
            let sub = rest.first?.lowercased() ?? ""
            guard ["list", "get", "set", "export", "import"].contains(sub) else {
                throw ZeusCLIError.usage("settings takes list, get <key>, set <key> <value>, export [path], or import <path> [--dry-run]")
            }
            if sub == "get", rest.count < 2 { throw ZeusCLIError.usage("settings get needs a key") }
            if sub == "set", rest.count < 3 { throw ZeusCLIError.usage("settings set needs <key> <value>") }
            if sub == "import", rest.count < 2 { throw ZeusCLIError.usage("settings import needs a file path") }
        case .debug:
            if text.isEmpty { throw ZeusCLIError.usage("debug needs a subcommand, e.g. open-settings, onboarding, screenshot, tab, animate") }
        case .todo:
            let sub = rest.first ?? ""
            if sub == "add", rest.count < 2 { throw ZeusCLIError.usage("todo add needs the to-do text") }
            if !["add", "list", "done", "remove"].contains(sub) { throw ZeusCLIError.usage("todo takes add \"<text>\", list, done <n|words> or remove <n|words>") }
            if sub == "done" || sub == "remove", rest.count < 2 { throw ZeusCLIError.usage("todo \(sub) needs a number from zeus todo list or words from the title") }
            if sub == "list", rest.count > 1 { throw ZeusCLIError.usage("todo list takes no text") }
        case .status, .tasks, .listen, .stop:
            if !text.isEmpty { throw ZeusCLIError.usage("\(op.rawValue) takes no text") }
        }
        if separate, op != .browse { throw ZeusCLIError.usage("--separate only goes with browse") }
        if (browseMode != nil || browsePlan || browseContinue || browseWorkflow != nil || browseSaveWorkflow != nil), op != .browse {
            throw ZeusCLIError.usage("--mode, --plan, --continue, --workflow and --save-workflow only go with browse")
        }
        let timeout: TimeInterval = switch op {
        case .ask: deep ? 300 : 150
        // Up to 25 steps, each a short brain call, plus time for Tony to approve risky steps.
        case .browse: 1_200
        case .desktop: 600
        case .listen: (seconds ?? 6) + 150
        case .stt: rest.first?.lowercased() == "download" ? 600 : (seconds ?? 6) + 120
        case .voice: 90
        // Opening a terminal is quick; research waits for the whole report.
        case .code, .term: 20
        case .research: deep ? 600 : 240
        case .utility: 45
        case .debug: 30
        default: 10
        }
        // `zeus term zeus` names the project as the argument.
        if op == .term, project == nil, !text.isEmpty { project = text }
        let normalizedText: String? = {
            if text.isEmpty { return nil }
            switch op {
            case .debug: return Self.normalizeDebugText(text)
            case .stt: return Self.encodeSTTTokens(rest)
            case .voice: return Self.encodeVoiceTokens(rest)
            case .utility: return Self.encodeUtilityTokens(rest)
            case .settings: return Self.encodeSettingsTokens(rest)
            default: return text
            }
        }()
        let command = ZeusCommand(id: id, op: op, text: op == .term ? nil : normalizedText, deep: deep,
                                  speak: !quiet, seconds: seconds, project: project,
                                  tool: tool.flatMap(CodingTool.named)?.rawValue, separate: separate,
                                  browseMode: browseMode, browsePlan: browsePlan, browseContinue: browseContinue,
                                  browseWorkflow: browseWorkflow, browseSaveWorkflow: browseSaveWorkflow)
        return ZeusCLIInvocation(command: command, json: json, timeout: timeout)
    }

    /// Makes WAV paths absolute at the CLI so the app receives a stable path (R24 dictate-file).
    static func normalizeDebugText(_ text: String) -> String {
        let parts = text.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return text }
        let sub = parts[0].lowercased()
        guard sub == "dictate-file" || sub == "wake-file" else { return text }
        let path = DebugAudioPath.resolve(ZeusCommandBox.trimmedText(parts[1]))
        return "\(parts[0]) \(path)"
    }

    static func encodeSTTTokens(_ tokens: [String]) -> String {
        let sub = tokens.first?.lowercased() ?? ""
        if sub == "file" {
            var payload = ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "path")
            var fields = payload.fields
            if let path = fields["path"] {
                fields["path"] = DebugAudioPath.resolve(ZeusCommandBox.trimmedText(path))
            }
            payload = ZeusSubcommandPayload(subcommand: sub, fields: fields)
            return payload.encode()
        }
        if sub == "download" {
            return ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "engine").encode()
        }
        return ZeusSubcommandPayload.fromCLITokens(tokens).encode()
    }

    static func encodeVoiceTokens(_ tokens: [String]) -> String {
        let sub = tokens.first?.lowercased() ?? ""
        switch sub {
        case "speak", "render":
            var payload = ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "text")
            if sub == "render", let out = payload.fields["out"] {
                var fields = payload.fields
                fields["out"] = DebugAudioPath.resolve(ZeusCommandBox.trimmedText(out))
                payload = ZeusSubcommandPayload(subcommand: sub, fields: fields)
            }
            return payload.encode()
        case "studio":
            guard tokens.count >= 2 else { return "studio" }
            let action = tokens[1].lowercased()
            let subPayload = ZeusSubcommandPayload.fromCLITokens(Array(tokens.dropFirst()))
            var fields = subPayload.fields
            fields["action"] = action
            if action == "search", let arg = fields["arg"], fields["query"] == nil { fields["query"] = arg }
            if action == "design", let arg = fields["arg"], fields["prompt"] == nil { fields["prompt"] = arg }
            if action == "remix", let arg = fields["arg"], fields["instruction"] == nil { fields["instruction"] = arg }
            if (action == "use" || action == "delete"), let arg = fields["arg"], fields["voice_id"] == nil { fields["voice_id"] = arg }
            return ZeusSubcommandPayload(subcommand: "studio", fields: fields).encode()
        case "live":
            guard tokens.count >= 2 else { return "live" }
            let action = tokens[1].lowercased()
            let subPayload = ZeusSubcommandPayload.fromCLITokens(Array(tokens.dropFirst()), positionalKey: action == "send" ? "text" : nil)
            var fields = subPayload.fields
            fields["action"] = action
            return ZeusSubcommandPayload(subcommand: "live", fields: fields).encode()
        default:
            return ZeusSubcommandPayload.fromCLITokens(tokens).encode()
        }
    }

    static func encodeUtilityTokens(_ tokens: [String]) -> String {
        ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "value").encode()
    }

    static func encodeSettingsTokens(_ tokens: [String]) -> String {
        let sub = tokens.first?.lowercased() ?? ""
        var fields: [String: String] = [:]
        if sub == "get", tokens.count >= 2 {
            fields["key"] = tokens[1]
        } else if sub == "set", tokens.count >= 3 {
            fields["key"] = tokens[1]
            fields["value"] = tokens.dropFirst(2).joined(separator: " ")
        } else if sub == "export" {
            let payload = ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "path")
            let rawPath = payload.fields["out"] ?? payload.fields["path"] ?? ""
            if !rawPath.isEmpty {
                fields["path"] = DebugAudioPath.resolve(ZeusCommandBox.trimmedText(rawPath))
            }
        } else if sub == "import" {
            let payload = ZeusSubcommandPayload.fromCLITokens(tokens, positionalKey: "path")
            if let rawPath = payload.fields["path"], !rawPath.isEmpty {
                fields["path"] = DebugAudioPath.resolve(ZeusCommandBox.trimmedText(rawPath))
            }
            if payload.fields["dry-run"] != nil || payload.fields["dry_run"] != nil {
                fields["dryRun"] = "true"
            }
        }
        return ZeusSubcommandPayload(subcommand: sub, fields: fields).encode()
    }

    public static func render(_ reply: ZeusCommandReply, op: ZeusCommand.Op) -> String {
        var lines: [String]
        switch op {
        case .status:
            lines = reply.status.keys.sorted().map { "\($0): \(reply.status[$0] ?? "")" }
        case .tasks:
            lines = [reply.text] + reply.tasks.map {
                "\($0.id.prefix(8))  \($0.state.padding(toLength: 10, withPad: " ", startingAt: 0))\($0.op)  \($0.text)"
            }
        default:
            lines = reply.text.isEmpty ? [] : [reply.text]
        }
        lines += reply.actions.map { "action: \($0)" }
        lines += reply.problems.map { "problem: \($0)" }
        return lines.joined(separator: "\n")
    }
}
