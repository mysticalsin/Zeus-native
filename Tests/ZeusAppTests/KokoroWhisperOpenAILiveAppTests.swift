import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore

@Suite("Kokoro voice, Whisper ears & OpenAI Live app proofs", .serialized)
@MainActor
struct KokoroWhisperOpenAILiveAppTests {
    @Test func dictationSettingsDefaultsToWhisperKitForBothDictationAndVoiceTurns() throws {
        let suite = NSTemporaryDirectory() + "zeus.whisper.defaults.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let fresh = DictationSettings(defaults: defaults)
        #expect(fresh.engine == .whisperKit)
        #expect(fresh.engineForVoice == true)

        // Explicit user overrides persist cleanly across restarts.
        fresh.engine = .whisper
        fresh.engineForVoice = false
        let reloaded = DictationSettings(defaults: defaults)
        #expect(reloaded.engine == .whisper)
        #expect(reloaded.engineForVoice == false)
    }

    @Test func openAILiveKokoroModeStreamsCompleteSentencesAndBargeInFlushesCleanly() {
        let controller = OpenAILiveController()
        defer { controller.stop() }

        let gen = controller.beginSyntheticTestSession(outputMode: .kokoro)

        // First-word speech_started with no active response must NOT send response.cancel.
        controller.handleEvent(.interrupted, generation: gen)
        #expect(controller.cancelRequestsSent == 0)

        controller.handleEvent(.inputTranscript(text: "What is ", isFinal: false), generation: gen)
        controller.handleEvent(.inputTranscript(text: "What is the status?", isFinal: true), generation: gen)
        #expect(controller.lastInputTranscript == "What is the status?")

        // Next turn's non-final delta resets the completed transcript instead of concatenating.
        controller.handleEvent(.inputTranscript(text: "Next turn", isFinal: false), generation: gen)
        #expect(controller.lastInputTranscript == "Next turn")

        controller.handleEvent(.responseStarted, generation: gen)
        controller.handleEvent(.outputText("Systems are "), generation: gen)
        #expect(controller.kokoroDispatchedSentences.isEmpty)

        controller.handleEvent(.outputText("nominal. Standing "), generation: gen)
        #expect(controller.kokoroDispatchedSentences == ["Systems are nominal."])

        controller.handleEvent(.outputText("by for orders"), generation: gen)
        controller.handleEvent(.turnComplete, generation: gen)
        #expect(controller.kokoroDispatchedSentences == ["Systems are nominal.", "Standing by for orders"])
        #expect(controller.lastOutputTranscript == "Systems are nominal. Standing by for orders")

        // Barge-in mid-sentence sends exactly one response.cancel, resets transcript, and drops the buffered fragment.
        controller.handleEvent(.responseStarted, generation: gen)
        controller.handleEvent(.outputText("Half finished thought"), generation: gen)
        controller.handleEvent(.interrupted, generation: gen)
        #expect(controller.cancelRequestsSent == 1)
        // A duplicate speech_started with no active response sends no second cancel.
        controller.handleEvent(.interrupted, generation: gen)
        #expect(controller.cancelRequestsSent == 1)

        controller.handleEvent(.responseStarted, generation: gen)
        controller.handleEvent(.outputText("Fresh reply."), generation: gen)
        controller.handleEvent(.turnComplete, generation: gen)
        #expect(controller.lastOutputTranscript == "Fresh reply.")
        #expect(controller.kokoroDispatchedSentences == [
            "Systems are nominal.",
            "Standing by for orders",
            "Fresh reply.",
        ])

        // Stale generation events after stop() are ignored.
        controller.stop()
        #expect(controller.state == .idle)
        controller.handleEvent(.outputText("Stale ghost."), generation: gen)
        #expect(controller.kokoroDispatchedSentences.count == 3)
    }

    @Test func openAILiveSendTextFailsClosedWhenIdle() {
        let controller = OpenAILiveController()
        controller.stop()
        switch controller.sendText("Hello") {
        case .success:
            Issue.record("Expected sendText to fail when OpenAI Live is idle")
        case .failure(let err):
            #expect(err.message.contains("not running"))
        }
    }

    @Test func kokoroWorkerHonorsExplicitModelDirectoryOverride() throws {
        let suite = NSTemporaryDirectory() + "zeus.kokoro.dir.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let custom = FileManager.default.temporaryDirectory
            .appendingPathComponent("zeus-kokoro-override-\(UUID().uuidString)", isDirectory: true)
        defaults.set(custom.path, forKey: "voice.kokoro.modelDir")
        #expect(KokoroWorker.modelDir(from: defaults).path == custom.path)
        #expect(!KokoroWorker.modelFilesPresent(defaults: defaults))
    }

    @Test func openAILiveBargeInSuppressesLateDeltasUntilNextResponse() {
        let controller = OpenAILiveController()
        defer { controller.stop() }

        let gen = controller.beginSyntheticTestSession(outputMode: .kokoro)
        controller.handleEvent(.responseStarted, generation: gen)
        controller.handleEvent(.outputText("First reply "), generation: gen)
        controller.handleEvent(.interrupted, generation: gen)
        #expect(controller.cancelRequestsSent == 1)

        // Late server deltas arriving after barge-in before the next response must be dropped.
        controller.handleEvent(.outputText("stale trailing sentence. Still stale."), generation: gen)
        controller.handleEvent(.outputTranscript("stale trailing"), generation: gen)
        #expect(controller.kokoroDispatchedSentences.isEmpty)
        #expect(controller.lastOutputTranscript.isEmpty)

        // Once the next response starts, output flows normally again.
        controller.handleEvent(.responseStarted, generation: gen)
        controller.handleEvent(.outputText("Clean answer."), generation: gen)
        controller.handleEvent(.turnComplete, generation: gen)
        #expect(controller.kokoroDispatchedSentences == ["Clean answer."])
        #expect(controller.lastOutputTranscript == "Clean answer.")
    }
}
