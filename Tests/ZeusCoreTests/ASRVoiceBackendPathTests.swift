import Foundation
import Testing
@testable import ZeusCore

@Suite("ASR voice backend path")
struct ASRVoiceBackendPathTests {
    @Test func chosenWordsStayAndLiveWordsDoNotStartAnotherBackend() {
        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .whisperKit,
            outcome: .text("  open notes  "),
            live: "open note",
            cancelled: false,
            samplesUsable: true
        ) == .chosen("open notes"))

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .whisperKit,
            outcome: .failed("model stopped"),
            live: " hello ",
            cancelled: false,
            samplesUsable: true
        ) == .live(text: "hello", toast: DictationFallback.toast(for: .whisperKit)))

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .parakeet,
            outcome: .text("   "),
            live: "hello",
            cancelled: false,
            samplesUsable: true
        ) == .live(text: "hello", toast: nil))

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .parakeet,
            outcome: .text("  "),
            live: "",
            cancelled: false,
            samplesUsable: true
        ) == .silent)
    }

    @Test func aFailedEngineWithNoLiveWordsAsksAppleOnly() {
        let toast = DictationFallback.toast(for: .whisperKit)
        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .whisperKit,
            outcome: .failed("x"),
            live: "  ",
            cancelled: false,
            samplesUsable: true
        ) == .apple(toast: toast))

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .openAI,
            outcome: .failed("offline"),
            live: "",
            cancelled: false,
            samplesUsable: true
        ) == .apple(toast: DictationFallback.toast(for: .openAI)))

        #expect(ASRVoiceBackendPath.appleRecovery == [.apple])
        #expect(!ASRVoiceBackendPath.appleRecovery.contains { $0.isCloud })
        #expect(!ASRVoiceBackendPath.appleRecovery.contains(.whisperKit))
    }

    @Test func aCancellationOrUnusableSamplesOrARepeatOfAppleStartsNothing() {
        #expect(ASRVoiceBackendPath.samplesUsable([]) == false)
        #expect(ASRVoiceBackendPath.samplesUsable([.nan]) == false)
        #expect(ASRVoiceBackendPath.samplesUsable([.infinity, 0]) == false)
        #expect(ASRVoiceBackendPath.samplesUsable([0, -0.25]) == true)
        #expect(ASRVoiceBackendPath.stops(CancellationError()))
        #expect(!ASRVoiceBackendPath.stops(TranscriptionError.noSpeech))

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .whisperKit,
            outcome: .failed("x"),
            live: "",
            cancelled: true,
            samplesUsable: true
        ) == .silent)

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .whisperKit,
            outcome: .failed("x"),
            live: "",
            cancelled: false,
            samplesUsable: false
        ) == .silent)

        #expect(ASRVoiceBackendPath.afterChosen(
            chosen: .apple,
            outcome: .failed("x"),
            live: "",
            cancelled: false,
            samplesUsable: true
        ) == .silent)
    }

    @Test func voiceRecoveryAsksAppleOnlyAndACancellationDoesNotWalkTheChain() async throws {
        let recovery = AttemptLog()
        let router = TranscriptionRouter(engines: [
            CountingEngine(kind: .whisperKit, log: recovery, text: "again"),
            CountingEngine(kind: .openAI, log: recovery, text: "cloud"),
            CountingEngine(kind: .apple, log: recovery, fails: true),
        ])
        await #expect(throws: TranscriptionError.noSpeech) {
            try await router.transcribeVoiceRecovery(samples: [0.1, -0.2])
        }
        #expect(recovery.snapshot() == [.apple])

        let idle = AttemptLog()
        let refused = TranscriptionRouter(engines: [
            CountingEngine(kind: .whisperKit, log: idle, text: "local"),
            CountingEngine(kind: .apple, log: idle, text: "apple"),
        ])
        await #expect(throws: TranscriptionError.noSpeech) {
            try await refused.transcribeVoiceRecovery(samples: [.nan])
        }
        await #expect(throws: TranscriptionError.noSpeech) {
            try await refused.transcribeVoiceRecovery(samples: [])
        }
        #expect(idle.snapshot().isEmpty)

        let chain = AttemptLog()
        let cancelled = TranscriptionRouter(engines: [
            CountingEngine(kind: .parakeet, log: chain, cancel: true),
            CountingEngine(kind: .whisperKit, log: chain, text: "should not run"),
            CountingEngine(kind: .apple, log: chain, text: "should not run"),
        ])
        await #expect(throws: CancellationError.self) {
            try await cancelled.transcribe(samples: [0.2], preferred: .parakeet)
        }
        #expect(chain.snapshot() == [.parakeet])
    }
}

private final class AttemptLog: @unchecked Sendable {
    private let lock = NSLock()
    private var kinds: [TranscriptionEngineKind] = []

    func add(_ kind: TranscriptionEngineKind) {
        lock.lock()
        kinds.append(kind)
        lock.unlock()
    }

    func snapshot() -> [TranscriptionEngineKind] {
        lock.lock()
        defer { lock.unlock() }
        return kinds
    }
}

private struct CountingEngine: TranscriptionEngine {
    let kind: TranscriptionEngineKind
    let log: AttemptLog
    var text = "heard"
    var fails = false
    var cancel = false
    var state: EngineAvailability = .ready

    func availability() async -> EngineAvailability { state }
    func prepare(progress: (@Sendable (Double) -> Void)?) async throws {}
    func transcribe(samples: [Float], hints: [String], language: String?) async throws -> String {
        log.add(kind)
        if cancel { throw CancellationError() }
        if fails { throw TranscriptionError.noSpeech }
        return text
    }
}
