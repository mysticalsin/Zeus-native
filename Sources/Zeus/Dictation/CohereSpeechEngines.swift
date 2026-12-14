import CoreML
import FluidAudio
import Foundation
import ZeusCore

/// Cohere Transcribe 2 (2B) and Cohere Transcribe 2 Nano (450M) running natively on the Apple Neural Engine
/// through `FluidAudio`'s Core ML `CoherePipeline`.
///
/// - Downloads ONLY on explicit user click inside `prepare(progress:)`; `transcribe`, `prewarm`, and `init`
///   never touch the network (obeying Zeus model-download consent rules).
/// - Implements `StreamingTranscriptionEngine` via `IncrementalTranscriptionStream` so long dictations and
///   voice turns transcribe incrementally on the Neural Engine while speaking.
final class CohereLocalEngine: StreamingTranscriptionEngine, @unchecked Sendable {
    let kind: TranscriptionEngineKind
    private let modelVariant: CohereAsrConfig.Model
    private let lock = NSLock()
    private var loaded: CoherePipeline.LoadedModels?
    private var loadingTask: Task<CoherePipeline.LoadedModels, Error>?
    private var loadGeneration: UInt64 = 0
    private var downloadProgress: Double?
    private let keepAlive = ModelKeepAlivePolicy()
    private var lastUse: Date?
    private var activeUses = 0
    private var idleTask: Task<Void, Never>?

    init(_ kind: TranscriptionEngineKind = .cohereTranscribe2Nano) {
        self.kind = kind
        self.modelVariant = (kind == .cohereTranscribe2) ? .transcribe2 : .transcribe2Nano
    }

