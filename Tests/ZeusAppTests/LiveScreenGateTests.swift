import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Every payload a live voice session would put on the wire, observed at its one send function. With Live stream off no
/// image goes out on any path: the periodic share, a Copilot run that reuses the session, or a tool result. The sessions
/// are not connected, so nothing touches the network.
private final class Wire: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ text: String) { lock.withLock { items.append(text) } }
    var payloads: [String] { lock.withLock { items } }
    func carries(_ jpeg: Data) -> Bool { payloads.contains { $0.contains(jpeg.base64EncodedString()) } }
    var anyImage: Bool { payloads.contains { $0.contains("inlineData") || $0.contains("input_image") || $0.contains("image/jpeg") || $0.contains("data:image") } }
}

// Base64 of repeated "A" has no slash or plus, so JSON escaping cannot hide it from a substring search.
private let jpeg = Data(repeating: 0x41, count: 48)

@Suite("Live screen gate")
struct LiveScreenGateTests {
    // MARK: Gemini

    @Test func geminiSendsNoImageOnAnyPathWhileLiveStreamIsOff() {
        let session = GeminiLiveSession()
        let wire = Wire()
        session.wireObserver = { wire.add($0) }
        session.screenAllowed = { false }
        session.sendImageFrame(jpeg: jpeg)
        session.sendTextWithImage("what is on the screen", jpeg: jpeg)
        session.sendToolResponse(id: "c1", name: "desktop", output: "Done", inlineJPEG: jpeg)
        #expect(!wire.carries(jpeg) && !wire.anyImage, "no image bytes on any Gemini path: \(wire.payloads.map { $0.prefix(80) })")
        #expect(wire.payloads.contains { $0.contains("what is on the screen") }, "the text of a Copilot turn still goes")
        #expect(wire.payloads.contains { $0.contains("Done") }, "the tool result text still goes")
    }

    @Test func geminiSendsImagesWhileLiveStreamIsOn() {
        let session = GeminiLiveSession()
        let wire = Wire()
        session.wireObserver = { wire.add($0) }
        session.sendImageFrame(jpeg: jpeg)
        session.sendToolResponse(id: "c1", name: "desktop", output: "Done", inlineJPEG: jpeg)
        #expect(wire.payloads.filter { $0.contains(jpeg.base64EncodedString()) }.count == 2)
    }

    @Test func geminiHonoursTheSettingChangedMidSession() {
        let session = GeminiLiveSession()
        let wire = Wire()
        let on = Flag(true)
        session.wireObserver = { wire.add($0) }
        session.screenAllowed = { on.value }
        session.sendImageFrame(jpeg: jpeg)
        #expect(wire.carries(jpeg))
        let before = wire.payloads.count
        on.value = false
        session.sendImageFrame(jpeg: jpeg)
        session.sendToolResponse(id: "c2", name: "desktop", output: "Done", inlineJPEG: jpeg)
        session.sendTextWithImage("and now?", jpeg: jpeg)
        #expect(!wire.payloads.dropFirst(before).contains { $0.contains(jpeg.base64EncodedString()) }, "switched off: nothing more is uploaded")
        on.value = true
        session.sendImageFrame(jpeg: jpeg)
        #expect(wire.payloads.suffix(1).allSatisfy { $0.contains(jpeg.base64EncodedString()) }, "and back on, it resumes")
    }

    // MARK: OpenAI

    @Test func openAISendsNoImageOnAnyPathWhileLiveStreamIsOff() {
        let session = OpenAILiveSession()
        let wire = Wire()
        session.wireObserver = { wire.add($0) }
        session.screenAllowed = { false }
        session.sendImageFrame(jpeg: jpeg, label: "primary display", itemID: "i1")
        session.sendToolOutputWithImage(callID: "c1", output: "Done", jpeg: jpeg, label: "updated screen", itemID: "i2")
        #expect(!wire.carries(jpeg) && !wire.anyImage, "no image bytes on any OpenAI path: \(wire.payloads.map { $0.prefix(80) })")
        #expect(wire.payloads.contains { $0.contains("Done") }, "the tool output text still goes")
        #expect(wire.payloads.contains { $0.contains("response.create") }, "and the model is still asked to answer")
    }

