import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Sanitized, level-safe, minimum-length-padded 16 kHz mono audio ready for local ASR engines.
public struct STTPreparedAudio: Equatable, Sendable {
    public let samples: [Float]
    public let originalSampleCount: Int
    public let leadingPaddingCount: Int
    public let trailingPaddingCount: Int
    public let hadNonFiniteSamples: Bool
    public let wasAttenuated: Bool
    public let hasUsableSignal: Bool
    public let peakAmplitude: Float

    public init(
        samples: [Float],
        originalSampleCount: Int,
        leadingPaddingCount: Int,
        trailingPaddingCount: Int,
        hadNonFiniteSamples: Bool,
        wasAttenuated: Bool,
        hasUsableSignal: Bool,
        peakAmplitude: Float
    ) {
        self.samples = samples
        self.originalSampleCount = originalSampleCount
        self.leadingPaddingCount = leadingPaddingCount
        self.trailingPaddingCount = trailingPaddingCount
        self.hadNonFiniteSamples = hadNonFiniteSamples
        self.wasAttenuated = wasAttenuated
        self.hasUsableSignal = hasUsableSignal
        self.peakAmplitude = peakAmplitude
    }
}

/// Prepares captured 16 kHz mono Float PCM before handing it to CoreML / FluidAudio / WhisperKit.
/// Sanitizes non-finite values, attenuates over-driven peaks so mel front-ends never distort,
/// and pads short clips cleanly so engines with a minimum-frame floor (FluidAudio requires 1.0 s)
/// handle short voice commands and incremental tails reliably.
public enum STTAudioPreparation {
    public static let sampleRate = 16_000
    /// FluidAudio 0.18.0 rejects clips shorter than 1.0 s with `ASRError.invalidAudioData`.
    public static let minimumParakeetSampleCount = 16_000
    /// 120 ms of leading silence keeps word onsets clear of encoder edge effects.
    public static let preferredLeadingPaddingSamples = 1_920
    public static let minimumUsableAmplitude: Float = 1e-7
    public static let normalizationPeakCeiling: Float = 0.95
    public static let normalizationTargetPeak: Float = 0.90

    public static func prepare(_ rawSamples: [Float], minimumSampleCount: Int = 0) -> STTPreparedAudio {
        guard !rawSamples.isEmpty else {
            return STTPreparedAudio(
                samples: [],
                originalSampleCount: 0,
                leadingPaddingCount: 0,
                trailingPaddingCount: 0,
                hadNonFiniteSamples: false,
                wasAttenuated: false,
                hasUsableSignal: false,
                peakAmplitude: 0
            )
        }

        var sanitized = [Float]()
        sanitized.reserveCapacity(max(rawSamples.count, minimumSampleCount))
        var hadNonFinite = false
        var hasUsableSignal = false
        var peak: Float = 0

        for sample in rawSamples {
            let clean: Float
            if sample.isFinite {
                clean = sample
            } else {
                clean = 0
                hadNonFinite = true
            }
            sanitized.append(clean)
            let magnitude = abs(clean)
            if magnitude > minimumUsableAmplitude {
                hasUsableSignal = true
            }
            if magnitude > peak {
                peak = magnitude
            }
        }

        // Attenuate over-driven captures without ever amplifying quiet noise floors.
        var attenuated = false
        if peak > normalizationPeakCeiling {
            let scale = normalizationTargetPeak / peak
            for index in sanitized.indices {
                sanitized[index] *= scale
            }
            attenuated = true
        }

        let targetCount = max(0, minimumSampleCount)
        guard hasUsableSignal, sanitized.count < targetCount else {
            return STTPreparedAudio(
                samples: sanitized,
                originalSampleCount: rawSamples.count,
                leadingPaddingCount: 0,
                trailingPaddingCount: 0,
                hadNonFiniteSamples: hadNonFinite,
                wasAttenuated: attenuated,
                hasUsableSignal: hasUsableSignal,
                peakAmplitude: peak
            )
        }

        let totalPadding = targetCount - sanitized.count
        let leading = min(preferredLeadingPaddingSamples, totalPadding / 2)
        let trailing = totalPadding - leading
        var padded = [Float]()
        padded.reserveCapacity(targetCount)
        if leading > 0 { padded.append(contentsOf: repeatElement(Float(0), count: leading)) }
        padded.append(contentsOf: sanitized)
        if trailing > 0 { padded.append(contentsOf: repeatElement(Float(0), count: trailing)) }

        return STTPreparedAudio(
            samples: padded,
            originalSampleCount: rawSamples.count,
            leadingPaddingCount: leading,
            trailingPaddingCount: trailing,
            hadNonFiniteSamples: hadNonFinite,
            wasAttenuated: attenuated,
            hasUsableSignal: true,
            peakAmplitude: peak
        )
    }

