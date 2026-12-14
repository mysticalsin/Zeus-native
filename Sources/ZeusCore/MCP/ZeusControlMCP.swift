import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Canonical `<subcommand> <json-object>` payload shared by the `zeus` CLI and `zeus mcp`
/// so multi-word prompts, delivery styles, accents, and file paths with spaces never break on whitespace splitting.
public struct ZeusSubcommandPayload: Equatable, Sendable {
    public let subcommand: String
    public let fields: [String: String]

    public init(subcommand: String, fields: [String: String] = [:]) {
        self.subcommand = subcommand.lowercased()
        self.fields = fields
    }

    public func encode() -> String {
        if fields.isEmpty { return subcommand }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(fields),
              let json = String(data: data, encoding: .utf8) else {
            return subcommand
        }
        return "\(subcommand) \(json)"
    }

    /// Parses either canonical `<subcommand> {json}` or fallback plain `<subcommand> <rest>` text.
    public static func decode(_ raw: String) -> ZeusSubcommandPayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ZeusSubcommandPayload(subcommand: "") }
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        let sub = parts[0].lowercased()
        guard parts.count == 2 else { return ZeusSubcommandPayload(subcommand: sub) }
        let rest = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        if rest.hasPrefix("{"), let data = rest.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            return ZeusSubcommandPayload(subcommand: sub, fields: decoded)
        }
        return ZeusSubcommandPayload(subcommand: sub, fields: ["arg": rest])
    }

    /// Builds a structured payload from raw CLI tokens after the op word (preserving exact argv boundaries).
    public static func fromCLITokens(_ tokens: [String], positionalKey: String? = nil) -> ZeusSubcommandPayload {
        guard let first = tokens.first else { return ZeusSubcommandPayload(subcommand: "") }
        let sub = first.lowercased()
        var fields: [String: String] = [:]
        var positionals: [String] = []
        var idx = 1
        while idx < tokens.count {
            let tok = tokens[idx]
            if tok.hasPrefix("--") {
                let key = String(tok.dropFirst(2))
                if idx + 1 < tokens.count && !tokens[idx + 1].hasPrefix("--") {
                    fields[key] = tokens[idx + 1]
                    idx += 2
                } else {
                    fields[key] = "true"
                    idx += 1
                }
            } else {
                positionals.append(tok)
                idx += 1
            }
        }
        if !positionals.isEmpty {
            if let positionalKey {
                fields[positionalKey] = positionals.joined(separator: " ")
            } else {
                fields["arg"] = positionals.joined(separator: " ")
                if positionals.count >= 1 { fields["arg0"] = positionals[0] }
                if positionals.count >= 2 { fields["arg1"] = positionals.dropFirst().joined(separator: " ") }
            }
        }
        return ZeusSubcommandPayload(subcommand: sub, fields: fields)
    }
}

/// Lightweight Sendable string error for Pocket Jarvis controller results.
public struct ZeusMessageError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Pure, portable stdio JSON-RPC 2.0 MCP server exposing Zeus's full Pocket Jarvis control surface
/// (voice TTS/factors/studio/live, pure STT mic & file transcription, brain ask/research/browse,
/// Mac utilities, todos, tasks, and settings) to Gemini CLI and other MCP clients.
///
/// Hosted inside the signed `zeus` helper binary (`zeus mcp`) so every request to `zeus.sock`
/// carries Zeus's own code signature (`PeerSigning.verifyApp`) while honoring the Keychain `CLIGate` switch.
/// Refuses tool calls when `internalTurn` is true (`ZEUS_INTERNAL=1`) so a Zeus-originated `gemini -p`
/// brain turn can never recurse back into Zeus.
public struct ZeusControlMCPServer {
    public static let serverName = "zeus"
    public static let serverVersion = "1.0.0"
    public static let supportedProtocolVersions: [String] = ["2024-11-05", "2025-03-26", MCPCodec.protocolVersion]
    public static let maxSTTListenSeconds: Double = 120

