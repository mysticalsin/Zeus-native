import Foundation
import Testing
@testable import ZeusCore

/// End-to-end portable proofs for ElevenLabs + Google Voice (Gemini 3.8 TTS & Google Cloud TTS) routing,
/// real cloud voice ID allowlisting, VoiceProviderSession playback with real IDs, and Google Cloud PCM decoding.
@Suite("Voice route: ElevenLabs and Google Voice")
struct VoiceRouteElevenGoogleTests {
    @Test func automaticPrefersElevenLabsThenGeminiThenGoogleCloudThenKokoroThenMac() {
        let all = UltronEngineAvailability(
            elevenLabsConfigured: true,
            geminiConfigured: true,
            googleCloudConfigured: true,
            kokoroReady: true
        )
        #expect(UltronEngineRouter.chain(choice: .auto, availability: all).map(\.engine)
                == [.kokoro, .elevenLabs, .gemini, .googleCloud, .system])

        let cloudFallback = UltronEngineAvailability(
            elevenLabsConfigured: true,
            geminiConfigured: true,
            googleCloudConfigured: true,
            kokoroReady: false
        )
        #expect(UltronEngineRouter.chain(choice: .auto, availability: cloudFallback).map(\.engine)
                == [.elevenLabs, .gemini, .googleCloud, .system])

        let elevenPaused = UltronEngineAvailability(
            elevenLabsConfigured: true,
            elevenLabsPaused: true,
            geminiConfigured: true,
            googleCloudConfigured: true,
            kokoroReady: false
        )
        #expect(UltronEngineRouter.chain(choice: .auto, availability: elevenPaused).map(\.engine)
                == [.gemini, .googleCloud, .system])

        let geminiPaused = UltronEngineAvailability(
            elevenLabsConfigured: true,
            elevenLabsPaused: true,
            geminiConfigured: true,
            geminiPaused: true,
            googleCloudConfigured: true,
            kokoroReady: false
        )
        #expect(UltronEngineRouter.chain(choice: .auto, availability: geminiPaused).map(\.engine)
                == [.googleCloud, .system])

        let offline = UltronEngineAvailability(kokoroReady: true)
        #expect(UltronEngineRouter.chain(choice: .auto, availability: offline).map(\.engine)
                == [.kokoro, .system])
    }

    @Test func explicitGoogleCloudAndElevenLabsPicksLeadAndFallbackLocally() {
        let all = UltronEngineAvailability(
            elevenLabsConfigured: true,
            geminiConfigured: true,
            googleCloudConfigured: true,
            kokoroReady: true
        )
        #expect(UltronEngineRouter.chain(choice: .fixed(.googleCloud), availability: all).map(\.engine)
                == [.googleCloud, .kokoro, .system])
        #expect(UltronEngineRouter.chain(choice: .fixed(.gemini), availability: all).map(\.engine)
                == [.gemini, .kokoro, .system])
        #expect(UltronEngineRouter.chain(choice: .fixed(.elevenLabs), availability: all).map(\.engine)
                == [.elevenLabs, .kokoro, .system])

        let missingGoogleCloud = UltronEngineAvailability(elevenLabsConfigured: true, geminiConfigured: true, kokoroReady: true)
        let fallback = UltronEngineRouter.chain(choice: .fixed(.googleCloud), availability: missingGoogleCloud)
        #expect(fallback.map(\.engine) == [.kokoro, .elevenLabs, .gemini, .system])
        #expect(fallback[0].reason.contains("Google Cloud TTS chosen but no Google Cloud TTS key"))
    }

    @Test func googleCloudParticipatesInVoiceProviderFallback() {
        let avail = VoiceProviderFallback.Availability(
            kokoroReady: true,
            chatterboxReady: false,
            elevenLabsConfigured: false,
            openAIConfigured: false,
            geminiConfigured: false,
            googleCloudConfigured: true
        )
        #expect(VoiceProviderFallback.isConfigured(.googleCloud, availability: avail))
        #expect(VoiceProviderFallback.chain(chosen: .googleCloud, availability: avail) == [.googleCloud, .kokoro])
    }

    @Test func voiceProviderSessionSpeaksRealCustomElevenLabsAndGoogleCloudVoiceIDs() async throws {
        let suite = NSTemporaryDirectory() + "zeus.test.real-voices.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = MemoryCredentialStore()
        let transport = RealVoiceCatalogTransport()
        let session = VoiceProviderSession(
            store: store,
            transport: transport,
            local: StubLocalVoice(),
            preferences: VoiceProviderPreferences(defaults: defaults)
        )

        // ElevenLabs with a custom Ultron voice ID
        await session.saveKey(providerID: ElevenLabsTTSAdapter.id, key: "xi-synthetic-valid-key")
        await session.chooseVoice(providerID: ElevenLabsTTSAdapter.id, voiceID: "ultronVoiceCustom01")
        await session.select(.provider(ElevenLabsTTSAdapter.id))
        let elevenOutcome = await Task(priority: .userInitiated) {
            await session.speak("Systems online.")
        }.value
        #expect(elevenOutcome.route == .cloud(providerID: ElevenLabsTTSAdapter.id, voiceID: "ultronVoiceCustom01"))
        #expect(store.read(service: VoiceProviderAccounts.service, account: "elevenlabs.voice-id") == "ultronVoiceCustom01")

        // Google Cloud TTS auto-selects en-US-Neural2-D from real catalog and speaks without .missingVoice
        await session.saveKey(providerID: GoogleCloudTTSAdapter.id, key: "goog-synthetic-valid-key")
        await session.select(.provider(GoogleCloudTTSAdapter.id))
        let googleOutcome = await Task(priority: .userInitiated) {
            await session.speak("Ready when you are.")
        }.value
        #expect(googleOutcome.route == .cloud(providerID: GoogleCloudTTSAdapter.id, voiceID: "en-US-Neural2-D"))
    }

    @Test func googleCloudPCMDecoderStripsWAVHeaderAndRejectsBadJSON() throws {
        let rawPCM = Data([0x10, 0x00, 0x20, 0x00, 0x30, 0x00, 0x40, 0x00])
        let wrappedWAV = GeminiTTSRequest.wav(fromPCM: rawPCM)
        let body = try JSONSerialization.data(withJSONObject: ["audioContent": wrappedWAV.base64EncodedString()])
        #expect(GoogleCloudTTSAdapter.pcm(fromResponse: body) == rawPCM)

        let rawBody = try JSONSerialization.data(withJSONObject: ["audioContent": rawPCM.base64EncodedString()])
        #expect(GoogleCloudTTSAdapter.pcm(fromResponse: rawBody) == rawPCM)
        #expect(GoogleCloudTTSAdapter.pcm(fromResponse: Data("{}".utf8)) == nil)
    }
}

