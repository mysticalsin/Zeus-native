import AppKit
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Dictation delivery and safety stops, the Polyglot microphone guard, a failed fast command in Chat,
/// and a cut-off answer. No microphone, no keys, no real clipboard, no network.
@MainActor
@Suite("Voice and understanding fixes in the app", .serialized)
struct VoiceUnderstandingAppTests {
    private typealias Identity = DictationFileInject.TargetIdentity

    // MARK: A password field (VOICE-1)

    @Test func aSecureFieldInFrontNeverGetsAPasteOrAKey() {
        let app = Identity(pid: 10, bundleID: "com.example.editor")
        func verdict(secure: Bool, fallback: Bool) -> TextInserter.DeliveryGate.Action {
            var probe = TextInserter.DeliveryGate.Probe(frontmost: { app }, focused: { app })
            probe.secureFocus = { secure }
            return TextInserter.DeliveryGate.verdict(target: app, terminated: false, probe: probe,
                                                     allowClipboardFallback: fallback)
        }
        #expect(verdict(secure: false, fallback: true) == .paste)
        #expect(verdict(secure: true, fallback: true) == .clipboardOnly)
        #expect(verdict(secure: true, fallback: false) == .abort)
    }

    // MARK: The clipboard after a field write (VOICE-2)

    @Test func theClipboardComesBackOnceTheWordsReachedTheField() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); TextInserter.pendingOriginal = nil }
        board.clearContents()
        board.setString("dictated words", forType: .string)
        TextInserter.pendingOriginal = .init(changeCount: board.changeCount,
                                             saved: [[.string: Data("what I had copied".utf8)]])
        TextInserter.restorePendingOriginal(to: board)
        #expect(board.string(forType: .string) == "what I had copied")
        #expect(TextInserter.pendingOriginal == nil)
    }

    // MARK: A dictation left running (VOICE-7)

    private func dictation() throws -> DictationController {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("f3-dictation-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let controller = DictationController(topBar: TopBarModel(), store: DictationStore(root: root))
        var seams = DictationController.Seams()
        seams.pauseMedia = { _ in nil }
        seams.speechStop = { _, _, _ in "" }
        controller.seams = seams
        return controller
    }

    @Test func lockingTheMacEndsADictation() async throws {
        ZeusSound.isMutedForTesting = true
        let controller = try dictation()
        _ = controller.beginListeningForTesting(session: 61)
        #expect(controller.flow.isListening)
        controller.sessionDidLock()
        #expect(!controller.flow.isListening)
    }

    @Test func aForgottenDictationEndsItself() async throws {
        ZeusSound.isMutedForTesting = true
        let controller = try dictation()
        #expect(controller.maxListeningSeconds <= 30 * 60)
        controller.maxListeningSeconds = 0.02
        _ = controller.beginListeningForTesting(session: 62)
        for _ in 0..<200 where controller.flow.isListening { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!controller.flow.isListening)
    }

    // MARK: The microphone changing as Polyglot starts (VOICE-9)

    @Test func anObjectiveCExceptionFromTheAudioEngineBecomesAnError() {
        #expect(throws: PolyglotAudioError.self) {
            try PolyglotMicCapture.guarded {
                NSException(name: .internalInconsistencyException, reason: "format changed").raise()
            }
        }
    }

    // MARK: A fast command that fails in Chat (CORE-5)

    private final class RefusingReminders: ReminderStoring, @unchecked Sendable {
        var hasAccess: Bool { true }
        func requestAccess() async -> ReminderAccess { .granted }
        func add(_ reminder: TimedReminder) async throws { throw CocoaError(.fileWriteNoPermission) }
    }

    @Test func aFastCommandThatFailsSaysSoInTheChat() async throws {
        ZeusSound.isMutedForTesting = true
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("f3-chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let actions = FastActions(reminders: RefusingReminders(), locale: Locale(identifier: "en_US"))
        let model = ChatModel(store: ChatStore(root: root), fast: actions)
        model.draft = "remind me to call Mom in 20 minutes"
        model.send()
        let ack = try #require(model.current.messages.last?.text)
        for _ in 0..<300 where model.current.messages.last?.failed != true {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(model.current.messages.count == 2)
        #expect(model.current.messages.last?.failed == true)
        #expect(model.current.messages.last?.text != ack)
    }

    // MARK: A stream that closes partway (CORE-13)

    private func answer(_ body: String) async -> (text: String, failed: Bool) {
        StreamStub.body = body
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StreamStub.self]
        let provider = OpenAICompatProvider(id: .ollama, baseURL: URL(string: "http://127.0.0.1:9/v1")!,
                                            model: "llama3.2", key: nil, keepAlive: nil,
                                            session: URLSession(configuration: configuration))
        var text = ""
        do {
            for try await event in provider.send(BrainRequest(transcript: "hi", systemPrompt: "Be brief.")) {
                if case .textDelta(let piece) = event { text += piece }
            }
            return (text, false)
        } catch {
            return (text, true)
        }
    }

    @Test func aStreamWithoutItsEndMarkerIsNotACompleteAnswer() async {
        let cut = await answer("data: {\"choices\":[{\"delta\":{\"content\":\"Half\"}}]}\n\n")
        #expect(cut.text == "Half")
        #expect(cut.failed)
        let whole = await answer("data: {\"choices\":[{\"delta\":{\"content\":\"All\"}}]}\n\ndata: [DONE]\n\n")
        #expect(whole.text == "All")
        #expect(!whole.failed)
    }
}

private final class StreamStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