    @Test func openAISendsImagesWhileLiveStreamIsOn() {
        let session = OpenAILiveSession()
        let wire = Wire()
        session.wireObserver = { wire.add($0) }
        session.sendImageFrame(jpeg: jpeg, label: "primary display", itemID: "i1")
        session.sendToolOutputWithImage(callID: "c1", output: "Done", jpeg: jpeg, label: "updated screen", itemID: "i2")
        #expect(wire.payloads.filter { $0.contains(jpeg.base64EncodedString()) }.count == 2)
    }

    @Test func openAIHonoursTheSettingChangedMidSession() {
        let session = OpenAILiveSession()
        let wire = Wire()
        let on = Flag(true)
        session.wireObserver = { wire.add($0) }
        session.screenAllowed = { on.value }
        session.sendImageFrame(jpeg: jpeg, label: nil, itemID: "i1")
        #expect(wire.carries(jpeg))
        let before = wire.payloads.count
        on.value = false
        session.sendImageFrame(jpeg: jpeg, label: nil, itemID: "i2")
        session.sendToolOutputWithImage(callID: "c2", output: "Done", jpeg: jpeg, label: nil, itemID: "i3")
        #expect(!wire.payloads.dropFirst(before).contains { $0.contains(jpeg.base64EncodedString()) })
    }
}

// MARK: Re-review 3

@MainActor
extension LiveScreenGateTests {
    private func started(_ controller: OpenAILiveController, allowance: LiveScreenAllowance, wire: Wire) {
        controller.keyOverride = "test-key"
        controller.liveSession.connectHook = { true }
        controller.liveSession.wireObserver = { wire.add($0) }
        _ = controller.start(withMicrophone: false, streamsScreen: allowance)
    }

    @Test func openAIDoesNotDeleteAScreenItemItNeverCreated() {
        let on = Flag(false)
        let controller = OpenAILiveController()
        let wire = Wire()
        started(controller, allowance: LiveScreenAllowance { on.value }, wire: wire)
        defer { controller.stop() }
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        #expect(!wire.payloads.contains { $0.contains("conversation.item.delete") }, "stream off: two Copilot turns delete nothing")
        #expect(!wire.carries(jpeg))
        on.value = true
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        #expect(!wire.payloads.contains { $0.contains("conversation.item.delete") }, "off then on: the first real frame has no prior item")
        #expect(wire.carries(jpeg))
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        #expect(wire.payloads.filter { $0.contains("conversation.item.delete") }.count == 1, "the second real frame replaces the first")
    }

    @Test func openAIDeletesTheRealPriorFrameWhenTheStreamGoesOff() {
        let on = Flag(true)
        let controller = OpenAILiveController()
        let wire = Wire()
        started(controller, allowance: LiveScreenAllowance { on.value }, wire: wire)
        defer { controller.stop() }
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        on.value = false
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        #expect(wire.payloads.filter { $0.contains("conversation.item.delete") }.count == 1, "the real frame is removed once, then nothing")
    }

    @Test func voiceStopsWithTheStreamSwitchOnBothBackends() {
        let on = Flag(true)
        let gemini = GeminiLiveSession()
        let wire = Wire()
        gemini.wireObserver = { wire.add($0) }
        gemini.screenAllowed = { on.value }
        gemini.sendAudio(samples16k: [0.1, 0.2, 0.3])
        #expect(wire.payloads.count == 1, "switch on: the audio chunk goes")
        on.value = false
        gemini.sendAudio(samples16k: [0.1, 0.2, 0.3])
        #expect(wire.payloads.count == 1, "switch off: no audio leaves, even if the microphone is still tapped")
        let openAI = OpenAILiveSession()
        openAI.screenAllowed = { false }
        openAI.sendAudio(samples16k: [0.1, 0.2, 0.3])
        #expect(openAI.audioDroppedForStreamOff == 1, "OpenAI counts the chunk it refused")
    }

    // The wiring from the Live controller's start down to the session, with no socket.

