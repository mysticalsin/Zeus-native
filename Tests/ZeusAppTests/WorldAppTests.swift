import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// The world model, notification coalescing and the scanner-side hub contracts, driven by `SyntheticDesktop`'s
/// scripted AX tree and notification source. No Accessibility, no AXObserver, no display, no prompt.
@MainActor
@Suite("World model app")
struct WorldAppTests {
    @Test func theSecondSnapshotComesFromTheWorldModelWithoutAnotherWalk() async throws {
        let desk = SyntheticDesktop()
        let first = try #require(await desk.accessibilitySnapshot())
        let startMs = desk.clockMs
        let second = try #require(await desk.accessibilitySnapshot())
        #expect(desk.accessibilitySnapshotCount == 2)
        #expect(desk.accessibilityWalkCount == 1)
        #expect(second == first, "the same ids come back, so a held target stays valid")
        #expect(desk.clockMs - startMs == Double(desk.delays.cachedAccessibilitySnapshotMs))
    }

    @Test func aBurstOfScriptedNotificationsInvalidatesOnceAndCostsOneRevision() async throws {
        let desk = SyntheticDesktop()
        _ = await desk.accessibilitySnapshot()
        let before = await desk.world.revision
        for _ in 0..<25 { desk.emit(.valueChanged("note-body")) }
        desk.emit(.windowCreated("sheet"))
        desk.emit(.windowCreated("sheet"))
        await desk.runLoopTurn()
        #expect(await desk.world.revision == before + 1)
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2, "the window notification forced a re-walk")
    }

    @Test func aFocusMoveKeepsTheCacheWarmButAValueChangeDoesNot() async throws {
        let desk = SyntheticDesktop()
        _ = await desk.accessibilitySnapshot()
        desk.emit(.focusedElementChanged("note-body"))
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 1)
        desk.emit(.valueChanged("note-body"))
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2, "a scroll changes values and moves every rectangle")
    }

    @Test func anotherAppComingForwardInvalidatesTheCachedWindow() async throws {
        let desk = SyntheticDesktop()
        _ = await desk.accessibilitySnapshot()
        desk.emit(.appActivated(999))
        await desk.runLoopTurn()
        #expect(await desk.world.state().frontmostPID == 999)
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2, "the synthetic note app is no longer in front, so nothing is served from its cache")
        desk.emit(.appActivated(SyntheticDesktop.syntheticPID))
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 3, "coming back re-walks")
    }

    @Test func theAgeLimitForcesAReWalkOnTheFakeClock() async throws {
        let desk = SyntheticDesktop()
        _ = await desk.accessibilitySnapshot()
        desk.advanceClock(byMs: 3_100)
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2)
    }

    @Test func aWindowChangeDuringTheWalkReWalksOnceAndStillMatchesAnElementThatIsStillThere() async throws {
        let desk = SyntheticDesktop()
        let snapshot = try #require(await desk.accessibilitySnapshot())
        let save = try #require(snapshot.controls.first { $0.name == "Save" })
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: save)
        #expect(await desk.accessibilityStillMatches(target))
        let walksBefore = desk.accessibilityWalkCount
        desk.emit(.windowClosed("sheet"))
        #expect(await desk.accessibilityStillMatches(target), "the gate re-walks once; the live check accepts the same element")
        #expect(desk.accessibilityWalkCount == walksBefore + 1)
    }

    @Test func theReWalkStillRefusesAnElementThatIsGone() async throws {
        let desk = SyntheticDesktop()
        let snapshot = try #require(await desk.accessibilitySnapshot())
        let save = try #require(snapshot.controls.first { $0.name == "Save" })
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: save)
        desk.emit(.windowClosed("sheet"))
        desk.controls.removeAll { $0.id == "save" }
        #expect(!(await desk.accessibilityStillMatches(target)))
    }

    @Test func aFailedLiveIdentityCheckRefusesAndForcesTheNextReadToWalk() async throws {
        let desk = SyntheticDesktop()
        let snapshot = try #require(await desk.accessibilitySnapshot())
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: snapshot.controls[0])
        desk.identityOverride = { _ in false }
        #expect(!(await desk.accessibilityStillMatches(target)))
        desk.identityOverride = nil
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2)
    }

    @Test func theFakesPressGoesThroughTheSameModelGateAsTheScanner() async throws {
        let desk = SyntheticDesktop()
        let snapshot = try #require(await desk.accessibilitySnapshot())
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: snapshot.controls[0])
        await desk.world.invalidate(pid: nil)
        #expect(!(await desk.accessibilityPress(target)), "authorizeDispatch refuses an invalidated window, so nothing is pressed")
        #expect(desk.pressedControlIDs.isEmpty)
        _ = await desk.accessibilitySnapshot()
        desk.identityOverride = { _ in false }
        #expect(!(await desk.accessibilityPress(target)), "a failed identity recheck presses nothing")
        desk.identityOverride = nil
        #expect(await desk.accessibilityPress(target))
        #expect(desk.pressedControlIDs == [target.control.id])
    }

    @Test func anIdThatWasNeverWalkedIsRefused() async throws {
        let desk = SyntheticDesktop()
        _ = await desk.accessibilitySnapshot()
        let ghost = DesktopControlTarget(
            windowID: desk.windowID,
            control: DesktopRawControl(id: "ghost", role: .button, name: "Ghost", x: 1, y: 1, width: 10, height: 10)
        )
        #expect(!(await desk.accessibilityStillMatches(ghost)))
    }

    @Test func aPressInvalidatesTheCacheBecauseTheAppHasChanged() async throws {
        let desk = SyntheticDesktop()
        let snapshot = try #require(await desk.accessibilitySnapshot())
        let target = DesktopControlTarget(windowID: snapshot.windowID, control: snapshot.controls[0])
        #expect(await desk.accessibilityPress(target))
        _ = await desk.accessibilitySnapshot()
        #expect(desk.accessibilityWalkCount == 2)
    }

    @Test func secureFocusIsNeverCachedOrSerialized() async throws {
        let desk = SyntheticDesktop()
        let secure = WorldRawElement(
            id: "pw", role: "textfield", name: "Password", value: "hunter2", isSecure: true, isActionable: true,
            x: 10, y: 10, width: 200, height: 24
        )
        _ = await desk.world.ingest(walk: WorldWalk(
            pid: SyntheticDesktop.syntheticPID, windowID: desk.windowID, windowBounds: desk.displayBounds,
            snapshot: DesktopControlSnapshot(windowID: desk.windowID, controls: desk.controls),
            extraElements: [secure], focus: WorldFocus(role: "textfield", name: "Password", isSecure: true)
        ))
        let text = WorldSerializer.serialize(await desk.world.state(), bounds: desk.displayBounds)
        #expect(!text.contains("hunter2") && !text.contains("Password"))
    }

    // MARK: Hub contract (pure parts only; the real AXObserver is never created here)

    @Test func axNotificationNamesMapToWorldNotificationKinds() {
        let expected: [(String, WorldNotification.Kind)] = [
            ("AXFocusedUIElementChanged", .focusedElementChanged),
            ("AXFocusedWindowChanged", .focusedWindowChanged),
            ("AXValueChanged", .valueChanged),
            ("AXWindowCreated", .windowCreated),
            ("AXUIElementDestroyed", .windowDestroyed),
            ("AXWindowMoved", .windowGeometryChanged),
            ("AXWindowResized", .windowGeometryChanged),
            ("AXTitleChanged", .titleChanged),
            ("AXMenuOpened", .menuOpened),
            ("AXMenuClosed", .menuClosed),
            ("AXLayoutChanged", .layoutChanged),
            ("AXSheetCreated", .sheetCreated),
            ("AXRowCountChanged", .rowCountChanged),
            ("AXSelectedChildrenChanged", .selectedChildrenChanged),
            ("AXMainWindowChanged", .mainWindowChanged),
            ("AXApplicationHidden", .appHidden),
        ]
        for (name, kind) in expected {
            #expect(AXObserverHub.notificationKind(forAXName: name) == kind, "\(name)")
        }
        #expect(AXObserverHub.notificationKind(forAXName: "AXSomethingElse") == nil)
    }

    @Test func theHubWatchesFocusValueWindowTitleAndMenuNotifications() {
        let names = Set(AXObserverHub.observedAXNotificationNames)
        for required in [
            "AXFocusedUIElementChanged", "AXValueChanged", "AXWindowCreated", "AXTitleChanged", "AXMenuOpened",
            "AXLayoutChanged", "AXSheetCreated", "AXRowCountChanged", "AXSelectedChildrenChanged",
            "AXMainWindowChanged", "AXApplicationHidden",
        ] {
            #expect(names.contains(required), "\(required)")
        }
    }

    @Test func theScannerOwnsOneWorldModelAndStartsNoObserverUntilItWalks() {
        let scanner = DesktopAXScanner.shared
        #expect(scanner.hubIsObserving == false)
        _ = scanner.world
    }
}
