import AVFoundation
import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Wave 7 HeyClicky, Pointing, and Audio Recovery guards", .serialized)
struct Wave7HeyClickyGuardsTests {
    @MainActor
    private final class IdleProvider: ExplanationModelProviding {
        func respond(_ request: ExplanationModelRequest,
                     receive: @escaping @MainActor (ExplanationEvent) async throws -> Void) async throws {
            _ = request
            _ = receive
        }
    }

    @MainActor
    private final class IdleSpeech: SpeechOutputProvider {
        func render(_ request: ExplanationSpeechRequest) async throws -> ExplanationPreparedAudio {
            _ = request
            throw ExplanationAudioError.unavailable
        }
    }

    @MainActor
    private final class FakeMedia: ExplanationMediaPlaying {
        var duration: Double = 0.01
        var currentTime: Double = 0
        var rate: Float = 1
        var isPlaying = false
        var onFinish: ((Bool) -> Void)?
        var stops = 0

        func play() -> Bool {
            isPlaying = true
            return true
        }

        func pause() { isPlaying = false }
        func stop() {
            isPlaying = false
            stops += 1
        }
    }

    @MainActor
    private final class SyntheticWriter: ExplanationSpeechWriting {
        let deliverMarkers: Bool
        init(deliverMarkers: Bool = false) { self.deliverMarkers = deliverMarkers }

        func write(text: String, voiceIdentifier: String?, language: String,
                   receive: @escaping @Sendable (AVAudioBuffer) -> Void) throws {
            try write(text: text, voiceIdentifier: voiceIdentifier, language: language, receive: receive, receiveMarkers: { _ in })
        }

