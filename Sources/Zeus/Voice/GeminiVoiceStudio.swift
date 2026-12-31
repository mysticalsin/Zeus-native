import AVFoundation
import Foundation
import Observation
import ZeusCore

/// Interactive Gemini 3.8 Voice Studio backing Settings > Voice:
/// - Extended Voice Library search (`GET /v1beta/voices`)
/// - Voice Design (`POST /v1beta/voices`, `type: "prompted"`)
/// - Voice Remixing (`POST /v1beta/voices`, `prompted.base_voice`)
/// - Custom project voice listing & cleanup (`DELETE /v1beta/voices/{id}`)
///
/// Strictly on-demand: zero network requests happen until the user explicitly clicks a button.
@MainActor
@Observable
final class GeminiVoiceStudio {
    static let shared = GeminiVoiceStudio()

    var designName = ""
    var designPrompt = ""
    var remixInstruction = ""
    var libraryQuery = ""
    var libraryGender = ""
    var libraryPitch = ""

    private(set) var busy = false
    private(set) var statusMessage: String?
    private(set) var customVoices: [GeminiVoicesAPI.VoiceRecord] = []
    private(set) var libraryVoices: [GeminiVoicesAPI.VoiceRecord] = []
    private(set) var latestCreated: GeminiVoicesAPI.VoiceRecord?
    private(set) var playingID: String?

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var playerDelegate: StudioAudioDelegate?
    @ObservationIgnored private var tempAudioURL: URL?

    isolated deinit {
        stopAudio()
    }

    func stopAudio() {
        player?.stop()
        player = nil
        playerDelegate = nil
        playingID = nil
        if let url = tempAudioURL {
            try? FileManager.default.removeItem(at: url)
            tempAudioURL = nil
        }
    }

    func loadCustomVoices() {
        guard !busy else { return }
        guard let key = GeminiTTSVoice.apiKey() else {
            statusMessage = "Save a Gemini API key first."
            return
        }
        guard let request = GeminiVoicesAPI.listRequest(
            apiKey: key,
            filter: .init(types: [.prompted, .replicated], pageSize: 100)
        ) else { return }
        busy = true
        statusMessage = "Loading saved Gemini voices..."
        Task { @MainActor [weak self] in
            defer { self?.busy = false }
            let result = await Self.performRequest(request)
            guard let self else { return }
            switch result {
            case .success(let data):
                let parsed = GeminiVoicesAPI.parseList(data: data)
                self.customVoices = parsed?.voices ?? []
                self.statusMessage = self.customVoices.isEmpty
                    ? "No saved custom Gemini voices yet."
                    : "Loaded \(self.customVoices.count) saved Gemini voice\(self.customVoices.count == 1 ? "" : "s")."
            case .failure(let message):
                self.statusMessage = message
            }
        }
    }

    func searchLibrary() {
        guard !busy else { return }
        guard let key = GeminiTTSVoice.apiKey() else {
            statusMessage = "Save a Gemini API key first."
            return
        }
        let filter = GeminiVoicesAPI.ListFilter(
            search: libraryQuery.isEmpty ? nil : libraryQuery,
            gender: libraryGender.isEmpty ? nil : libraryGender,
            pitch: libraryPitch.isEmpty ? nil : libraryPitch,
            types: [.prebuilt],
            pageSize: 40
        )
        guard let request = GeminiVoicesAPI.listRequest(apiKey: key, filter: filter) else { return }
        busy = true
        statusMessage = "Searching Extended Voice Library..."
        Task { @MainActor [weak self] in
            defer { self?.busy = false }
            let result = await Self.performRequest(request)
            guard let self else { return }
            switch result {
            case .success(let data):
                let parsed = GeminiVoicesAPI.parseList(data: data)
                self.libraryVoices = parsed?.voices ?? []
                self.statusMessage = self.libraryVoices.isEmpty
                    ? "No voices matched those filters."
                    : "Found \(self.libraryVoices.count) voices in the Extended Voice Library."
            case .failure(let message):
                self.statusMessage = message
            }
        }
    }