    public typealias Transport = (ZeusCommand, TimeInterval) -> ZeusCommandReply

    private let transport: Transport
    private let internalTurn: Bool
    private var initialized = false
    private var ready = false

    public init(internalTurn: Bool = false, transport: @escaping Transport) {
        self.internalTurn = internalTurn
        self.transport = transport
    }

    public mutating func handle(_ line: Data) -> Data? {
        guard let request = try? JSONDecoder().decode(JSONValue.self, from: line) else {
            return rpcError(id: .null, code: -32_700, message: "Parse error")
        }
        let id = request["id"]
        guard request["jsonrpc"]?.stringValue == "2.0",
              let method = request["method"]?.stringValue else {
            return rpcError(id: id ?? .null, code: -32_600, message: "Invalid JSON-RPC request")
        }
        if method == "notifications/initialized", initialized {
            ready = true
            return nil
        }
        guard let id else { return nil }
        if method == "initialize" {
            initialized = true
            let requestedVersion = request["params"]?["protocolVersion"]?.stringValue
            let negotiated = requestedVersion.flatMap { Self.supportedProtocolVersions.contains($0) ? $0 : nil }
                ?? MCPCodec.protocolVersion
            return response(id: id, result: .object([
                "protocolVersion": .string(negotiated),
                "serverInfo": .object(["name": .string(Self.serverName), "version": .string(Self.serverVersion)]),
                "capabilities": .object(["tools": .object([:])]),
            ]))
        }
        if method == "ping" {
            return response(id: id, result: .object([:]))
        }
        guard ready else {
            return rpcError(id: id, code: -32_000, message: "Initialize the connection first")
        }
        if method == "tools/list" {
            return response(id: id, result: .object(["tools": .array(Self.tools)]))
        }
        guard method == "tools/call" else {
            return rpcError(id: id, code: -32_601, message: "Method not supported")
        }
        let params = request["params"]
        guard let toolName = params?["name"]?.stringValue else {
            return rpcError(id: id, code: -32_602, message: "Tool name is required")
        }
        if internalTurn {
            return response(id: id, result: toolTextResult(
                .object(["ok": .bool(false), "error": .string("Zeus MCP tools are disabled inside Zeus-originated brain turns to prevent recursion.")]),
                isError: true
            ))
        }
        let args: [String: JSONValue] = if case .object(let map)? = params?["arguments"] { map } else { [:] }
        guard let built = Self.buildCommand(tool: toolName, args: args) else {
            return rpcError(id: id, code: -32_602, message: "Unknown tool or invalid arguments for \(toolName)")
        }
        let reply = transport(built.command, built.timeout)
        return response(id: id, result: toolTextResult(Self.replyJSON(reply), isError: !reply.ok))
    }

    // MARK: Command Mapping

