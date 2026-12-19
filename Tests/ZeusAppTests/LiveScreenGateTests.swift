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

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(_ value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
