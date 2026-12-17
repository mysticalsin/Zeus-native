import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Own-process tests for the Desktop Copilot review card. They raise the real card panel but post no input,
/// register no real Carbon hot key and trigger no permission prompt.
@MainActor
private final class FakeReviewClock: DesktopReviewClock {
    private var sleepers: [(id: Int, deadline: Double, continuation: CheckedContinuation<Void, Error>)] = []
    private var now = 0.0
    private var nextID = 0

    var sleeperCount: Int { sleepers.count }

    func sleep(seconds: Double) async throws {
        nextID += 1
        let id = nextID
        let deadline = now + seconds
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                sleepers.append((id, deadline, continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelSleeper(id) }
        }
    }

    private func cancelSleeper(_ id: Int) {
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return }
        sleepers.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    func advance(by seconds: Double) {
        now += seconds
        let due = sleepers.filter { $0.deadline <= now }
        sleepers.removeAll { $0.deadline <= now }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

@MainActor
private final class FakeReviewHotKeys: DesktopReviewHotKeyRegistering {
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0
    private(set) var isRegistered = false
    private var onApprove: (@MainActor () -> Void)?
    private var onDecline: (@MainActor () -> Void)?

    func register(onApprove: @escaping @MainActor () -> Void, onDecline: @escaping @MainActor () -> Void) -> Bool {
        registerCount += 1
        isRegistered = true
        self.onApprove = onApprove
        self.onDecline = onDecline
        return true
    }

    func unregister() {
        unregisterCount += 1
        isRegistered = false
        onApprove = nil
        onDecline = nil
    }

    func pressApprove() { onApprove?() }
    func pressDecline() { onDecline?() }
}

@MainActor
private struct ReviewHarness {
    let clock = FakeReviewClock()
    let hotKeys = FakeReviewHotKeys()
    let paint = PaintRecorder()
    let eventUserData = UserDataBox()
    let controller: DesktopActionReviewController

    @MainActor final class PaintRecorder {
        var pending: (@MainActor () -> Void)?
        var schedules = 0
        func firePaint() { let callback = pending; pending = nil; callback?() }
    }

    @MainActor final class UserDataBox { var value: Int64? }

    /// `realPaint` leaves the controller's own first-paint path in place; otherwise paint is fired by hand.
    init(realPaint: Bool = false) {
        let paint = self.paint
        let box = self.eventUserData
        var scheduler: (@MainActor (NSPanel, @escaping @MainActor () -> Void) -> Void)?
        if !realPaint {
            scheduler = { _, onPainted in
                paint.schedules += 1
                paint.pending = onPainted
            }
        }
        controller = DesktopActionReviewController(
            clock: clock,
            hotKeys: hotKeys,
            schedulePaint: scheduler,
            currentEventUserData: { box.value }
        )
    }

    static let request = DesktopActionReviewRequest(
        step: DesktopActionStep(action: .click, x: 500, y: 500),
        controlName: "Save",
        previewImage: nil,
        markerPoint: nil,
        previewSize: nil
    )

    /// Starts a review and waits until the card is up and the timeout is armed.
    func begin() async -> Task<Bool, Never> {
        let task = Task { @MainActor in await controller.requestApproval(Self.request) }
        while !(controller.isReviewing && clock.sleeperCount > 0) { await Task.yield() }
        return task
    }
}

@MainActor
@Suite("Desktop review panel", .serialized)
struct DesktopReviewPanelAppTests {
    @Test func cardPanelIsNonActivatingCannotBecomeKeyAndHiddenFromCapture() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        let panel = harness.controller.panelForTesting
        #expect(panel != nil)
        #expect(panel?.sharingType == NSWindow.SharingType.none)
        #expect(panel?.styleMask.contains(.nonactivatingPanel) == true)
        #expect(panel?.canBecomeKey == false)
        #expect(panel?.canBecomeMain == false)
        harness.controller.cancelActive()
        #expect(await task.value == false)
    }

    @Test func nothingIsAcceptedBeforeTheFirstPaint() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        #expect(harness.controller.isPainted == false)
        #expect(harness.hotKeys.registerCount == 0, "no hot key before paint")

        #expect(harness.controller.resolve(allowed: true) == false, "approval before paint is ignored")
        harness.controller.approveFromButton()
        #expect(harness.controller.isReviewing, "the card is still waiting")

        harness.paint.firePaint()
        #expect(harness.controller.isPainted)
        #expect(harness.controller.resolve(allowed: true))
        #expect(await task.value == true)
    }

