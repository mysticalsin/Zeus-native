import AVFoundation
import Foundation
import Security
import ZeusCore

/// ElevenLabs streaming text to speech. A key on this Mac (Keychain `com.zeus.app`, account
/// `elevenlabs.api-key`, migrated from `com.zeus.elevenlabs`) calls ElevenLabs directly; otherwise
/// the ZEUS worker's secret is used through `/tts`. Keys are never logged or shown.
struct ElevenLabsVoice: Sendable {
    static let service = "com.zeus.app"
    static let model = "eleven_flash_v2_5"
    /// A stock ElevenLabs voice, used until the designed Ultron voice id is saved.
    static let defaultVoiceID = "JBFqnCBsd6RMkjVDRZzb"
    /// Offline fallback when ElevenLabs is unavailable (matches the Obsidian orb preset).
    static let offlineKokoroVoice = UltronCloudVoice.kokoroVoice
    static let offlineKokoroSpeed = UltronCloudVoice.kokoroSpeed

    /// Where the ElevenLabs key lives. Tony's setup keeps it as the worker secret
    /// `ELEVENLABS_API_KEY`, so with no key on this Mac ZEUS streams through the worker's `/tts`
    /// (same PCM format) using `worker.url` and `worker.token` from the Keychain. Nobody is asked
    /// to type a key that already exists.
    enum Route: Sendable {
        case direct(apiKey: String)
        case worker(url: URL, token: String)
    }

    let route: Route
    let voiceID: String?

    var description: String {
        switch route {
        case .direct: "ElevenLabs voice (\(Self.model), streaming, system voice as fallback)"
        case .worker: "ElevenLabs voice via your Zeus worker (streaming, system voice as fallback)"
        }
    }

    /// Delivery for each personality (docs/PERSONA.md, section 6). Plain is a natural, steady read.
    /// Ultron (take C) is steadier and brisker: stability 0.6, some style, speaker boost on, normal speed.
    static func voiceSettings(for personality: ZeusPersonality) -> [String: Any] {
        switch personality {
        case .plain:
            let plain: [String: Any] = ["stability": 0.45, "similarity_boost": 0.8, "style": 0.0, "use_speaker_boost": true]
            return plain
        case .ultron:
            return UltronCloudVoice.elevenLabsSettings.reduce(into: ["use_speaker_boost": true] as [String: Any]) { $0[$1.key] = $1.value }
        }
    }

    /// The JSON body of a direct text to speech request.
    static func speechBody(text: String, personality: ZeusPersonality, model: String = ElevenLabsVoice.model) -> [String: Any] {
        ["text": text, "model_id": model, "voice_settings": voiceSettings(for: personality)]
    }

    /// 24 kHz 16-bit mono PCM, played without decoding. `pcm_44100` needs the Pro tier (ElevenLabs docs);
    /// the tier rules for `pcm_32000` and `pcm_48000` are not stated there, so they are not used.
    static let pcmOutputFormat = "pcm_24000"

    static func isKeyRejection(_ status: Int) -> Bool { status == 401 || status == 402 || status == 429 }

    static func detailStatus(from body: Data) -> String {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let detail = json?["detail"] as? [String: Any]
        return (detail?["status"] as? String) ?? "unknown"
    }

    /// One line for voice.log: HTTP status and ElevenLabs detail.status only (never the key).
    static func logKeyRejection(status: Int, body: Data) {
        VoiceLog.log("elevenlabs", "HTTP \(status) detail.status=\(detailStatus(from: body))")
    }

    static func settingsMessage(status: Int, body: Data) -> String {
        let detail = detailStatus(from: body)
        let kind = ProviderFailureMessage.kind(status: status, detail: detail == "unknown" ? "" : detail)
        if let message = ProviderFailureMessage.message(label: "ElevenLabs", kind: kind) { return message }
        if kind == .rateLimited {
            if detail != "unknown" {
                return "ElevenLabs rate limit (\(detail)), using the offline voice"
            }
            return "ElevenLabs rate limit hit, using the offline voice"
        }
        return "ElevenLabs key rejected, using the offline voice"
    }