    /// Trims leading and trailing silence around the voiced region for a single empty-result retry.
    /// Returns nil when no clear voiced region exists or when trimming would keep almost the whole clip.
    public static func extractVoicedWindow(
        from rawSamples: [Float],
        sampleRate: Int = STTAudioPreparation.sampleRate,
        leadingPadSeconds: Double = 0.12,
        trailingPadSeconds: Double = 0.18
    ) -> [Float]? {
        guard sampleRate > 0, !rawSamples.isEmpty else { return nil }
        let frameSamples = max(1, sampleRate / 50) // 20 ms frames
        let frameCount = rawSamples.count / frameSamples
        guard frameCount >= 4 else { return nil }

        var frameRMS = [Float]()
        frameRMS.reserveCapacity(frameCount)
        for frame in 0..<frameCount {
            let start = frame * frameSamples
            let end = start + frameSamples
            var sum: Float = 0
            for idx in start..<end {
                let s = rawSamples[idx].isFinite ? rawSamples[idx] : 0
                sum += s * s
            }
            frameRMS.append(sqrtf(sum / Float(frameSamples)))
        }

        let sorted = frameRMS.sorted()
        let noiseFloor = sorted[min(sorted.count - 1, max(0, Int(Double(sorted.count) * 0.2)))]
        let peak = sorted.last ?? 0
        let threshold = max(Float(0.002), noiseFloor * 2.5)
        guard peak >= threshold else { return nil }

        guard let firstFrame = frameRMS.firstIndex(where: { $0 >= threshold }),
              let lastFrame = frameRMS.lastIndex(where: { $0 >= threshold }) else {
            return nil
        }

        let leadingPad = max(0, Int((leadingPadSeconds * Double(sampleRate)).rounded()))
        let trailingPad = max(0, Int((trailingPadSeconds * Double(sampleRate)).rounded()))
        let sliceStart = max(0, firstFrame * frameSamples - leadingPad)
        let sliceEnd = min(rawSamples.count, (lastFrame + 1) * frameSamples + trailingPad)
        let sliceCount = sliceEnd - sliceStart
        guard sliceCount > 0 else { return nil }
        // Skip retry when the voiced window already spans almost the entire clip.
        guard Double(sliceCount) < Double(rawSamples.count) * 0.85 else { return nil }

        return rawSamples[sliceStart..<sliceEnd].map { $0.isFinite ? $0 : 0 }
    }
}

/// How much of a recording's wall-clock hold time actually reached the capture buffer.
public enum STTCaptureIntegrity: Equatable, Sendable {
    case intact
    case truncated(capturedSeconds: TimeInterval, wallSeconds: TimeInterval)
    case starved(capturedSeconds: TimeInterval, wallSeconds: TimeInterval)
}

/// Distinguishes a dead or flaky microphone route from normal short holds.
public enum STTCaptureIntegrityPolicy {
    public static let minimumAssessableWallSeconds: TimeInterval = 1.5
    public static let starvedCapturedSecondsCeiling: TimeInterval = 0.35
    public static let truncatedCaptureFraction: Double = 0.5
    public static let truncatedMissingSecondsFloor: TimeInterval = 1.0