    @Test func hotKeysExistOnlyWhileTheCardIsVisibleAndPainted() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        #expect(harness.hotKeys.isRegistered == false)
        harness.paint.firePaint()
        #expect(harness.hotKeys.isRegistered)
        #expect(harness.hotKeys.registerCount == 1)

        harness.hotKeys.pressApprove()
        #expect(await task.value == true)
        #expect(harness.hotKeys.isRegistered == false, "unregistered after resolve")
        #expect(harness.hotKeys.unregisterCount >= 1)
    }

    @Test func declineHotKeyDeclinesAndUnregisters() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        harness.paint.firePaint()
        harness.hotKeys.pressDecline()
        #expect(await task.value == false)
        #expect(harness.hotKeys.isRegistered == false)
    }

    @Test func timeoutOfTwentyFourSecondsDeclinesWithoutSleeping() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        harness.paint.firePaint()
        harness.clock.advance(by: 23)
        await Task.yield()
        #expect(harness.controller.isReviewing, "not yet at 23 s")
        harness.clock.advance(by: 1)
        #expect(await task.value == false)
        #expect(harness.controller.isReviewing == false)
        #expect(harness.hotKeys.isRegistered == false)
    }

    /// An approval override that fires while a real card waits must not strand that card: its 24 s timeout has to
    /// still resolve it. The wait below is bounded, so a regression fails here instead of hanging the run.
    @Test func aWaitingReviewStillResolvesByItsTimeoutWhenAnOverrideFiresMeanwhile() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        harness.paint.firePaint()
        harness.controller.approvalOverride = { _ in true }
        let other = await harness.controller.requestApproval(ReviewHarness.request)
        #expect(other, "the override answers its own request")
        harness.controller.approvalOverride = nil
        harness.clock.advance(by: 24)
        var waited = 0
        while harness.controller.isReviewing && waited < 200 {
            try? await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        let resolved = !harness.controller.isReviewing
        if !resolved { harness.controller.cancelActive() }
        #expect(resolved, "the waiting card must time out and decline, whatever an override did meanwhile")
        #expect(await task.value == false)
    }

    @Test func aResolveIsSingleUse() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        harness.paint.firePaint()
        #expect(harness.controller.resolve(allowed: false))
        #expect(await task.value == false)
        let countAfterFirst = harness.controller.reviewCount
        #expect(harness.controller.resolve(allowed: true) == false, "a second resolve does nothing")
        #expect(harness.controller.reviewCount == countAfterFirst)
        #expect(harness.controller.isReviewing == false)
    }

    @Test func approvalCarryingZeusOwnEventTagIsRefused() async {
        let harness = ReviewHarness()
        let task = await harness.begin()
        harness.paint.firePaint()

        harness.eventUserData.value = DriveInputAttribution.eventTag
        harness.controller.approveFromButton()
        #expect(harness.controller.isReviewing, "a Zeus-posted click cannot approve")
        #expect(harness.controller.resolve(allowed: true, eventUserData: DriveInputAttribution.eventTag) == false)

        harness.eventUserData.value = nil
        harness.controller.approveFromButton()
        #expect(await task.value == true)
    }

    @Test func cardOpensOnTheDisplayHoldingTheTargetThenThePointerThenMain() {
        let left = DesktopReviewPlacement.ScreenArea(
            frame: CGRect(x: 0, y: 0, width: 1000, height: 800), visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 780))
        let right = DesktopReviewPlacement.ScreenArea(
            frame: CGRect(x: 1000, y: 0, width: 1200, height: 800), visibleFrame: CGRect(x: 1000, y: 0, width: 1200, height: 780))
        let screens = [left, right]
        #expect(DesktopReviewPlacement.area(screens: screens, targetPoint: CGPoint(x: 1500, y: 400), pointer: CGPoint(x: 10, y: 10))
                == right.visibleFrame)
        #expect(DesktopReviewPlacement.area(screens: screens, targetPoint: nil, pointer: CGPoint(x: 10, y: 10))
                == left.visibleFrame)
        #expect(DesktopReviewPlacement.area(screens: screens, targetPoint: nil, pointer: CGPoint(x: 9000, y: 9000))
                == left.visibleFrame, "main (first) display as the last resort")
        #expect(DesktopReviewPlacement.area(screens: [], targetPoint: nil, pointer: .zero) == nil)
    }

    /// The real paint path, with no injected scheduler and no event posted: an idle accessory app must still paint.
    @Test func realPaintPathPaintsAndRegistersHotKeysWithoutAnyEvent() async throws {
        let harness = ReviewHarness(realPaint: true)
        let task = await harness.begin()
        var waited = 0
        while !harness.controller.isPainted && waited < 200 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        #expect(harness.controller.isPainted, "first paint arrives on its own")
        #expect(harness.hotKeys.isRegistered)
        harness.controller.cancelActive()
        #expect(await task.value == false)
    }

    @Test func droppingTheControllerReleasesItsHotKeys() {
        let hotKeys = FakeReviewHotKeys()
        do {
            _ = DesktopActionReviewController(clock: FakeReviewClock(), hotKeys: hotKeys)
        }
        #expect(hotKeys.unregisterCount >= 1)
    }

    @Test func aTargetPointMapsFromTheDisplayToAppKitGlobalCoordinates() {
        // A second display to the right: Quartz origin (1440, 0), primary screen 900 pt tall.
        let bounds = DesktopRect(x: 1440, y: 0, width: 1000, height: 800)
        let point = DesktopReviewPlacement.appKitPoint(
            normalizedX: 500, normalizedY: 250, displayBounds: bounds, primaryScreenHeight: 900)
        #expect(point == CGPoint(x: 1940, y: 900 - 200))
    }

    @Test func carbonHandlerDeliversOnlyTheReviewCardSignature() async throws {
        final class Counter { var approved = 0; var declined = 0 }
        let counter = Counter()
        let keys = CarbonDesktopReviewHotKeys()
        keys.activate(onApprove: { counter.approved += 1 }, onDecline: { counter.declined += 1 })

        let own = sendHotKeyEvent(kind: kEventHotKeyPressed, signature: CarbonHotkeySignature.desktopReview.rawValue, id: 1)
        #expect(own == noErr, "the card's own key is consumed")
        let foreign = sendHotKeyEvent(kind: kEventHotKeyPressed, signature: CarbonHotkeySignature.chat.rawValue, id: 1)
        #expect(foreign == OSStatus(eventNotHandledErr), "another Zeus hot key is left alone")

        var waited = 0
        while counter.approved == 0 && waited < 200 { try await Task.sleep(for: .milliseconds(10)); waited += 1 }
        #expect(counter.approved == 1 && counter.declined == 0)

        keys.unregister()
        _ = sendHotKeyEvent(kind: kEventHotKeyReleased, signature: CarbonHotkeySignature.desktopReview.rawValue, id: 1)
        try await waitUntil { !keys.isHoldingKeysUntilRelease }
    }

    @Test func keysStayRegisteredUntilReleaseSoAHeldPressDoesNotRepeatIntoTheTarget() async throws {
        final class Counter { var approved = 0 }
        let counter = Counter()
        let keys = CarbonDesktopReviewHotKeys()
        keys.activate(onApprove: { counter.approved += 1 }, onDecline: {})
        _ = sendHotKeyEvent(kind: kEventHotKeyPressed, signature: CarbonHotkeySignature.desktopReview.rawValue, id: 1)
        // The press reaches the card on the next main-queue turn; the review then resolves and unregisters.
        try await waitUntil { counter.approved == 1 }
        keys.unregister()
        #expect(keys.isHoldingKeysUntilRelease, "a key still down keeps its hot key until released")
        _ = sendHotKeyEvent(kind: kEventHotKeyReleased, signature: CarbonHotkeySignature.desktopReview.rawValue, id: 1)
        try await waitUntil { !keys.isHoldingKeysUntilRelease }
        #expect(keys.isHoldingKeysUntilRelease == false)

        keys.activate(onApprove: {}, onDecline: {})
        keys.unregister()
        #expect(keys.isHoldingKeysUntilRelease == false, "nothing held, nothing deferred")
    }

    @Test func returnAndKeypadEnterBothApprove() {
        let approveKeys = CarbonDesktopReviewHotKeys.keys.filter { $0.isApprove }.map(\.code)
        #expect(approveKeys.contains(UInt32(kVK_Return)))
        #expect(approveKeys.contains(UInt32(kVK_ANSI_KeypadEnter)))
    }
}

@MainActor
private func waitUntil(_ condition: @MainActor () -> Bool) async throws {
    var waited = 0
    while !condition() && waited < 200 {
        try await Task.sleep(for: .milliseconds(10))
        waited += 1
    }
}

/// Sends a synthetic hot key event through the application event target. No real hot key is registered.
@MainActor
private func sendHotKeyEvent(kind: Int, signature: UInt32, id: UInt32) -> OSStatus {
    var event: EventRef?
    CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kind), 0, EventAttributes(kEventAttributeNone), &event)
    guard let event else { return OSStatus(paramErr) }
    var hotKeyID = EventHotKeyID(signature: signature, id: id)
    SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                      MemoryLayout<EventHotKeyID>.size, &hotKeyID)
    let status = SendEventToEventTarget(event, GetApplicationEventTarget())
    ReleaseEvent(event)
    return status
}
