import Foundation
import Testing
@testable import ZeusCore

@Suite("Pocket Jarvis: Gemini CLI, voice, STT, and MCP control")
struct GeminiPocketJarvisTests {
    // MARK: - Subcommand Payload Codec

    @Test func payloadRoundTripPreservesSpacesAndSpecialCharacters() {
        let original = ZeusSubcommandPayload(
            subcommand: "Speak",
            fields: [
                "text": "Good morning, Tony! Ready for takeoff?",
                "style": "close mic, slight smile, calm cadence",
                "accent": "British",
                "path": "/Users/tony/Voice Notes/meeting 01 (final).wav",
            ]
        )
        let encoded = original.encode()
        #expect(encoded.hasPrefix("speak {"))
        let decoded = ZeusSubcommandPayload.decode(encoded)
        #expect(decoded == original)
    }

    @Test func payloadDecodeFallsBackToPlainArgument() {
        let plain = ZeusSubcommandPayload.decode("brightness 75")
        #expect(plain.subcommand == "brightness")
        #expect(plain.fields["arg"] == "75")

        let bare = ZeusSubcommandPayload.decode("status")
        #expect(bare.subcommand == "status")
        #expect(bare.fields.isEmpty)
    }

    @Test func payloadFromCLITokensPreservesMultiWordFlagsAndPositionals() {
        let payload = ZeusSubcommandPayload.fromCLITokens(
            ["speak", "Hello", "Tony", "--tone", "playful", "--style", "dry, close mic", "--inline-tags"],
            positionalKey: "text"
        )
        #expect(payload.subcommand == "speak")
        #expect(payload.fields["text"] == "Hello Tony")
        #expect(payload.fields["tone"] == "playful")
        #expect(payload.fields["style"] == "dry, close mic")
        #expect(payload.fields["inline-tags"] == "true")
    }

    // MARK: - ZeusCLI Parsing

