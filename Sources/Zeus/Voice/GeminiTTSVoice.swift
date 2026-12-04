import Foundation
import ZeusCore

/// Google Gemini 3.8 text-to-speech with the owner's own AI Studio key (Keychain account `gemini-tts.api-key`).
///
/// Reads the selected model (`gemini-3.8-flash-lite-tts` or `gemini-3.8-flash-tts`), voice (30 prebuilt,
/// Extended Voice Library ID, or designed/remixed `voice_...` ID), and structured `GeminiVoiceFactors`
/// sent via `speech_metadata.style` so delivery cues are never read aloud. The key is never logged.
enum GeminiTTSVoice {
    static let modelKey = "voice.gemini.model"
    static let voiceKey = "voice.gemini.voice"
    static let voiceLabelKey = "voice.gemini.voiceLabel"
    static let factorsKey = "voice.gemini.factors"

    static func apiKey() -> String? {
        guard let key = Keychain.get("gemini-tts.api-key")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    static func loadFactors(defaults: UserDefaults = .standard) -> GeminiVoiceFactors {
        guard let data = defaults.data(forKey: factorsKey),
              let decoded = try? JSONDecoder().decode(GeminiVoiceFactors.self, from: data) else {
            return GeminiVoiceFactors()
        }
        return decoded
    }

    static func saveFactors(_ factors: GeminiVoiceFactors, defaults: UserDefaults = .standard) {
        if let encoded = try? JSONEncoder().encode(factors) {
            defaults.set(encoded, forKey: factorsKey)
        }
    }

    static func resolvedVoice(defaults: UserDefaults = .standard) -> String {
        let raw = defaults.string(forKey: voiceKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !raw.isEmpty, defaults.string(forKey: voiceLabelKey)?.isEmpty == false {
            return raw
        }
        return GeminiVoiceCatalog.resolve(stored: raw)
    }

    static var geminiDotEnvURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/.env")
    }

    /// True when `~/.gemini/.env` exists as a readable file so Settings can offer the explicit import button.
    /// Never reads or parses file contents until the user explicitly clicks the button.
    static func dotEnvFileExists() -> Bool {
        guard !TopBarStyle.isSnapshotSafe else { return false }
        return FileManager.default.isReadableFile(atPath: geminiDotEnvURL.path)
    }

    /// Explicitly imports `GEMINI_API_KEY` / `GOOGLE_API_KEY` from `~/.gemini/.env` into Zeus's Keychain.
    /// Called only on explicit user click; never logs the key and never modifies `~/.gemini/.env`.
    @MainActor
    static func importKeyFromGeminiDotEnv() -> Bool {
        guard !TopBarStyle.isSnapshotSafe,
              let key = AIConnectFlow.geminiDotEnvAPIKey(from: try? Data(contentsOf: geminiDotEnvURL)),
              !key.isEmpty else {
            VoiceSettings.shared.keyMessage = "No GEMINI_API_KEY or GOOGLE_API_KEY found in ~/.gemini/.env."
            return false
        }
        VoiceSettings.shared.geminiKeyDraft = key
        VoiceSettings.shared.saveGeminiKey()
        return VoiceSettings.shared.geminiKeySaved
    }

    static func config(
        defaults: UserDefaults = .standard,
        situation: GeminiVoiceFactors.Situation = .standard,
        stream: Bool = false,
        voiceOverride: String? = nil,
        modelOverride: GeminiTTSModel? = nil,
        factorsOverride: GeminiVoiceFactors? = nil
    ) -> GeminiTTSRequest.Config? {
        guard let key = apiKey() else { return nil }
        let model = (modelOverride ?? GeminiTTSModel.resolve(stored: defaults.string(forKey: modelKey))).rawValue
        let voice = voiceOverride?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? voiceOverride!.trimmingCharacters(in: .whitespacesAndNewlines)
            : resolvedVoice(defaults: defaults)
        let factors = factorsOverride ?? loadFactors(defaults: defaults)
        let style = factors.composedStyle(
            personalityIsWry: ZeusPersonality.current(defaults) == .ultron,
            situation: situation
        )
        return GeminiTTSRequest.Config(model: model, voice: voice, apiKey: key, style: style, stream: stream)
    }

    static func preparedText(_ text: String, defaults: UserDefaults = .standard, factorsOverride: GeminiVoiceFactors? = nil) -> String {
        (factorsOverride ?? loadFactors(defaults: defaults)).preparedTranscript(text)
    }

    static var isConfigured: Bool { apiKey() != nil }

    /// Raw 24 kHz 16-bit mono PCM for `text`, or nil on any failure. Optional overrides apply per call.
    static func renderPCM(
        _ text: String,
        voice: String? = nil,
        model: GeminiTTSModel? = nil,
        factors: GeminiVoiceFactors? = nil,
        situation: GeminiVoiceFactors.Situation = .standard,
        session: URLSession = .shared
    ) async -> Data? {
        guard let config = config(
            situation: situation,
            stream: false,
            voiceOverride: voice,
            modelOverride: model,
            factorsOverride: factors
        ) else { return nil }
        let script = preparedText(text, factorsOverride: factors)
        guard let request = GeminiTTSRequest.makeRequest(text: script, config: config) else { return nil }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            return GeminiTTSRequest.pcm(fromResponse: data)
        } catch {
            return nil
        }
    }

    /// Writes a WAV file in the temporary folder and returns its URL, or nil on failure.
    static func render(
        _ text: String,
        voice: String? = nil,
        model: GeminiTTSModel? = nil,
        factors: GeminiVoiceFactors? = nil,
        session: URLSession = .shared
    ) async -> URL? {
        guard let pcm = await renderPCM(text, voice: voice, model: model, factors: factors, session: session) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-gemini-tts-\(UUID().uuidString).wav")
        do {
            try GeminiTTSRequest.wav(fromPCM: pcm).write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