    /// Keeps only ASCII alphanumeric, hyphen, and underscore characters so voice IDs are always safe URL path segments.
    static func sanitizedVoiceID(_ raw: String) -> String {
        raw.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// The voice picked or designed in Settings, read from the in-memory Keychain cache so a new choice
    /// applies to the next sentence immediately without blocking the main actor on Keychain I/O.
    static func savedVoiceID() -> String? {
        guard let raw = Keychain.get("elevenlabs.voice-id") else { return nil }
        let saved = sanitizedVoiceID(raw)
        return saved.isEmpty ? nil : saved
    }

    var engineName: String {
        if case .direct = route { return "elevenlabs-direct" }
        return "elevenlabs-worker"
    }

    /// The first route ZEUS tries.
    static func load() -> ElevenLabsVoice? { loadRoutes().first }

    /// True when a worker `/tts` route is saved in the cached Keychain store (no synchronous `SecItemCopyMatching`).
    static var hasWorkerRoute: Bool { loadWorker(voice: nil) != nil }

    /// True when a key or a worker route exists. Cheap enough to ask before every reply.
    static var hasRoute: Bool { !loadRoutes().isEmpty }

    /// Every ElevenLabs route on this Mac, in order: the key in the Keychain straight from the Mac
    /// (no worker needed), then the ZEUS worker `/tts`. The system voice comes after both.
    static func loadRoutes() -> [ElevenLabsVoice] {
        let voice = savedVoiceID()
        var routes: [ElevenLabsVoice] = []
        if let key = Keychain.get("elevenlabs.api-key")?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            routes.append(ElevenLabsVoice(route: .direct(apiKey: key), voiceID: voice ?? defaultVoiceID))
        }
        if let worker = loadWorker(voice: voice) { routes.append(worker) }
        return routes
    }

    private static func loadWorker(voice: String?) -> ElevenLabsVoice? {
        if let raw = Keychain.get("worker.url"), let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
           url.scheme == "https", let token = Keychain.get("worker.token"), !token.isEmpty {
            // The worker's own ELEVENLABS_VOICE_ID applies unless a voice was picked here.
            return ElevenLabsVoice(route: .worker(url: url, token: token), voiceID: voice)
        }
        return nil
    }

    func request(for text: String, model: String = ElevenLabsVoice.model, voiceOverride: String? = nil,
                 savedVoice: () -> String? = ElevenLabsVoice.savedVoiceID,
                 personality: ZeusPersonality = .current()) -> URLRequest {
        let cleanedOverride = voiceOverride.map(Self.sanitizedVoiceID)
        let explicitVoice = cleanedOverride?.isEmpty == false ? cleanedOverride : nil
        let resolvedVoice = explicitVoice ?? savedVoice().map(Self.sanitizedVoiceID).flatMap { $0.isEmpty ? nil : $0 }
        switch route {
        case .direct(let apiKey):
            let candidate = resolvedVoice ?? voiceID.map(Self.sanitizedVoiceID).flatMap({ $0.isEmpty ? nil : $0 }) ?? Self.defaultVoiceID
            let voice = candidate.isEmpty ? Self.defaultVoiceID : candidate
            var components = URLComponents(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voice)/stream")
                ?? URLComponents(string: "https://api.elevenlabs.io/v1/text-to-speech/\(Self.defaultVoiceID)/stream")!
            components.queryItems = [URLQueryItem(name: "output_format", value: Self.pcmOutputFormat),
                                     URLQueryItem(name: "optimize_streaming_latency", value: "4")]
            let url = components.url ?? URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(Self.defaultVoiceID)/stream")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("audio/pcm", forHTTPHeaderField: "Accept")
            request.httpBody = try? JSONSerialization.data(withJSONObject: Self.speechBody(text: text, personality: personality, model: model))
            return request
        case .worker(let url, let token):
            var request = URLRequest(url: url.appendingPathComponent("tts"))
            request.httpMethod = "POST"
            request.timeoutInterval = 15
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            var body: [String: String] = ["text": text, "provider": "elevenlabs"]
            if let voice = resolvedVoice ?? voiceID { body["voice"] = voice }
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            return request
        }
    }

    /// Raw 24 kHz 16-bit mono PCM for a short preview sentence, or nil on failure.
    static func renderPCM(_ text: String, voice: String? = nil, session: URLSession = .shared) async -> Data? {
        guard let route = loadRoutes().first else { return nil }
        do {
            let (data, response) = try await session.data(for: route.request(for: text, voiceOverride: voice))
            guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else { return nil }
            return data
        } catch {
            return nil
        }
    }
}