    func designVoice() {
        guard !busy else { return }
        guard let key = GeminiTTSVoice.apiKey() else {
            statusMessage = "Save a Gemini API key first."
            return
        }
        let prompt = designPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            statusMessage = "Describe the voice traits first (age, timbre, accent)."
            return
        }
        guard let request = GeminiVoicesAPI.designRequest(
            apiKey: key,
            prompt: prompt,
            displayName: designName.isEmpty ? nil : designName
        ) else { return }
        busy = true
        statusMessage = "Designing voice with Gemini 3.8 Flash TTS..."
        Task { @MainActor [weak self] in
            defer { self?.busy = false }
            let result = await Self.performRequest(request)
            guard let self else { return }
            switch result {
            case .success(let data):
                guard let created = GeminiVoicesAPI.parseVoice(data: data) else {
                    self.statusMessage = "Gemini returned an unexpected voice response."
                    return
                }
                self.latestCreated = created
                self.customVoices.removeAll { $0.id == created.id }
                self.customVoices.insert(created, at: 0)
                self.statusMessage = "Created \(created.displayName). Preview it or click Use."
                if let wav = created.sampleAudioWAV {
                    self.playSample(wav, id: created.id)
                }
            case .failure(let message):
                self.statusMessage = message
            }
        }
    }

    func remixCurrentVoice() {
        guard !busy else { return }
        guard let key = GeminiTTSVoice.apiKey() else {
            statusMessage = "Save a Gemini API key first."
            return
        }
        let base = VoiceSettings.shared.geminiVoice
        let instruction = remixInstruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else {
            statusMessage = "Describe how to shift \(base) (pitch, warmth, cadence)."
            return
        }
        let name = designName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let request = GeminiVoicesAPI.remixRequest(
            apiKey: key,
            baseVoice: base,
            instruction: instruction,
            displayName: name.isEmpty ? "\(VoiceSettings.shared.geminiVoiceDisplayName) remix" : name
        ) else { return }
        busy = true
        statusMessage = "Remixing \(VoiceSettings.shared.geminiVoiceDisplayName)..."
        Task { @MainActor [weak self] in
            defer { self?.busy = false }
            let result = await Self.performRequest(request)
            guard let self else { return }
            switch result {
            case .success(let data):
                guard let created = GeminiVoicesAPI.parseVoice(data: data) else {
                    self.statusMessage = "Gemini returned an unexpected remix response."
                    return
                }
                self.latestCreated = created
                self.customVoices.removeAll { $0.id == created.id }
                self.customVoices.insert(created, at: 0)
                self.remixInstruction = ""
                self.statusMessage = "Remixed into \(created.displayName). Preview or click Use."
                if let wav = created.sampleAudioWAV {
                    self.playSample(wav, id: created.id)
                }
            case .failure(let message):
                self.statusMessage = message
            }
        }
    }

    func useVoice(_ record: GeminiVoicesAPI.VoiceRecord) {
        VoiceSettings.shared.selectGeminiVoice(id: record.id, displayName: record.displayName)
        statusMessage = "Selected \(record.displayName) for Gemini 3.8 TTS."
    }

    func deleteVoice(_ record: GeminiVoicesAPI.VoiceRecord) {
        guard !busy else { return }
        guard let key = GeminiTTSVoice.apiKey(),
              let request = GeminiVoicesAPI.deleteRequest(apiKey: key, voiceID: record.id) else {
            statusMessage = "Only stored custom voices (voice_...) can be deleted."
            return
        }
        busy = true
        statusMessage = "Deleting \(record.displayName)..."
        Task { @MainActor [weak self] in
            defer { self?.busy = false }
            let result = await Self.performRequest(request)
            guard let self else { return }
            switch result {
            case .success:
                if self.playingID == record.id { self.stopAudio() }
                self.customVoices.removeAll { $0.id == record.id }
                if self.latestCreated?.id == record.id { self.latestCreated = nil }
                if VoiceSettings.shared.geminiVoice == record.id {
                    VoiceSettings.shared.selectGeminiVoice(id: GeminiVoiceCatalog.defaultVoice, displayName: nil)
                }
                self.statusMessage = "Deleted \(record.displayName)."
            case .failure(let message):
                self.statusMessage = message
            }
        }
    }

    func togglePreview(_ record: GeminiVoicesAPI.VoiceRecord) {
        if playingID == record.id {
            stopAudio()
            return
        }
        if let wav = record.sampleAudioWAV {
            playSample(wav, id: record.id)
        } else {
            stopAudio()
            VoicePreviewModel.shared.toggle(.gemini, voice: record.id)
        }
    }

    // MARK: Awaitable API for CLI & MCP

    func listCustomVoicesAsync() async -> Result<[GeminiVoicesAPI.VoiceRecord], ZeusMessageError> {
        guard !busy else { return .failure(ZeusMessageError("Gemini Voice Studio is busy.")) }
        guard let key = GeminiTTSVoice.apiKey() else { return .failure(ZeusMessageError("Save a Gemini API key first.")) }
        guard let request = GeminiVoicesAPI.listRequest(apiKey: key, filter: .init(types: [.prompted, .replicated], pageSize: 100)) else {
            return .failure(ZeusMessageError("Could not build Gemini Voices list request."))
        }
        busy = true
        defer { busy = false }
        switch await Self.performRequest(request) {
        case .success(let data):
            let voices = GeminiVoicesAPI.parseList(data: data)?.voices ?? []
            customVoices = voices
            statusMessage = voices.isEmpty ? "No saved custom Gemini voices yet." : "Loaded \(voices.count) saved Gemini voices."
            return .success(voices)
        case .failure(let message):
            statusMessage = message
            return .failure(ZeusMessageError(message))
        }
    }

    func searchLibraryAsync(query: String?, gender: String?, pitch: String?) async -> Result<[GeminiVoicesAPI.VoiceRecord], ZeusMessageError> {
        guard !busy else { return .failure(ZeusMessageError("Gemini Voice Studio is busy.")) }
        guard let key = GeminiTTSVoice.apiKey() else { return .failure(ZeusMessageError("Save a Gemini API key first.")) }
        let filter = GeminiVoicesAPI.ListFilter(search: query, gender: gender, pitch: pitch, types: [.prebuilt], pageSize: 40)
        guard let request = GeminiVoicesAPI.listRequest(apiKey: key, filter: filter) else {
            return .failure(ZeusMessageError("Could not build Gemini Voices search request."))
        }
        busy = true
        defer { busy = false }
        switch await Self.performRequest(request) {
        case .success(let data):
            let voices = GeminiVoicesAPI.parseList(data: data)?.voices ?? []
            libraryVoices = voices
            statusMessage = voices.isEmpty ? "No voices matched those filters." : "Found \(voices.count) voices."
            return .success(voices)
        case .failure(let message):
            statusMessage = message
            return .failure(ZeusMessageError(message))
        }
    }

    func designVoiceAsync(name: String?, prompt: String) async -> Result<GeminiVoicesAPI.VoiceRecord, ZeusMessageError> {
        guard !busy else { return .failure(ZeusMessageError("Gemini Voice Studio is busy.")) }
        guard let key = GeminiTTSVoice.apiKey() else { return .failure(ZeusMessageError("Save a Gemini API key first.")) }
        let cleanPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPrompt.isEmpty else { return .failure(ZeusMessageError("Describe the voice traits first (age, timbre, accent).")) }
        guard let request = GeminiVoicesAPI.designRequest(apiKey: key, prompt: cleanPrompt, displayName: name) else {
            return .failure(ZeusMessageError("Could not build Voice Design request."))
        }
        busy = true
        defer { busy = false }
        switch await Self.performRequest(request) {
        case .success(let data):
            guard let created = GeminiVoicesAPI.parseVoice(data: data) else {
                return .failure(ZeusMessageError("Gemini returned an unexpected voice response."))
            }
            latestCreated = created
            customVoices.removeAll { $0.id == created.id }
            customVoices.insert(created, at: 0)
            statusMessage = "Created \(created.displayName)."
            return .success(created)
        case .failure(let message):
            statusMessage = message
            return .failure(ZeusMessageError(message))
        }
    }

    func remixVoiceAsync(name: String?, instruction: String) async -> Result<GeminiVoicesAPI.VoiceRecord, ZeusMessageError> {
        guard !busy else { return .failure(ZeusMessageError("Gemini Voice Studio is busy.")) }
        guard let key = GeminiTTSVoice.apiKey() else { return .failure(ZeusMessageError("Save a Gemini API key first.")) }
        let cleanInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInstruction.isEmpty else { return .failure(ZeusMessageError("Describe how to shift the current voice.")) }
        let base = VoiceSettings.shared.geminiVoice
        let finalName = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? name!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "\(VoiceSettings.shared.geminiVoiceDisplayName) remix"
        guard let request = GeminiVoicesAPI.remixRequest(apiKey: key, baseVoice: base, instruction: cleanInstruction, displayName: finalName) else {
            return .failure(ZeusMessageError("Could not build Voice Remix request."))
        }
        busy = true
        defer { busy = false }
        switch await Self.performRequest(request) {
        case .success(let data):
            guard let created = GeminiVoicesAPI.parseVoice(data: data) else {
                return .failure(ZeusMessageError("Gemini returned an unexpected remix response."))
            }
            latestCreated = created
            customVoices.removeAll { $0.id == created.id }
            customVoices.insert(created, at: 0)
            statusMessage = "Remixed into \(created.displayName)."
            return .success(created)
        case .failure(let message):
            statusMessage = message
            return .failure(ZeusMessageError(message))
        }
    }

    func deleteVoiceAsync(voiceID: String) async -> Result<String, ZeusMessageError> {
        guard !busy else { return .failure(ZeusMessageError("Gemini Voice Studio is busy.")) }
        guard let key = GeminiTTSVoice.apiKey(),
              let request = GeminiVoicesAPI.deleteRequest(apiKey: key, voiceID: voiceID) else {
            return .failure(ZeusMessageError("Only stored custom voices (voice_...) can be deleted."))
        }
        busy = true
        defer { busy = false }
        switch await Self.performRequest(request) {
        case .success:
            if playingID == voiceID { stopAudio() }
            customVoices.removeAll { $0.id == voiceID }
            if latestCreated?.id == voiceID { latestCreated = nil }
            if VoiceSettings.shared.geminiVoice == voiceID {
                VoiceSettings.shared.selectGeminiVoice(id: GeminiVoiceCatalog.defaultVoice, displayName: nil)
            }
            statusMessage = "Deleted \(voiceID)."
            return .success("Deleted \(voiceID).")
        case .failure(let message):
            statusMessage = message
            return .failure(ZeusMessageError(message))
        }
    }

    private func playSample(_ wav: Data, id: String) {
        VoicePreviewModel.shared.stop()
        stopAudio()
        let env = ProcessInfo.processInfo.environment
        let audibleOK = (env["AUDIBLE-OK"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if env["ZEUS_SILENT_TESTS"] == "1" || audibleOK == "0" || audibleOK == "false" {
            statusMessage = "Silent mode is on. Sample audio was not played."
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-gemini-sample-\(UUID().uuidString).wav")
        do {
            try wav.write(to: url)
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            let delegate = StudioAudioDelegate { [weak self] in
                Task { @MainActor in
                    guard let self, self.playingID == id else { return }
                    self.stopAudio()
                }
            }
            audioPlayer.delegate = delegate
            audioPlayer.volume = ZeusSound.audible(1)
            tempAudioURL = url
            player = audioPlayer
            playerDelegate = delegate
            playingID = id
            if !audioPlayer.play() {
                stopAudio()
                statusMessage = "Could not play the returned voice preview."
            }
        } catch {
            try? FileManager.default.removeItem(at: url)
            statusMessage = "Could not decode the returned voice preview."
        }
    }

    private enum RequestOutcome: Sendable {
        case success(Data)
        case failure(String)
    }

    private nonisolated static func performRequest(_ request: URLRequest) async -> RequestOutcome {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200..<300:
                return .success(data)
            case 401, 403:
                return .failure("Gemini rejected the API key. Check your AI Studio key or Paid Tier access.")
            case 429:
                return .failure("Gemini quota or rate limit reached. Try again shortly.")
            default:
                let msg = ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
                return .failure(msg ?? "Gemini Voices API returned HTTP \(status).")
            }
        } catch {
            return .failure("Could not reach the Gemini Voices API.")
        }
    }
}

private final class StudioAudioDelegate: NSObject, AVAudioPlayerDelegate, @unchecked Sendable {
    private let onFinish: @Sendable () -> Void
    init(onFinish: @escaping @Sendable () -> Void) { self.onFinish = onFinish }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { onFinish() }
    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) { onFinish() }
}