    private static var cacheRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FluidAudio/Models", isDirectory: true)
    }

    var modelDirectory: URL {
        Self.cacheRoot.appendingPathComponent(modelVariant.repo.folderName, isDirectory: true)
    }

    var isDownloaded: Bool {
        let fm = FileManager.default
        let dir = modelDirectory
        let vocab = dir.appendingPathComponent(ModelNames.CohereTranscribe.vocab)
        guard fileIsNonEmpty(vocab, fm: fm) else { return false }

        let encoders = [
            ModelNames.CohereTranscribe.encoderV3CompiledFile,
            ModelNames.CohereTranscribe.encoderV2CompiledFile,
            ModelNames.CohereTranscribe.encoderCompiledFile,
        ]
        let decoders = [
            ModelNames.CohereTranscribe.decoderCacheExternalV4CompiledFile,
            ModelNames.CohereTranscribe.decoderCacheExternalV3CompiledFile,
        ]
        guard let enc = encoders.first(where: { bundleIsValid(dir.appendingPathComponent($0), fm: fm) }),
              let dec = decoders.first(where: { bundleIsValid(dir.appendingPathComponent($0), fm: fm) }) else {
            return false
        }
        return !enc.isEmpty && !dec.isEmpty
    }

    private func bundleIsValid(_ bundle: URL, fm: FileManager) -> Bool {
        let coremlData = bundle.appendingPathComponent("coremldata.bin")
        guard fileIsNonEmpty(coremlData, fm: fm) else { return false }
        let weightBin = bundle.appendingPathComponent("weights/weight.bin")
        if fm.fileExists(atPath: weightBin.path) {
            return fileIsNonEmpty(weightBin, fm: fm)
        }
        return true
    }

    private func fileIsNonEmpty(_ url: URL, fm: FileManager) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.int64Value > 0
    }

    func availability() async -> EngineAvailability {
        let (isLoaded, fraction) = lock.withLock { (loaded != nil, downloadProgress) }
        if isLoaded { return .ready }
        if let fraction { return .downloading(fraction) }
        return isDownloaded ? .ready : .notDownloaded
    }

    /// Explicit user-triggered download and warm load. Never called implicitly by `transcribe`.
    func prepare(progress report: (@Sendable (Double) -> Void)?) async throws {
        _ = try await loadedModels(progress: report, allowDownload: true)
    }

    /// Starts loading already-downloaded Core ML weights into ANE memory on key-down. Never downloads.
    func prewarm() {
        guard isDownloaded else { return }
        markUse()
        Task { [self] in _ = try? await loadedModels(progress: nil, allowDownload: false) }
    }

    func unload() {
        let stale: Task<CoherePipeline.LoadedModels, Error>? = lock.withLock {
            loadGeneration &+= 1
            loaded = nil
            downloadProgress = nil
            defer { loadingTask = nil }
            return loadingTask
        }
        stale?.cancel()
    }

    func openStream(hints: [String], language: String?) -> any TranscriptionStream {
        prewarm()
        return IncrementalTranscriptionStream(engine: self, hints: hints, language: language)
    }

    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        guard !samples.isEmpty else { throw TranscriptionError.noSpeech }
        let prepared = STTAudioPreparation.prepare(samples)
        guard prepared.hasUsableSignal, !prepared.samples.isEmpty else { throw TranscriptionError.noSpeech }
        let models = try await loadedModels(progress: nil, allowDownload: false)
        beginUse()
        defer { endUse() }

        let cohereLang = Self.mapLanguage(language)
        let text = try await Self.runInference(samples: prepared.samples, models: models, language: cohereLang)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }

        if let voiced = STTAudioPreparation.extractVoicedWindow(from: prepared.samples) {
            let retryText = try await Self.runInference(samples: voiced, models: models, language: cohereLang)
            return retryText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    /// Isolated inference helper so each invocation owns a fresh `CohereMelSpectrogram` and runs off the main actor.
    private static func runInference(
        samples: [Float],
        models: CoherePipeline.LoadedModels,
        language: CohereAsrConfig.Language?
    ) async throws -> String {
        let pipeline = CoherePipeline()
        // Short clips (<= 35s) run in one single fast pass; longer Scribe/dictation clips use pause-aligned chunking.
        if samples.count <= CohereAsrConfig.maxSamples {
            let result = try await pipeline.transcribe(
                audio: samples,
                models: models,
                language: language,
                transcriptMode: .clean
            )
            return result.text
        }
        let result = try await pipeline.transcribeLong(
            audio: samples,
            models: models,
            language: language,
            transcriptMode: .clean,
            chunking: .pauseAligned(maxSeconds: 20),
            skipSilentWindows: true,
            maxConcurrency: 2
        )
        return result.text
    }

    private static func mapLanguage(_ language: String?) -> CohereAsrConfig.Language? {
        guard let code = DictationLanguage.engineLanguageCode(for: language)?.lowercased() else { return nil }
        return CohereAsrConfig.Language(rawValue: code)
    }

    private func loadedModels(
        progress report: (@Sendable (Double) -> Void)?,
        allowDownload: Bool
    ) async throws -> CoherePipeline.LoadedModels {
        let (task, generation): (Task<CoherePipeline.LoadedModels, Error>, UInt64) = lock.withLock {
            if let existing = loaded {
                return (Task { existing }, loadGeneration)
            }
            let needsFetch = !isDownloaded
            if !allowDownload && (downloadProgress != nil || needsFetch) {
                return (Task { throw TranscriptionError.notReady(self.kind) }, loadGeneration)
            }
            if let inFlight = loadingTask {
                return (inFlight, loadGeneration)
            }
            if needsFetch { downloadProgress = 0.01 }
            let gen = loadGeneration
            let dir = modelDirectory
            let variant = modelVariant
            let task = Task { [self] () throws -> CoherePipeline.LoadedModels in
                if needsFetch {
                    try FileManager.default.createDirectory(at: Self.cacheRoot, withIntermediateDirectories: true)
                    try await ModelHub.download(
                        variant.repo,
                        to: Self.cacheRoot,
                        progressHandler: { [weak self] update in
                            let fraction = max(0, min(1, update.fractionCompleted))
                            self?.lock.withLock { self?.downloadProgress = fraction }
                            report?(fraction)
                        }
                    )
                }
                // Load encoder + decoder without the 51 MB word-alignment head for fastest ANE startup and decode.
                let models = try await CoherePipeline.loadModels(
                    encoderDir: dir,
                    decoderDir: dir,
                    vocabDir: dir,
                    model: variant,
                    wordTimestamps: false
                )
                return models
            }
            loadingTask = task
            return (task, gen)
        }

        do {
            let models = try await task.value
            lock.withLock {
                guard loadGeneration == generation else { return }
                loaded = models
                downloadProgress = nil
                loadingTask = nil
            }
            markUse()
            return models
        } catch {
            lock.withLock {
                guard loadGeneration == generation else { return }
                downloadProgress = nil
                loadingTask = nil
            }
            throw error
        }
    }

    private func beginUse() {
        lock.withLock {
            activeUses += 1
            lastUse = Date()
            idleTask?.cancel()
            idleTask = nil
        }
    }

    private func endUse() {
        let delay = lock.withLock { () -> TimeInterval? in
            activeUses = max(0, activeUses - 1)
            lastUse = Date()
            return activeUses == 0 ? keepAlive.keepAliveSeconds : nil
        }
        if let delay { scheduleIdleCheck(after: delay) }
    }

    private func markUse() {
        lock.withLock { lastUse = Date() }
        scheduleIdleCheck(after: keepAlive.keepAliveSeconds)
    }

    private func scheduleIdleCheck(after seconds: TimeInterval) {
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.unloadIfIdle()
        }
        let previous = lock.withLock { () -> Task<Void, Never>? in
            defer { idleTask = task }
            return idleTask
        }
        previous?.cancel()
    }

    private func unloadIfIdle() {
        let now = Date()
        let shouldUnload = lock.withLock { () -> Bool in
            guard activeUses == 0, loaded != nil, let lastUse else { return false }
            return now.timeIntervalSince(lastUse) >= keepAlive.keepAliveSeconds
        }
        if shouldUnload { unload() }
    }
}