    public static func assess(wallSeconds: TimeInterval, capturedSeconds: TimeInterval) -> STTCaptureIntegrity {
        guard wallSeconds.isFinite, capturedSeconds.isFinite, wallSeconds >= minimumAssessableWallSeconds else {
            return .intact
        }
        let captured = max(0, capturedSeconds)
        if captured <= starvedCapturedSecondsCeiling {
            return .starved(capturedSeconds: captured, wallSeconds: wallSeconds)
        }
        if captured < wallSeconds * truncatedCaptureFraction,
           wallSeconds - captured >= truncatedMissingSecondsFloor {
            return .truncated(capturedSeconds: captured, wallSeconds: wallSeconds)
        }
        return .intact
    }
}

/// Signal diagnostics computed over captured 16 kHz mono PCM to diagnose empty or poor turns honestly.
public struct STTAudioSignalReport: Equatable, Sendable {
    public static let clippingSampleThreshold: Float = 0.98
    public static let clippingRatioThreshold: Float = 0.01
    public static let elevatedNoiseFloorDb: Float = -45
    public static let lowSignalToNoiseDb: Float = 15

    public let durationSeconds: TimeInterval
    public let peakRMS: Float
    public let truePeak: Float
    public let clipRatio: Float
    public let noiseFloorRMS: Float
    public let frameCount: Int
    public let nonFiniteCount: Int
    public let isDigitalSilence: Bool

    public init(
        durationSeconds: TimeInterval,
        peakRMS: Float,
        truePeak: Float,
        clipRatio: Float,
        noiseFloorRMS: Float,
        frameCount: Int,
        nonFiniteCount: Int,
        isDigitalSilence: Bool
    ) {
        self.durationSeconds = durationSeconds
        self.peakRMS = peakRMS
        self.truePeak = truePeak
        self.clipRatio = clipRatio
        self.noiseFloorRMS = noiseFloorRMS
        self.frameCount = frameCount
        self.nonFiniteCount = nonFiniteCount
        self.isDigitalSilence = isDigitalSilence
    }

    public static func toDecibels(_ rms: Float) -> Float {
        guard rms.isFinite, rms > 0 else { return -120 }
        let db = 20 * log10f(rms)
        return db.isFinite ? db : -120
    }

    public var peakDb: Float { Self.toDecibels(peakRMS) }
    public var truePeakDb: Float { Self.toDecibels(truePeak) }
    public var noiseFloorDb: Float { Self.toDecibels(noiseFloorRMS) }

    public var signalToNoiseDb: Float {
        let snr = peakDb - noiseFloorDb
        return snr.isFinite ? snr : 0
    }

    public var indicatesClipping: Bool {
        clipRatio >= Self.clippingRatioThreshold
            || truePeakDb > -1
            || (peakDb.isFinite && peakDb > -10)
    }

    public var indicatesHighBackgroundNoise: Bool {
        noiseFloorDb.isFinite
            && noiseFloorDb > Self.elevatedNoiseFloorDb
            && signalToNoiseDb < Self.lowSignalToNoiseDb
    }

    public var indicatesTooQuiet: Bool {
        !isDigitalSilence && durationSeconds >= 0.25 && peakDb < -52 && truePeak < 0.004
    }