    @Test func cliParsesStopVoiceSTTUtilityAndSettings() throws {
        let stop = try ZeusCLI.parse(["stop"])
        let stopCmd = try #require(stop.command)
        #expect(stopCmd.op == .stop)
        #expect(stopCmd.text == nil)

        let voiceSet = try ZeusCLI.parse([
            "voice", "set", "--provider", "gemini", "--voice", "Kore",
            "--tone", "playful", "--pace", "brisk", "--accent", "British",
            "--style", "close mic, warm", "--inline-tags", "on",
        ])
        let voiceSetCmd = try #require(voiceSet.command)
        #expect(voiceSetCmd.op == .voice)
        let voicePayload = ZeusSubcommandPayload.decode(try #require(voiceSetCmd.text))
        #expect(voicePayload.subcommand == "set")
        #expect(voicePayload.fields["provider"] == "gemini")
        #expect(voicePayload.fields["voice"] == "Kore")
        #expect(voicePayload.fields["tone"] == "playful")
        #expect(voicePayload.fields["pace"] == "brisk")
        #expect(voicePayload.fields["accent"] == "British")
        #expect(voicePayload.fields["style"] == "close mic, warm")
        #expect(voicePayload.fields["inline-tags"] == "on")

        let voiceStudio = try ZeusCLI.parse([
            "voice", "studio", "design", "--name", "Jarvis", "--prompt", "Warm British baritone",
        ])
        let voiceStudioCmd = try #require(voiceStudio.command)
        let studioPayload = ZeusSubcommandPayload.decode(try #require(voiceStudioCmd.text))
        #expect(studioPayload.subcommand == "studio")
        #expect(studioPayload.fields["action"] == "design")
        #expect(studioPayload.fields["name"] == "Jarvis")
        #expect(studioPayload.fields["prompt"] == "Warm British baritone")

        let sttListen = try ZeusCLI.parse(["stt", "listen", "--seconds", "9", "--engine", "gemini", "--smart", "on"])
        let sttListenCmd = try #require(sttListen.command)
        #expect(sttListenCmd.op == .stt)
        #expect(sttListenCmd.seconds == 9)
        let sttListenPayload = ZeusSubcommandPayload.decode(try #require(sttListenCmd.text))
        #expect(sttListenPayload.subcommand == "listen")
        #expect(sttListenPayload.fields["engine"] == "gemini")
        #expect(sttListenPayload.fields["smart"] == "on")

        let sttFile = try ZeusCLI.parse(["stt", "file", "/tmp/my clip.wav", "--engine", "gemini", "--diarize", "on"])
        let sttFileCmd = try #require(sttFile.command)
        let sttFilePayload = ZeusSubcommandPayload.decode(try #require(sttFileCmd.text))
        #expect(sttFilePayload.subcommand == "file")
        #expect(sttFilePayload.fields["path"] == "/tmp/my clip.wav")
        #expect(sttFilePayload.fields["diarize"] == "on")

        let sttDownloadDefault = try ZeusCLI.parse(["stt", "download"])
        #expect(sttDownloadDefault.timeout == 600)
        let sttDownloadDefaultCmd = try #require(sttDownloadDefault.command)
        #expect(sttDownloadDefaultCmd.op == .stt)
        let sttDownloadDefaultPayload = ZeusSubcommandPayload.decode(try #require(sttDownloadDefaultCmd.text))
        #expect(sttDownloadDefaultPayload.subcommand == "download")
        #expect(sttDownloadDefaultPayload.fields["engine"] == nil)

        let sttDownloadNamed = try ZeusCLI.parse(["stt", "download", "whisperkit"])
        #expect(sttDownloadNamed.timeout == 600)
        let sttDownloadNamedPayload = ZeusSubcommandPayload.decode(try #require(sttDownloadNamed.command?.text))
        #expect(sttDownloadNamedPayload.subcommand == "download")
        #expect(sttDownloadNamedPayload.fields["engine"] == "whisperkit")

        let util = try ZeusCLI.parse(["utility", "brightness", "70"])
        let utilCmd = try #require(util.command)
        #expect(utilCmd.op == .utility)
        let utilPayload = ZeusSubcommandPayload.decode(try #require(utilCmd.text))
        #expect(utilPayload.subcommand == "brightness")
        #expect(utilPayload.fields["value"] == "70")

        let setting = try ZeusCLI.parse(["settings", "set", "router.quickAnswer", "gemini"])
        let settingCmd = try #require(setting.command)
        #expect(settingCmd.op == .settings)
        let settingPayload = ZeusSubcommandPayload.decode(try #require(settingCmd.text))
        #expect(settingPayload.subcommand == "set")
        #expect(settingPayload.fields["key"] == "router.quickAnswer")
        #expect(settingPayload.fields["value"] == "gemini")
    }

    @Test func cliRejectsMalformedPocketJarvisInvocations() {
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["stop", "now"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["voice", "bogus"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["stt", "file"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["stt", "bogus"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["utility"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["settings", "get"]) }
        #expect(throws: ZeusCLIError.self) { _ = try ZeusCLI.parse(["settings", "set", "router.quickAnswer"]) }
    }

    // MARK: - CLIGate Security Policy

    @Test func cliGateProtectsSensitiveVoiceSTTUtilityAndSettingsOps() {
        #expect(!CLIGate.isSensitive(op: .stop, debugSubcommand: "", argument: ""))
        #expect(!CLIGate.isSensitive(op: .voice, debugSubcommand: "status", argument: ""))
        #expect(CLIGate.isSensitive(op: .voice, debugSubcommand: "set", argument: ""))
        #expect(CLIGate.isSensitive(op: .voice, debugSubcommand: "speak", argument: ""))
        #expect(CLIGate.isSensitive(op: .voice, debugSubcommand: "render", argument: ""))
        #expect(CLIGate.isSensitive(op: .voice, debugSubcommand: "studio", argument: ""))
        #expect(CLIGate.isSensitive(op: .voice, debugSubcommand: "live", argument: ""))

        #expect(!CLIGate.isSensitive(op: .stt, debugSubcommand: "status", argument: ""))
        #expect(CLIGate.isSensitive(op: .stt, debugSubcommand: "listen", argument: ""))
        #expect(CLIGate.isSensitive(op: .stt, debugSubcommand: "file", argument: ""))
        #expect(CLIGate.isSensitive(op: .stt, debugSubcommand: "set", argument: ""))
        #expect(CLIGate.isSensitive(op: .stt, debugSubcommand: "download", argument: ""))

        #expect(!CLIGate.isSensitive(op: .utility, debugSubcommand: "list", argument: ""))
        #expect(CLIGate.isSensitive(op: .utility, debugSubcommand: "dark-mode", argument: ""))
        #expect(CLIGate.isSensitive(op: .utility, debugSubcommand: "ocr", argument: ""))
        #expect(CLIGate.isSensitive(op: .settings, debugSubcommand: "list", argument: ""))
        #expect(CLIGate.isSensitive(op: .settings, debugSubcommand: "set", argument: ""))

        // Capture cue fires only for real mic/audio/screen/camera capture subcommands.
        #expect(CLIGate.startsCapture(op: .stt, debugSubcommand: "listen"))
        #expect(CLIGate.startsCapture(op: .stt, debugSubcommand: "file"))
        #expect(!CLIGate.startsCapture(op: .stt, debugSubcommand: "status"))
        #expect(!CLIGate.startsCapture(op: .stt, debugSubcommand: "set"))
        #expect(!CLIGate.startsCapture(op: .stt, debugSubcommand: "download"))
        #expect(CLIGate.startsCapture(op: .voice, debugSubcommand: "live"))
        #expect(!CLIGate.startsCapture(op: .voice, debugSubcommand: "speak"))
        #expect(CLIGate.startsCapture(op: .utility, debugSubcommand: "ocr"))
        #expect(CLIGate.startsCapture(op: .utility, debugSubcommand: "camera-preview"))
        #expect(!CLIGate.startsCapture(op: .utility, debugSubcommand: "dark-mode"))
    }

    // MARK: - ZeusControlMCPServer

    private func jsonLine(_ value: JSONValue) throws -> Data {
        try JSONEncoder().encode(value)
    }

    private func decodeJSON(_ data: Data) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: data)
    }

    private func handshake(_ server: inout ZeusControlMCPServer, protocolVersion: String = MCPCodec.protocolVersion) throws {
        let initReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(1),
            "method": .string("initialize"),
            "params": .object(["protocolVersion": .string(protocolVersion)]),
        ]))
        let initRaw = server.handle(initReq)
        let initData = try #require(initRaw)
        let initResp = try decodeJSON(initData)
        #expect(initResp["result"]?["serverInfo"]?["name"]?.stringValue == "zeus")
        #expect(initResp["result"]?["protocolVersion"]?.stringValue == protocolVersion)

        let readyNotif = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "method": .string("notifications/initialized"),
        ]))
        let notifRaw = server.handle(readyNotif)
        #expect(notifRaw == nil)
    }

    @Test func mcpServerEnforcesHandshakeAndListsAll15PocketJarvisTools() throws {
        var server = ZeusControlMCPServer(internalTurn: false) { cmd, _ in
            ZeusCommandReply(id: cmd.id, ok: true, text: "ok")
        }

        // Malformed JSON returns -32700; invalid JSON-RPC request preserves id with -32600.
        let badJSONRaw = server.handle(Data("{not-json".utf8))
        let badJSONResp = try decodeJSON(try #require(badJSONRaw))
        #expect(badJSONResp["error"]?["code"]?.numberValue == -32_700)

        let badReq = try jsonLine(.object(["jsonrpc": .string("2.0"), "id": .number(77)]))
        let badReqRaw = server.handle(badReq)
        let badReqResp = try decodeJSON(try #require(badReqRaw))
        #expect(badReqResp["error"]?["code"]?.numberValue == -32_600)
        #expect(badReqResp["id"]?.numberValue == 77)

        // Calling tools/list before handshake must return -32000.
        let earlyReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(0),
            "method": .string("tools/list"),
        ]))
        let earlyRaw = server.handle(earlyReq)
        let earlyResp = try decodeJSON(try #require(earlyRaw))
        #expect(earlyResp["error"]?["code"]?.numberValue == -32_000)

        // ping works even before ready.
        let pingReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(99),
            "method": .string("ping"),
        ]))
        let pingRaw = server.handle(pingReq)
        let pingResp = try decodeJSON(try #require(pingRaw))
        #expect(pingResp["error"] == nil)

        try handshake(&server, protocolVersion: "2024-11-05")

        let listReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(2),
            "method": .string("tools/list"),
        ]))
        let listRaw = server.handle(listReq)
        let listResp = try decodeJSON(try #require(listRaw))
        let tools = try #require(listResp["result"]?["tools"]?.arrayValue)
        let names = Set(tools.compactMap { $0["name"]?.stringValue })
        let expected: Set<String> = [
            "zeus_status", "zeus_speak", "zeus_stop", "zeus_voice_config",
            "zeus_voice_studio", "zeus_voice_live", "zeus_settings", "zeus_listen_stt",
            "zeus_transcribe_file", "zeus_stt_config", "zeus_ask",
            "zeus_utility", "zeus_todo", "zeus_tasks", "zeus_research", "zeus_browse",
        ]
        #expect(names == expected)
    }

    @Test func mcpServerMapsVoiceSTTAndUtilityToolCallsAccurately() throws {
        var seen: [ZeusCommand] = []
        var server = ZeusControlMCPServer(internalTurn: false) { cmd, _ in
            seen.append(cmd)
            return ZeusCommandReply(id: cmd.id, ok: true, text: "dispatched \(cmd.op.rawValue)")
        }
        try handshake(&server)

        // 1. Plain zeus_speak routes to .say
        let plainSpeak = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(10), "method": .string("tools/call"),
            "params": .object(["name": .string("zeus_speak"), "arguments": .object(["text": .string("Hello")])]),
        ]))
        let plainRaw = server.handle(plainSpeak)
        let plainResp = try decodeJSON(try #require(plainRaw))
        #expect(plainResp["result"]?["isError"]?.boolValue == false)
        #expect(seen.last?.op == .say)
        #expect(seen.last?.text == "Hello")

        // 2. Factor-rich zeus_speak routes to .voice speak with preserved fields
        let styledSpeak = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(11), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_speak"),
                "arguments": .object([
                    "text": .string("Standing by, sir."),
                    "voice": .string("Kore"),
                    "tone": .string("playful"),
                    "accent": .string("British"),
                    "inline_tags": .bool(true),
                ]),
            ]),
        ]))
        _ = server.handle(styledSpeak)
        #expect(seen.last?.op == .voice)
        let speakPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(speakPayload.subcommand == "speak")
        #expect(speakPayload.fields["voice"] == "Kore")
        #expect(speakPayload.fields["tone"] == "playful")
        #expect(speakPayload.fields["accent"] == "British")
        #expect(speakPayload.fields["inline-tags"] == "on")

        // 3. zeus_listen_stt captures pure STT with speak == false and rejects >120s
        let tooLongSTT = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(110), "method": .string("tools/call"),
            "params": .object(["name": .string("zeus_listen_stt"), "arguments": .object(["seconds": .number(200)])]),
        ]))
        let tooLongRaw = server.handle(tooLongSTT)
        let tooLongResp = try decodeJSON(try #require(tooLongRaw))
        #expect(tooLongResp["error"]?["code"]?.numberValue == -32_602)

        let sttReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(12), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_listen_stt"),
                "arguments": .object(["seconds": .number(7), "engine": .string("gemini"), "smart": .bool(true)]),
            ]),
        ]))
        _ = server.handle(sttReq)
        #expect(seen.last?.op == .stt)
        #expect(seen.last?.speak == false)
        #expect(seen.last?.seconds == 7)
        let sttPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(sttPayload.subcommand == "listen")
        #expect(sttPayload.fields["engine"] == "gemini")
        #expect(sttPayload.fields["smart"] == "on")

        // 4. zeus_transcribe_file preserves path & diarize flag
        let fileReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(13), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_transcribe_file"),
                "arguments": .object(["path": .string("/tmp/note with spaces.wav"), "diarize": .bool(true)]),
            ]),
        ]))
        _ = server.handle(fileReq)
        #expect(seen.last?.op == .stt)
        let filePayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(filePayload.subcommand == "file")
        #expect(filePayload.fields["path"] == "/tmp/note with spaces.wav")
        #expect(filePayload.fields["diarize"] == "on")

        // 5. zeus_ask defaults speak to false for MCP callers
        let askReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(14), "method": .string("tools/call"),
            "params": .object(["name": .string("zeus_ask"), "arguments": .object(["text": .string("what is my next meeting")])]),
        ]))
        _ = server.handle(askReq)
        #expect(seen.last?.op == .ask)
        #expect(seen.last?.speak == false)

        // 6. zeus_voice_config preserves OpenAI Live fields
        let liveCfgReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(15), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_voice_config"),
                "arguments": .object([
                    "action": .string("set"),
                    "live_provider": .string("openai"),
                    "live_voice": .string("ash"),
                    "live_kokoro": .bool(true),
                ]),
            ]),
        ]))
        _ = server.handle(liveCfgReq)
        #expect(seen.last?.op == .voice)
        let liveCfgPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(liveCfgPayload.subcommand == "set")
        #expect(liveCfgPayload.fields["live-provider"] == "openai")
        #expect(liveCfgPayload.fields["live-voice"] == "ash")
        #expect(liveCfgPayload.fields["live-kokoro"] == "on")

        // 7. zeus_voice_live passes provider and kokoro
        let liveStartReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(16), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_voice_live"),
                "arguments": .object([
                    "action": .string("start"),
                    "provider": .string("openai"),
                    "kokoro": .bool(true),
                ]),
            ]),
        ]))
        _ = server.handle(liveStartReq)
        #expect(seen.last?.op == .voice)
        let liveStartPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(liveStartPayload.subcommand == "live")
        #expect(liveStartPayload.fields["provider"] == "openai")
        #expect(liveStartPayload.fields["kokoro"] == "on")

        // 8. zeus_settings maps to .settings
        let settingsReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(17), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_settings"),
                "arguments": .object(["action": .string("set"), "key": .string("dictation.engine"), "value": .string("whisperkit")]),
            ]),
        ]))
        _ = server.handle(settingsReq)
        #expect(seen.last?.op == .settings)
        let settingsPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(settingsPayload.subcommand == "set")
        #expect(settingsPayload.fields["key"] == "dictation.engine")
        #expect(settingsPayload.fields["value"] == "whisperkit")

        // 9. zeus_stt_config download dispatches stt download with speak == false
        let sttDownloadReq = try jsonLine(.object([
            "jsonrpc": .string("2.0"), "id": .number(18), "method": .string("tools/call"),
            "params": .object([
                "name": .string("zeus_stt_config"),
                "arguments": .object(["action": .string("download"), "engine": .string("whisperkit")]),
            ]),
        ]))
        _ = server.handle(sttDownloadReq)
        #expect(seen.last?.op == .stt)
        #expect(seen.last?.speak == false)
        let sttDownloadPayload = ZeusSubcommandPayload.decode(try #require(seen.last?.text))
        #expect(sttDownloadPayload.subcommand == "download")
        #expect(sttDownloadPayload.fields["engine"] == "whisperkit")
    }

    @Test func mcpServerBlocksRecursionDuringInternalZeusTurns() throws {
        var transportCalls = 0
        var server = ZeusControlMCPServer(internalTurn: true) { cmd, _ in
            transportCalls += 1
            return ZeusCommandReply(id: cmd.id, ok: true, text: "should not run")
        }
        try handshake(&server)

        let req = try jsonLine(.object([
            "jsonrpc": .string("2.0"),
            "id": .number(5),
            "method": .string("tools/call"),
            "params": .object(["name": .string("zeus_status"), "arguments": .object([:])]),
        ]))
        let raw = server.handle(req)
        let resp = try decodeJSON(try #require(raw))
        #expect(transportCalls == 0)
        #expect(resp["result"]?["isError"]?.boolValue == true)
        let content = resp["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        #expect(content.contains("recursion"))
    }

    // MARK: - Gemini CLI ~/.gemini/settings.json MCP Registration

    @Test func agentHookConfigInstallsAndUninstallsGeminiMCPPreservingSiblings() {
        let existing: JSONValue = .object([
            "theme": .string("Default"),
            "mcpServers": .object([
                "other": .object(["command": .string("/usr/local/bin/other")]),
            ]),
        ])
        #expect(!AgentHookConfig.isGeminiMCPInstalled(in: existing))

        let installed = AgentHookConfig.installGeminiMCP(into: existing, zeusBinary: "/Applications/Zeus.app/Contents/Helpers/zeus")
        #expect(AgentHookConfig.isGeminiMCPInstalled(in: installed))
        #expect(installed["theme"]?.stringValue == "Default")
        #expect(installed["mcpServers"]?["other"]?["command"]?.stringValue == "/usr/local/bin/other")
        #expect(installed["mcpServers"]?["zeus"]?["command"]?.stringValue == "/Applications/Zeus.app/Contents/Helpers/zeus")
        #expect(installed["mcpServers"]?["zeus"]?["args"]?.arrayValue == [.string("mcp")])

        // Re-install updates path idempotently without disturbing siblings.
        let updated = AgentHookConfig.installGeminiMCP(into: installed, zeusBinary: "/Users/tony/Library/Application Support/Zeus/bin/zeus")
        #expect(updated["mcpServers"]?["zeus"]?["command"]?.stringValue == "/Users/tony/Library/Application Support/Zeus/bin/zeus")
        #expect(updated["mcpServers"]?["other"]?["command"]?.stringValue == "/usr/local/bin/other")

        // Uninstall removes zeus while keeping other server and theme.
        let removed = AgentHookConfig.uninstallGeminiMCP(from: updated)
        #expect(!AgentHookConfig.isGeminiMCPInstalled(in: removed))
        #expect(removed["mcpServers"]?["other"]?["command"]?.stringValue == "/usr/local/bin/other")
        #expect(removed["theme"]?.stringValue == "Default")

        // Removing the sole entry cleans up empty mcpServers cleanly.
        let cleanInstall = AgentHookConfig.installGeminiMCP(into: nil, zeusBinary: "/bin/zeus")
        let cleanUninstall = AgentHookConfig.uninstallGeminiMCP(from: cleanInstall)
        #expect(cleanUninstall["mcpServers"] == nil)
    }

    // MARK: - ~/.gemini/.env Key Parser

    @Test func aiConnectFlowParsesGeminiDotEnvAndRecognizesSignIn() {
        let dotEnv = Data("""
        # Gemini CLI config
        export GOOGLE_API_KEY="AIza-google-fallback"
        GEMINI_API_KEY='AIza-primary-key' # inline comment
        """.utf8)
        #expect(AIConnectFlow.geminiDotEnvAPIKey(from: dotEnv) == "AIza-primary-key")

        let googleOnly = Data("GOOGLE_API_KEY=AIza-google-only # trailing\n".utf8)
        #expect(AIConnectFlow.geminiDotEnvAPIKey(from: googleOnly) == "AIza-google-only")

        let empty = Data("# only comments\nGEMINI_API_KEY=\n".utf8)
        #expect(AIConnectFlow.geminiDotEnvAPIKey(from: empty) == nil)

        #expect(AIConnectFlow.geminiSignedIn(oauthCredentialsExist: false, settings: nil, environment: [:], dotEnv: dotEnv))
        #expect(!AIConnectFlow.geminiSignedIn(oauthCredentialsExist: false, settings: nil, environment: [:], dotEnv: empty))
    }
}