/// Cohere Transcribe 2 over Cohere's hosted v2 API (`POST https://api.cohere.com/v2/audio/transcriptions`).
/// Uses a shared persistent HTTP/2 `URLSession`, TLS key-down warmup, and incremental chunk streaming
/// so responses arrive as fast as possible. Audio leaves this Mac.
final class CohereCloudEngine: StreamingTranscriptionEngine, @unchecked Sendable {
    let kind = TranscriptionEngineKind.cohereCloud
    private let session: URLSession
    private let lock = NSLock()
    private var lastWarmAt: Date = .distantPast

    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 4
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config)
    }()

    init(session: URLSession? = nil) {
        self.session = session ?? Self.sharedSession
    }

    func availability() async -> EngineAvailability {
        CloudKeys.has(kind) ? .ready : .needsKey
    }

    func prepare(progress: (@Sendable (Double) -> Void)?) async throws {}

    /// Warms DNS + TCP + TLS on key-down so the first audio upload skips handshake latency.
    func prewarm() {
        guard CloudKeys.has(kind) else { return }
        let shouldWarm = lock.withLock { () -> Bool in
            let now = Date()
            guard now.timeIntervalSince(lastWarmAt) >= 45 else { return false }
            lastWarmAt = now
            return true
        }
        guard shouldWarm else { return }
        Task.detached(priority: .utility) {
            await Self.warmConnection()
        }
    }

    /// Async TLS/HTTP2 handshake warm on the shared Cohere session (never transmits audio or keys).
    static func warmConnection() async {
        var req = URLRequest(url: URL(string: "https://api.cohere.com/")!)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 4
        _ = try? await sharedSession.data(for: req)
    }

    func openStream(hints: [String], language: String?) -> any TranscriptionStream {
        prewarm()
        return IncrementalTranscriptionStream(engine: self, hints: hints, language: language)
    }

    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        guard !samples.isEmpty else { throw TranscriptionError.noSpeech }
        guard let key = CloudKeys.key(for: kind) else {
            throw CloudTranscriptionError.missingKey(CohereTranscription.provider)
        }
        let wav = PCM16.wav(samples)
        guard wav.count < CohereTranscription.maxFileBytes else {
            throw CloudTranscriptionError.server(CohereTranscription.provider, "The recording is over 25 MB.")
        }
        let request = CohereTranscription.request(
            wav: wav,
            apiKey: key,
            model: CohereTranscription.model2,
            language: language,
            transcriptMode: .clean
        )
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            throw CloudTranscriptionError.timeout(CohereTranscription.provider)
        } catch {
            throw CloudTranscriptionError.network(CohereTranscription.provider)
        }
        return try CohereTranscription.parse(data: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}
