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

    static func config(
        defaults: UserDefaults = .standard,
        situation: GeminiVoiceFactors.Situation = .standard,
        stream: Bool = false
    ) -> GeminiTTSRequest.Config? {
        guard let key = apiKey() else { return nil }
        let model = GeminiTTSModel.resolve(stored: defaults.string(forKey: modelKey)).rawValue
        let voice = resolvedVoice(defaults: defaults)
        let factors = loadFactors(defaults: defaults)
        let style = factors.composedStyle(
            personalityIsWry: ZeusPersonality.current(defaults) == .ultron,
            situation: situation
        )
        return GeminiTTSRequest.Config(model: model, voice: voice, apiKey: key, style: style, stream: stream)
    }

    static func preparedText(_ text: String, defaults: UserDefaults = .standard) -> String {
        loadFactors(defaults: defaults).preparedTranscript(text)
    }

    static var isConfigured: Bool { apiKey() != nil }

    /// Raw 24 kHz 16-bit mono PCM for `text`, or nil on any failure. `voice` overrides the saved one (previews).
    static func renderPCM(
        _ text: String,
        voice: String? = nil,
        situation: GeminiVoiceFactors.Situation = .standard,
        session: URLSession = .shared
    ) async -> Data? {
        guard var config = config(situation: situation, stream: false) else { return nil }
        if let voice, !voice.isEmpty { config.voice = voice }
        let script = preparedText(text)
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
    static func render(_ text: String, session: URLSession = .shared) async -> URL? {
        guard let pcm = await renderPCM(text, session: session) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-gemini-tts-\(UUID().uuidString).wav")
        do {
            try GeminiTTSRequest.wav(fromPCM: pcm).write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