    public static func analyze(samples: [Float], sampleRate: Int = STTAudioPreparation.sampleRate) -> STTAudioSignalReport {
        guard sampleRate > 0, !samples.isEmpty else {
            return STTAudioSignalReport(
                durationSeconds: 0,
                peakRMS: 0,
                truePeak: 0,
                clipRatio: 0,
                noiseFloorRMS: 0,
                frameCount: 0,
                nonFiniteCount: 0,
                isDigitalSilence: true
            )
        }

        let duration = Double(samples.count) / Double(sampleRate)
        let frameSamples = max(1, sampleRate / 50) // 20 ms
        var truePeak: Float = 0
        var clippedCount = 0
        var nonFiniteCount = 0
        var hasUsableSignal = false
        var frameRMS = [Float]()
        frameRMS.reserveCapacity(max(1, samples.count / frameSamples))

        var frameSum: Float = 0
        var inFrame = 0

        for sample in samples {
            let clean: Float
            if sample.isFinite {
                clean = sample
            } else {
                clean = 0
                nonFiniteCount += 1
            }
            let mag = abs(clean)
            if mag > STTAudioPreparation.minimumUsableAmplitude { hasUsableSignal = true }
            if mag > truePeak { truePeak = mag }
            if mag >= clippingSampleThreshold { clippedCount += 1 }
            frameSum += clean * clean
            inFrame += 1
            if inFrame == frameSamples {
                frameRMS.append(sqrtf(frameSum / Float(frameSamples)))
                frameSum = 0
                inFrame = 0
            }
        }
        if inFrame > 0 {
            frameRMS.append(sqrtf(frameSum / Float(inFrame)))
        }

        let sorted = frameRMS.sorted()
        let peakRMS = sorted.last ?? 0
        let noiseFloor = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.2))]
        let clipRatio = Float(clippedCount) / Float(samples.count)

        return STTAudioSignalReport(
            durationSeconds: duration,
            peakRMS: peakRMS,
            truePeak: truePeak,
            clipRatio: clipRatio,
            noiseFloorRMS: noiseFloor,
            frameCount: frameRMS.count,
            nonFiniteCount: nonFiniteCount,
            isDigitalSilence: !hasUsableSignal
        )
    }
}

/// Actionable diagnosis when a turn finishes without a transcript.
public enum STTEmptyTranscriptDiagnosis: Equatable, Sendable {
    case starvedCapture
    case digitalSilence
    case tooQuiet
    case clipping
    case highBackgroundNoise
    case engineFailed(String)
    case noSpeech

    public var userMessage: String {
        switch self {
        case .starvedCapture:
            "Microphone stopped delivering audio. Check your input device and try again."
        case .digitalSilence:
            "Microphone delivered silence. Check that your input is not muted."
        case .tooQuiet:
            "Audio was too quiet to hear. Speak closer or raise input volume."
        case .clipping:
            "Microphone input is clipping. Lower input gain or step back."
        case .highBackgroundNoise:
            "Background noise drowned out your voice. Move closer to the mic."
        case .engineFailed(let reason):
            reason
        case .noSpeech:
            "No speech was heard."
        }
    }

    public var shortNotchMessage: String {
        switch self {
        case .starvedCapture: "Microphone delivered no audio"
        case .digitalSilence: "Microphone is muted or silent"
        case .tooQuiet: "Audio too quiet to transcribe"
        case .clipping: "Microphone input is clipping"
        case .highBackgroundNoise: "Too much background noise"
        case .engineFailed(let reason): reason
        case .noSpeech: "No speech heard"
        }
    }

    public static func diagnose(
        integrity: STTCaptureIntegrity,
        signal: STTAudioSignalReport,
        engineError: String?
    ) -> STTEmptyTranscriptDiagnosis {
        if case .starved = integrity { return .starvedCapture }
        if signal.isDigitalSilence && signal.durationSeconds >= 0.2 { return .digitalSilence }
        if let engineError {
            let trimmed = engineError.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return .engineFailed(trimmed) }
        }
        if signal.isDigitalSilence { return .noSpeech }
        if signal.indicatesClipping { return .clipping }
        if signal.indicatesHighBackgroundNoise { return .highBackgroundNoise }
        if signal.indicatesTooQuiet { return .tooQuiet }
        return .noSpeech
    }
}

/// Decides when a running capture graph stalled or went digitally silent and should be rebuilt.
public enum STTCaptureStallPolicy {
    public static let stalledAfterSeconds: TimeInterval = 1.2
    public static let firstBufferGraceSeconds: TimeInterval = 2.0
    public static let digitalSilenceRestartAfterSeconds: TimeInterval = 1.0
    public static let maximumStallRestarts = 2
    public static let maximumDigitalSilenceRestarts = 1

