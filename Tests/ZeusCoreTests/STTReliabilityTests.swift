import Foundation
import Testing
@testable import ZeusCore

@Suite("STT reliability primitives")
struct STTReliabilityTests {
    // MARK: - Audio preparation

    @Test func audioPreparationSanitizesNonFiniteAndAttenuatesOverdrivenPeaks() {
        let raw: [Float] = [Float.nan, Float.infinity, -Float.infinity, 1.8, -0.9, 0.45]
        let prepared = STTAudioPreparation.prepare(raw)
        #expect(prepared.hadNonFiniteSamples)
        #expect(prepared.wasAttenuated)
        #expect(prepared.hasUsableSignal)
        #expect(prepared.samples.count == raw.count)
        let allFinite = prepared.samples.allSatisfy(\.isFinite)
        #expect(allFinite)
        #expect(prepared.samples[0] == 0)
        #expect(prepared.samples[1] == 0)
        #expect(prepared.samples[2] == 0)
        let peak = prepared.samples.map { abs($0) }.max() ?? 0
        #expect(abs(peak - STTAudioPreparation.normalizationTargetPeak) < 0.001)
    }

    @Test func audioPreparationDoesNotAmplifyQuietSignal() {
        let raw = Array(repeating: Float(0.05), count: 800)
        let prepared = STTAudioPreparation.prepare(raw)
        #expect(!prepared.wasAttenuated)
        #expect(prepared.hasUsableSignal)
        #expect(prepared.samples == raw)
    }

    @Test func audioPreparationPadsShortClipToParakeetMinimumFloor() {
        let raw = Array(repeating: Float(0.2), count: 4_000) // 0.25 s at 16 kHz
        let prepared = STTAudioPreparation.prepare(raw, minimumSampleCount: STTAudioPreparation.minimumParakeetSampleCount)
        #expect(prepared.samples.count == STTAudioPreparation.minimumParakeetSampleCount)
        #expect(prepared.originalSampleCount == 4_000)
        #expect(prepared.leadingPaddingCount == STTAudioPreparation.preferredLeadingPaddingSamples)
        #expect(prepared.leadingPaddingCount + prepared.originalSampleCount + prepared.trailingPaddingCount == STTAudioPreparation.minimumParakeetSampleCount)
        #expect(prepared.samples[0] == 0)
        #expect(prepared.samples[prepared.leadingPaddingCount] == Float(0.2))
        #expect(prepared.samples.last == 0)
    }

    @Test func audioPreparationDoesNotPadDigitalSilence() {
        let zeros = Array(repeating: Float(0), count: 4_000)
        let prepared = STTAudioPreparation.prepare(zeros, minimumSampleCount: STTAudioPreparation.minimumParakeetSampleCount)
        #expect(!prepared.hasUsableSignal)
        #expect(prepared.leadingPaddingCount == 0)
        #expect(prepared.trailingPaddingCount == 0)
        #expect(prepared.samples.count == 4_000)
    }

    @Test func extractVoicedWindowTrimsLongLeadingAndTrailingSilence() throws {
        // 1.0 s silence + 0.5 s speech tone + 1.0 s silence = 2.5 s at 16 kHz
        var samples = Array(repeating: Float(0), count: 16_000)
        for i in 0..<8_000 {
            samples.append(Float(sin(2.0 * Double.pi * 440.0 * Double(i) / 16_000.0) * 0.25))
        }
        samples.append(contentsOf: repeatElement(Float(0), count: 16_000))
        let window = try #require(STTAudioPreparation.extractVoicedWindow(from: samples))
        #expect(window.count < samples.count)
        #expect(window.count >= 8_000)
        let hasVoicedPeak = window.contains { abs($0) > 0.1 }
        #expect(hasVoicedPeak)
    }

    @Test func extractVoicedWindowReturnsNilWhenClipIsAlreadyMostlyVoiced() {
        let voiced = (0..<16_000).map { Float(sin(2.0 * Double.pi * 440.0 * Double($0) / 16_000.0) * 0.2) }
        #expect(STTAudioPreparation.extractVoicedWindow(from: voiced) == nil)
    }

    // MARK: - Capture integrity & signal report

    @Test func captureIntegrityClassifiesShortHoldStarvedTruncatedAndIntact() {
        #expect(STTCaptureIntegrityPolicy.assess(wallSeconds: 0.8, capturedSeconds: 0.1) == .intact)
        #expect(STTCaptureIntegrityPolicy.assess(wallSeconds: 2.0, capturedSeconds: 0.1) == .starved(capturedSeconds: 0.1, wallSeconds: 2.0))
        #expect(STTCaptureIntegrityPolicy.assess(wallSeconds: 4.0, capturedSeconds: 1.0) == .truncated(capturedSeconds: 1.0, wallSeconds: 4.0))
        #expect(STTCaptureIntegrityPolicy.assess(wallSeconds: 3.0, capturedSeconds: 2.7) == .intact)
    }

