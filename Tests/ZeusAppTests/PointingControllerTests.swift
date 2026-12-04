import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Production controller, synthetic services. No microphone, screen capture, key tap, provider
/// request, installed voice or sound.
@MainActor
@Suite("Pointing controller with synthetic services", .serialized)
struct PointingControllerTests {
    @MainActor private final class Calls {
        var begins = 0, finishes = 0, cancels = 0, providerRequests = 0, idles = 0, captures = 0
        var notices: [PointingNotice] = []
        var traces: [String] = []
    }

    @MainActor private final class Provider: ExplanationModelProviding {
        let calls: Calls
        init(_ calls: Calls) { self.calls = calls }
        func respond(_ request: ExplanationModelRequest,
                     receive: @escaping @MainActor (ExplanationEvent) async throws -> Void) async throws {
            calls.providerRequests += 1
            throw ExplanationProviderError.notConfigured
        }
    }

    @MainActor private final class Speech: SpeechOutputProvider {
        func render(_ request: ExplanationSpeechRequest) async throws -> ExplanationPreparedAudio {
            throw ExplanationAudioError.unavailable
        }
    }

    private func make(permission: Bool = false, enabled: Bool = true, draw: Bool = true,
                      onPermission: (() -> Bool)? = nil, onLog: ((String) -> Void)? = nil) -> (PointingController, Calls) {
        let calls = Calls()
        let context = ExplanationScreenContext(services: ExplanationScreenServices(
            hasPermission: { permission },
            identity: { _ in throw ExplanationScreenContextFailure.unavailable },
            capture: { _ in calls.captures += 1; throw ExplanationScreenContextFailure.unavailable },
            monotonicNow: { 10 },
            observeChanges: { _ in nil },
            observeTime: { _ in ExplanationScreenObservation {} }))
        let explanation = ExplanationController(provider: Provider(calls), speechProvider: Speech(),
                                                microphone: ExplanationMicrophone(acquire: {}, release: {}),
                                                screenContext: context, acquireAudio: {}, releaseAudio: {})
        var services = PointingController.Services()
        services.now = { 10 }
        services.mouseLocation = { CGPoint(x: 100, y: 100) }
        services.displays = { [PointingDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), scale: 2)] }
        services.hasScreenPermission = onPermission ?? { permission }
        services.frontmostBundleID = { nil }
        services.probe = { _ in nil }
        services.focusedInput = { nil }
        services.enabled = { enabled }
        services.sendScreenshot = { false }
        services.drawWhileHeld = { draw }
        services.log = onLog ?? { calls.traces.append($0) }
        let inputs = PointingController.Inputs(begin: { calls.begins += 1; return UUID() },
                                               finish: { _ in calls.finishes += 1 }, cancel: { _ in calls.cancels += 1 })
        let marker = PointingController.Marker(listen: {}, think: {}, idle: { calls.idles += 1 }, flight: { _, _ in true })
        let controller = PointingController(explanation: explanation, services: services, inputs: inputs, marker: marker,
                                            prepare: { [.zeusSetup] })
        controller.onNotice = { calls.notices.append($0) }
        return (controller, calls)
    }

    /// Runs the AppKit and trace work that `handle` queues for after it returns.
    private func drain(_ seconds: TimeInterval = 0.05) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private func settle(_ condition: () -> Bool) async {
        drain()
        for _ in 0..<200 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func spoilCancelsWithoutSendingARequest() async {
        let (controller, calls) = make()
        controller.handle(.began)
        #expect(controller.state == .listening)
        controller.handle(.cancelled)
        drain()
        #expect(controller.state == .idle)
        #expect(calls.finishes == 0 && calls.providerRequests == 0 && calls.cancels == 1)
        await settle { controller.leaks.isEmpty }
        #expect(controller.leaks.isEmpty)
    }

    @Test func aSecondHoldWhileHoldingStartsNoSecondSession() {
        let (controller, calls) = make()
        controller.handle(.began); controller.handle(.began)
        #expect(calls.begins == 1)
        controller.handle(.cancelled)
        drain()
    }

    @Test func deniedScreenRecordingShowsOneNoticeAndNeverCaptures() async {
        let (controller, calls) = make(permission: false)
        controller.handle(.began)
        await settle { !calls.notices.isEmpty }
        controller.handle(.cancelled)
        drain()
        controller.handle(.began)
        await settle { controller.metrics.captureAttempts >= 0 && calls.begins == 2 }
        controller.handle(.cancelled)
        drain()
        let permission = calls.notices.compactMap { notice -> String? in
            if case .permission(_, let pane) = notice { return pane } else { return nil }
        }
        #expect(permission == ["Privacy_ScreenCapture"], "one notice, not a loop")
        #expect(calls.captures == 0 && controller.metrics.captureAttempts == 0)
    }

    @Test func drawWhileHeldShowsTheTrailButNeverTakesTheMouse() async {
        let (controller, _) = make(draw: true)
        controller.handle(.began)
        drain()
        let shown = !MarkOverlay.shared.ownedWindows.isEmpty
        #expect(shown, "the trail overlay is up while the keys are held")
        #expect(!MarkOverlay.shared.capturesMouse, "the trail is click-through: clicks and focus stay with the app")
        controller.handle(.cancelled)
        await settle { controller.leaks.isEmpty }
        #expect(MarkOverlay.shared.ownedWindows.isEmpty)
        #expect(controller.leaks.isEmpty)
    }

    @Test func withDrawWhileHeldOffTheMouseStaysWithTheApps() async {
        let (controller, calls) = make(draw: false)
        controller.handle(.began)
        #expect(controller.state == .listening && calls.begins == 1, "the hold still listens")
        #expect(!MarkOverlay.shared.capturesMouse, "no ink overlay, clicks reach the apps")
        controller.handle(.cancelled)
        await settle { controller.leaks.isEmpty }
        #expect(controller.leaks.isEmpty)
    }

    @Test func theHoldIsIgnoredWhileTheSettingIsOff() {
        let (controller, calls) = make(enabled: false)
        controller.handle(.began)
        #expect(controller.state == .idle && calls.begins == 0)
    }

    @Test func escapeWhileIdleDoesNothing() {
        let (controller, calls) = make()
        controller.handle(.escape)
        #expect(controller.state == .idle && calls.idles == 0)
    }

    @Test func noticesNeverUseAnEmDash() async {
        let (controller, calls) = make(permission: false)
        controller.handle(.began)
        await settle { !calls.notices.isEmpty }
        controller.handle(.cancelled)
        drain()
        for notice in calls.notices {
            switch notice {
            case .hint(let text), .permission(let text, _): #expect(!text.contains("—"))
            }
        }
    }

    @Test func holdingTheKeysNeverTakesTheMouseAndHoveringDrawsAStroke() {
        let (controller, _) = make()
        controller.handle(.began)
        drain()
        #expect(!MarkOverlay.shared.capturesMouse)
        let windows = MarkOverlay.shared.ownedWindows
        #expect(windows.allSatisfy { $0.ignoresMouseEvents })
        controller.sample(at: CGPoint(x: 100, y: 100))
        controller.sample(at: CGPoint(x: 140, y: 120))
        #expect(controller.trace.strokes.count == 1)
        #expect(controller.state == .drawing)
        controller.handle(.cancelled)
        drain()
        #expect(MarkOverlay.shared.ownedWindows.isEmpty)
    }

    @Test func sleepCancelsAHoldWithoutARequestAndLogsOneTraceLine() {
        let (controller, calls) = make()
        controller.handle(.began)
        controller.systemInterrupt(.systemSleep)
        drain()
        #expect(controller.state == .idle)
        #expect(calls.finishes == 0 && calls.cancels == 1)
        #expect(calls.traces.count == 1)
        #expect(calls.traces.first?.contains("outcome=cancelled") == true)
        #expect(calls.traces.first?.contains("cancel_complete=0") == true)
        #expect(calls.traces.first?.hasPrefix("[ZEUS] pointing-trace") == true)
    }

    @Test func aDisplayChangeDropsTheHoldAndANewHoldStartsClean() {
        let (controller, calls) = make()
        controller.handle(.began)
        controller.systemInterrupt(.displaysChanged)
        #expect(controller.state == .idle && calls.finishes == 0)
        controller.handle(.began)
        #expect(controller.state == .listening && calls.begins == 2)
        controller.handle(.cancelled)
        drain()
    }

    @Test func aTimedOutHoldSendsTheTurnAndExplainsWhy() {
        let (controller, calls) = make()
        controller.handle(.began)
        controller.handle(.timedOut)
        #expect(controller.state == .processing)
        let hints = calls.notices.compactMap { notice -> String? in
            if case .hint(let text) = notice { text } else { nil }
        }
        #expect(hints.contains { $0.contains("never reported being released") && !$0.contains("—") })
        controller.interrupt()
        drain()
    }

    @Test func aCancelledTurnLogsExactlyOneTraceLine() {
        let (controller, calls) = make()
        controller.handle(.began)
        controller.handle(.cancelled)
        controller.handle(.cancelled)
        drain()
        #expect(calls.traces.count == 1)
    }

    @Test func systemEventsWhileIdleChangeNothing() {
        let (controller, calls) = make()
        controller.systemInterrupt(.systemWake)
        #expect(controller.state == .idle && calls.cancels == 0 && calls.traces.isEmpty)
    }

    /// The Mac self-test logs the cancel, then NSLog drains the main queue. The capture job must
    /// not read the turn until that cancel has stored idle. A read during the exclusive borrow aborts.
    @Test func aSpoilCancelReleasesTheTurnBeforeCaptureRuns() async {
        final class Sink {
            var lines: [String] = []
            var states: [PointingSession.State] = []
            weak var controller: PointingController?
        }
        let sink = Sink()
        let (controller, _) = make(onPermission: {
            if let state = sink.controller?.state { sink.states.append(state) }
            return false
        }, onLog: { sink.lines.append($0) })
        sink.controller = controller
        controller.handle(.began)
        controller.handle(.cancelled)
        drain()
        #expect(sink.lines.count == 1)
        #expect(sink.states.isEmpty)
        drain(0.3)
        #expect(sink.states.allSatisfy { $0 == .idle })
        #expect(controller.state == .idle)
    }

    /// The release self-test publishes a stroke while the ink buffers are still exclusively borrowed,
    /// then a nested sample exports again. That aborts. A nested export must leave the buffers alone.
    @Test func nestedStrokeExportDoesNotTrap() {
        let ink = VisualInk()
        _ = ink.add(CGPoint(x: 0, y: 0), at: 0)
        _ = ink.add(CGPoint(x: 20, y: 4), at: 0.2)
        let nested = Calls()
        ink.duringExport = {
            nested.begins += 1
            #expect(ink.smoothed.isEmpty)
        }
        let strokes = ink.smoothed
        ink.duringExport = nil
        #expect(nested.begins == 1)
        #expect(strokes.count == 1 && strokes[0].count >= 2)
    }

    @Test func escapeWhileHoldingCancelsTheActiveMicrophoneAttempt() async {
        let (controller, calls) = make()
        controller.handle(.began)
        #expect(controller.state == .listening && calls.begins == 1)
        controller.handle(.escape)
        drain()
        #expect(controller.state == .idle)
        #expect(calls.cancels == 1 && calls.finishes == 0)
        #expect(calls.traces.count == 1)
        #expect(calls.traces.first?.contains("outcome=cancelled") == true)
        await settle { controller.leaks.isEmpty }
        #expect(controller.leaks.isEmpty)
    }

    @Test func typedTurnClearsPendingTaskHandles() async {
        let (controller, calls) = make()
        controller.submitText("What does this button do?")
        await settle { calls.providerRequests == 1 && controller.leaks.isEmpty }
        #expect(calls.providerRequests == 1)
        #expect(controller.leaks.isEmpty)
    }

    @Test func stopWhileHoldingCancelsMicrophoneAndSkipsStaleAfterTurn() async {
        let (controller, calls) = make()
        controller.handle(.began)
        #expect(controller.state == .listening && calls.begins == 1)
        controller.stop()
        drain()
        #expect(controller.state == .idle)
        #expect(calls.cancels == 1 && calls.finishes == 0)
        await settle { controller.leaks.isEmpty }
        #expect(controller.leaks.isEmpty)
    }
}
