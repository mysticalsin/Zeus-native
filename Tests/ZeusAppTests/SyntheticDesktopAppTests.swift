import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Synthetic desktop")
struct SyntheticDesktopAppTests {
    @Test func theFakeClockAdvancesOnSleepAndCountsFixedWaits() async {
        let desk = SyntheticDesktop()
        let start = desk.nowMs()
        await desk.sleep(milliseconds: 85)
        await desk.sleep(milliseconds: 55)
        #expect(desk.nowMs() - start == 140)
        #expect(desk.fixedSleepMs == 140)
        #expect(desk.sleepRequestsMs == [85, 55])
    }

    @Test func framesAdvanceOnInputAndEachCaptureEncodesAJPEG() async throws {
        let desk = SyntheticDesktop()
        let first = try #require(await desk.captureDisplayFrame(containing: desk.pointerLocation()))
        let again = try #require(await desk.captureDisplayFrame(containing: desk.pointerLocation()))
        #expect(first.jpegData == again.jpegData)
        try desk.post(.scroll(dy: 300))
        let after = try #require(await desk.captureDisplayFrame(containing: desk.pointerLocation()))
        #expect(after.jpegData != first.jpegData)
        #expect(desk.captureCount == 3)
        #expect(desk.jpegEncodeCount == 3)
        #expect(desk.postedEvents == [.scroll(dy: 300)])
    }

    @Test func menuBarNotificationsAndAppleEventsAreScriptedAndRecorded() async throws {
        let desk = SyntheticDesktop()
        #expect(desk.enabledMenuItem(path: ["File", "Save"])?.shortcut == "cmd+s")
        #expect(desk.enabledMenuItem(path: ["Edit", "Undo"]) == nil, "a disabled item is not offered")
        var seen: [SyntheticDesktop.AXNotification] = []
        desk.subscribeToNotifications { seen.append($0) }
        try desk.post(.unicodeText("x"))
        #expect(seen == [.valueChanged("note-body")])
        desk.sendAppleEvent(.init(bundleID: "com.example.notes", eventClass: "core", eventID: "crel", parameters: ["name": "n"]))
        #expect(desk.sentAppleEvents.count == 1)
    }

    @Test func theScriptedModelStreamsAFirstLineThenTheRestAndChargesTheFakeClock() async throws {
        let desk = SyntheticDesktop()
        desk.modelReplies = ["\"steps\":[]}"]
        let provider = try #require(desk.modelProviderOverride())
        let before = desk.nowMs()
        var text = ""
        for try await event in provider.send(BrainRequest(transcript: "t", systemPrompt: "s")) {
            if case .textDelta(let piece) = event { text += piece }
        }
        #expect(text == "{\"answer\":\"\",\n\"steps\":[]}")
        #expect(desk.nowMs() - before == Double(desk.delays.modelFirstLineMs + desk.delays.modelRestOfReplyMs))
        #expect(desk.modelRequestCount == 1)
    }

    @Test func theFirstChunkArrivesBeforeTheRestOfTheReplyIsCharged() async throws {
        let desk = SyntheticDesktop()
        desk.modelReplies = ["\"steps\":[]}"]
        let provider = try #require(desk.modelProviderOverride())
        let before = desk.nowMs()
        var clockAtEachChunk: [Double] = []
        for try await event in provider.send(BrainRequest(transcript: "t", systemPrompt: "s")) {
            if case .textDelta = event { clockAtEachChunk.append(desk.nowMs() - before) }
        }
        #expect(clockAtEachChunk == [
            Double(desk.delays.modelFirstLineMs),
            Double(desk.delays.modelFirstLineMs + desk.delays.modelRestOfReplyMs),
        ], "each chunk is delivered at its own simulated time, so a consumer can mark the first line early")
    }
}