    @Test func geminiStartCarriesTheAllowanceThroughTheBackendToTheSession() {
        let on = Flag(false)
        let controller = GeminiLiveController()
        controller.keyOverride = "test-key"
        controller.liveSession.connectHook = { true }
        let wire = Wire()
        controller.liveSession.wireObserver = { wire.add($0) }
        let backend = GeminiLiveBackend(controller: controller)
        #expect(backend.start(withMicrophone: false, streamsScreen: LiveScreenAllowance { on.value }))
        defer { controller.stop() }
        #expect(!controller.isScreenShareAllowed, "the controller (and its share loop) hear the stream switch")
        controller.liveSession.sendImageFrame(jpeg: jpeg)
        controller.liveSession.sendToolResponse(id: "c", name: "desktop", output: "Done", inlineJPEG: jpeg)
        #expect(!wire.carries(jpeg), "the session sends no image while it is off")
        on.value = true
        #expect(controller.isScreenShareAllowed, "and the same closure is read live, not copied at start")
        controller.liveSession.sendImageFrame(jpeg: jpeg)
        #expect(wire.carries(jpeg))
    }

    @Test func openAIStartCarriesTheAllowanceThroughTheBackendToTheSession() {
        let on = Flag(false)
        let controller = OpenAILiveController()
        controller.keyOverride = "test-key"
        controller.liveSession.connectHook = { true }
        let wire = Wire()
        controller.liveSession.wireObserver = { wire.add($0) }
        let backend = OpenAILiveBackend(controller: controller)
        #expect(backend.start(withMicrophone: false, streamsScreen: LiveScreenAllowance { on.value }))
        defer { controller.stop() }
        #expect(!controller.isScreenShareAllowed)
        controller.liveSession.sendImageFrame(jpeg: jpeg, label: nil, itemID: "i1")
        #expect(!wire.carries(jpeg))
        on.value = true
        #expect(controller.isScreenShareAllowed)
        controller.liveSession.sendImageFrame(jpeg: jpeg, label: nil, itemID: "i2")
        #expect(wire.carries(jpeg))
    }

    // Closing the microphone tells the server the audio input ended.

    @Test func geminiClosingTheMicrophoneEndsTheAudioStream() {
        let controller = GeminiLiveController()
        controller.keyOverride = "test-key"
        controller.liveSession.connectHook = { true }
        let wire = Wire()
        controller.liveSession.wireObserver = { wire.add($0) }
        _ = controller.start(withMicrophone: false, streamsScreen: true)
        defer { controller.stop() }
        controller.closeMicrophone()
        #expect(wire.payloads.contains { $0.contains("audioStreamEnd") }, "server VAD must see the stream end: \(wire.payloads)")
    }

    @Test func openAIClosingTheMicrophoneClearsTheServerAudioBuffer() {
        let controller = OpenAILiveController()
        let wire = Wire()
        started(controller, allowance: true, wire: wire)
        defer { controller.stop() }
        controller.closeMicrophone()
        #expect(wire.payloads.contains { $0.contains("input_audio_buffer.clear") }, "a half-heard utterance must not stay in the buffer: \(wire.payloads)")
    }

    // The share loop's off branch removes the last uploaded frame from the model's context.

    @Test func theShareLoopOffBranchDeletesTheLastUploadedFrameOnce() {
        let on = Flag(true)
        let controller = OpenAILiveController()
        let wire = Wire()
        started(controller, allowance: LiveScreenAllowance { on.value }, wire: wire)
        defer { controller.stop() }
        controller.replaceScreenFrame(jpeg: jpeg, label: nil, generation: 1)
        controller.dropScreenFrameIfStreamOff()
        #expect(!wire.payloads.contains { $0.contains("conversation.item.delete") }, "stream still on: the frame stays")
        on.value = false
        controller.dropScreenFrameIfStreamOff()
        controller.dropScreenFrameIfStreamOff()
        #expect(wire.payloads.filter { $0.contains("conversation.item.delete") }.count == 1, "off: the uploaded frame is removed, once")
    }

    // Copilot's own session while Live is active.

    @Test func aCopilotSessionStartedWhileLiveIsActiveInheritsLivesSwitch() {
        let off = DesktopCopilotAgent.liveScreenAllowance(gate: { LiveScreenAllowance(booleanLiteral: false) })
        #expect(!off.isAllowed, "Live active with stream off: Copilot's own socket sends no frame either")
        let switchable = Flag(false)
        let live = DesktopCopilotAgent.liveScreenAllowance(gate: { LiveScreenAllowance { switchable.value } })
        switchable.value = true
        #expect(live.isAllowed, "and it reads Live's switch live")
        #expect(DesktopCopilotAgent.liveScreenAllowance(gate: { nil }).isAllowed, "no Live session: unrestricted, as before")
        #expect(DesktopCopilotAgent.liveScreenAllowance(gate: nil).isAllowed)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
