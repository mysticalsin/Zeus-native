import AVFoundation
import FluidAudio
import Foundation
import Speech
import ZeusCore

/// Parakeet TDT 0.6b v3 through FluidAudio, on the Neural Engine. The model (about 480 MB)
/// downloads once into ~/Library/Application Support/FluidAudio and loads in under a second.
/// Parakeet Ultra (Moondream's post-training of v3, same tokenizer and decoder contract) runs
/// through the very same FluidAudio path with `AsrModelVersion.ultra`.
final class ParakeetEngine: StreamingTranscriptionEngine, @unchecked Sendable {
    private static let legacyV3FolderName = "parakeet-tdt-0.6b-v3-coreml"

    let kind: TranscriptionEngineKind
    private let version: AsrModelVersion
    private let lock = NSLock()
    private var manager: AsrManager?
    private var loading: Task<AsrManager, Error>?
    private var loadGeneration: UInt64 = 0
    private var progress: Double?
    // Keep-alive: the model stays in memory for ten minutes after its last use (ModelKeepAlivePolicy).
    private let keepAlive = ModelKeepAlivePolicy()
    private var lastUse: Date?
    private var activeUses = 0
    private var idleTask: Task<Void, Never>?

    init(_ kind: TranscriptionEngineKind = .parakeet) {
        self.kind = kind
        version = kind == .parakeetUltra ? .ultra : .v3
        if version == .v3 {
            Self.migrateLegacyV3CacheIfNeeded()
        }
    }

    private var modelDirectory: URL { AsrModels.defaultCacheDirectory(for: version) }

    var isDownloaded: Bool {
        guard AsrModels.modelsExist(at: modelDirectory, version: version) else { return false }
        return Self.compiledModelsHaveNonEmptyWeights(in: modelDirectory)
    }

