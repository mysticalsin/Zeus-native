import AppKit
import Darwin
import Foundation
import ZeusCore

/// Pocket Jarvis handlers for `CommandCenter`: `stop`, `voice`, `stt`, `utility`, and safe `settings`.
/// Shared by both the terminal `zeus` CLI and the `zeus mcp` stdio server for Gemini CLI.
@MainActor
extension CommandCenter {
    func handleStop(id: String) -> ZeusCommandReply {
        let wasSpeaking = voice.isSpeaking
        let wasOpenAILive = OpenAILiveController.shared.isRunning
        let wasGeminiLive = GeminiLiveController.shared.isRunning
        let wasDesktopCopilot = DesktopCopilotAgent.shared.isRunning
        let wasLive = wasOpenAILive || wasGeminiLive
        voice.stopSpeaking()
        GeminiVoiceStudio.shared.stopAudio()
        VoicePreviewModel.shared.stop()
        if wasOpenAILive { OpenAILiveController.shared.stop() }
        if wasGeminiLive { GeminiLiveController.shared.stop() }
        if wasDesktopCopilot { DesktopCopilotAgent.shared.stop() }
        let msg: String
        if wasSpeaking || wasLive || wasDesktopCopilot {
            msg = wasDesktopCopilot && !wasSpeaking && !wasLive ? "Stopped Desktop Copilot." : "Stopped active speech."
        } else {
            msg = "Nothing was speaking."
        }
        return ZeusCommandReply(id: id, ok: true, text: msg)
    }

    // MARK: `zeus voice <status|set|speak|render|studio|live>`

