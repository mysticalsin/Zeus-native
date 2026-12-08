import Foundation
import WhisperKit
import ZeusCore

/// Whisper large-v3 turbo on the Neural Engine through Argmax's WhisperKit package (code MIT,
/// CoreML weights argmaxinc/whisperkit-coreml MIT, OpenAI Whisper weights MIT). The model
/// (about 632 MB) downloads only when the person clicks Download in Settings, into
/// ~/Library/Application Support/Zeus/models/whisperkit, and is prewarmed the first time it is used.
public final class WhisperKitEngine: TranscriptionEngine, @unchecked Sendable {
    public let kind = TranscriptionEngineKind.whisperKit
    private let store: WhisperKitModelStore
    private let machine: WhisperKitDownloadMachine
    private let lock = NSLock()
    private var loading: Task<PipeBox, Error>?
    private var loadingID: UInt64 = 0
    private var preparedPipe: PipeBox?
    private var activeDecodeToken: UInt64?
    private var nextDecodeToken: UInt64 = 0
    private let keepAlive = ModelKeepAlivePolicy()
    private var lastUse: Date?
    private var idleTask: Task<Void, Never>?

    public init(store: WhisperKitModelStore = WhisperKitModelStore(),
                downloader: any WhisperKitModelDownloader = HubModelDownloader()) {
        self.store = store
        machine = WhisperKitDownloadMachine(store: store, downloader: downloader)
    }

    /// The shared instance the picker and the controller use for the real model location.
    public var isDownloaded: Bool { store.isDownloaded }
    public var modelFolder: URL { store.modelFolder }

    public func availability() async -> EngineAvailability {
        if case .downloading(let fraction) = machine.state { return .downloading(fraction) }
        return store.isDownloaded ? .ready : .notDownloaded
    }

    /// Starts loading and prewarming on key-down when already downloaded, so release is fast. Never downloads.
    public func prewarm() {
        guard store.isDownloaded else { return }
        markUse()
        Task { [self] in _ = try? await loadedPipe() }
    }

    /// Releases the loaded pipeline so a wedged CoreML / ANE prediction cannot block future turns.
    public func unload() {
        let stale: Task<PipeBox, Error>? = lock.withLock {
            loadingID &+= 1
            preparedPipe = nil
            activeDecodeToken = nil
            defer { loading = nil }
            return loading
        }
        stale?.cancel()
    }

    /// Downloads the model (progress 0...0.9), then loads and prewarms it (to 1) so the first
    /// dictation is quick and the tokenizer is cached for offline use.
    public func prepare(progress report: (@Sendable (Double) -> Void)?) async throws {
        if !store.isDownloaded {
            let end = await machine.start { report?($0 * 0.9) }
            switch end {
            case .failed(let message): throw WhisperKitEngineError.download(message)
            case .downloading: break
            case .idle: break
            }
            guard store.isDownloaded else { throw CancellationError() }
        }
        report?(0.9)
        _ = try await loadedPipe()
        markUse()
        report?(1)
    }

    public func cancelDownload() { machine.cancel() }

    /// The Whisper prompt for the vocabulary: Zeus builds the same short sentence for every Whisper engine.
    public static func prompt(for hints: [String]) -> String { DictationVocabularyPrompt.whisperPrompt(terms: hints) }

    /// Prompt token ids for the decoder, special tokens dropped (the decoder adds its own).
    public static func promptTokens(_ prompt: String, encode: (String) -> [Int], specialTokenBegin: Int) -> [Int]? {
        guard !prompt.isEmpty else { return nil }
        let tokens = encode(" " + prompt).filter { $0 < specialTokenBegin }
        return tokens.isEmpty ? nil : tokens
    }