    /// Migrates pre-0.13 FluidAudio v3 cache folders in place so existing downloads keep working.
    private static func migrateLegacyV3CacheIfNeeded() {
        let current = AsrModels.defaultCacheDirectory(for: .v3)
        let legacy = current.deletingLastPathComponent().appendingPathComponent(legacyV3FolderName)
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacy.path), !fm.fileExists(atPath: current.path) else { return }
        try? fm.moveItem(at: legacy, to: current)
    }

    /// Checks that compiled `.mlmodelc` folders under `directory` are not empty interrupted stubs.
    private static func compiledModelsHaveNonEmptyWeights(in directory: URL) -> Bool {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return true
        }
        let mlModels = entries.filter { $0.pathExtension == "mlmodelc" }
        guard !mlModels.isEmpty else { return true }
        for bundle in mlModels {
            let coremlData = bundle.appendingPathComponent("coremldata.bin")
            guard fileIsNonEmpty(coremlData, fm: fm) else { return false }
            let weightsDir = bundle.appendingPathComponent("weights", isDirectory: true)
            if fm.fileExists(atPath: weightsDir.path) {
                let weightBin = weightsDir.appendingPathComponent("weight.bin")
                if fm.fileExists(atPath: weightBin.path), !fileIsNonEmpty(weightBin, fm: fm) {
                    return false
                }
            }
        }
        return true
    }

    private static func fileIsNonEmpty(_ url: URL, fm: FileManager) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.int64Value > 0
    }

    func availability() async -> EngineAvailability {
        let (loaded, fraction) = lock.withLock { (manager != nil, progress) }
        if loaded { return .ready }
        if let fraction { return .downloading(fraction) }
        // Downloaded but not loaded yet still counts as ready: loading takes about half a second.
        return isDownloaded ? .ready : .notDownloaded
    }

    /// The only path that may download the model. It runs from a Download button (Settings, onboarding),
    /// or to load a model already on disk; `transcribe` never reaches the network.
    func prepare(progress report: (@Sendable (Double) -> Void)?) async throws {
        _ = try await loadedManager(progress: report, allowDownload: true)
    }

    /// Starts loading the model now (key down) so the first chunk does not wait for it. Never downloads.
    func prewarm() {
        guard isDownloaded else { return }
        markUse()
        Task { [self] in _ = try? await loadedManager(progress: nil, allowDownload: false) }
    }

    /// Releases the loaded manager so a wedged CoreML / ANE prediction cannot block future turns.
    func unload() {
        let stale: Task<AsrManager, Error>? = lock.withLock {
            loadGeneration &+= 1
            manager = nil
            progress = nil
            defer { loading = nil }
            return loading
        }
        stale?.cancel()
    }

    /// Audio is transcribed in chunks while the key is held; release only finishes the tail.
    func openStream(hints: [String], language: String?) -> any TranscriptionStream {
        prewarm()
        return IncrementalTranscriptionStream(engine: self, hints: hints, language: language)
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
        let action = lock.withLock { keepAlive.evaluate(lastUse: lastUse, activeUses: activeUses, now: Date()) }
        switch action {
        case .checkAgain(let seconds):
            scheduleIdleCheck(after: seconds)
        case .unload:
            let released = lock.withLock { () -> Bool in
                guard activeUses == 0, manager != nil else { return false }
                loadGeneration &+= 1
                manager = nil
                return true
            }
            if released { NSLog("[ZEUS] dictation: %@ unloaded after %.0f s idle", kind.rawValue, keepAlive.keepAliveSeconds) }
        }
    }

    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        guard !samples.isEmpty else { throw TranscriptionError.noSpeech }
        let prepared = STTAudioPreparation.prepare(samples, minimumSampleCount: STTAudioPreparation.minimumParakeetSampleCount)
        guard prepared.hasUsableSignal else { throw TranscriptionError.noSpeech }
        lock.withLock { activeUses += 1; lastUse = Date() }
        defer {
            lock.withLock { activeUses -= 1; lastUse = Date() }
            scheduleIdleCheck(after: keepAlive.keepAliveSeconds)
        }
        let manager = try await loadedManager(progress: nil, allowDownload: false)
        let code = DictationLanguage.engineLanguageCode(for: language)
        let scriptHint = code.flatMap(Language.init(rawValue:))
        let duration = Double(samples.count) / Double(STTAudioPreparation.sampleRate)
        let timeout = STTDecodeDeadline.budget(forAudioDuration: duration)
        let preparedSamples = prepared.samples
        let primary = try await STTDecodeDeadline.run(
            timeout: timeout,
            engineName: kind.title,
            onTimeout: { [weak self] in self?.unload() }
        ) {
            try await STTTransientRetry.runOnce(
                operation: {
                    let layers = await manager.decoderLayerCount
                    var state = TdtDecoderState.make(decoderLayers: layers)
                    return try await manager.transcribe(preparedSamples, decoderState: &state, language: scriptHint).text
                },
                shouldRetryValue: { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            )
        }
        if !primary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return primary
        }
        // Empty decode on a clip with leading/trailing silence: retry once on the voiced window.
        guard let voicedWindow = STTAudioPreparation.extractVoicedWindow(from: samples) else {
            return primary
        }
        let paddedWindow = STTAudioPreparation.prepare(voicedWindow, minimumSampleCount: STTAudioPreparation.minimumParakeetSampleCount)
        guard paddedWindow.hasUsableSignal else { return primary }
        let windowSamples = paddedWindow.samples
        let windowBudget = STTDecodeDeadline.budget(forAudioDuration: Double(voicedWindow.count) / Double(STTAudioPreparation.sampleRate))
        return try await STTDecodeDeadline.run(
            timeout: windowBudget,
            engineName: kind.title,
            onTimeout: { [weak self] in self?.unload() }
        ) {
            let layers = await manager.decoderLayerCount
            var state = TdtDecoderState.make(decoderLayers: layers)
            return try await manager.transcribe(windowSamples, decoderState: &state, language: scriptHint).text
        }
    }

    private func loadedManager(progress report: (@Sendable (Double) -> Void)?, allowDownload: Bool) async throws -> AsrManager {
        let (task, generation): (Task<AsrManager, Error>, UInt64) = lock.withLock {
            if let manager { return (Task { manager }, loadGeneration) }
            if let loading { return (loading, loadGeneration) }
            let downloading = !isDownloaded
            // A missing model is never fetched unless the caller is the explicit download path.
            if downloading, !allowDownload { return (Task<AsrManager, Error> { throw TranscriptionError.notReady(self.kind) }, loadGeneration) }
            if downloading { progress = 0 }
            loadGeneration &+= 1
            let nextGeneration = loadGeneration
            let task = Task { [self] () throws -> AsrManager in
                let models: AsrModels
                if downloading {
                    models = try await AsrModels.downloadAndLoad(version: self.version) { update in
                        self.lock.withLock { self.progress = update.fractionCompleted }
                        report?(update.fractionCompleted)
                    }
                } else {
                    models = try await AsrModels.load(from: self.modelDirectory, version: self.version)
                }
                let manager = AsrManager(config: .default)
                try await manager.loadModels(models)
                return manager
            }
            loading = task
            return (task, nextGeneration)
        }
        do {
            let manager = try await task.value
            lock.withLock {
                if loadGeneration == generation {
                    self.manager = manager
                    lastUse = Date()
                    if loading == task { loading = nil; progress = nil }
                }
            }
            return manager
        } catch {
            lock.withLock {
                if loadGeneration == generation, loading == task { loading = nil; progress = nil }
            }
            throw error
        }
    }

    /// Stops a download or load in flight (Settings, onboarding). The next `prepare` starts fresh.
    func cancelPreparation() {
        let running = lock.withLock { () -> Task<AsrManager, Error>? in
            loadGeneration &+= 1
            defer { loading = nil; progress = nil }
            return loading
        }
        running?.cancel()
    }
}

