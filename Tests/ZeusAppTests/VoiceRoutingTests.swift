import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// QA7 round 12: `zeus status`, the Settings > Voice card and `voice.log` disagreed about which
/// engine was about to speak, because `Speaker.engineDescription` was a separate, older guess.
/// `VoiceRouting.resolve` is now the one pure decision both call sites use; these tests cover it
/// without touching AVFoundation, the Keychain or any singleton.
@Suite("Voice routing resolves one truth for every engine/pause combination")
struct VoiceRoutingTests {
    @Test func kokoroChosenAndReadyWinsOverEverythingElse() {
        #expect(VoiceRouting.resolve(engine: .kokoro, kokoroReady: true, hasElevenLabsRoute: true, elevenLabsPaused: false) == .kokoro)
    }

    @Test func systemChosenAlwaysWinsRegardlessOfElevenLabs() {
        #expect(VoiceRouting.resolve(engine: .system, kokoroReady: true, hasElevenLabsRoute: true, elevenLabsPaused: false) == .system)
    }

    @Test func elevenLabsChosenAndAvailableAndNotPausedWins() {
        #expect(VoiceRouting.resolve(engine: .elevenLabs, kokoroReady: true, hasElevenLabsRoute: true, elevenLabsPaused: false) == .elevenLabs)
    }

    @Test func elevenLabsChosenButPausedFallsToKokoroWhenReady() {
        #expect(VoiceRouting.resolve(engine: .elevenLabs, kokoroReady: true, hasElevenLabsRoute: true, elevenLabsPaused: true) == .kokoro)
    }

    @Test func elevenLabsChosenButPausedAndKokoroNotReadyFallsToSystem() {
        #expect(VoiceRouting.resolve(engine: .elevenLabs, kokoroReady: false, hasElevenLabsRoute: true, elevenLabsPaused: true) == .system)
    }

    @Test func elevenLabsChosenButNoRouteAtAllFallsToKokoroThenSystem() {
        #expect(VoiceRouting.resolve(engine: .elevenLabs, kokoroReady: true, hasElevenLabsRoute: false, elevenLabsPaused: false) == .kokoro)
        #expect(VoiceRouting.resolve(engine: .elevenLabs, kokoroReady: false, hasElevenLabsRoute: false, elevenLabsPaused: false) == .system)
    }

    /// Kokoro chosen but not actually set up yet (e.g. mid first-run download) falls through to
    /// ElevenLabs if one is configured, matching the pre-existing fallback order -- not a silent
    /// system-voice downgrade while a perfectly good cloud voice is available.
    @Test func kokoroChosenButNotReadyFallsToElevenLabsWhenAvailable() {
        #expect(VoiceRouting.resolve(engine: .kokoro, kokoroReady: false, hasElevenLabsRoute: true, elevenLabsPaused: false) == .elevenLabs)
    }

    @Test func kokoroChosenButNotReadyAndNoElevenLabsFallsToSystem() {
        #expect(VoiceRouting.resolve(engine: .kokoro, kokoroReady: false, hasElevenLabsRoute: false, elevenLabsPaused: false) == .system)
    }

    @Test @MainActor func googleCloudProviderMapsToGoogleCloudEngine() {
        #expect(VoiceSettings.engine(for: .googleCloud) == .googleCloud)
        #expect(VoiceSettings.engine(for: .gemini) == .gemini)
        #expect(VoiceSettings.engine(for: .elevenLabs) == .elevenLabs)
    }

    @Test func elevenLabsRequestUsesCustomVoiceOverrideWhenProvided() {
        let voice = ElevenLabsVoice(route: .direct(apiKey: "xi-synthetic-key-1234"), voiceID: ElevenLabsVoice.defaultVoiceID)
        let custom = voice.request(for: "Good evening.", voiceOverride: "ultron_custom_id_01", savedVoice: { nil }, personality: .ultron)
        #expect(custom.url?.path == "/v1/text-to-speech/ultron_custom_id_01/stream")
        #expect(custom.value(forHTTPHeaderField: "xi-api-key") == "xi-synthetic-key-1234")
        let saved = voice.request(for: "Good evening.", savedVoice: { "saved_ultron_id_99" }, personality: .ultron)
        #expect(saved.url?.path == "/v1/text-to-speech/saved_ultron_id_99/stream")
        let nonASCII = voice.request(for: "Good evening.", voiceOverride: "éü日本語!!!", savedVoice: { nil }, personality: .ultron)
        #expect(nonASCII.url?.path == "/v1/text-to-speech/\(ElevenLabsVoice.defaultVoiceID)/stream")
    }

    @Test func googleCloudResolvedVoiceDefaultsToNeural2AndHonorsStoredChoice() throws {
        let suite = NSTemporaryDirectory() + "zeus.test.gcloud.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(GoogleCloudTTSVoice.resolvedVoice(defaults: defaults) == "en-US-Neural2-D")
        defaults.set("en-US-Chirp3-HD-Achernar", forKey: GoogleCloudTTSVoice.voiceKey)
        #expect(GoogleCloudTTSVoice.resolvedVoice(defaults: defaults) == "en-US-Chirp3-HD-Achernar")
        defaults.set("../bad/path", forKey: GoogleCloudTTSVoice.voiceKey)
        #expect(GoogleCloudTTSVoice.resolvedVoice(defaults: defaults) == "en-US-Neural2-D")
    }

    @Test @MainActor func settingsImportNeverSelectsGoogleCloudOrElevenLabs() {
        #expect(SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.googleCloud.rawValue))
        #expect(SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.elevenLabs.rawValue))
        #expect(SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.gemini.rawValue))
        #expect(!SettingsStore.importWouldSelectCloud(key: "voice.ttsProvider", value: VoiceTTSProvider.kokoro.rawValue))
    }
}
