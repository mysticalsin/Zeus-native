import AppKit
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

    init() {
        let paint = self.paint
        let box = self.eventUserData
        controller = DesktopActionReviewController(
            clock: clock,
            hotKeys: hotKeys,
            schedulePaint: { _, onPainted in
                paint.schedules += 1
                paint.pending = onPainted
            },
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
}