/// Apple's on-device recognizer over recorded samples. Always ready, so it is the fallback.
final class AppleSpeechEngine: TranscriptionEngine, @unchecked Sendable {
    let kind = TranscriptionEngineKind.apple
    private let defaultLocale: Locale

    init(locale: Locale = .current) {
        defaultLocale = locale
    }

    private func recognizer(language: String?) -> SFSpeechRecognizer? {
        if let language { return SFSpeechRecognizer(locale: Locale(identifier: language)) }
        let candidates = STTLocaleFallback.automaticCandidates(
            currentIdentifier: defaultLocale.identifier,
            preferredLanguages: Locale.preferredLanguages
        )
        var firstAvailable: SFSpeechRecognizer?
        for identifier in candidates {
            guard let candidate = SFSpeechRecognizer(locale: Locale(identifier: identifier)) else { continue }
            if candidate.isAvailable && candidate.supportsOnDeviceRecognition {
                return candidate
            }
            if firstAvailable == nil && candidate.isAvailable {
                firstAvailable = candidate
            }
        }
        return firstAvailable ?? SFSpeechRecognizer(locale: defaultLocale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }

    /// Raised instead of sending audio to Apple's servers under an "on-device" label.
    struct OnDeviceUnavailable: LocalizedError {
        var errorDescription: String? {
            "On-device speech recognition isn't available for this language, so nothing was sent to Apple. Pick another language or engine."
        }
    }

    func availability() async -> EngineAvailability {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return .unavailable("Speech Recognition is not allowed.") }
        guard let recognizer = recognizer(language: nil), recognizer.isAvailable else {
            return .unavailable("Apple speech recognition is unavailable.")
        }
        return recognizer.supportsOnDeviceRecognition ? .ready : .unavailable("On-device speech recognition isn't available for this language.")
    }

