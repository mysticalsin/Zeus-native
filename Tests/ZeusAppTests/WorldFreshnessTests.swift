import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// R2 review fixes at the executor: input Zeus posts invalidates the world, a stale cached name never reaches the
/// review card, and a new run reuses the world only when nothing changed. Driven through `SyntheticDesktop`, no
/// Accessibility. Nested in the Desktop Copilot suite because these drive the shared executor.
extension DesktopCopilotAppTests {
@MainActor
@Suite("Desktop world freshness", .serialized)
struct DesktopWorldFreshnessTests {
    private func saveStep(_ desk: SyntheticDesktop) throws -> DesktopActionStep {
        let mapped = DesktopControlMap.build(
            snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls),
            bounds: desk.displayBounds
        ).first { $0.name == "Save" }
        let save = try #require(mapped)
        return DesktopActionStep(action: .click, x: Double(save.x), y: Double(save.y))
    }

    @Test func aSyntheticScrollTheAppNeverAnnouncesStillMakesTheNextObserveWalk() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            desk.appEmitsNotificationsOnInput = false
            let executor = DesktopCopilotExecutor.shared
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 1, "the second observe is served warm")
            _ = try await executor.execute(steps: [DesktopActionStep(action: .scroll, dy: 300)], localOnly: false)
            #expect(desk.syntheticInputNotes == 1)
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 2, "observe() must not serve the map from before the scroll")
        }
    }

    @Test func aSyntheticClickOnBlankScreenAlsoInvalidatesTheMap() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            desk.appEmitsNotificationsOnInput = false
            let executor = DesktopCopilotExecutor.shared
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 900, y: 900)], localOnly: false)
            #expect(desk.syntheticInputNotes >= 1)
            // One walk for the click at a point the cached map had nothing at, one for the observe after the input.
            let walksAfterClick = desk.accessibilityWalkCount
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == walksAfterClick + 1, "the observe after the click is cold")
        }
    }

    @Test func aStepThatPostsNothingDoesNotInvalidateTheMap() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [DesktopActionStep(action: .wait)], localOnly: false)
            #expect(desk.syntheticInputNotes == 0)
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 1)
        }
    }

    @Test func aStaleCachedControlNameNeverReachesTheReviewCard() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            let step = try saveStep(desk)
            var cardNames: [String?] = []
            var walksAtCard = 0
            DesktopActionReviewController.shared.approvalOverride = { request in
                cardNames.append(request.controlName)
                walksAtCard = desk.accessibilityWalkCount
                return true
            }
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            // The app renames the control and sends no notification: the cache still says "Save".
            desk.controls[0].name = "Delete"
            _ = try await executor.execute(steps: [step], localOnly: false)
            #expect(cardNames == ["Delete"], "the card showed \(cardNames)")
            #expect(walksAtCard == 2, "one re-walk to learn the real name, before the card")
        }
    }

    @Test func aControlThatStillFailsTheLiveCheckAfterTheReWalkIsRefusedBeforeAnyCard() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            let step = try saveStep(desk)
            var cards = 0
            DesktopActionReviewController.shared.approvalOverride = { _ in
                cards += 1
                return true
            }
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            desk.identityOverride = { _ in false }
            await #expect(throws: DesktopExecutorError.targetChanged) {
                _ = try await executor.execute(steps: [step], localOnly: false)
            }
            #expect(cards == 0)
            #expect(desk.pressedControlIDs.isEmpty)
            #expect(desk.postedEvents.isEmpty)
            #expect(desk.accessibilityWalkCount == 2, "re-walked once, then refused: no loop")
        }
    }

    @Test func aClickAtAControlTheCachedMapNeverSawReWalksOnceAndFindsIt() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            var cardNames: [String?] = []
            DesktopActionReviewController.shared.approvalOverride = { request in
                cardNames.append(request.controlName)
                return true
            }
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            // A control appears and the app says nothing: the cached map has no hit where the model will click.
            desk.controls.append(DesktopRawControl(id: "delete", role: .button, name: "Delete", x: 400, y: 300, width: 80, height: 30))
            let mapped = DesktopControlMap.build(
                snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls),
                bounds: desk.displayBounds
            ).first { $0.name == "Delete" }
            let delete = try #require(mapped)
            _ = try await executor.execute(
                steps: [DesktopActionStep(action: .click, x: Double(delete.x), y: Double(delete.y))], localOnly: false
            )
            #expect(desk.accessibilityWalkCount == 2, "a nil hit from a cache-served map re-walks once")
            #expect(cardNames == ["Delete"], "the new control is reviewed, not clicked as an unknown point: \(cardNames)")
        }
    }

    @Test func anUnchangedControlShowsItsNameWithNoExtraWalk() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            let step = try saveStep(desk)
            var cardNames: [String?] = []
            var walksAtCard = 0
            DesktopActionReviewController.shared.approvalOverride = { request in
                cardNames.append(request.controlName)
                walksAtCard = desk.accessibilityWalkCount
                return true
            }
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            _ = try await executor.execute(steps: [step], localOnly: false)
            #expect(cardNames == ["Save"])
            #expect(walksAtCard == 1)
        }
    }

    @Test func theSecondRunsFirstSnapshotIsWarmWhenNothingChangedAndColdAfterAStructuralChange() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            let frame = await executor.capturePrimaryFrame()
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 1)
            executor.cancel()   // what every run start does
            #expect(desk.accessibilityCancelCount == 1, "run start cancels in-flight work through the host")
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 1, "nothing changed, so the second run starts warm")
            desk.emit(.windowCreated("sheet"))
            executor.cancel()
            _ = await executor.observe(frame: frame, shareHints: false)
            #expect(desk.accessibilityWalkCount == 2, "a structural change makes the next run start cold")
        }
    }

    @Test func pointingTwiceWalksTheTreeOnceBecauseTheSecondReadIsServedFromTheModel() async throws {
        try await DesktopBench.withScopedDesk { desk, _ in
            let executor = DesktopCopilotExecutor.shared
            _ = await executor.pointLocally("point to the Save button")
            _ = await executor.pointLocally("point to the Share button")
            #expect(desk.accessibilityWalkCount == 1)
        }
    }
}
}