    @Test func signalReportIdentifiesDigitalSilenceQuietClippingAndHighNoise() {
        let silent = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0), count: 8_000))
        #expect(silent.isDigitalSilence)
        #expect(!silent.indicatesTooQuiet)

        let quiet = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0.0005), count: 8_000))
        #expect(!quiet.isDigitalSilence)
        #expect(quiet.indicatesTooQuiet)

        let clipped = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0.995), count: 8_000))
        #expect(clipped.indicatesClipping)

        // Constant -30 dB noise floor with virtually no SNR separation.
        let noisy = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0.03), count: 16_000))
        #expect(noisy.indicatesHighBackgroundNoise)
    }

    @Test func emptyTranscriptDiagnosisPrioritizesActionableCauses() {
        let silentReport = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0), count: 8_000))
        #expect(
            STTEmptyTranscriptDiagnosis.diagnose(
                integrity: .starved(capturedSeconds: 0, wallSeconds: 2.0),
                signal: silentReport,
                engineError: "ignored"
            ) == .starvedCapture
        )
        #expect(
            STTEmptyTranscriptDiagnosis.diagnose(
                integrity: .intact,
                signal: silentReport,
                engineError: "ignored"
            ) == .digitalSilence
        )
        let normalTone = (0..<16_000).map { Float(sin(2.0 * Double.pi * 300.0 * Double($0) / 16_000.0) * 0.1) }
        let normalReport = STTAudioSignalReport.analyze(samples: normalTone)
        #expect(
            STTEmptyTranscriptDiagnosis.diagnose(
                integrity: .intact,
                signal: normalReport,
                engineError: "WhisperKit timed out while transcribing."
            ) == .engineFailed("WhisperKit timed out while transcribing.")
        )
        let quietReport = STTAudioSignalReport.analyze(samples: Array(repeating: Float(0.0005), count: 8_000))
        #expect(
            STTEmptyTranscriptDiagnosis.diagnose(
                integrity: .intact,
                signal: quietReport,
                engineError: nil
            ) == .tooQuiet
        )
        #expect(STTEmptyTranscriptDiagnosis.noSpeech.userMessage == "No speech was heard.")
        #expect(STTEmptyTranscriptDiagnosis.noSpeech.shortNotchMessage == "No speech heard")
    }

    // MARK: - Capture stall & digital silence watchdog policy

    @Test func captureStallPolicyTriggersAfterFirstBufferGraceAndMidStreamGap() {
        // Before first buffer arrives: wait for firstBufferGraceSeconds (2.0 s).
        #expect(!STTCaptureStallPolicy.shouldRestartForStall(
            secondsSinceSessionStart: 1.5,
            secondsSinceLastDelivery: nil,
            stallRestartsSoFar: 0
        ))
        #expect(STTCaptureStallPolicy.shouldRestartForStall(
            secondsSinceSessionStart: 2.1,
            secondsSinceLastDelivery: nil,
            stallRestartsSoFar: 0
        ))
        // After delivery started: restart after stalledAfterSeconds (1.2 s) without buffers.
        #expect(!STTCaptureStallPolicy.shouldRestartForStall(
            secondsSinceSessionStart: 3.0,
            secondsSinceLastDelivery: 0.8,
            stallRestartsSoFar: 0
        ))
        #expect(STTCaptureStallPolicy.shouldRestartForStall(
            secondsSinceSessionStart: 3.0,
            secondsSinceLastDelivery: 1.3,
            stallRestartsSoFar: 1
        ))
        // Respect maximum restart budget.
        #expect(!STTCaptureStallPolicy.shouldRestartForStall(
            secondsSinceSessionStart: 5.0,
            secondsSinceLastDelivery: 2.5,
            stallRestartsSoFar: STTCaptureStallPolicy.maximumStallRestarts
        ))
    }

    @Test func digitalSilencePolicyTriggersOnceWhenOnlyZerosArrive() {
        #expect(STTCaptureStallPolicy.shouldRestartForDigitalSilence(
            secondsSinceSessionStart: 1.3,
            secondsSinceLastDelivery: 0.05,
            secondsSinceDigitalSilenceBegan: 1.1,
            captureHasNonZeroAudio: false,
            stallRestartsSoFar: 0,
            digitalSilenceRestartsSoFar: 0
        ))
        // Never restart once real audio has been heard or restart budget is spent.
        #expect(!STTCaptureStallPolicy.shouldRestartForDigitalSilence(
            secondsSinceSessionStart: 1.3,
            secondsSinceLastDelivery: 0.05,
            secondsSinceDigitalSilenceBegan: 1.1,
            captureHasNonZeroAudio: true,
            stallRestartsSoFar: 0,
            digitalSilenceRestartsSoFar: 0
        ))
        #expect(!STTCaptureStallPolicy.shouldRestartForDigitalSilence(
            secondsSinceSessionStart: 2.5,
            secondsSinceLastDelivery: 0.05,
            secondsSinceDigitalSilenceBegan: 1.2,
            captureHasNonZeroAudio: false,
            stallRestartsSoFar: 1,
            digitalSilenceRestartsSoFar: STTCaptureStallPolicy.maximumDigitalSilenceRestarts
        ))
    }

    // MARK: - Decode deadline & transient retry

    @Test func decodeDeadlineReturnsResultWithinBudget() async throws {
        let value = try await STTDecodeDeadline.run(timeout: .seconds(2), engineName: "TestEngine") {
            "hello world"
        }
        #expect(value == "hello world")
        #expect(STTDecodeDeadline.budget(forAudioDuration: 2.0) == .seconds(20))
        #expect(STTDecodeDeadline.budget(forAudioDuration: 20.0) == .seconds(60))
        #expect(STTDecodeDeadline.budget(forAudioDuration: 120.0) == .seconds(180))
    }

    @Test func decodeDeadlineTimesOutAndInvokesOnTimeoutHook() async {
        final class Flag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func mark() { lock.withLock { value = true } }
            var marked: Bool { lock.withLock { value } }
        }
        let resetCalled = Flag()
        do {
            _ = try await STTDecodeDeadline.run(
                timeout: .milliseconds(60),
                engineName: "Parakeet",
                onTimeout: { resetCalled.mark() }
            ) {
                try await Task.sleep(for: .seconds(5))
                return "late"
            }
            Issue.record("Expected STTDecodeTimeoutError")
        } catch let error as STTDecodeTimeoutError {
            #expect(error.engineName == "Parakeet")
            #expect(resetCalled.marked)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func transientRetryRetriesTransientFailureOnceAndNeverRetriesTerminalErrors() async throws {
        struct TransientBoom: Error {}
        var attempts = 0
        let recovered = try await STTTransientRetry.runOnce {
            attempts += 1
            if attempts == 1 { throw TransientBoom() }
            return "recovered"
        }
        #expect(recovered == "recovered")
        #expect(attempts == 2)

        #expect(!STTTransientRetry.isRetriable(CancellationError()))
        #expect(!STTTransientRetry.isRetriable(STTDecodeTimeoutError(engineName: "Whisper")))
        #expect(!STTTransientRetry.isRetriable(TranscriptionError.notReady(.parakeet)))
        #expect(!STTTransientRetry.isRetriable(TranscriptionError.noSpeech))
        #expect(!STTTransientRetry.isRetriable(TranscriptionError.noEngine))
        #expect(STTTransientRetry.isRetriable(TransientBoom()))
    }

    // MARK: - Locale fallback, Accessibility trust & Recovery fallback

    @Test func localeFallbackResolvesInternationalHybridLocalesToCanonicalInstalledLocales() {
        let candidates = STTLocaleFallback.automaticCandidates(
            currentIdentifier: "en_FR",
            preferredLanguages: ["en-FR", "fr-FR"]
        )
        #expect(candidates.first == "en-FR")
        #expect(candidates.contains("en-US"))
        #expect(candidates.contains("en-GB"))
        #expect(candidates.contains("fr-FR"))
        let enUSIndex = candidates.firstIndex(of: "en-US") ?? Int.max
        let frFRIndex = candidates.firstIndex(of: "fr-FR") ?? Int.max
        #expect(enUSIndex < frFRIndex)
    }

    @Test func accessibilityTrustPolicyDistinguishesTrustedFreshAndStaleAfterRebuild() {
        #expect(STTAccessibilityTrustPolicy.copiedOnlyMessage(accessibilityTrusted: true, previouslyGranted: false) == "Copied. Press \u{2318}V to paste.")
        let stale = STTAccessibilityTrustPolicy.copiedOnlyMessage(accessibilityTrusted: false, previouslyGranted: true)
        #expect(stale.contains("Re-enable Zeus in Accessibility"))
        let fresh = STTAccessibilityTrustPolicy.copiedOnlyMessage(accessibilityTrusted: false, previouslyGranted: false)
        #expect(fresh.contains("Allow Accessibility in System Settings"))
    }

    @Test func recoveryFallbackPrefersReadyLocalEnginesAndSkipsUnavailableApple() {
        let withApple = STTRecoveryFallbackPolicy.fallbackCandidates(
            after: .whisperKit,
            readyLocalEngines: [.whisperKit, .parakeet, .whisper],
            appleOnDeviceAvailable: true
        )
        #expect(withApple.first == .parakeet)
        #expect(withApple.contains(.whisper))
        #expect(withApple.last == .apple)
        #expect(!withApple.contains(.whisperKit))

        let withoutApple = STTRecoveryFallbackPolicy.fallbackCandidates(
            after: .parakeet,
            readyLocalEngines: [.parakeet, .whisperKit],
            appleOnDeviceAvailable: false
        )
        #expect(withoutApple == [.whisperKit])
    }
}