        func write(text: String, voiceIdentifier: String?, language: String,
                   receive: @escaping @Sendable (AVAudioBuffer) -> Void,
                   receiveMarkers: @escaping @Sendable ([ExplanationRawSpeechMarker]) -> Void) throws {
            _ = voiceIdentifier
            _ = language
            let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
            let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160)!
            pcm.frameLength = 160
            if let ch = pcm.floatChannelData {
                for i in 0..<160 { ch[0][i] = 0.01 }
            }
            if deliverMarkers, let firstSpace = text.firstIndex(of: " ") {
                let firstLen = text.utf16.distance(from: text.startIndex, to: firstSpace)
                receiveMarkers([
                    ExplanationRawSpeechMarker(kind: .word, utf16Location: 0, utf16Length: firstLen, byteSampleOffset: 0),
                ])
            }
            receive(pcm)
            let empty = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)!
            empty.frameLength = 0
            receive(empty)
        }

        func stop() {}
    }

    private func makeController(
        isFocusedSecure: @escaping () -> Bool = { false },
        onOpenURL: @escaping (URL) -> Bool = { _ in true }
    ) -> PointingController {
        let explanation = ExplanationController(
            provider: IdleProvider(),
            speechProvider: IdleSpeech(),
            player: ExplanationAudioPlayer(factory: { _ in FakeMedia() }),
            microphone: ExplanationMicrophone(acquire: {}, release: {}),
            acquireAudio: {},
            releaseAudio: {}
        )
        var services = PointingController.Services()
        services.isFocusedSecure = isFocusedSecure
        services.openURL = onOpenURL
        services.focusedInput = { nil }
        services.log = { _ in }
        return PointingController(
            explanation: explanation,
            services: services,
            marker: .init(listen: {}, think: {}, idle: {}, flight: { _, _ in true }),
            prepare: { [.zeusSetup] }
        )
    }

    @Test func openURLProposalRequiresExplicitAcceptanceAndRespectsDecline() {
        var opened: [URL] = []
        let controller = makeController(onOpenURL: { url in
            opened.append(url)
            return true
        })
        defer { controller.stop() }

        let draft = PointingProposalDraft(
            id: "url-1",
            kind: "action",
            tool: "openURL",
            targetID: nil,
            arguments: ["url": "https://docs.example.com/guide"],
            summary: "Open documentation guide"
        )
        controller.handleLiveProposalsForTest([draft])
        #expect(opened.isEmpty)
        #expect(controller.confirmationCard.activeCardID == "url-1")

        controller.declineConfirmationForTest("url-1")
        #expect(opened.isEmpty)

        controller.handleLiveProposalsForTest([draft])
        #expect(opened.isEmpty)
        controller.acceptConfirmationForTest("url-1")
        #expect(opened.map(\.absoluteString) == ["https://docs.example.com/guide"])
    }

    @Test func liveFocusedSecureFieldRefusesInsertTextEvenWithoutSecureCandidate() {
        let controller = makeController(isFocusedSecure: { true })
        defer { controller.stop() }

        var notices: [PointingNotice] = []
        controller.onNotice = { notices.append($0) }

        let draft = PointingProposalDraft(
            id: "ins-1",
            kind: "action",
            tool: "insertText",
            targetID: nil,
            arguments: ["text": "hello world"],
            summary: "Insert greeting"
        )
        let decisions = controller.performProposals(
            [draft],
            candidates: [],
            focusedSecure: true,
            sink: controller.actionSink
        )
        #expect(decisions == [.refused("secure")])
        controller.handleLiveProposalsForTest([draft])
        #expect(controller.confirmationCard.activeCardID == nil)
        _ = notices
    }

    @Test func systemSpeechOutputComputesAlignmentMarksFromWriterMarkers() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zeus-wave7-align-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let output = SystemExplanationSpeechOutput(writer: SyntheticWriter(deliverMarkers: true), temporaryRoot: root)
        let event = ExplanationEvent(
            sessionID: UUID(),
            turnID: UUID(),
            sceneID: UUID(),
            sequence: 0,
            baseRevision: 0,
            revision: 1,
            beatID: "b1",
            speech: .init(chunkID: "c1", text: "Hello world"),
            cues: [],
            isFinal: true
        )
        let prepared = try await output.render(ExplanationSpeechRequest(event: event))
        #expect(prepared.chunk.alignment.count == 1)
        #expect(prepared.chunk.alignment.first?.wordIndex == 0)
        #expect(prepared.chunk.alignment.first?.start == 0)
    }

    private func wait(_ predicate: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !predicate(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(predicate(), "Expected synthetic observation did not arrive")
    }

    @Test func audioPlayerRebuildsFromBeatStartOnOutputDeviceChange() async throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("zeus-wave7-audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let output = SystemExplanationSpeechOutput(writer: SyntheticWriter(), temporaryRoot: root)
        let event = ExplanationEvent(
            sessionID: UUID(),
            turnID: UUID(),
            sceneID: UUID(),
            sequence: 0,
            baseRevision: 0,
            revision: 1,
            beatID: "beat-1",
            speech: .init(chunkID: "chunk-1", text: "Testing output recovery"),
            cues: [],
            isFinal: true
        )
        let prepared = try await output.render(ExplanationSpeechRequest(event: event))
        var playback = try ExplanationPlayback(
            sessionID: event.sessionID,
            turnID: event.turnID,
            sceneID: event.sceneID,
            baseRevision: event.baseRevision
        )
        _ = try playback.enqueue(event)
        let startEffects = try playback.prepare(prepared.chunk)
        guard case .audio(.play(let ticket, _, _, _))? = startEffects.first else {
            Issue.record("Expected play command from ExplanationPlayback.prepare")
            return
        }

        var players: [FakeMedia] = []
        var notices: [String] = []
        var observed: [ExplanationPlaybackObservation] = []
        let player = ExplanationAudioPlayer(factory: { _ in
            let media = FakeMedia()
            players.append(media)
            return media
        })
        player.onOutputDeviceRecovery = { notices.append($0) }
        player.onObservation = { observed.append($0) }
        try player.register(prepared)

        player.execute(.play(ticket: ticket, audio: prepared.chunk, position: 0.004, rate: 1.0))
        try await wait { observed.count >= 1 }
        #expect(players.count == 1)
        #expect(players[0].isPlaying)
        #expect(observed[0].position == 0.004)
        let beforeSwitchCount = observed.count

        player.handleOutputDeviceChange(to: "audio-999")
        try await wait { observed.count > beforeSwitchCount }
        #expect(players.count == 2)
        #expect(players[0].stops == 1)
        #expect(players[1].isPlaying)
        #expect(players[1].currentTime == PointingFailureRecovery.beatStart)
        #expect(observed[beforeSwitchCount].position >= observed[0].position)
        #expect(notices == [PointingFailureRecovery.outputDeviceNotice])

        players[1].currentTime = 0.008
        player.observeClock()
        players[1].onFinish?(true)
        try await wait { observed.last?.state == .finished }
        for sample in observed {
            _ = try playback.observe(sample)
        }
        #expect(playback.state == .completed)
        player.stopAll()
    }

    @Test func annotationControllerRespectsOptInSettingsStoreDefault() {
        let store = SettingsStore.shared
        let prior = store.bool(AnnotationController.enabledKey)
        defer { store.set(AnnotationController.enabledKey, prior ? "true" : "false") }

        store.set(AnnotationController.enabledKey, "false")
        #expect(!AnnotationController.shared.enabled)

        store.set(AnnotationController.enabledKey, "true")
        #expect(AnnotationController.shared.enabled)
    }

    @Test func pointingProvidersEnforceLocalOnlyAndBlockCloudPaths() async {
        let providers = PointingProviders(
            anyLLM: { (AnyLLMConfig(baseURL: "http://127.0.0.1:11434/v1", model: "qwen2.5"), nil) },
            localOnly: { true },
            anyLLMComplete: { true },
            choice: { .openAI }
        )
        let order = await providers.prepareTurn()
        #expect(order.isEmpty)
        #expect(providers.speech.path == .zeusSetup)

        providers.model.order = [.openAI, .anthropicElevenLabs]
        let scene = ExplanationScene(sessionID: UUID(), sceneID: UUID())
        let req = ExplanationModelRequest(turnID: UUID(), scene: scene, history: [], prompt: "What is here?")
        do {
            try await providers.model.respond(req) { _ in }
            Issue.record("Expected localEndpointRequired when localOnly is true on cloud paths")
        } catch let error as ExplanationProviderError {
            if case .localEndpointRequired = error {
                // Expected fail-closed behavior.
            } else {
                Issue.record("Unexpected ExplanationProviderError: \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func walkthroughSessionRecognizesPauseResumeAndSkipVoiceCommands() {
        #expect(WalkthroughSession.command(for: "pause") == "pause")
        #expect(WalkthroughSession.command(for: "pause the tour.") == "pause")
        #expect(WalkthroughSession.command(for: "resume") == "resume")
        #expect(WalkthroughSession.command(for: "continue") == "resume")
        #expect(WalkthroughSession.command(for: "skip") == "skip")
        #expect(WalkthroughSession.command(for: "skip this step") == "skip")
    }
}