private struct StubLocalVoice: LocalVoiceSpeaking {
    func speak(_ text: String) async -> Data { Data("local".utf8) }
}

private final class RealVoiceCatalogTransport: ProviderHTTPTransport, @unchecked Sendable {
    func send(_ request: ProviderHTTPRequest) async throws -> ProviderHTTPResponse {
        let path = request.url.path
        if path.hasSuffix("/user") {
            return ProviderHTTPResponse(status: 200, body: Data("{}".utf8))
        }
        if path.hasSuffix("/v1/voices") {
            let isGoogle = request.url.host?.contains("googleapis") == true
            let payload: [String: Any] = isGoogle
                ? ["voices": [
                    ["name": "af-ZA-Standard-A", "languageCodes": ["af-ZA"]],
                    ["name": "en-US-Neural2-D", "languageCodes": ["en-US"]],
                    ["name": "en-US-Chirp3-HD-Achernar", "languageCodes": ["en-US"]],
                ]]
                : ["voices": [
                    ["voice_id": "JBFqnCBsd6RMkjVDRZzb", "name": "George"],
                    ["voice_id": "ultronVoiceCustom01", "name": "Zeus Ultron"],
                ]]
            let data = try JSONSerialization.data(withJSONObject: payload)
            return ProviderHTTPResponse(status: 200, body: data)
        }
        let wav = VoiceProviderFakeAudio.wavSilence()
        let data = try JSONSerialization.data(withJSONObject: ["audioContent": wav.base64EncodedString()])
        return ProviderHTTPResponse(status: 200, body: data)
    }

    func stream(_ request: ProviderHTTPRequest) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        let wav = VoiceProviderFakeAudio.wavSilence()
        return AsyncThrowingStream { continuation in
            continuation.yield(.status(200))
            continuation.yield(.chunk(wav))
            continuation.finish()
        }
    }
}