    func handleVoice(id: String, rawText: String) async -> ZeusCommandReply {
        let payload = ZeusSubcommandPayload.decode(rawText)
        let settings = VoiceSettings.shared
        let f = payload.fields

        switch payload.subcommand {
        case "status", "":
            let statusMap = voiceStatusMap()
            let lines = statusMap.keys.sorted().map { "\($0): \(statusMap[$0] ?? "")" }.joined(separator: "\n")
            return ZeusCommandReply(id: id, ok: true, text: lines, status: statusMap)

        case "set":
            var changes: [String] = []
            if let autoVal = parseBoolFlag(f["auto"]) {
                settings.engineAuto = autoVal
                changes.append("auto=\(autoVal ? "on" : "off")")
            }
            if let providerRaw = f["provider"]?.lowercased(), !providerRaw.isEmpty {
                if providerRaw == "auto" || providerRaw == "automatic" {
                    settings.engineAuto = true
                    changes.append("provider=auto")
                } else if let provider = parseTTSProvider(providerRaw) {
                    settings.engineAuto = false
                    settings.ttsProvider = provider
                    changes.append("provider=\(provider.rawValue)")
                } else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown TTS provider '\(providerRaw)'. Use auto, kokoro, chatterbox, elevenlabs, openai, gemini, or google-cloud.")
                }
            }
            if let modelRaw = f["model"]?.lowercased(), !modelRaw.isEmpty {
                if let model = parseGeminiTTSModel(modelRaw) {
                    settings.geminiModel = model
                    changes.append("geminiModel=\(model.rawValue)")
                } else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown Gemini TTS model '\(modelRaw)'. Use flash-lite or flash.")
                }
            }
            if let voiceID = f["voice"]?.trimmingCharacters(in: .whitespacesAndNewlines), !voiceID.isEmpty {
                let label = f["voice-label"] ?? f["voice_label"]
                let explicitProvider = f["provider"]?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                let pinnedProvider: VoiceTTSProvider? = {
                    if let explicitProvider, !explicitProvider.isEmpty, explicitProvider != "auto", explicitProvider != "automatic" {
                        return parseTTSProvider(explicitProvider)
                    }
                    return settings.engineAuto ? nil : settings.ttsProvider
                }()
                let isGeminiCatalogVoice = GeminiVoiceCatalog.voices.contains(where: { $0.id.caseInsensitiveCompare(voiceID) == .orderedSame })
                    || GeminiVoiceCatalog.isCustomVoiceID(voiceID)
                if pinnedProvider == .elevenLabs {
                    let clean = ElevenLabsVoice.sanitizedVoiceID(voiceID)
                    guard !clean.isEmpty else {
                        return ZeusCommandReply(id: id, ok: false, text: "Invalid ElevenLabs voice ID '\(voiceID)'. Use ASCII letters, digits, '-' or '_'.")
                    }
                    settings.setElevenVoice(clean)
                    changes.append("elevenVoiceID=\(settings.elevenVoiceID)")
                } else if pinnedProvider == .googleCloud {
                    guard VoiceSpeakAllowlist.accepts(voiceID), voiceID != VoiceSpeakAllowlist.syntheticID else {
                        return ZeusCommandReply(id: id, ok: false, text: "Invalid Google Cloud voice ID '\(voiceID)'.")
                    }
                    settings.googleCloudVoice = voiceID
                    changes.append("googleCloudVoice=\(voiceID)")
                } else if pinnedProvider == .gemini || isGeminiCatalogVoice {
                    let canonical = GeminiVoiceCatalog.voices.first(where: { $0.id.caseInsensitiveCompare(voiceID) == .orderedSame })?.id ?? voiceID
                    settings.selectGeminiVoice(id: canonical, displayName: label)
                    changes.append("geminiVoice=\(canonical)")
                } else if pinnedProvider == .openAICompatible {
                    settings.openAIVoice = voiceID
                    changes.append("openAIVoice=\(voiceID)")
                } else if pinnedProvider == .kokoro {
                    settings.kokoroVoice = voiceID
                    changes.append("kokoroVoice=\(voiceID)")
                } else {
                    settings.selectGeminiVoice(id: voiceID, displayName: label)
                    changes.append("geminiVoice=\(voiceID)")
                }
            }
            var factors = settings.geminiFactors
            var factorsChanged = false
            if let toneRaw = f["tone"]?.lowercased(), !toneRaw.isEmpty {
                guard let tone = GeminiVoiceFactors.Tone(rawValue: toneRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown tone '\(toneRaw)'. Use: \(GeminiVoiceFactors.Tone.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                factors.tone = tone
                factorsChanged = true
                changes.append("tone=\(tone.rawValue)")
            }
            if let paceRaw = f["pace"]?.lowercased(), !paceRaw.isEmpty {
                guard let pace = GeminiVoiceFactors.Pace(rawValue: paceRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown pace '\(paceRaw)'. Use: \(GeminiVoiceFactors.Pace.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                factors.pace = pace
                factorsChanged = true
                changes.append("pace=\(pace.rawValue)")
            }
            if let accent = f["accent"] {
                factors.accent = accent == "clear" || accent == "none" ? "" : accent
                factorsChanged = true
                changes.append("accent=\(factors.accent.isEmpty ? "default" : factors.accent)")
            }
            if let style = f["style"] {
                factors.customStyle = style == "clear" || style == "none" ? "" : style
                factorsChanged = true
                changes.append("style=\(factors.customStyle.isEmpty ? "default" : factors.customStyle)")
            }
            if let inlineVal = parseBoolFlag(f["inline-tags"] ?? f["inline_tags"]) {
                factors.allowInlineVocalTags = inlineVal
                factorsChanged = true
                changes.append("inlineTags=\(inlineVal ? "on" : "off")")
            }
            if factorsChanged {
                settings.geminiFactors = factors
            }
            if let liveProviderRaw = (f["live-provider"] ?? f["live_provider"])?.lowercased(), !liveProviderRaw.isEmpty {
                guard let liveProvider = LiveVoiceProvider(rawValue: liveProviderRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown live provider '\(liveProviderRaw)'. Use openai or gemini.")
                }
                settings.liveProvider = liveProvider
                changes.append("liveProvider=\(liveProvider.rawValue)")
            }
            if let liveRaw = (f["live-model"] ?? f["live_model"])?.lowercased(), !liveRaw.isEmpty {
                if let openAIModel = parseOpenAILiveModel(liveRaw) {
                    settings.openAILiveModel = openAIModel
                    changes.append("openAILiveModel=\(openAIModel.rawValue)")
                } else if let geminiModel = parseGeminiLiveModel(liveRaw) {
                    settings.geminiLiveModel = geminiModel
                    changes.append("geminiLiveModel=\(geminiModel.rawValue)")
                } else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown live model '\(liveRaw)'. Use gpt-realtime-2.1, gpt-realtime-2.1-mini, gpt-realtime, live4, live, or live-thinking.")
                }
            }
            if let liveVoiceRaw = (f["live-voice"] ?? f["live_voice"])?.trimmingCharacters(in: .whitespacesAndNewlines), !liveVoiceRaw.isEmpty {
                guard OpenAILiveProtocol.validVoiceIDs.contains(liveVoiceRaw.lowercased()) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown OpenAI Live voice '\(liveVoiceRaw)'. Use: \(OpenAILiveProtocol.voices.map(\.id).joined(separator: ", ")).")
                }
                settings.openAILiveVoice = liveVoiceRaw.lowercased()
                changes.append("openAILiveVoice=\(settings.openAILiveVoice)")
            }
            if let liveKokoro = parseBoolFlag(f["live-kokoro"] ?? f["live_kokoro"]) {
                settings.openAILiveSpeakWithKokoro = liveKokoro
                changes.append("openAILiveKokoro=\(liveKokoro ? "on" : "off")")
            }
            guard !changes.isEmpty else {
                return ZeusCommandReply(id: id, ok: false, text: "Specify at least one voice option (--provider, --voice, --model, --tone, --pace, --accent, --style, --inline-tags, --live-provider, --live-model, --live-voice, --live-kokoro).")
            }
            return ZeusCommandReply(id: id, ok: true, text: "Updated voice: \(changes.joined(separator: ", ")).", status: voiceStatusMap())

        case "speak":
            let text = (f["text"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return ZeusCommandReply(id: id, ok: false, text: "Nothing to speak.") }
            if let providerRaw = f["provider"]?.lowercased(), !providerRaw.isEmpty, providerRaw != "auto" {
                guard let chosen = parseTTSProvider(providerRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown TTS provider '\(providerRaw)'. Use kokoro, chatterbox, elevenlabs, openai, gemini, or google-cloud.")
                }
                if chosen != .gemini {
                    let ok = await voice.speakWithProvider(text, provider: chosen)
                    return ZeusCommandReply(id: id, ok: ok, text: ok ? "Spoke with \(chosen.title)." : "\(chosen.title) could not play that line.")
                }
            }
            let hasGeminiOverrides = ["voice", "model", "tone", "pace", "accent", "style", "inline-tags", "inline_tags"].contains { f[$0] != nil }
                || f["provider"]?.lowercased() == "gemini"
            if hasGeminiOverrides {
                guard settings.geminiKeySaved else {
                    return ZeusCommandReply(id: id, ok: false, text: "Save a Gemini API key in Settings > Voice first.")
                }
                var factors = settings.geminiFactors
                if let toneRaw = f["tone"]?.lowercased(), !toneRaw.isEmpty {
                    guard let tone = GeminiVoiceFactors.Tone(rawValue: toneRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown tone '\(toneRaw)'. Use: \(GeminiVoiceFactors.Tone.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    factors.tone = tone
                }
                if let paceRaw = f["pace"]?.lowercased(), !paceRaw.isEmpty {
                    guard let pace = GeminiVoiceFactors.Pace(rawValue: paceRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown pace '\(paceRaw)'. Use: \(GeminiVoiceFactors.Pace.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    factors.pace = pace
                }
                if let accent = f["accent"] { factors.accent = accent }
                if let style = f["style"] { factors.customStyle = style }
                if let inlineVal = parseBoolFlag(f["inline-tags"] ?? f["inline_tags"]) { factors.allowInlineVocalTags = inlineVal }
                let model: GeminiTTSModel?
                if let modelRaw = f["model"]?.lowercased(), !modelRaw.isEmpty {
                    guard let parsed = parseGeminiTTSModel(modelRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown Gemini TTS model '\(modelRaw)'. Use flash-lite or flash.")
                    }
                    model = parsed
                } else {
                    model = nil
                }
                let voiceOverride = f["voice"]
                if let usedVoice = await voice.speakWithGeminiOverride(text, voice: voiceOverride, model: model, factors: factors) {
                    return ZeusCommandReply(id: id, ok: true, text: "Spoke with Gemini 3.8 (\(usedVoice)).")
                }
                return ZeusCommandReply(id: id, ok: false, text: "Gemini 3.8 TTS could not play that line.")
            }
            voice.sayAloud(text)
            return ZeusCommandReply(id: id, ok: true, text: "Speaking with \(voice.voiceDescription).")

        case "render":
            let text = (f["text"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return ZeusCommandReply(id: id, ok: false, text: "Provide text to render.") }
            let requestedOut = (f["out"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !requestedOut.isEmpty else { return ZeusCommandReply(id: id, ok: false, text: "Provide --out <path.wav>.") }
            var allowed = DebugOutputPath.allowedFolders(cachesDirectory: CLIAccess.cachesDirectory, environment: ProcessInfo.processInfo.environment)
            allowed.append(NSTemporaryDirectory())
            let validatedPath: String
            switch DebugOutputPath.validate(requestedOut, allowedFolders: allowed) {
            case .success(let resolved):
                validatedPath = resolved
            case .failure:
                return ZeusCommandReply(id: id, ok: false, text: "Rendered WAV must be inside Zeus's caches folder, $TMPDIR (\(NSTemporaryDirectory())), or \(DebugOutputPath.ownerFolderVariable).")
            }
            let destination = URL(fileURLWithPath: validatedPath)
            try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let explicitProvider = f["provider"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let useGemini: Bool
            if let explicitProvider, !explicitProvider.isEmpty, explicitProvider != "auto" {
                switch explicitProvider {
                case "gemini":
                    guard settings.geminiKeySaved else {
                        return ZeusCommandReply(id: id, ok: false, text: "Gemini API key is not saved. Save it in Settings > Voice first.")
                    }
                    useGemini = true
                case "local", "kokoro", "mac", "system":
                    useGemini = false
                default:
                    return ZeusCommandReply(id: id, ok: false, text: "Unsupported render provider '\(explicitProvider)'. Use auto, gemini, or local.")
                }
            } else {
                useGemini = (!settings.engineAuto && settings.ttsProvider == .gemini)
                    || ["voice", "model", "tone", "pace", "accent", "style", "inline-tags", "inline_tags"].contains { f[$0] != nil }
            }
            if useGemini, settings.geminiKeySaved {
                var factors = settings.geminiFactors
                if let toneRaw = f["tone"]?.lowercased(), !toneRaw.isEmpty {
                    guard let tone = GeminiVoiceFactors.Tone(rawValue: toneRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown tone '\(toneRaw)'. Use: \(GeminiVoiceFactors.Tone.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    factors.tone = tone
                }
                if let paceRaw = f["pace"]?.lowercased(), !paceRaw.isEmpty {
                    guard let pace = GeminiVoiceFactors.Pace(rawValue: paceRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown pace '\(paceRaw)'. Use: \(GeminiVoiceFactors.Pace.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    factors.pace = pace
                }
                if let accent = f["accent"] { factors.accent = accent }
                if let style = f["style"] { factors.customStyle = style }
                if let inlineVal = parseBoolFlag(f["inline-tags"] ?? f["inline_tags"]) { factors.allowInlineVocalTags = inlineVal }
                let model: GeminiTTSModel?
                if let modelRaw = f["model"]?.lowercased(), !modelRaw.isEmpty {
                    guard let parsed = parseGeminiTTSModel(modelRaw) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown Gemini TTS model '\(modelRaw)'. Use flash-lite or flash.")
                    }
                    model = parsed
                } else {
                    model = nil
                }
                guard let pcm = await GeminiTTSVoice.renderPCM(text, voice: f["voice"], model: model, factors: factors, session: Speaker.geminiSession) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Gemini 3.8 TTS render failed.")
                }
                do {
                    try GeminiTTSRequest.wav(fromPCM: pcm).write(to: destination, options: .atomic)
                    return ZeusCommandReply(id: id, ok: true, text: "Rendered WAV to \(destination.path)", actions: ["wav:\(destination.path)"])
                } catch {
                    return ZeusCommandReply(id: id, ok: false, text: "Could not write WAV: \(error.localizedDescription)")
                }
            }
            let ok = await voice.renderSpeechWAV(text, to: destination)
            return ZeusCommandReply(id: id, ok: ok, text: ok ? "Rendered WAV to \(destination.path)" : "Could not render WAV.", actions: ok ? ["wav:\(destination.path)"] : [])

        case "studio":
            return await handleVoiceStudio(id: id, fields: f)

        case "live":
            return handleVoiceLive(id: id, fields: f)

        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unknown voice subcommand '\(payload.subcommand)'. Use status, set, speak, render, studio, or live.")
        }
    }

    private func handleVoiceStudio(id: String, fields f: [String: String]) async -> ZeusCommandReply {
        let studio = GeminiVoiceStudio.shared
        let action = (f["action"] ?? f["arg0"] ?? "list").lowercased()
        switch action {
        case "list":
            switch await studio.listCustomVoicesAsync() {
            case .success(let voices):
                if voices.isEmpty { return ZeusCommandReply(id: id, ok: true, text: "No saved custom Gemini voices.") }
                let summary = voices.map { "\($0.id) | \($0.displayName) | \($0.summaryLine)" }.joined(separator: "\n")
                return ZeusCommandReply(id: id, ok: true, text: summary)
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        case "search":
            switch await studio.searchLibraryAsync(query: f["query"], gender: f["gender"], pitch: f["pitch"]) {
            case .success(let voices):
                if voices.isEmpty { return ZeusCommandReply(id: id, ok: true, text: "No voices matched.") }
                let summary = voices.map { "\($0.id) | \($0.displayName) | \($0.summaryLine)" }.joined(separator: "\n")
                return ZeusCommandReply(id: id, ok: true, text: summary)
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        case "design":
            let prompt = (f["prompt"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch await studio.designVoiceAsync(name: f["name"], prompt: prompt) {
            case .success(let voice):
                return ZeusCommandReply(id: id, ok: true, text: "Created \(voice.displayName) (\(voice.id)).")
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        case "remix":
            let instruction = (f["instruction"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch await studio.remixVoiceAsync(name: f["name"], instruction: instruction) {
            case .success(let voice):
                return ZeusCommandReply(id: id, ok: true, text: "Remixed \(voice.displayName) (\(voice.id)).")
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        case "use":
            let voiceID = (f["voice_id"] ?? f["voice-id"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !voiceID.isEmpty else { return ZeusCommandReply(id: id, ok: false, text: "Provide a voice ID to select.") }
            VoiceSettings.shared.selectGeminiVoice(id: voiceID, displayName: f["display_name"] ?? f["name"])
            VoiceSettings.shared.engineAuto = false
            VoiceSettings.shared.ttsProvider = .gemini
            return ZeusCommandReply(id: id, ok: true, text: "Selected Gemini voice \(VoiceSettings.shared.geminiVoiceDisplayName) (\(voiceID)).")
        case "delete":
            let voiceID = (f["voice_id"] ?? f["voice-id"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch await studio.deleteVoiceAsync(voiceID: voiceID) {
            case .success(let msg): return ZeusCommandReply(id: id, ok: true, text: msg)
            case .failure(let err): return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unknown voice studio action '\(action)'. Use list, search, design, remix, use, or delete.")
        }
    }

    private func handleVoiceLive(id: String, fields f: [String: String]) -> ZeusCommandReply {
        let action = (f["action"] ?? f["arg0"] ?? "status").lowercased()
        let rawProvider = (f["provider"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawModel = (f["model"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let provider: LiveVoiceProvider
        if !rawProvider.isEmpty {
            guard let parsed = LiveVoiceProvider(rawValue: rawProvider) else {
                return ZeusCommandReply(id: id, ok: false, text: "Unknown live provider '\(rawProvider)'. Use openai or gemini.")
            }
            provider = parsed
        } else if !rawModel.isEmpty {
            if parseOpenAILiveModel(rawModel) != nil {
                provider = .openAI
            } else if parseGeminiLiveModel(rawModel) != nil {
                provider = .gemini
            } else {
                return ZeusCommandReply(id: id, ok: false, text: "Unknown live model '\(rawModel)'. Use gpt-realtime-2.1, gpt-realtime-2.1-mini, gpt-realtime, live4, live, or live-thinking.")
            }
        } else if action != "start" {
            if OpenAILiveController.shared.isRunning && !GeminiLiveController.shared.isRunning {
                provider = .openAI
            } else if GeminiLiveController.shared.isRunning && !OpenAILiveController.shared.isRunning {
                provider = .gemini
            } else {
                provider = VoiceSettings.shared.liveProvider
            }
        } else {
            provider = VoiceSettings.shared.liveProvider
        }

        if provider == .gemini {
            let live = GeminiLiveController.shared
            switch action {
            case "status":
                let map: [String: String] = [
                    "provider": LiveVoiceProvider.gemini.rawValue,
                    "state": live.state.rawValue,
                    "status": live.statusMessage,
                    "model": live.activeModel.rawValue,
                    "voice": live.activeVoice,
                    "last input": live.lastInputTranscript,
                    "last output": live.lastOutputTranscript,
                ]
                return ZeusCommandReply(id: id, ok: true, text: live.statusMessage, status: map)
            case "start":
                guard VoicePermissions.mic == .authorized else {
                    return ZeusCommandReply(id: id, ok: false, text: "Microphone access is not granted. Enable microphone permission in System Settings first.")
                }
                let model: GeminiLiveProtocol.Model?
                if !rawModel.isEmpty {
                    guard let parsed = parseGeminiLiveModel(rawModel) else {
                        return ZeusCommandReply(id: id, ok: false, text: "Unknown Gemini Live model '\(rawModel)'. Use live4, live, or live-thinking.")
                    }
                    model = parsed
                } else {
                    model = nil
                }
                switch live.start(model: model, voice: f["voice"], systemInstruction: f["system"]) {
                case .success(let msg): return ZeusCommandReply(id: id, ok: true, text: msg)
                case .failure(let err): return ZeusCommandReply(id: id, ok: false, text: err.message)
                }
            case "stop":
                live.stop()
                return ZeusCommandReply(id: id, ok: true, text: "Gemini Live stopped.")
            case "send":
                let text = f["text"] ?? f["arg"] ?? ""
                switch live.sendText(text) {
                case .success(let msg): return ZeusCommandReply(id: id, ok: true, text: msg)
                case .failure(let err): return ZeusCommandReply(id: id, ok: false, text: err.message)
                }
            default:
                return ZeusCommandReply(id: id, ok: false, text: "Unknown voice live action '\(action)'. Use status, start, stop, or send.")
            }
        }

        let live = OpenAILiveController.shared
        switch action {
        case "status":
            let map: [String: String] = [
                "provider": LiveVoiceProvider.openAI.rawValue,
                "state": live.state.rawValue,
                "status": live.statusMessage,
                "model": live.activeModel.rawValue,
                "voice": live.activeVoice,
                "output mode": live.activeOutputMode.rawValue,
                "last input": live.lastInputTranscript,
                "last output": live.lastOutputTranscript,
            ]
            return ZeusCommandReply(id: id, ok: true, text: live.statusMessage, status: map)
        case "start":
            guard VoicePermissions.mic == .authorized else {
                return ZeusCommandReply(id: id, ok: false, text: "Microphone access is not granted. Enable microphone permission in System Settings first.")
            }
            let model: OpenAILiveProtocol.Model?
            if !rawModel.isEmpty {
                guard let parsed = parseOpenAILiveModel(rawModel) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown OpenAI Live model '\(rawModel)'. Use gpt-realtime-2.1, gpt-realtime-2.1-mini, or gpt-realtime.")
                }
                model = parsed
            } else {
                model = nil
            }
            let outputMode: OpenAILiveProtocol.OutputMode? = parseBoolFlag(f["kokoro"]).map { $0 ? .kokoro : .nativeAudio }
            switch live.start(model: model, voice: f["voice"], outputMode: outputMode, systemInstruction: f["system"]) {
            case .success(let msg): return ZeusCommandReply(id: id, ok: true, text: msg)
            case .failure(let err): return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        case "stop":
            live.stop()
            return ZeusCommandReply(id: id, ok: true, text: "OpenAI Live stopped.")
        case "send":
            let text = f["text"] ?? f["arg"] ?? ""
            switch live.sendText(text) {
            case .success(let msg): return ZeusCommandReply(id: id, ok: true, text: msg)
            case .failure(let err): return ZeusCommandReply(id: id, ok: false, text: err.message)
            }
        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unknown voice live action '\(action)'. Use status, start, stop, or send.")
        }
    }

    // MARK: `zeus stt <status|listen|file|set|download>`

    func handleSTT(id: String, rawText: String, seconds: Double?) async -> ZeusCommandReply {
        let payload = ZeusSubcommandPayload.decode(rawText)
        let f = payload.fields
        let dSettings = DictationSettings.shared
        let controller = DictationHub.shared.controller

        switch payload.subcommand {
        case "status", "":
            let statusMap = sttStatusMap()
            let lines = statusMap.keys.sorted().map { "\($0): \(statusMap[$0] ?? "")" }.joined(separator: "\n")
            return ZeusCommandReply(id: id, ok: true, text: lines, status: statusMap)

        case "set":
            var changes: [String] = []
            if let engineRaw = f["engine"]?.lowercased(), !engineRaw.isEmpty {
                guard let kind = parseSTTEngine(engineRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown STT engine '\(engineRaw)'. Use: \(TranscriptionEngineKind.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                dSettings.engine = kind
                changes.append("engine=\(kind.rawValue)")
            }
            if let langRaw = f["language"]?.trimmingCharacters(in: .whitespacesAndNewlines), !langRaw.isEmpty {
                guard let lang = parseDictationLanguage(langRaw) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown language '\(langRaw)'. Use: \(DictationLanguage.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                dSettings.language = lang
                changes.append("language=\(lang.rawValue)")
            }
            if let forVoice = parseBoolFlag(f["for-voice"] ?? f["for_voice"]) {
                dSettings.engineForVoice = forVoice
                changes.append("forVoice=\(forVoice ? "on" : "off")")
            }
            if let smart = parseBoolFlag(f["smart"]) {
                VoiceSettings.shared.geminiSmartTranscribe = smart
                changes.append("geminiSmart=\(smart ? "on" : "off")")
            }
            guard !changes.isEmpty else {
                return ZeusCommandReply(id: id, ok: false, text: "Specify at least one STT option (--engine, --language, --for-voice, --smart).")
            }
            return ZeusCommandReply(id: id, ok: true, text: "Updated STT: \(changes.joined(separator: ", ")).", status: sttStatusMap())

        case "download":
            guard let controller else {
                return ZeusCommandReply(id: id, ok: false, text: "Dictation controller is not available.")
            }
            let targetKind: TranscriptionEngineKind
            if let rawEngine = (f["engine"] ?? f["arg"])?.trimmingCharacters(in: .whitespacesAndNewlines), !rawEngine.isEmpty {
                guard let parsed = parseSTTEngine(rawEngine) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown STT engine '\(rawEngine)'. Use: \(TranscriptionEngineKind.allCases.map(\.rawValue).joined(separator: ", ")).")
                }
                targetKind = parsed
            } else {
                targetKind = dSettings.engine
            }
            switch await controller.prepareEngineForCLI(targetKind) {
            case .success(let message):
                return ZeusCommandReply(
                    id: id,
                    ok: true,
                    text: message,
                    actions: ["stt-download:\(targetKind.rawValue)"],
                    status: sttStatusMap()
                )
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message, status: sttStatusMap())
            }

        case "listen":
            guard let controller else {
                return ZeusCommandReply(id: id, ok: false, text: "Dictation controller is not available.")
            }
            guard VoicePermissions.mic == .authorized else {
                return ZeusCommandReply(id: id, ok: false, text: "Microphone access is not granted. Enable microphone permission in System Settings first.")
            }
            let requestedEngine: TranscriptionEngineKind?
            if let rawEngine = f["engine"] {
                guard let parsed = parseSTTEngine(rawEngine) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown STT engine '\(rawEngine)'.")
                }
                requestedEngine = parsed
            } else {
                requestedEngine = nil
            }
            let resolvedEngine: TranscriptionEngineKind
            switch controller.resolveCLIEngine(requested: requestedEngine) {
            case .unavailable(_, let reason):
                return ZeusCommandReply(id: id, ok: false, text: reason)
            case .run(let engine, _):
                resolvedEngine = engine
            }
            if resolvedEngine == .apple && VoicePermissions.speech != .authorized {
                return ZeusCommandReply(id: id, ok: false, text: "Speech Recognition access is required for Apple on-device STT. Enable it in System Settings > Privacy & Security > Speech Recognition, or download a local model with 'zeus stt download whisperkit'.")
            }
            let rawDuration = seconds ?? Double(f["seconds"] ?? "") ?? 6
            let duration = rawDuration.isFinite ? min(max(rawDuration, 0.5), 120) : 6
            let input = SpeechInput()
            input.recordsSamples = true
            input.recognizes = false
            VoiceTurnController.applyChosenMicrophone(to: input)
            do {
                _ = try input.start()
            } catch {
                return ZeusCommandReply(id: id, ok: false, text: "Could not open microphone: \(error.localizedDescription)")
            }
            try? await Task.sleep(for: .seconds(duration))
            _ = await input.stop(waitForFinal: false)
            let samples = input.takeSamples()
            let smartOverride = parseBoolFlag(f["smart"]) ?? (f["verbatim"] != nil ? false : nil)
            let lang = f["language"].flatMap { $0.lowercased() == "auto" ? nil : $0 }
            switch await controller.transcribeSamplesForCLI(samples, requestedEngine: requestedEngine, language: lang, smartOverride: smartOverride) {
            case .success(let res):
                var actions = ["stt:\(res.engine)"]
                if let origin = res.fallbackFrom { actions.append("stt-fallback-from:\(origin)") }
                return ZeusCommandReply(id: id, ok: true, text: res.text, actions: actions)
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }

        case "file":
            guard let controller else {
                return ZeusCommandReply(id: id, ok: false, text: "Dictation controller is not available.")
            }
            let path = (f["path"] ?? f["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else { return ZeusCommandReply(id: id, ok: false, text: "Provide an audio file path.") }
            let url = URL(fileURLWithPath: path)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
                return ZeusCommandReply(id: id, ok: false, text: "Audio file not found: \(url.path)")
            }
            let requestedEngine: TranscriptionEngineKind?
            if let rawEngine = f["engine"] {
                guard let parsed = parseSTTEngine(rawEngine) else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown STT engine '\(rawEngine)'.")
                }
                requestedEngine = parsed
            } else {
                requestedEngine = nil
            }
            let smartOverride = parseBoolFlag(f["smart"]) ?? (f["verbatim"] != nil ? false : nil)
            let diarize = parseBoolFlag(f["diarize"]) ?? false
            let lang = f["language"].flatMap { $0.lowercased() == "auto" ? nil : $0 }
            switch await controller.transcribeFileForCLI(url: url, requestedEngine: requestedEngine, language: lang, smartOverride: smartOverride, diarize: diarize) {
            case .success(let res):
                var actions = ["stt:\(res.engine)"]
                if let origin = res.fallbackFrom { actions.append("stt-fallback-from:\(origin)") }
                return ZeusCommandReply(id: id, ok: true, text: res.text, actions: actions)
            case .failure(let err):
                return ZeusCommandReply(id: id, ok: false, text: err.message)
            }

        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unknown stt subcommand '\(payload.subcommand)'. Use status, listen, file, set, or download.")
        }
    }

    // MARK: `zeus utility <list|action>`

    func handleUtility(id: String, rawText: String) async -> ZeusCommandReply {
        let payload = ZeusSubcommandPayload.decode(rawText)
        let action = payload.subcommand
        let value = (payload.fields["value"] ?? payload.fields["arg"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let supported = [
            "dark-mode", "hidden-files", "desktop-icons", "mute", "mic-mute",
            "keep-awake", "scratchpad", "radial", "cleaning-lock", "quit-all",
            "command-bar", "color-pick", "ocr", "camera-preview", "fill-window",
            "ports", "brightness", "notch",
        ]
        if action == "list" || action.isEmpty {
            return ZeusCommandReply(id: id, ok: true, text: "Supported utilities: \(supported.joined(separator: ", "))")
        }

        switch action {
        case "dark-mode":
            QuickUtilitiesController.shared.toggleDarkMode()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled Dark Mode.")
        case "hidden-files":
            QuickUtilitiesController.shared.toggleHiddenFiles()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled Finder hidden files.")
        case "desktop-icons":
            QuickUtilitiesController.shared.toggleDesktopIcons()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled Desktop icons.")
        case "mute":
            QuickUtilitiesController.shared.toggleSystemOutputMute()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled system output mute.")
        case "mic-mute":
            SoundDeskModel.shared.toggleMicrophoneMute()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled microphone mute.")
        case "keep-awake":
            let lower = value.lowercased()
            if lower == "off" || lower == "stop" {
                InsomniaController.shared.stop()
                return ZeusCommandReply(id: id, ok: true, text: "Keep Awake stopped.")
            } else {
                InsomniaController.shared.start()
                if !InsomniaController.shared.isRunning, let failure = InsomniaController.shared.message, !failure.isEmpty {
                    return ZeusCommandReply(id: id, ok: false, text: failure)
                }
                let note = InsomniaController.shared.message
                return ZeusCommandReply(id: id, ok: true, text: (note?.isEmpty == false ? note! : "Keep Awake started."))
            }
        case "scratchpad":
            guard let topBar = onTopBar?() else { return ZeusCommandReply(id: id, ok: false, text: "Top bar not ready.") }
            QuickUtilitiesController.shared.toggleScratchpad(topBar: topBar)
            return ZeusCommandReply(id: id, ok: true, text: "Toggled scratchpad.")
        case "radial":
            guard let topBar = onTopBar?() else { return ZeusCommandReply(id: id, ok: false, text: "Top bar not ready.") }
            QuickUtilitiesController.shared.toggleRadialMenu(topBar: topBar)
            return ZeusCommandReply(id: id, ok: true, text: "Toggled radial menu.")
        case "cleaning-lock":
            if value.lowercased() == "off" || value.lowercased() == "stop" {
                QuickUtilitiesController.shared.stopCleaningLock()
                return ZeusCommandReply(id: id, ok: true, text: "Cleaning lock ended.")
            }
            let duration = Double(value).flatMap { $0 >= 10 && $0 <= 300 ? $0 : nil } ?? CleaningLockMachine.defaultMaxDuration
            QuickUtilitiesController.shared.startCleaningLock(duration: duration)
            return ZeusCommandReply(id: id, ok: true, text: "Cleaning lock started (\(Int(duration)) s; hold Escape for 2 s to unlock).")
        case "quit-all":
            let count = QuickUtilitiesController.shared.quitAllApps()
            return ZeusCommandReply(id: id, ok: true, text: "Requested quit for \(count) app(s).")
        case "command-bar":
            guard let topBar = onTopBar?() else { return ZeusCommandReply(id: id, ok: false, text: "Top bar not ready.") }
            CommandBarController.shared.toggle(topBar: topBar)
            return ZeusCommandReply(id: id, ok: true, text: "Toggled Spark Command Bar.")
        case "color-pick":
            guard let topBar = onTopBar?() else { return ZeusCommandReply(id: id, ok: false, text: "Top bar not ready.") }
            ScreenUtilitiesController.shared.pickColor(topBar: topBar)
            return ZeusCommandReply(id: id, ok: true, text: "Opened native color sampler.")
        case "ocr":
            guard let topBar = onTopBar?() else { return ZeusCommandReply(id: id, ok: false, text: "Top bar not ready.") }
            ScreenUtilitiesController.shared.startRegionOCR(topBar: topBar)
            return ZeusCommandReply(id: id, ok: true, text: "Started screen OCR region selector.")
        case "camera-preview":
            CameraPreviewController.shared.toggle()
            return ZeusCommandReply(id: id, ok: true, text: "Toggled camera preview.")
        case "fill-window":
            let ok = MenuBarSnapWindow.fillWithoutSpace()
            return ZeusCommandReply(id: id, ok: ok, text: ok ? "Toggled front window fill." : "No eligible front window to fill.")
        case "ports":
            let ports: [MaintenanceModels.ListeningPort] = await withCheckedContinuation { continuation in
                MaintenanceController.shared.refreshPorts { list in
                    continuation.resume(returning: list)
                }
            }
            if ports.isEmpty { return ZeusCommandReply(id: id, ok: true, text: "No listening TCP ports found.") }
            let text = ports.prefix(25).map { ":\($0.port)  \($0.processName) (pid \($0.pid))" }.joined(separator: "\n")
            return ZeusCommandReply(id: id, ok: true, text: text)
        case "brightness":
            guard let pct = Double(value), pct.isFinite, pct >= 0, pct <= 100 else {
                return ZeusCommandReply(id: id, ok: false, text: "Provide brightness percentage 0 to 100.")
            }
            let unit = pct / 100.0
            let okBuiltIn = DisplayBrightness.set(unit, on: CGMainDisplayID())
            let okExt = okBuiltIn ? false : ExternalDisplayDDC.setBrightness(unit)
            return ZeusCommandReply(id: id, ok: okBuiltIn || okExt, text: (okBuiltIn || okExt) ? "Brightness set to \(Int(pct.rounded()))%." : "Could not write hardware brightness on this display.")
        case "notch":
            let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
            let sub = parts.first?.lowercased() ?? "open"
            switch sub {
            case "open":
                onNotchVisibility?(true)
                return ZeusCommandReply(id: id, ok: true, text: "Notch opened.")
            case "close":
                onNotchVisibility?(false)
                return ZeusCommandReply(id: id, ok: true, text: "Notch closed.")
            case "tab":
                let tab = parts.count > 1 ? parts[1] : ""
                guard !tab.isEmpty, let ok = onDebugTab?(tab), ok else {
                    return ZeusCommandReply(id: id, ok: false, text: "Unknown notch tab '\(tab)'.")
                }
                return ZeusCommandReply(id: id, ok: true, text: "Notch switched to \(tab).")
            default:
                return ZeusCommandReply(id: id, ok: false, text: "Use notch open, close, or tab <name>.")
            }
        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unknown utility '\(action)'. Run 'zeus utility list' to see supported actions.")
        }
    }

    // MARK: `zeus settings <list|get|set>` (safe non-privileged subset only)

    private static let safeSettingsKeys: [String] = [
        "router.quickAnswer", "router.code", "router.research", "router.longWriting", "router.privateLocal", "router.voice",
        "voice.provider", "voice.engineAuto", "voice.gemini.model", "voice.gemini.voice", "voice.gemini.liveModel",
        "dictation.engine", "dictation.language", "dictation.engineForVoice", "dictation.gemini.smartMode",
    ]

    private static func resolveRouterTask(forSettingKey key: String) -> RouterTask? {
        guard key.hasPrefix("router.") else { return nil }
        let suffix = String(key.dropFirst("router.".count))
        if suffix == "voice" { return .quickAnswer }
        return RouterTask(rawValue: suffix)
    }

    func handleSettings(id: String, rawText: String) async -> ZeusCommandReply {
        let payload = ZeusSubcommandPayload.decode(rawText)
        let f = payload.fields
        switch payload.subcommand {
        case "list":
            var map: [String: String] = [:]
            for key in Self.safeSettingsKeys where key != "router.voice" { map[key] = readSafeSetting(key) ?? "default" }
            let text = map.keys.sorted().map { "\($0) = \(map[$0] ?? "")" }.joined(separator: "\n")
            return ZeusCommandReply(id: id, ok: true, text: text, status: map)
        case "get":
            let key = f["key"] ?? f["arg"] ?? ""
            guard Self.safeSettingsKeys.contains(key) else {
                return ZeusCommandReply(id: id, ok: false, text: "Setting '\(key)' is not in the CLI-readable safe list. Run 'zeus settings list'.")
            }
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(readSafeSetting(key) ?? "default")")
        case "set":
            let key = f["key"] ?? ""
            let value = (f["value"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.safeSettingsKeys.contains(key) else {
                return ZeusCommandReply(id: id, ok: false, text: "Setting '\(key)' cannot be modified over CLI (privacy/security boundary).")
            }
            return applySafeSetting(id: id, key: key, value: value)
        case "export":
            do {
                let data = try SettingsStore.shared.exportJSON()
                if let rawPath = f["path"], !rawPath.isEmpty {
                    let url = try Self.validateSettingsExportURL(rawPath)
                    try TopBarServices.writeOwnerOnlyAtomicThrowing(data, to: url)
                    return ZeusCommandReply(id: id, ok: true, text: "Exported Zeus settings backup to \(url.path) (\(data.count) bytes).")
                }
                let text = String(data: data, encoding: .utf8) ?? "{}"
                return ZeusCommandReply(id: id, ok: true, text: text)
            } catch {
                return ZeusCommandReply(id: id, ok: false, text: "Settings export failed: \(error.localizedDescription)")
            }
        case "import":
            guard let rawPath = f["path"], !rawPath.isEmpty else {
                return ZeusCommandReply(id: id, ok: false, text: "settings import needs a JSON file path.")
            }
            let dryRun = f["dryRun"] == "true"
            do {
                let (expanded, data) = try await Task.detached(priority: .userInitiated) {
                    try Self.readBoundedSettingsImportFile(rawPath)
                }.value
                let count = try SettingsStore.shared.importJSON(data, dryRun: dryRun)
                if dryRun {
                    return ZeusCommandReply(id: id, ok: true, text: "Dry run: \(count) safe settings/dotfiles entries would be updated from \(expanded).")
                }
                return ZeusCommandReply(id: id, ok: true, text: "Imported \(count) safe settings/dotfiles entries from \(expanded).")
            } catch {
                return ZeusCommandReply(id: id, ok: false, text: "Settings import failed: \(error.localizedDescription)")
            }
        default:
            return ZeusCommandReply(id: id, ok: false, text: "Use settings list, get <key>, set <key> <value>, export [path], or import <path> [--dry-run].")
        }
    }

    private nonisolated static func validateSettingsExportURL(_ rawPath: String) throws -> URL {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else {
            throw ZeusMessageError("Settings export path must be a non-empty .json file path.")
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard url.pathExtension.lowercased() == "json" else {
            throw ZeusMessageError("Settings export path must end in .json.")
        }
        let parent = url.deletingLastPathComponent()
        let resolvedParent = parent.resolvingSymlinksInPath().path
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        let backupsDir = ZeusPaths.supportDirectory.appendingPathComponent("backups", isDirectory: true).resolvingSymlinksInPath().path
        let tmpDir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let allowedRoots = [
            backupsDir,
            (home as NSString).appendingPathComponent("Downloads"),
            (home as NSString).appendingPathComponent("Desktop"),
            (home as NSString).appendingPathComponent("Documents"),
            tmpDir,
        ]
        let inAllowedRoot = allowedRoots.contains { root in
            resolvedParent == root || resolvedParent.hasPrefix(root + "/")
        }
        guard inAllowedRoot else {
            throw ZeusMessageError("Settings export path must live inside Zeus backups, Downloads, Desktop, Documents, or temporary directory.")
        }
        let canonicalURL = URL(fileURLWithPath: resolvedParent).appendingPathComponent(url.lastPathComponent)
        var st = stat()
        if lstat(canonicalURL.path, &st) == 0 {
            if (st.st_mode & S_IFMT) == S_IFLNK {
                throw ZeusMessageError("Refusing to write settings export through a symbolic link.")
            }
            if (st.st_mode & S_IFMT) != S_IFREG {
                throw ZeusMessageError("Refusing to overwrite non-regular file at settings export path.")
            }
        }
        return canonicalURL
    }

    private nonisolated static func readBoundedSettingsImportFile(_ rawPath: String) throws -> (String, Data) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else {
            throw ZeusMessageError("Settings import path must be a non-empty .json file path.")
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        guard url.pathExtension.lowercased() == "json" else {
            throw ZeusMessageError("Settings import path must end in .json.")
        }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else {
            throw ZeusMessageError("Cannot open settings import file (missing, unreadable, or symlink).")
        }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw ZeusMessageError("Settings import path must be a regular file.")
        }
        let maxBytes = 2 * 1024 * 1024
        guard st.st_size >= 0 && st.st_size <= off_t(maxBytes) else {
            throw ZeusMessageError("Settings import file exceeds the 2 MB safety limit.")
        }
        var data = Data()
        data.reserveCapacity(Int(st.st_size))
        var chunk = [UInt8](repeating: 0, count: 32_768)
        while true {
            let n = read(fd, &chunk, chunk.count)
            if n > 0 {
                if data.count + n > maxBytes {
                    throw ZeusMessageError("Settings import file exceeds the 2 MB safety limit.")
                }
                data.append(chunk, count: n)
            } else if n == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                throw ZeusMessageError("Failed reading settings import file.")
            }
        }
        return (url.path, data)
    }

    private func readSafeSetting(_ key: String) -> String? {
        if let task = Self.resolveRouterTask(forSettingKey: key) {
            return RouterSettings.shared.choices[task]?.storageValue ?? "auto"
        }
        switch key {
        case "voice.provider": return VoiceSettings.shared.ttsProvider.rawValue
        case "voice.engineAuto": return VoiceSettings.shared.engineAuto ? "on" : "off"
        case "voice.gemini.model": return VoiceSettings.shared.geminiModel.rawValue
        case "voice.gemini.voice": return VoiceSettings.shared.geminiVoice
        case "voice.gemini.liveModel": return VoiceSettings.shared.geminiLiveModel.rawValue
        case "dictation.engine": return DictationSettings.shared.engine.rawValue
        case "dictation.language": return DictationSettings.shared.language.rawValue
        case "dictation.engineForVoice": return DictationSettings.shared.engineForVoice ? "on" : "off"
        case "dictation.gemini.smartMode": return VoiceSettings.shared.geminiSmartTranscribe ? "on" : "off"
        default: return nil
        }
    }

    private func applySafeSetting(id: String, key: String, value: String) -> ZeusCommandReply {
        if let task = Self.resolveRouterTask(forSettingKey: key) {
            let lower = value.lowercased()
            let choice: RouterChoice
            if lower == "auto" || lower == "automatic" {
                choice = .auto
            } else if let engine = RouterEngine(rawValue: lower) ?? RouterEngine.allCases.first(where: { $0.rawValue.lowercased() == lower }) {
                choice = .engine(engine)
            } else {
                return ZeusCommandReply(id: id, ok: false, text: "Unknown brain '\(value)'. Use auto, gemini, claude, codex, cursorAgent, grok, or ollama.")
            }
            RouterSettings.shared.set(choice, for: task)
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(choice.storageValue)")
        }
        switch key {
        case "voice.provider":
            guard let provider = parseTTSProvider(value) else {
                return ZeusCommandReply(id: id, ok: false, text: "Unknown TTS provider '\(value)'.")
            }
            VoiceSettings.shared.engineAuto = false
            VoiceSettings.shared.ttsProvider = provider
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(provider.rawValue)")
        case "voice.engineAuto":
            guard let flag = parseBoolFlag(value) else { return ZeusCommandReply(id: id, ok: false, text: "Use on or off.") }
            VoiceSettings.shared.engineAuto = flag
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(flag ? "on" : "off")")
        case "voice.gemini.model":
            guard let model = parseGeminiTTSModel(value) else { return ZeusCommandReply(id: id, ok: false, text: "Use flash-lite or flash.") }
            VoiceSettings.shared.geminiModel = model
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(model.rawValue)")
        case "voice.gemini.voice":
            VoiceSettings.shared.selectGeminiVoice(id: value, displayName: nil)
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(VoiceSettings.shared.geminiVoice)")
        case "voice.gemini.liveModel":
            guard let model = parseGeminiLiveModel(value) else { return ZeusCommandReply(id: id, ok: false, text: "Use live4, live, or live-thinking.") }
            VoiceSettings.shared.geminiLiveModel = model
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(model.rawValue)")
        case "dictation.engine":
            guard let kind = parseSTTEngine(value) else { return ZeusCommandReply(id: id, ok: false, text: "Unknown STT engine '\(value)'.") }
            DictationSettings.shared.engine = kind
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(kind.rawValue)")
        case "dictation.language":
            guard let lang = parseDictationLanguage(value) else { return ZeusCommandReply(id: id, ok: false, text: "Unknown language '\(value)'.") }
            DictationSettings.shared.language = lang
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(lang.rawValue)")
        case "dictation.engineForVoice":
            guard let flag = parseBoolFlag(value) else { return ZeusCommandReply(id: id, ok: false, text: "Use on or off.") }
            DictationSettings.shared.engineForVoice = flag
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(flag ? "on" : "off")")
        case "dictation.gemini.smartMode":
            guard let flag = parseBoolFlag(value) else { return ZeusCommandReply(id: id, ok: false, text: "Use on or off.") }
            VoiceSettings.shared.geminiSmartTranscribe = flag
            return ZeusCommandReply(id: id, ok: true, text: "\(key) = \(flag ? "on" : "off")")
        default:
            return ZeusCommandReply(id: id, ok: false, text: "Unsupported setting '\(key)'.")
        }
    }

    // MARK: Status Maps & Parsers

    func voiceStatusMap() -> [String: String] {
        let s = VoiceSettings.shared
        let factors = s.geminiFactors
        return [
            "mode": s.engineAuto ? "auto (kokoro -> elevenlabs -> google -> mac)" : "manual",
            "provider": s.ttsProvider.rawValue,
            "voice": voice.voiceDescription,
            "kokoro ready": s.kokoroReady ? "yes" : "no",
            "kokoro voice": s.kokoroVoice,
            "openai key": s.hasOpenAILiveKey ? "saved" : "not set",
            "openai live": "\(OpenAILiveController.shared.state.rawValue) (\(s.openAILiveModel.rawValue), \(s.openAILiveSpeakWithKokoro ? "kokoro" : s.openAILiveVoice))",
            "elevenlabs key": ElevenLabsVoice.hasRoute ? "saved" : "not set",
            "elevenlabs voice": s.elevenVoiceID,
            "gemini key": s.geminiKeySaved ? "saved" : "not set",
            "gemini model": s.geminiModel.rawValue,
            "gemini voice": "\(s.geminiVoiceDisplayName) (\(s.geminiVoice))",
            "gemini tone": factors.tone.rawValue,
            "gemini pace": factors.pace.rawValue,
            "gemini accent": factors.accent.isEmpty ? "default" : factors.accent,
            "gemini style": factors.customStyle.isEmpty ? "default" : factors.customStyle,
            "gemini inline tags": factors.allowInlineVocalTags ? "on" : "off",
            "gemini live": "\(GeminiLiveController.shared.state.rawValue) (\(s.geminiLiveModel.rawValue))",
            "google cloud key": s.googleCloudKeySaved ? "saved" : "not set",
            "google cloud voice": s.googleCloudVoice,
        ]
    }

    func sttStatusMap() -> [String: String] {
        let d = DictationSettings.shared
        let ready = DictationHub.shared.controller?.readyEngineKinds ?? [.apple]
        return CLISTTEngineResolution.statusFields(
            preferred: d.engine,
            ready: ready,
            language: d.language.rawValue,
            forVoice: d.engineForVoice,
            geminiSmart: VoiceSettings.shared.geminiSmartTranscribe,
            appleAnalyzerSupported: AppleAnalyzerEngine.isSupportedOS
        )
    }

    func activeBrainStatusLine(claudeHealth: ProviderHealth) -> String {
        let router = RouterSettings.shared
        let quickChoice = router.choices[.quickAnswer] ?? .auto
        let installedNames = RouterEngine.allCases.filter { router.installed[$0] != nil }.map(\.rawValue)
        if case .engine(let chosen) = quickChoice {
            let isInstalled = router.installed[chosen] != nil
            return "\(chosen.rawValue) CLI (chosen for quick answers), \(isInstalled ? "installed" : "not installed")"
        }
        if AnthropicAPIProvider.hasKey {
            return "anthropic API (Keychain), ready (CLIs: \(installedNames.joined(separator: ", ")))"
        }
        let installedNote = installedNames.isEmpty ? "" : " | CLIs: \(installedNames.joined(separator: ", "))"
        return "claude CLI, \(Self.describe(claudeHealth))\(installedNote)"
    }

    private func parseBoolFlag(_ raw: String?) -> Bool? {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "on", "yes": return true
        case "0", "false", "off", "no": return false
        default: return nil
        }
    }

    private func parseTTSProvider(_ raw: String) -> VoiceTTSProvider? {
        switch raw.lowercased() {
        case "kokoro", "local": return .kokoro
        case "chatterbox": return .chatterbox
        case "elevenlabs", "eleven": return .elevenLabs
        case "openai", "openaicompatible", "openai-compatible": return .openAICompatible
        case "gemini", "google-gemini": return .gemini
        case "googlecloud", "google-cloud", "gcloud": return .googleCloud
        default: return VoiceTTSProvider(rawValue: raw)
        }
    }

    private func parseGeminiTTSModel(_ raw: String) -> GeminiTTSModel? {
        switch raw.lowercased() {
        case "flash-lite", "flashlite", "lite", GeminiTTSModel.flashLite.rawValue: return .flashLite
        case "flash", GeminiTTSModel.flash.rawValue: return .flash
        default: return nil
        }
    }

    private func parseGeminiLiveModel(_ raw: String) -> GeminiLiveProtocol.Model? {
        switch raw.lowercased() {
        case "live4", "4", GeminiLiveProtocol.Model.live4.rawValue: return .live4
        case "live", GeminiLiveProtocol.Model.live.rawValue: return .live
        case "live-thinking", "extended", "thinking", GeminiLiveProtocol.Model.liveExtendedThinking.rawValue: return .liveExtendedThinking
        default: return nil
        }
    }

    private func parseOpenAILiveModel(_ raw: String) -> OpenAILiveProtocol.Model? {
        switch raw.lowercased() {
        case "2.1", "realtime-2.1", OpenAILiveProtocol.Model.realtime21.rawValue: return .realtime21
        case "mini", "2.1-mini", "realtime-2.1-mini", OpenAILiveProtocol.Model.realtime21Mini.rawValue: return .realtime21Mini
        case "realtime", "legacy", OpenAILiveProtocol.Model.realtime.rawValue: return .realtime
        default: return nil
        }
    }

    private func parseSTTEngine(_ raw: String) -> TranscriptionEngineKind? {
        switch raw.lowercased() {
        case "parakeet": return .parakeet
        case "parakeet-ultra", "parakeetultra": return .parakeetUltra
        case "cohere-nano", "cohere-transcribe-2-nano", "transcribe-2-nano", "coheretranscribe2nano": return .cohereTranscribe2Nano
        case "cohere", "cohere-2", "cohere-transcribe-2", "transcribe-2", "coheretranscribe2": return .cohereTranscribe2
        case "cohere-cloud", "coherecloud", "cohere-api": return .cohereCloud
        case "whisperkit", "whisper-kit": return .whisperKit
        case "whisper", "whispercpp", "whisper.cpp": return .whisper
        case "apple-analyzer", "appleanalyzer": return .appleAnalyzer
        case "apple": return .apple
        case "faster-whisper", "fasterwhisper": return .fasterWhisper
        case "elevenlabs", "eleven": return .elevenLabs
        case "openai": return .openAI
        case "gemini", "gemini-3.5-transcribe": return .gemini
        default: return TranscriptionEngineKind(rawValue: raw)
        }
    }

    private func parseDictationLanguage(_ raw: String) -> DictationLanguage? {
        let lower = raw.lowercased()
        if lower == "auto" || lower == "automatic" { return .automatic }
        if let exact = DictationLanguage(rawValue: raw) { return exact }
        return DictationLanguage.allCases.first { $0.rawValue.lowercased().hasPrefix(lower) }
    }
}