    func prepare(progress: (@Sendable (Double) -> Void)?) async throws {}

    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        guard let recognizer = recognizer(language: language), recognizer.isAvailable else {
            throw TranscriptionError.notReady(.apple)
        }
        // "Apple on-device" means on-device: fail closed rather than fall back to servers.
        guard recognizer.supportsOnDeviceRecognition else { throw OnDeviceUnavailable() }
        let prepared = STTAudioPreparation.prepare(samples, minimumSampleCount: 0)
        guard prepared.hasUsableSignal, let buffer = AudioSamples.buffer(prepared.samples) else { throw TranscriptionError.noSpeech }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.contextualStrings = hints
        request.requiresOnDeviceRecognition = true
        request.append(buffer)
        request.endAudio()
        let run = AppleRecognitionRun()
        let latest = LatestPartial()
        // A recognizer that never calls back is cancelled on the on-device budget.
        // This is not the 8 s, 20 s or 45 s budget used by other subsystems.
        let audioMs = prepared.samples.count / 16
        let timeout = Double(STTSessionPolicy.production.batchGiveUpMs(audioMs: audioMs)) / 1000
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                run.begin(continuation)
                let task = recognizer.recognitionTask(with: request) { result, error in
                    if let result {
                        let heard = result.bestTranscription.formattedString
                        if !heard.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            latest.store(heard)
                        }
                        if result.isFinal { run.finish(.success(latest.load())) }
                    } else if let error {
                        let kept = latest.load().trimmingCharacters(in: .whitespacesAndNewlines)
                        if !kept.isEmpty {
                            run.finish(.success(kept))
                        } else {
                            run.finish(.failure(error))
                        }
                    }
                }
                run.attach(task)
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    let text = latest.load().trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty { run.finish(.failure(AppleRecognitionTimedOut())) }
                    else { run.finish(.success(text)) }
                }
            }
        } onCancel: {
            run.finish(.failure(CancellationError()))
        }
    }
}

/// The newest partial from one recognition callback. The text stays in memory and is not logged.
private final class LatestPartial: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    func store(_ text: String) { lock.withLock { self.text = text } }
    func load() -> String { lock.withLock { text } }
}

struct AppleRecognitionTimedOut: LocalizedError {
    var errorDescription: String? { "Apple speech recognition did not answer in time." }
}

/// One recognition request: the first of result, error, timeout and cancellation resumes the
/// continuation exactly once, and the recognition task is cancelled with it.
private final class AppleRecognitionRun: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String, Error>?
    private var task: SFSpeechRecognitionTask?
    private var done = false

    func begin(_ continuation: CheckedContinuation<String, Error>) {
        let alreadyDone = lock.withLock { () -> Bool in
            if done { return true }
            self.continuation = continuation
            return false
        }
        if alreadyDone { continuation.resume(throwing: CancellationError()) }
    }

    func attach(_ task: SFSpeechRecognitionTask) {
        let lost = lock.withLock { () -> Bool in
            if done { return true }
            self.task = task
            return false
        }
        if lost { task.cancel() }
    }

    func finish(_ result: Result<String, Error>) {
        let (pending, running) = lock.withLock { () -> (CheckedContinuation<String, Error>?, SFSpeechRecognitionTask?) in
            guard !done else { return (nil, nil) }
            done = true
            defer { continuation = nil; task = nil }
            return (continuation, task)
        }
        running?.cancel()
        pending?.resume(with: result)
    }
}

