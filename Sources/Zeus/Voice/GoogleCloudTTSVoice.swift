import Foundation
import ZeusCore

/// Google Cloud Text-to-Speech (Neural2, WaveNet, Chirp HD / Chirp 3 HD) with the owner's own
/// API key (Keychain account `google-cloud-tts.api-key`). The key travels only in `X-Goog-Api-Key`
/// and is never logged or written to preferences.
enum GoogleCloudTTSVoice {
    static let defaultVoiceID = "en-US-Neural2-D"
    static let voiceKey = VoiceProviderAccounts.voiceDefaultsKey(for: GoogleCloudTTSAdapter.id)

    static func apiKey() -> String? {
        guard let key = Keychain.get(VoiceTTSProvider.googleCloud.keychainAccount)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    static var isConfigured: Bool { apiKey() != nil }

    static func resolvedVoice(defaults: UserDefaults = .standard) -> String {
        let raw = defaults.string(forKey: voiceKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if VoiceSpeakAllowlist.accepts(raw), raw != VoiceSpeakAllowlist.syntheticID {
            return raw
        }
        return defaultVoiceID
    }

    static func makeRequest(
        text: String,
        voiceOverride: String? = nil,
        defaults: UserDefaults = .standard,
        timeout: TimeInterval = 15
    ) -> (request: URLRequest, voice: String)? {
        guard let key = apiKey() else { return nil }
        let chosen = voiceOverride?.trimmingCharacters(in: .whitespacesAndNewlines)
        let voiceID = (chosen.flatMap { VoiceSpeakAllowlist.accepts($0) && $0 != VoiceSpeakAllowlist.syntheticID ? $0 : nil })
            ?? resolvedVoice(defaults: defaults)
        let voice = ProviderVoice(id: voiceID, name: voiceID, language: nil)
        let credential = ProviderCredential(fields: [ProviderCredentialLocation.account: key])
        guard let spec = GoogleCloudTTSAdapter.synthesizeRequest(text: text, voice: voice, credential: credential) else { return nil }
        var request = URLRequest(url: spec.url, timeoutInterval: timeout)
        request.httpMethod = spec.method
        request.httpBody = spec.body
        for (header, value) in spec.headers {
            request.setValue(value, forHTTPHeaderField: header)
        }
        return (request, voiceID)
    }

    static func renderPCM(
        _ text: String,
        voice: String? = nil,
        session: URLSession = .shared
    ) async -> Data? {
        guard let built = makeRequest(text: text, voiceOverride: voice) else { return nil }
        do {
            let (data, response) = try await session.data(for: built.request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return GoogleCloudTTSAdapter.pcm(fromResponse: data)
        } catch {
            return nil
        }
    }

    static func render(
        _ text: String,
        voice: String? = nil,
        session: URLSession = .shared
    ) async -> URL? {
        guard let pcm = await renderPCM(text, voice: voice, session: session) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-google-tts-\(UUID().uuidString).wav")
        do {
            try GeminiTTSRequest.wav(fromPCM: pcm).write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