    public func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        guard !samples.isEmpty else { throw TranscriptionError.noSpeech }
        guard store.isDownloaded else { throw TranscriptionError.notReady(kind) }
        let prepared = STTAudioPreparation.prepare(samples, minimumSampleCount: 0)
        guard prepared.hasUsableSignal else { throw TranscriptionError.noSpeech }
        let box = try await loadedPipe()
        try Task.checkCancellation()
        let token = try claimInference()
        defer { releaseInference(token: token) }
        let preparedSamples = prepared.samples
        let duration = Double(preparedSamples.count) / Double(STTAudioPreparation.sampleRate)
        let timeout = STTDecodeDeadline.budget(forAudioDuration: duration)
        let primary = try await STTDecodeDeadline.run(
            timeout: timeout,
            engineName: kind.title,
            onTimeout: { [weak self] in self?.unload() }
        ) { [self] in
            try await self.decode(samples: preparedSamples, hints: hints, language: language, pipe: box.pipe)
        }
        if !primary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return primary
        }
        guard let voicedWindow = STTAudioPreparation.extractVoicedWindow(from: preparedSamples) else {
            return primary
        }
        let windowBudget = STTDecodeDeadline.budget(forAudioDuration: Double(voicedWindow.count) / Double(STTAudioPreparation.sampleRate))
        return try await STTDecodeDeadline.run(
            timeout: windowBudget,
            engineName: kind.title,
            onTimeout: { [weak self] in self?.unload() }
        ) { [self] in
            try await self.decode(samples: voicedWindow, hints: hints, language: language, pipe: box.pipe)
        }
    }

    /// Files on disk are not sufficient: Argmax 1.1.1 may fetch a missing/invalid
    /// tokenizer even with download:false. This path admits only a fully loaded,
    /// privately owned instance. It never creates, prepares, joins a load, or downloads.
    public func availabilityWithoutLoading() -> EngineAvailability {
        lock.withLock { preparedPipe == nil ? .notDownloaded : .ready }
    }

    public func transcribeWithoutLoading(samples: [Float], hints: [String], language: String?) async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty else { throw TranscriptionError.noSpeech }
        guard lock.withLock({ preparedPipe != nil }) else { throw TranscriptionError.notReady(kind) }
        let prepared = STTAudioPreparation.prepare(samples, minimumSampleCount: 0)
        guard prepared.hasUsableSignal else { throw TranscriptionError.noSpeech }
        let (ready, token) = try lock.withLock { () throws -> (PipeBox, UInt64) in
            guard let preparedPipe else { throw TranscriptionError.notReady(kind) }
            guard activeDecodeToken == nil else { throw WhisperKitEngineError.busy }
            nextDecodeToken &+= 1
            let nextToken = nextDecodeToken
            activeDecodeToken = nextToken
            lastUse = Date()
            return (preparedPipe, nextToken)
        }
        defer { releaseInference(token: token) }
        guard ready.pipe.modelState == .loaded, ready.pipe.tokenizer != nil else {
            throw TranscriptionError.notReady(kind)
        }
        let preparedSamples = prepared.samples
        let duration = Double(preparedSamples.count) / Double(STTAudioPreparation.sampleRate)
        let timeout = STTDecodeDeadline.budget(forAudioDuration: duration)
        return try await STTDecodeDeadline.run(
            timeout: timeout,
            engineName: kind.title,
            onTimeout: { [weak self] in self?.unload() }
        ) { [self] in
            try await self.decode(samples: preparedSamples, hints: hints, language: language, pipe: ready.pipe)
        }
    }

    private func claimInference() throws -> UInt64 {
        try lock.withLock {
            guard activeDecodeToken == nil else { throw WhisperKitEngineError.busy }
            nextDecodeToken &+= 1
            let token = nextDecodeToken
            activeDecodeToken = token
            lastUse = Date()
            return token
        }
    }

    private func releaseInference(token: UInt64) {
        lock.withLock {
            if activeDecodeToken == token { activeDecodeToken = nil }
            lastUse = Date()
        }
        scheduleIdleCheck(after: keepAlive.keepAliveSeconds)
    }

    private func markUse() {
        lock.withLock { lastUse = Date() }
        scheduleIdleCheck(after: keepAlive.keepAliveSeconds)
    }

    private func scheduleIdleCheck(after seconds: TimeInterval) {
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.idleCheck()
        }
        lock.withLock {
            idleTask?.cancel()
            idleTask = task
        }
    }

    private func idleCheck() {
        let action = lock.withLock {
            keepAlive.evaluate(lastUse: lastUse, activeUses: activeDecodeToken != nil ? 1 : 0, now: Date())
        }
        switch action {
        case .checkAgain(let seconds):
            scheduleIdleCheck(after: seconds)
        case .unload:
            let released = lock.withLock { () -> Bool in
                guard activeDecodeToken == nil, preparedPipe != nil || loading != nil else { return false }
                preparedPipe = nil
                loading = nil
                loadingID &+= 1
                return true
            }
            if released {
                NSLog("[ZEUS] dictation: %@ unloaded after %.0f s idle", kind.rawValue, keepAlive.keepAliveSeconds)
            }
        }
    }

    private func decode(samples: [Float], hints: [String], language: String?, pipe: WhisperKit) async throws -> String {
        let code = DictationLanguage.engineLanguageCode(for: language)
        let prompt = Self.prompt(for: hints)
        var options = DecodingOptions()
        options.task = .transcribe
        options.language = code
        options.detectLanguage = code == nil
        options.temperature = 0
        options.skipSpecialTokens = true
        options.withoutTimestamps = true
        // Only a prompt actually delivered to the tokenizer can be echoed by the model.
        let sentPrompt = pipe.tokenizer == nil ? "" : prompt
        let raw = try await WhisperPromptRecovery.transcribe(sentPrompt: sentPrompt) { attempt in
            var attemptOptions = options
            if let tokenizer = pipe.tokenizer {
                attemptOptions.promptTokens = Self.promptTokens(attempt.prompt, encode: { tokenizer.encode(text: $0) },
                                                                specialTokenBegin: tokenizer.specialTokens.specialTokenBegin)
            }
            let results = try await pipe.transcribe(audioArray: samples, decodeOptions: attemptOptions)
            return results.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return WhisperHallucinationFilter.clean(raw)
    }

    /// Loads and prewarms once; concurrent callers share the one load. A failed or incomplete load is retried next time.
    private func loadedPipe() async throws -> PipeBox {
        let (task, id): (Task<PipeBox, Error>, UInt64) = lock.withLock {
            if let preparedPipe { return (Task { preparedPipe }, loadingID) }
            if let loading { return (loading, loadingID) }
            loadingID &+= 1
            let nextID = loadingID
            let folder = store.modelFolder.path
            let tokenizers = store.root
            let task = Task {
                PipeBox(pipe: try await WhisperKit(WhisperKitConfig(downloadBase: store.root, modelFolder: folder, tokenizerFolder: tokenizers,
                                                      verbose: false, prewarm: true, load: true, download: false)))
            }
            loading = task
            return (task, nextID)
        }
        do {
            let result = try await task.value
            guard result.pipe.modelState == .loaded, result.pipe.tokenizer != nil else {
                lock.withLock {
                    if loadingID == id { loading = nil }
                }
                throw WhisperKitEngineError.loadFailed("WhisperKit finished loading without a ready tokenizer. Re-download the model while online.")
            }
            lock.withLock {
                if loadingID == id {
                    preparedPipe = result
                    loading = nil
                    lastUse = Date()
                }
            }
            return result
        } catch {
            lock.withLock {
                if loadingID == id { loading = nil }
            }
            throw error
        }
    }
}

/// WhisperKit is not Sendable; the engine only ever uses one instance, one transcription at a time.
private struct PipeBox: @unchecked Sendable { let pipe: WhisperKit }

public enum WhisperKitEngineError: LocalizedError {
    case download(String)
    case loadFailed(String)
    case busy
    public var errorDescription: String? {
        switch self {
        case .download(let message): "The WhisperKit download did not finish: \(message)"
        case .loadFailed(let message): message
        case .busy: "WhisperKit is already transcribing. Wait for the current transcription to finish."
        }
    }
}

/// The real downloader: WhisperKit's Hugging Face client, fetching only the turbo variant.
public struct HubModelDownloader: WhisperKitModelDownloader {
    public init() {}
    public func download(into store: WhisperKitModelStore, progress: @escaping @Sendable (Double) -> Void) async throws {
        let downloadedFolder = try await WhisperKit.download(
            variant: WhisperKitModelStore.variant,
            downloadBase: store.root,
            from: WhisperKitModelStore.repo
        ) { update in
            progress(update.fractionCompleted)
        }
        try WhisperKitModelStore.syncDownloadedFolder(downloadedFolder, into: store)
    }
}