    public static func shouldRestartForStall(
        secondsSinceSessionStart: TimeInterval,
        secondsSinceLastDelivery: TimeInterval?,
        stallRestartsSoFar: Int
    ) -> Bool {
        guard secondsSinceSessionStart.isFinite,
              stallRestartsSoFar < maximumStallRestarts else { return false }
        guard let secondsSinceLastDelivery,
              secondsSinceLastDelivery.isFinite,
              secondsSinceLastDelivery <= secondsSinceSessionStart else {
            return secondsSinceSessionStart >= firstBufferGraceSeconds
        }
        return secondsSinceLastDelivery >= stalledAfterSeconds
    }

    public static func shouldRestartForDigitalSilence(
        secondsSinceSessionStart: TimeInterval,
        secondsSinceLastDelivery: TimeInterval?,
        secondsSinceDigitalSilenceBegan: TimeInterval?,
        captureHasNonZeroAudio: Bool,
        stallRestartsSoFar: Int,
        digitalSilenceRestartsSoFar: Int
    ) -> Bool {
        guard !captureHasNonZeroAudio,
              secondsSinceSessionStart.isFinite,
              stallRestartsSoFar < maximumStallRestarts,
              digitalSilenceRestartsSoFar < maximumDigitalSilenceRestarts,
              let secondsSinceLastDelivery,
              secondsSinceLastDelivery.isFinite,
              secondsSinceLastDelivery <= secondsSinceSessionStart,
              let secondsSinceDigitalSilenceBegan,
              secondsSinceDigitalSilenceBegan.isFinite else { return false }
        let silenceDuration = min(secondsSinceDigitalSilenceBegan, secondsSinceSessionStart)
        return silenceDuration >= digitalSilenceRestartAfterSeconds
    }
}

/// Raised when a local CoreML / ANE / SpeechAnalyzer decode hangs past its deadline.
public struct STTDecodeTimeoutError: LocalizedError, Equatable, Sendable {
    public let engineName: String

    public init(engineName: String = "Speech model") {
        self.engineName = engineName
    }

    public var errorDescription: String? {
        "\(engineName) timed out while transcribing."
    }
}

/// Bounds a decode that ignores Swift task cancellation (CoreML / ANE / WhisperKit / FluidAudio).
/// On timeout, `onTimeout` resets the wedged model instance before returning control so the next
/// dictation starts fresh instead of locking up until relaunch.
public enum STTDecodeDeadline {
    public static func budget(forAudioDuration duration: TimeInterval) -> Duration {
        let safeDuration = duration.isFinite ? max(0, duration) : 0
        let seconds = max(20.0, min(180.0, safeDuration * 3.0))
        return .seconds(seconds)
    }

    public static func run<T: Sendable>(
        timeout: Duration,
        engineName: String = "Speech model",
        onTimeout: @escaping @Sendable () -> Void = {},
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let gate = Gate<T>()
        let work = Task {
            do {
                gate.resume(with: .success(try await operation()))
            } catch {
                gate.resume(with: .failure(error))
            }
        }
        let timeoutError = STTDecodeTimeoutError(engineName: engineName)
        let timer = Task {
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            gate.resume(with: .failure(timeoutError))
            work.cancel()
        }
        defer { timer.cancel() }
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    gate.install(continuation)
                }
            } onCancel: {
                work.cancel()
                gate.resume(with: .failure(CancellationError()))
            }
        } catch let err as STTDecodeTimeoutError {
            onTimeout()
            throw err
        }
    }

    private final class Gate<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Error>?
        private var pending: Result<T, Error>?
        private var finished = false

        func install(_ continuation: CheckedContinuation<T, Error>) {
            let ready: Result<T, Error>? = lock.withLock {
                if let pending {
                    self.pending = nil
                    return pending
                }
                self.continuation = continuation
                return nil
            }
            if let ready {
                continuation.resume(with: ready)
            }
        }

        func resume(with result: Result<T, Error>) {
            let target: CheckedContinuation<T, Error>? = lock.withLock {
                guard !finished else { return nil }
                finished = true
                guard let continuation else {
                    pending = result
                    return nil
                }
                self.continuation = nil
                return continuation
            }
            target?.resume(with: result)
        }
    }
}