/// 16 kHz mono Float audio, the format every engine takes.
enum AudioSamples {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        return buffer
    }

    /// Why a file could not be turned into samples (never a silent empty result).
    struct LoadError: LocalizedError {
        let errorDescription: String?
    }

    /// Reads any audio or movie file into 16 kHz mono samples, one chunk at a time so a long
    /// recording never needs one buffer for the whole file.
    static func load(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard file.length > 0 else { throw LoadError(errorDescription: "That file has no audio.") }
        let resampler = Resampler(from: format)
        guard resampler.canConvert else {
            throw LoadError(errorDescription: "That audio format can't be converted.")
        }
        let chunk: AVAudioFrameCount = 65_536
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else {
            throw LoadError(errorDescription: "Not enough memory to read the file.")
        }
        var samples: [Float] = []
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: chunk)
            if buffer.frameLength == 0 { break }
            samples += try resampler.convertChecked(buffer, final: file.framePosition >= file.length)
        }
        guard !samples.isEmpty else { throw LoadError(errorDescription: "That file has no audio.") }
        return samples
    }

    /// Converts microphone buffers to 16 kHz mono as they arrive.
    /// Multi-channel inputs (>1 ch, such as USB audio interfaces or aggregate devices) are mixed
    /// down to mono Float32 first so AVAudioConverter never returns nil and active channels > 0
    /// are preserved at full level.
    final class Resampler: @unchecked Sendable {
        private var expectedInputFormat: AVAudioFormat
        private var monoInputFormat: AVAudioFormat?
        private var converter: AVAudioConverter?
        private var ratio: Double
        // Converter state belongs to one ordered stream. Never make a live audio callback wait
        // on an overlapping conversion; convert drops that failure, convertChecked reports it.
        private let conversionLock: NSLock
        private let logLock = NSLock()
        private var loggedLiveError = false

        var canConvert: Bool { conversionLock.withLock { converter != nil } }

        init(from input: AVAudioFormat, conversionLock: NSLock = NSLock()) {
            expectedInputFormat = input
            if input.channelCount > 1 {
                let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: input.sampleRate, channels: 1, interleaved: false)
                monoInputFormat = mono
                converter = mono.flatMap { AVAudioConverter(from: $0, to: AudioSamples.format) }
            } else {
                monoInputFormat = nil
                converter = AVAudioConverter(from: input, to: AudioSamples.format)
            }
            ratio = input.sampleRate > 0 ? (AudioSamples.format.sampleRate / input.sampleRate) : 1
            self.conversionLock = conversionLock
        }

        private func reconfigureLocked(for input: AVAudioFormat) {
            expectedInputFormat = input
            if input.channelCount > 1 {
                let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: input.sampleRate, channels: 1, interleaved: false)
                monoInputFormat = mono
                converter = mono.flatMap { AVAudioConverter(from: $0, to: AudioSamples.format) }
            } else {
                monoInputFormat = nil
                converter = AVAudioConverter(from: input, to: AudioSamples.format)
            }
            ratio = input.sampleRate > 0 ? (AudioSamples.format.sampleRate / input.sampleRate) : 1
        }

        private static func formatMatches(_ a: AVAudioFormat, _ b: AVAudioFormat) -> Bool {
            a.sampleRate == b.sampleRate
                && a.channelCount == b.channelCount
                && a.commonFormat == b.commonFormat
                && a.isInterleaved == b.isInterleaved
        }

        /// `final` flushes the converter; leave it off between microphone buffers. A failed buffer
        /// is dropped here: the live path logs the first error once, files use `convertChecked`.
        func convert(_ buffer: AVAudioPCMBuffer, final: Bool = false) -> [Float] {
            do {
                return try convertChecked(buffer, final: final)
            } catch {
                let shouldLog = logLock.withLock { () -> Bool in
                    guard !loggedLiveError else { return false }
                    loggedLiveError = true
                    return true
                }
                if shouldLog {
                    VoiceLog.log("audio", "resampler error: \(error.localizedDescription)")
                }
                return []
            }
        }

        /// Drains any buffered FIR tail samples remaining in the converter when capture stops.
        func flush() -> [Float] {
            guard conversionLock.try() else { return [] }
            defer { conversionLock.unlock() }
            guard let converter else { return [] }
            guard let output = AVAudioPCMBuffer(pcmFormat: AudioSamples.format, frameCapacity: 512) else { return [] }
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                return nil
            }
            defer { converter.reset() }
            guard status != .error, error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else {
                return []
            }
            return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        }

        /// Like `convert`, but a converter failure throws instead of returning an empty chunk, so a
        /// file transcript is never built from a partial conversion.
        func convertChecked(_ buffer: AVAudioPCMBuffer, final: Bool = false) throws -> [Float] {
            guard buffer.frameLength > 0 else { return [] }
            guard conversionLock.try() else {
                throw LoadError(errorDescription: "Audio conversion is already in progress. Nothing was transcribed.")
            }
            defer { conversionLock.unlock() }
            if !Self.formatMatches(buffer.format, expectedInputFormat) {
                reconfigureLocked(for: buffer.format)
            }
            guard let converter else { throw LoadError(errorDescription: "That audio format can't be converted.") }
            let sourceBuffer: AVAudioPCMBuffer
            if let monoInputFormat, buffer.format.channelCount > 1 {
                guard let downmixed = Self.downmixToMono(buffer, format: monoInputFormat) else {
                    throw LoadError(errorDescription: "Multi-channel audio could not be mixed down to mono.")
                }
                sourceBuffer = downmixed
            } else {
                sourceBuffer = buffer
            }
            let capacity = AVAudioFrameCount(Double(sourceBuffer.frameLength) * ratio) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: AudioSamples.format, frameCapacity: capacity) else {
                throw LoadError(errorDescription: "Not enough memory to convert the file.")
            }
            let input = PCMConversionInput(buffer: sourceBuffer, final: final)
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, inputStatus in
                input.take(status: inputStatus)
            }
            if status == .error || error != nil {
                throw LoadError(errorDescription: "Converting the audio failed: \(error?.localizedDescription ?? "unknown error"). Nothing was transcribed.")
            }
            guard let channel = output.floatChannelData?[0] else {
                throw LoadError(errorDescription: "Converting the audio failed. Nothing was transcribed.")
            }
            return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
        }

        /// Downmixes a multi-channel PCM buffer to 1-channel Float32 at the same sample rate.
        /// Averages only channels carrying signal so a microphone plugged into input 2 on a
        /// stereo or multi-channel interface is not halved or silenced by an unused input 1.
        private static func downmixToMono(_ buffer: AVAudioPCMBuffer, format: AVAudioFormat) -> AVAudioPCMBuffer? {
            let frames = Int(buffer.frameLength)
            let channelCount = Int(buffer.format.channelCount)
            guard frames > 0, channelCount > 1,
                  let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
                  let dst = out.floatChannelData?[0] else { return nil }
            out.frameLength = buffer.frameLength

            if buffer.format.commonFormat == .pcmFormatFloat32,
               !buffer.format.isInterleaved,
               let channels = buffer.floatChannelData {
                var active: [Int] = []
                active.reserveCapacity(channelCount)
                for ch in 0..<channelCount {
                    let ptr = channels[ch]
                    var maxMag: Float = 0
                    for i in 0..<frames {
                        let s = ptr[i]
                        if s.isFinite {
                            let mag = abs(s)
                            if mag > maxMag { maxMag = mag }
                        }
                    }
                    if maxMag > 1e-6 { active.append(ch) }
                }
                if active.isEmpty {
                    let ptr = channels[0]
                    for i in 0..<frames { dst[i] = ptr[i].isFinite ? ptr[i] : 0 }
                } else if active.count == 1 {
                    let ptr = channels[active[0]]
                    for i in 0..<frames { dst[i] = ptr[i].isFinite ? ptr[i] : 0 }
                } else {
                    let inv = 1.0 / Float(active.count)
                    for i in 0..<frames {
                        var sum: Float = 0
                        for ch in active {
                            let s = channels[ch][i]
                            if s.isFinite { sum += s }
                        }
                        dst[i] = sum * inv
                    }
                }
                return out
            }

            // Interleaved Float32 / Int16 / Int32 fallback: convert via AVAudioConverter.
            guard let fallback = AVAudioConverter(from: buffer.format, to: format) else { return nil }
            let input = PCMConversionInput(buffer: buffer, final: true)
            var error: NSError?
            let status = fallback.convert(to: out, error: &error) { _, inputStatus in
                input.take(status: inputStatus)
            }
            return (status != .error && error == nil && out.frameLength > 0) ? out : nil
        }
    }
}
