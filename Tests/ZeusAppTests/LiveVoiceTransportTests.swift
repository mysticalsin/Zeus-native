import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// A live voice backend with no socket, microphone or screen: it records how the transport started it.
@MainActor
final class FakeLiveBackend: LiveSessionBackend {
    struct StartCall: Equatable { var withMicrophone: Bool; var streamsScreen: Bool }

    var isLive = false
    var hasFailed = false
    var lastReply = ""
    var startResult = true
    var becomesLiveOnStart = true
    private(set) var startCalls: [StartCall] = []
    private(set) var stopCount = 0
    /// The allowance the session was opened with, asked later, as a voice session asks it at each send.
    private(set) var screenAllowance: LiveScreenAllowance = true
    private(set) var sent: [String] = []
    private var input: (@MainActor (String, Bool) -> Void)?
    private var turn: (@MainActor () -> Void)?

    func bind(onInput: @escaping @MainActor (String, Bool) -> Void, onTurnComplete: @escaping @MainActor () -> Void) {
        input = onInput
        turn = onTurnComplete
    }
    func unbind() { input = nil; turn = nil }
    func start(withMicrophone: Bool, streamsScreen: LiveScreenAllowance) -> Bool {
        screenAllowance = streamsScreen
        startCalls.append(StartCall(withMicrophone: withMicrophone, streamsScreen: streamsScreen.isAllowed))
        if startResult, becomesLiveOnStart { isLive = true }
        return startResult
    }
    func stop() { stopCount += 1; isLive = false }
    private(set) var microphoneClosedCount = 0
    func closeMicrophone() { microphoneClosedCount += 1 }
    func send(_ text: String) { sent.append(text) }

    func hear(_ text: String, isFinal: Bool) { input?(text, isFinal) }
    func finishTurn() { turn?() }
}

/// Polls a condition on the main actor for up to `timeout` seconds.
@MainActor
func liveWaitUntil(_ timeout: Double = 3, _ condition: @MainActor () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

@MainActor @Suite("Live voice transport")
struct LiveVoiceTransportTests {
    private func transport(_ backend: FakeLiveBackend, connectPolls: Int = 20) -> LiveVoiceTransport {
        LiveVoiceTransport(chooseBackend: { backend }, pollMs: 5, connectPolls: connectPolls)
    }

    @Test func textOnlyStartsTheBackendWithNoMicrophoneAndNoScreenStream() async {
        let backend = FakeLiveBackend()
        let opened = await transport(backend).open(startIn: .text, withMicrophone: false, streamsScreen: false)
        #expect(opened)
        #expect(backend.startCalls == [.init(withMicrophone: false, streamsScreen: false)])
    }

    @Test func voiceStartsTheBackendWithTheMicrophoneAndTheScreenStream() async {
        let backend = FakeLiveBackend()
        _ = await transport(backend).open(startIn: .voice, withMicrophone: true, streamsScreen: true)
        #expect(backend.startCalls == [.init(withMicrophone: true, streamsScreen: true)])
    }

    @Test func aBackendThatRefusesOrFailsOrNeverConnectsReportsNotOpen() async {
        let refuses = FakeLiveBackend()
        refuses.startResult = false
        #expect(await transport(refuses).open(startIn: .voice, withMicrophone: true, streamsScreen: true) == false)
        let fails = FakeLiveBackend()
        fails.becomesLiveOnStart = false
        fails.hasFailed = true
        #expect(await transport(fails).open(startIn: .voice, withMicrophone: true, streamsScreen: true) == false)
        let never = FakeLiveBackend()
        never.becomesLiveOnStart = false
        #expect(await transport(never, connectPolls: 3).open(startIn: .voice, withMicrophone: true, streamsScreen: true) == false)
    }

    @Test func aSocketThatDropsAfterGoingLiveTellsTheController() async {
        let backend = FakeLiveBackend()
        let live = transport(backend)
        var closed = 0
        live.onClosed = { closed += 1 }
        #expect(await live.open(startIn: .voice, withMicrophone: true, streamsScreen: true))
        backend.isLive = false
        #expect(await liveWaitUntil { closed == 1 }, "onClosed was never fired for a dropped socket")
        try? await Task.sleep(for: .milliseconds(60))
        #expect(closed == 1, "once")
    }

    @Test func closingOnPurposeDoesNotReadAsADrop() async {
        let backend = FakeLiveBackend()
        let live = transport(backend)
        var closed = 0
        live.onClosed = { closed += 1 }
        _ = await live.open(startIn: .voice, withMicrophone: true, streamsScreen: true)
        live.close()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(closed == 0)
        #expect(backend.stopCount == 1)
    }

    @Test func transcriptsRepliesAndTypedLinesPassThrough() async {
        let backend = FakeLiveBackend()
        let live = transport(backend)
        var heard: [String] = []
        var replies: [String] = []
        var turns = 0
        live.onInputTranscript = { text, isFinal in heard.append("\(text)|\(isFinal)") }
        live.onReplyText = { replies.append($0) }
        live.onTurnComplete = { turns += 1 }
        _ = await live.open(startIn: .voice, withMicrophone: true, streamsScreen: true)
        backend.hear("open notes", isFinal: true)
        backend.lastReply = "  Opened.  "
        backend.finishTurn()
        live.sendText("scroll down")
        #expect(heard == ["open notes|true"])
        #expect(replies == ["Opened."])
        #expect(turns == 1)
        #expect(backend.sent == ["scroll down"])
    }
}