/// One-shot transient retry for ANE / CoreML hiccups that never replays cancellation or timeouts.
public enum STTTransientRetry {
    public static func isRetriable(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if error is STTDecodeTimeoutError { return false }
        if let transcription = error as? TranscriptionError {
            switch transcription {
            case .noEngine, .notReady, .noSpeech:
                return false
            }
        }
        return true
    }

    public static func runOnce<Value>(
        operation: () async throws -> Value,
        shouldRetryValue: (Value) -> Bool = { _ in false }
    ) async throws -> Value {
        let value: Value
        do {
            value = try await operation()
        } catch {
            guard isRetriable(error), !Task.isCancelled else { throw error }
            return try await operation()
        }
        guard shouldRetryValue(value) else { return value }
        try Task.checkCancellation()
        return try await operation()
    }
}

/// Resolves automatic locale candidates so international region hybrids (such as en_FR or en_BR)
/// fall back to an installed on-device locale for the same language before trying en-US.
public enum STTLocaleFallback {
    private static let canonicalByLanguage: [String: [String]] = [
        "en": ["en-US", "en-GB", "en-AU", "en-CA"],
        "fr": ["fr-FR", "fr-CA"],
        "pt": ["pt-BR", "pt-PT"],
        "es": ["es-ES", "es-MX", "es-US"],
        "de": ["de-DE"],
        "it": ["it-IT"],
        "nl": ["nl-NL"],
        "ja": ["ja-JP"],
        "ko": ["ko-KR"],
        "zh": ["zh-CN", "zh-TW", "zh-HK"],
    ]

    public static func automaticCandidates(
        currentIdentifier: String,
        preferredLanguages: [String] = []
    ) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []

        func append(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let normalized = trimmed.replacingOccurrences(of: "_", with: "-")
            let key = normalized.lowercased()
            if seen.insert(key).inserted {
                result.append(normalized)
            }
        }

        func appendCanonical(for identifier: String) {
            if let code = DictationLanguage.engineLanguageCode(for: identifier),
               let canonical = canonicalByLanguage[code] {
                for locale in canonical { append(locale) }
            }
        }

        append(currentIdentifier)
        appendCanonical(for: currentIdentifier)

        for preferred in preferredLanguages {
            append(preferred)
            appendCanonical(for: preferred)
        }

        append("en-US")
        return result
    }
}

/// Actionable copy when text insertion falls back to the clipboard because Accessibility is missing or stale.
public enum STTAccessibilityTrustPolicy {
    public static let previouslyGrantedDefaultsKey = "dictation.accessibilityPreviouslyGranted"

    public static func copiedOnlyMessage(accessibilityTrusted: Bool, previouslyGranted: Bool) -> String {
        if accessibilityTrusted {
            return "Copied. Press \u{2318}V to paste."
        }
        if previouslyGranted {
            return "Copied. Re-enable Zeus in Accessibility after rebuilding, or press \u{2318}V."
        }
        return "Copied. Allow Accessibility in System Settings to auto-paste, or press \u{2318}V."
    }
}

/// Picks secondary local fallback engines after a chosen engine fails or times out,
/// avoiding a dead Apple on-device fallback when Speech Recognition is unavailable.
public enum STTRecoveryFallbackPolicy {
    public static func fallbackCandidates(
        after failed: TranscriptionEngineKind,
        readyLocalEngines: Set<TranscriptionEngineKind>,
        appleOnDeviceAvailable: Bool
    ) -> [TranscriptionEngineKind] {
        var ordered: [TranscriptionEngineKind] = []
        for candidate in EngineSelection.fallbackOrder where candidate != failed && candidate != .apple {
            if readyLocalEngines.contains(candidate) {
                ordered.append(candidate)
            }
        }
        if failed != .apple && appleOnDeviceAvailable {
            ordered.append(.apple)
        }
        return ordered
    }
}
