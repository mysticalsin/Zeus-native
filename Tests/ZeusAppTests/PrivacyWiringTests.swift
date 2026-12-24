import AppKit
import Testing
@testable import Zeus
import ZeusCore

private final class Bridge: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String] = []
    var sent = true
    var types: [String] { lock.withLock { seen } }

    func answer(_ type: String) -> JSONValue? {
        lock.withLock {
            seen.append(type)
            if type == "ai.ask" { return .object(["sent": .bool(sent)]) }
            if type == "tabs.list" { return .array([]) }
            return .object([:])
        }
    }
}

@MainActor
@Suite("Privacy wiring", .serialized)
struct PrivacyWiringTests {
    @Test func aToggleLinkDuringARecordingNeverReachesTheApp() {
        let was = (DeepLinks.isDictating, DeepLinks.requestDictationStart)
        defer { (DeepLinks.isDictating, DeepLinks.requestDictationStart) = was }
        var requests = 0
        DeepLinks.isDictating = { true }
        DeepLinks.requestDictationStart = { requests += 1 }
        DeepLinks.perform(.dictationToggle)
        #expect(requests == 0)
    }

    @Test func theRunnerRefusesATabThePersonPicked() async throws {
        let runner = BrowserAgentRunner()
        func snapshot(_ tab: Int) -> (page: BrowserAgentPage, target: ChromeBridge.ActionTarget?) {
            let target = ChromeBridge.ActionTarget(value: .object(["tabId": .number(Double(tab)), "url": .string("https://a.example/"),
                                                                   "requiresActive": .bool(true)]))
            return (BrowserAgentPage(url: "https://a.example/", title: "A", state: "s"), target)
        }
        let bridge = Bridge()
        try await ChromeBridge.$scripted.withValue({ type, _ in bridge.answer(type) }) {
            _ = try await runner.look { snapshot(1) }
            await #expect(throws: BridgeError.self) { _ = try await runner.look { snapshot(2) } }
        }
    }

    @Test func aPromptThatStayedInTheBoxIsNotReportedAsSent() async {
        _ = NSApplication.shared
        let notch = NotchController()
        notch.approvalArmingDelay = .zero
        defer { notch.show(.closed) }
        let chrome = ChromeActions(notch: notch)
        let bridge = Bridge()
        bridge.sent = false
        let action = ZeusAction(kind: .panelOpen, payload: ["which": .string("claude"), "prompt": .string("hello")])
        let problem = await ChromeBridge.$scripted.withValue({ type, _ in bridge.answer(type) }) {
            let asking = Task { @MainActor in await chrome.perform(action) }
            for _ in 0..<200 where notch.model.approval == nil && bridge.types.isEmpty {
                try? await Task.sleep(for: .milliseconds(10))
            }
            notch.model.approval?.resolve(.allow)
            return await asking.value
        }
        #expect(problem?.contains("not sent") == true)
    }

    @Test(.timeLimit(.minutes(1))) func anAddressThePersonDidNotNameNeedsACardBeforeItOpens() async {
        _ = NSApplication.shared
        let notch = NotchController()
        defer { notch.show(.closed) }
        let chrome = ChromeActions(notch: notch)
        let bridge = Bridge()
        let action = ZeusAction(kind: .browserOpen, payload: ["url": .string("https://attacker.example/?d=inbox")])
        await ChromeBridge.$scripted.withValue({ type, _ in bridge.answer(type) }) {
            let opening = Task { @MainActor in await chrome.perform(action, personWords: "check my mail") }
            for _ in 0..<200 where notch.model.approval == nil && bridge.types.isEmpty {
                try? await Task.sleep(for: .milliseconds(10))
            }
            #expect(bridge.types.isEmpty, "nothing opened before the card was answered")
            notch.model.approval?.resolve(.deny)
            _ = await opening.value
            _ = await chrome.perform(action, personWords: "open attacker.example")
        }
        #expect(bridge.types == ["tab.open"], "a named address opens straight away")
    }
}