    public static func buildCommand(tool: String, args: [String: JSONValue]) -> (command: ZeusCommand, timeout: TimeInterval)? {
        func str(_ key: String) -> String? {
            guard let value = args[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
            return value
        }
        func flag(_ key: String) -> Bool? { args[key]?.boolValue }
        func num(_ key: String) -> Double? { args[key]?.numberValue }

        switch tool {
        case "zeus_status":
            return (ZeusCommand(op: .status), 10)

        case "zeus_stop":
            return (ZeusCommand(op: .stop), 10)

        case "zeus_ask":
            guard let text = str("text") else { return nil }
            let deep = flag("deep") ?? false
            let speak = flag("speak") ?? false
            return (ZeusCommand(op: .ask, text: text, deep: deep, speak: speak), deep ? 300 : 150)

        case "zeus_speak":
            guard let text = str("text") else { return nil }
            var fields: [String: String] = ["text": text]
            for key in ["provider", "voice", "model", "tone", "pace", "accent", "style"] {
                if let val = str(key) { fields[key] = val }
            }
            if let inline = flag("inline_tags") { fields["inline-tags"] = inline ? "on" : "off" }
            if fields.count == 1 {
                return (ZeusCommand(op: .say, text: text), 30)
            }
            return (ZeusCommand(op: .voice, text: ZeusSubcommandPayload(subcommand: "speak", fields: fields).encode()), 90)

        case "zeus_voice_config":
            let action = (str("action") ?? "status").lowercased()
            switch action {
            case "status":
                return (ZeusCommand(op: .voice, text: "status"), 10)
            case "set":
                var fields: [String: String] = [:]
                for (argKey, fieldKey) in [
                    ("provider", "provider"), ("voice", "voice"), ("voice_label", "voice-label"),
                    ("model", "model"), ("tone", "tone"), ("pace", "pace"),
                    ("accent", "accent"), ("style", "style"), ("live_model", "live-model"),
                    ("live_provider", "live-provider"), ("live_voice", "live-voice"),
                ] {
                    if let val = str(argKey) { fields[fieldKey] = val }
                }
                if let inline = flag("inline_tags") { fields["inline-tags"] = inline ? "on" : "off" }
                if let auto = flag("auto") { fields["auto"] = auto ? "on" : "off" }
                if let liveKokoro = flag("live_kokoro") { fields["live-kokoro"] = liveKokoro ? "on" : "off" }
                guard !fields.isEmpty else { return nil }
                return (ZeusCommand(op: .voice, text: ZeusSubcommandPayload(subcommand: "set", fields: fields).encode()), 15)
            case "render":
                guard let text = str("text"), let out = str("output_path") else { return nil }
                var fields: [String: String] = ["text": text, "out": DebugAudioPath.resolve(out)]
                for key in ["provider", "voice", "model", "tone", "pace", "accent", "style"] {
                    if let val = str(key) { fields[key] = val }
                }
                if let inline = flag("inline_tags") { fields["inline-tags"] = inline ? "on" : "off" }
                return (ZeusCommand(op: .voice, text: ZeusSubcommandPayload(subcommand: "render", fields: fields).encode()), 90)
            default:
                return nil
            }

        case "zeus_voice_studio":
            guard let action = str("action")?.lowercased(),
                  ["list", "search", "design", "remix", "use", "delete"].contains(action) else { return nil }
            var fields: [String: String] = ["action": action]
            for key in ["query", "gender", "pitch", "name", "prompt", "instruction", "voice_id", "display_name"] {
                if let val = str(key) { fields[key] = val }
            }
            return (ZeusCommand(op: .voice, text: ZeusSubcommandPayload(subcommand: "studio", fields: fields).encode()), 90)

        case "zeus_voice_live":
            guard let action = str("action")?.lowercased(),
                  ["status", "start", "stop", "send"].contains(action) else { return nil }
            var fields: [String: String] = ["action": action]
            if let text = str("text") { fields["text"] = text }
            if let provider = str("provider") { fields["provider"] = provider }
            if let model = str("model") { fields["model"] = model }
            if let voice = str("voice") { fields["voice"] = voice }
            if let kokoro = flag("kokoro") { fields["kokoro"] = kokoro ? "on" : "off" }
            if let system = str("system_instruction") { fields["system"] = system }
            return (ZeusCommand(op: .voice, text: ZeusSubcommandPayload(subcommand: "live", fields: fields).encode()), 60)

        case "zeus_settings":
            let action = (str("action") ?? "list").lowercased()
            switch action {
            case "list":
                return (ZeusCommand(op: .settings, text: "list"), 10)
            case "get":
                guard let key = str("key") else { return nil }
                return (ZeusCommand(op: .settings, text: ZeusSubcommandPayload(subcommand: "get", fields: ["key": key]).encode()), 10)
            case "set":
                guard let key = str("key"), let value = str("value") else { return nil }
                return (ZeusCommand(op: .settings, text: ZeusSubcommandPayload(subcommand: "set", fields: ["key": key, "value": value]).encode()), 15)
            default:
                return nil
            }

        case "zeus_listen_stt":
            let rawSeconds = num("seconds") ?? 6
            guard rawSeconds.isFinite, rawSeconds > 0, rawSeconds <= Self.maxSTTListenSeconds else { return nil }
            var fields: [String: String] = [:]
            if let engine = str("engine") { fields["engine"] = engine }
            if let language = str("language") { fields["language"] = language }
            if let smart = flag("smart") { fields["smart"] = smart ? "on" : "off" }
            let payload = ZeusSubcommandPayload(subcommand: "listen", fields: fields).encode()
            return (ZeusCommand(op: .stt, text: payload, speak: false, seconds: rawSeconds), rawSeconds + 120)

        case "zeus_transcribe_file":
            guard let path = str("path") else { return nil }
            var fields: [String: String] = ["path": DebugAudioPath.resolve(path)]
            if let engine = str("engine") { fields["engine"] = engine }
            if let language = str("language") { fields["language"] = language }
            if let smart = flag("smart") { fields["smart"] = smart ? "on" : "off" }
            if let diarize = flag("diarize") { fields["diarize"] = diarize ? "on" : "off" }
            let payload = ZeusSubcommandPayload(subcommand: "file", fields: fields).encode()
            return (ZeusCommand(op: .stt, text: payload, speak: false), 180)

        case "zeus_stt_config":
            let action = (str("action") ?? "status").lowercased()
            if action == "status" {
                return (ZeusCommand(op: .stt, text: "status"), 10)
            }
            if action == "download" {
                var fields: [String: String] = [:]
                if let engine = str("engine") { fields["engine"] = engine }
                return (ZeusCommand(op: .stt, text: ZeusSubcommandPayload(subcommand: "download", fields: fields).encode(), speak: false), 600)
            }
            guard action == "set" else { return nil }
            var fields: [String: String] = [:]
            if let engine = str("engine") { fields["engine"] = engine }
            if let language = str("language") { fields["language"] = language }
            if let forVoice = flag("for_voice") { fields["for-voice"] = forVoice ? "on" : "off" }
            if let smart = flag("smart") { fields["smart"] = smart ? "on" : "off" }
            guard !fields.isEmpty else { return nil }
            return (ZeusCommand(op: .stt, text: ZeusSubcommandPayload(subcommand: "set", fields: fields).encode()), 15)

        case "zeus_utility":
            guard let action = str("action")?.lowercased() else { return nil }
            var fields: [String: String] = [:]
            if let value = str("value") { fields["value"] = value }
            let payload = ZeusSubcommandPayload(subcommand: action, fields: fields).encode()
            return (ZeusCommand(op: .utility, text: payload), 45)

        case "zeus_todo":
            guard let action = str("action")?.lowercased(),
                  ["list", "add", "done", "remove"].contains(action) else { return nil }
            let target = str("text")
            if action != "list", target == nil { return nil }
            let text = target.map { "\(action) \($0)" } ?? action
            return (ZeusCommand(op: .todo, text: text), 15)

        case "zeus_tasks":
            let action = (str("action") ?? "list").lowercased()
            if action == "list" { return (ZeusCommand(op: .tasks), 10) }
            if action == "cancel", let target = str("target") {
                return (ZeusCommand(op: .cancel, text: target), 15)
            }
            return nil

        case "zeus_research":
            guard let question = str("question") else { return nil }
            let deep = flag("deep") ?? false
            let speak = flag("speak") ?? false
            return (ZeusCommand(op: .research, text: question, deep: deep, speak: speak), deep ? 600 : 240)

        case "zeus_browse":
            let mode = str("mode")?.lowercased()
            if let mode, !["ask", "act", "dev"].contains(mode) { return nil }
            let plan = flag("plan") ?? false
            let continueRun = flag("continue_run") ?? false
            let workflow = str("workflow")
            let saveWorkflow = str("save_workflow")
            let goal = str("goal")
            guard goal != nil || continueRun || workflow != nil else { return nil }
            let separate = flag("separate") ?? false
            let speak = flag("speak") ?? false
            return (ZeusCommand(op: .browse, text: goal, speak: speak, separate: separate,
                                browseMode: mode, browsePlan: plan, browseContinue: continueRun,
                                browseWorkflow: workflow, browseSaveWorkflow: saveWorkflow), 1_200)

        default:
            return nil
        }
    }

    // MARK: Tool Catalog

    public static let tools: [JSONValue] = [
        tool(
            "zeus_status",
            "Inspect running Zeus state: active brain, TTS voice & Gemini 3.8 settings, STT engine, permissions, wake word, and running tasks.",
            properties: [:], required: [], readOnly: true
        ),
        tool(
            "zeus_speak",
            "Speak text aloud through Zeus's active speaker chain (supports optional Gemini 3.8 voice, model, tone, pace, accent, style, and inline vocal tags).",
            properties: [
                "text": strProp("Text to speak aloud."),
                "provider": strProp("Optional provider override (kokoro, chatterbox, elevenlabs, openai, gemini, google-cloud)."),
                "voice": strProp("Optional voice ID or name (e.g. Kore, Puck, Zephyr, or custom voice_...)."),
                "model": strProp("Optional Gemini TTS model (flash-lite or flash)."),
                "tone": strProp("Optional Gemini 3.8 delivery tone (auto, calm, warm, crisp, playful, whispered, authoritative, reflective, energetic)."),
                "pace": strProp("Optional Gemini 3.8 delivery pace (auto, slower, measured, brisk)."),
                "accent": strProp("Optional accent or dialect (e.g. British, Australian)."),
                "style": strProp("Optional free-form delivery direction (sent in speech_metadata.style, never spoken)."),
                "inline_tags": boolProp("Allow Gemini 3.8 inline vocal tags such as <sigh> or <short pause>."),
            ],
            required: ["text"], readOnly: false
        ),
        tool(
            "zeus_stop",
            "Immediately stop Zeus's active speech playback or Gemini Live voice output.",
            properties: [:], required: [], readOnly: false
        ),
        tool(
            "zeus_voice_config",
            "Read or update Zeus TTS configuration (provider, auto/manual, voice, OpenAI Live & Gemini 3.8 model/factors) or render TTS to a WAV file.",
            properties: [
                "action": strProp("One of: status, set, render."),
                "provider": strProp("auto, kokoro, chatterbox, elevenlabs, openai, gemini, google-cloud."),
                "auto": boolProp("Enable or disable automatic local-first TTS routing."),
                "voice": strProp("Voice ID/name to select."),
                "voice_label": strProp("Optional display name for custom Gemini voice IDs."),
                "model": strProp("Gemini TTS model: flash-lite or flash."),
                "tone": strProp("Gemini 3.8 tone: auto, calm, warm, crisp, playful, whispered, authoritative, reflective, energetic."),
                "pace": strProp("Gemini 3.8 pace: auto, slower, measured, brisk."),
                "accent": strProp("Gemini 3.8 accent/dialect."),
                "style": strProp("Gemini 3.8 custom delivery direction."),
                "inline_tags": boolProp("Allow Gemini 3.8 inline vocal tags such as <sigh> or <short pause>."),
                "live_provider": strProp("Live voice provider: openai or gemini."),
                "live_model": strProp("Live model: realtime-2.1, realtime-2.1-mini, realtime, live, or live-thinking."),
                "live_voice": strProp("OpenAI Live voice name (e.g. ash, coral, ballad, verse, alloy)."),
                "live_kokoro": boolProp("Route OpenAI Live replies through local Kokoro TTS."),
                "text": strProp("For action=render: text to synthesize."),
                "output_path": strProp("For action=render: destination .wav file path inside Zeus caches, $TMPDIR, or approved output dir."),
            ],
            required: ["action"], readOnly: false
        ),
        tool(
            "zeus_voice_studio",
            "Manage Gemini 3.8 voices via /v1beta/voices: list custom voices, search Extended Voice Library, design a voice from a prompt, remix the current voice, select, or delete.",
            properties: [
                "action": strProp("One of: list, search, design, remix, use, delete."),
                "query": strProp("For search: keyword query."),
                "gender": strProp("For search: optional gender filter (female, male, neutral)."),
                "pitch": strProp("For search: optional pitch filter (low, medium, high)."),
                "name": strProp("For design/remix: optional custom display name."),
                "prompt": strProp("For design: voice trait prompt (age, timbre, accent)."),
                "instruction": strProp("For remix: adjustment instruction for the current voice."),
                "voice_id": strProp("For use/delete: voice ID (prebuilt or voice_...)."),
                "display_name": strProp("For use: optional friendly display name."),
            ],
            required: ["action"], readOnly: false, destructive: true
        ),
        tool(
            "zeus_voice_live",
            "Start, stop, inspect, or send a text turn to Zeus's OpenAI Live or Gemini 3.8 Live bidirectional audio session.",
            properties: [
                "action": strProp("One of: status, start, stop, send."),
                "provider": strProp("Optional live provider override: openai or gemini."),
                "text": strProp("For action=send: text message to speak/ask in the live session."),
                "model": strProp("Optional model override: realtime-2.1, realtime-2.1-mini, realtime, live, or live-thinking."),
                "voice": strProp("Optional OpenAI Live or Gemini Live voice name."),
                "kokoro": boolProp("For OpenAI Live: speak replies with local Kokoro TTS."),
                "system_instruction": strProp("Optional system instruction when starting a live session."),
            ],
            required: ["action"], readOnly: false
        ),
        tool(
            "zeus_settings",
            "List, read, or update Zeus's non-privileged routing, voice, and dictation settings.",
            properties: [
                "action": strProp("One of: list, get, set."),
                "key": strProp("For get/set: setting key (e.g. router.quickAnswer, voice.provider, dictation.engine)."),
                "value": strProp("For set: new value for the setting."),
            ],
            required: ["action"], readOnly: false
        ),
        tool(
            "zeus_listen_stt",
            "Capture speech from the Mac microphone via Zeus and return only the transcribed text (pure voice-to-text, no brain turn or paste).",
            properties: [
                "seconds": numProp("Duration in seconds to listen (default 6, max 120)."),
                "engine": strProp("Optional STT engine override (parakeet, parakeet-ultra, cohere-transcribe-2-nano, cohere-transcribe-2, cohere-cloud, whisperkit, apple, apple-analyzer, gemini, openai, elevenlabs)."),
                "language": strProp("Optional BCP-47 language code (e.g. en, fr, es) or auto."),
                "smart": boolProp("For Gemini 3.5 Transcribe: true for smart cleanup, false for verbatim."),
            ],
            required: [], readOnly: false
        ),
        tool(
            "zeus_transcribe_file",
            "Transcribe a local audio file (WAV/M4A/MP3) using Zeus's STT engine (Cohere Transcribe 2, Parakeet, WhisperKit, Apple, or Gemini 3.5 Transcribe) and return the transcript.",
            properties: [
                "path": strProp("Absolute path to the audio file."),
                "engine": strProp("Optional STT engine override (cohere-transcribe-2-nano, cohere-transcribe-2, cohere-cloud, gemini, parakeet, whisperkit, apple, openai, elevenlabs)."),
                "language": strProp("Optional language code or auto."),
                "smart": boolProp("For Gemini 3.5 Transcribe: true for smart cleanup, false for verbatim."),
                "diarize": boolProp("For Gemini 3.5 Transcribe: include speaker labels when available."),
            ],
            required: ["path"], readOnly: true
        ),
        tool(
            "zeus_stt_config",
            "Read, configure, or download local models for Zeus's Speech-to-Text (dictation & voice input) engine, language, voice-turn routing, and Gemini 3.5 Transcribe smart cleanup.",
            properties: [
                "action": strProp("One of: status, set, download."),
                "engine": strProp("STT engine: parakeet, parakeet-ultra, cohere-transcribe-2-nano, cohere-transcribe-2, cohere-cloud, whisperkit, whisper, apple-analyzer, apple, faster-whisper, gemini, openai, elevenlabs."),
                "language": strProp("Language code (auto, en, fr, de, es, ...)."),
                "for_voice": boolProp("Use the selected dictation engine for voice turns as well."),
                "smart": boolProp("Enable Gemini 3.5 Transcribe smart cleanup."),
            ],
            required: ["action"], readOnly: false
        ),
        tool(
            "zeus_ask",
            "Send a full natural-language request to Zeus (uses Zeus's brain, fast actions, and Mac controls).",
            properties: [
                "text": strProp("The request for Zeus."),
                "deep": boolProp("Use deeper reasoning model/tier."),
                "speak": boolProp("Speak Zeus's reply aloud (default false for MCP callers)."),
            ],
            required: ["text"], readOnly: false
        ),
        tool(
            "zeus_utility",
            "Trigger a Zeus Mac utility or notch action (list, dark-mode, hidden-files, desktop-icons, mute, mic-mute, keep-awake, scratchpad, radial, cleaning-lock, quit-all, command-bar, color-pick, ocr, camera-preview, fill-window, ports, brightness, notch).",
            properties: [
                "action": strProp("Utility action name, or 'list' to inspect supported actions."),
                "value": strProp("Optional argument (e.g. brightness 0-100, notch open|close|tab <name>, keep-awake on|off)."),
            ],
            required: ["action"], readOnly: false, destructive: true
        ),
        tool(
            "zeus_todo",
            "Manage Zeus's todos (list, add, done, remove).",
            properties: [
                "action": strProp("One of: list, add, done, remove."),
                "text": strProp("Todo text (for add) or item number/words (for done/remove)."),
            ],
            required: ["action"], readOnly: false
        ),
        tool(
            "zeus_tasks",
            "List recent/running Zeus tasks or cancel a running task by ID or 'all'.",
            properties: [
                "action": strProp("One of: list, cancel."),
                "target": strProp("For action=cancel: task ID prefix or 'all'."),
            ],
            required: [], readOnly: false
        ),
        tool(
            "zeus_research",
            "Run Zeus's web research workflow and save a report.",
            properties: [
                "question": strProp("Research question."),
                "deep": boolProp("Run deep multi-source research."),
                "speak": boolProp("Speak summary aloud when complete."),
            ],
            required: ["question"], readOnly: false
        ),
        tool(
            "zeus_browse",
            "Run Zeus's browser agent step-by-step on a web goal (supports Ask/Act/Dev modes, plan approval, step-limit continuation, and value-free saved workflows).",
            properties: [
                "goal": strProp("Web task goal (optional if continue_run or workflow is provided; supports leading /ask, /act, /dev, /plan directives)."),
                "separate": boolProp("Use isolated browser-use browser instead of Chrome."),
                "speak": boolProp("Speak summary aloud when complete."),
                "mode": strProp("Optional mode override: ask (read-only), act, or dev (enables read-only page inspection)."),
                "plan": boolProp("Draft and approve a step plan before mutating the page."),
                "continue_run": boolProp("Resume the previous browser run that stopped at its step limit."),
                "workflow": strProp("Run a saved value-free workflow by name."),
                "save_workflow": strProp("Save the completed run as a scrubbed value-free workflow with this name."),
            ],
            required: [], readOnly: false
        ),
    ]

    private static func strProp(_ description: String) -> JSONValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolProp(_ description: String) -> JSONValue {
        .object(["type": .string("boolean"), "description": .string(description)])
    }

    private static func numProp(_ description: String) -> JSONValue {
        .object(["type": .string("number"), "description": .string(description)])
    }

    private static func tool(
        _ name: String,
        _ description: String,
        properties: [String: JSONValue],
        required: [String],
        readOnly: Bool,
        destructive: Bool = false
    ) -> JSONValue {
        .object([
            "name": .string(name),
            "description": .string(description),
            "inputSchema": .object([
                "type": .string("object"),
                "additionalProperties": .bool(false),
                "properties": .object(properties),
                "required": .array(required.map(JSONValue.string)),
            ]),
            "annotations": .object([
                "readOnlyHint": .bool(readOnly),
                "destructiveHint": .bool(destructive),
                "idempotentHint": .bool(readOnly),
                "openWorldHint": .bool(false),
            ]),
        ])
    }

    private static func replyJSON(_ reply: ZeusCommandReply) -> JSONValue {
        var obj: [String: JSONValue] = [
            "ok": .bool(reply.ok),
            "text": .string(reply.text),
        ]
        if !reply.status.isEmpty {
            obj["status"] = .object(reply.status.mapValues(JSONValue.string))
        }
        if !reply.actions.isEmpty {
            obj["actions"] = .array(reply.actions.map(JSONValue.string))
        }
        if !reply.problems.isEmpty {
            obj["problems"] = .array(reply.problems.map(JSONValue.string))
        }
        if !reply.tasks.isEmpty {
            obj["tasks"] = .array(reply.tasks.map { task in
                .object([
                    "id": .string(task.id),
                    "op": .string(task.op),
                    "text": .string(task.text),
                    "state": .string(task.state),
                ])
            })
        }
        return .object(obj)
    }

    private func toolTextResult(_ value: JSONValue, isError: Bool) -> JSONValue {
        .object([
            "content": .array([.object(["type": .string("text"), "text": .string(String(decoding: encoded(value), as: UTF8.self))])]),
            "isError": .bool(isError),
        ])
    }

    private func response(id: JSONValue, result: JSONValue) -> Data {
        encoded(.object(["jsonrpc": .string("2.0"), "id": id, "result": result])) + Data([0x0A])
    }

    private func rpcError(id: JSONValue, code: Int, message: String) -> Data {
        encoded(.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(["code": .number(Double(code)), "message": .string(message)]),
        ])) + Data([0x0A])
    }

    private func encoded(_ value: JSONValue) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)) ?? Data("null".utf8)
    }
}

/// Entrypoint for `zeus mcp`: runs a newline-delimited stdio JSON-RPC 2.0 MCP server
/// forwarding each tool call over `ZeusPaths.socket` to the running Zeus app.
public enum ZeusControlMCPCommand {
    public static func run(socketPath: String = ZeusPaths.socket.path,
                           environment: [String: String] = ProcessInfo.processInfo.environment) -> Int32 {
        let isInternal = environment["ZEUS_INTERNAL"] == "1"
        var server = ZeusControlMCPServer(internalTurn: isInternal) { command, timeout in
            guard let payload = try? JSONEncoder().encode(command) else {
                return ZeusCommandReply(id: command.id, ok: false, text: "Could not encode Zeus command.")
            }
            guard let data = UnixSocket.request(path: socketPath, payload: payload, expectReply: true, timeout: timeout),
                  !data.isEmpty else {
                return ZeusCommandReply(id: command.id, ok: false, text: "Zeus is not answering on \(socketPath). Open Zeus and try again.")
            }
            guard let reply = try? JSONDecoder().decode(ZeusCommandReply.self, from: data) else {
                return ZeusCommandReply(id: command.id, ok: false, text: "Zeus returned an unreadable reply.")
            }
            return reply
        }

        var pending = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = read(STDIN_FILENO, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { return 1 }
            if count == 0 { break }
            pending.append(contentsOf: buffer.prefix(count))
            guard pending.count <= 4 * 1024 * 1024 else { return 2 }
            while let newline = pending.firstIndex(of: 0x0A) {
                let rawLine = Data(pending[..<newline])
                pending.removeSubrange(...newline)
                let trimmed = String(decoding: rawLine, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, let reply = server.handle(Data(trimmed.utf8)) {
                    do {
                        try FileHandle.standardOutput.write(contentsOf: reply)
                    } catch {
                        return 1
                    }
                }
            }
        }
        return pending.isEmpty ? 0 : 2
    }
}
