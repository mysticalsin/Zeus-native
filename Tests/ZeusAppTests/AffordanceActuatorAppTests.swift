import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Affordance actuator")
struct AffordanceActuatorAppTests {
    /// Everything the actuator can reach, backed by the synthetic desktop.
    @MainActor
    struct Rig {
        let desk: SyntheticDesktop
        let menu: SyntheticMenuBackend
        let keys = RecordingKeyPoster()
        let ax = RecordingAXBackend()
        let urls = RecordingURLOpener()
        let files = RecordingFileOperator()
        let shortcuts = FakeShortcutRunner()
        let permission: FakeAutomationPermission
        let transport: SyntheticAppleEventTransport
        let authority: AffordanceApprovalAuthority
        let actuator: LadderAffordanceActuator

        init(
            permission: [String: AutomationPermissionStatus] = [:], withMenu: Bool = true,
            authority: AffordanceApprovalAuthority = AffordanceApprovalAuthority()
        ) {
            self.authority = authority
            let desk = SyntheticDesktop()
            self.desk = desk
            menu = SyntheticMenuBackend(desk: desk)
            self.permission = FakeAutomationPermission(permission)
            transport = SyntheticAppleEventTransport(desk: desk)
            let sender = AppleEventSender(permission: self.permission, transport: transport)
            actuator = LadderAffordanceActuator(backends: AffordanceBackends(
                menu: withMenu ? menu : nil, keys: keys, pid: keys, ax: ax, urls: urls, files: files,
                shortcuts: shortcuts, appleEvents: sender
            ), approvals: authority)
        }

        /// What the review card's Allow path would hand over: a token for exactly this plan.
        func token(for plan: AffordancePlan) -> AffordanceApprovalToken { authority.mintAfterUserAllowed(for: plan) }

        func approvedDispatch(_ plan: AffordancePlan) async -> AffordanceDispatchResult {
            await actuator.dispatch(plan: plan, approval: token(for: plan))
        }
    }

    static let target = AffordanceTarget(bundleID: "com.example.notes", pid: 4242)

    func plan(_ intent: AffordanceIntent, desk: SyntheticDesktop, target: AffordanceTarget = AffordanceActuatorAppTests.target, lazy: [[String]] = []) -> AffordancePlan {
        AffordanceResolver.resolve(intent: intent, target: target, graph: desk.affordanceGraph(lazy: lazy))
    }

    @Test func aMenuCommandRunsAtTierFiveWithNoFrameNoPostedEventAndNoModel() async {
        let rig = Rig()
        let result = await rig.approvedDispatch(plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk))
        #expect(result.outcome == .done)
        #expect(result.tier == .menuCommand)
        #expect(rig.menu.pressedPaths == [["File", "Save"]])
        #expect(rig.desk.captureCount == 0)
        #expect(rig.desk.postedEvents.isEmpty)
        #expect(rig.desk.accessibilitySnapshotCount == 0)
        #expect(rig.keys.chords.isEmpty, "tier 7 is not reached when tier 5 works")
    }

    @Test func aDisabledItemIsRefusedAtDispatchEvenThoughTheIndexSaidEnabled() async {
        let rig = Rig()
        // Index time: Undo is enabled.
        rig.desk.menuBar[2].enabled = true
        let planned = plan(AffordanceIntent(name: "Undo", menuPath: ["Edit", "Undo"]), desk: rig.desk)
        // Dispatch time: the app disabled it.
        rig.desk.menuBar[2].enabled = false
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .refused(.menuItemDisabled(path: ["Edit", "Undo"])))
        #expect(rig.menu.enabledReads == 1, "the state is re-read at dispatch")
        #expect(rig.menu.pressedPaths.isEmpty)
        #expect(rig.keys.chords.isEmpty, "a refusal must not fall through to the item's own shortcut")
        #expect(rig.desk.postedEvents.isEmpty)
    }

    @Test func aItemDisabledAtIndexTimeIsRefusedToo() async {
        let rig = Rig()
        let planned = plan(AffordanceIntent(name: "Undo", menuPath: ["Edit", "Undo"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .refused(.menuItemDisabled(path: ["Edit", "Undo"])))
    }

    @Test func whenTheMenuBackendCannotPressTheShortcutFromTheMenuIsTheNextTier() async {
        let rig = Rig()
        rig.menu.pressSucceeds = false
        let result = await rig.approvedDispatch(plan(AffordanceIntent(name: "Copy", menuPath: ["Edit", "Copy"]), desk: rig.desk))
        #expect(result.outcome == .done)
        #expect(result.tier == .keyShortcut)
        #expect(rig.keys.chords == ["cmd+c"])
        #expect(result.skipped.map(\.tier) == [.menuCommand])
        #expect(rig.desk.captureCount == 0)
    }

    @Test func aPlanThatNeedsReviewDoesNothingWithoutApprovalAndRunsWithIt() async {
        let rig = Rig()
        rig.desk.menuBar.append(.init(title: "Send", path: ["Message", "Send"], shortcut: "shift+cmd+d", enabled: true))
        let planned = plan(AffordanceIntent(name: "Send", menuPath: ["Message", "Send"]), desk: rig.desk)
        #expect(planned.requiresReview)
        let held = await rig.actuator.dispatch(plan: planned)
        #expect(held.outcome == .needsReview)
        #expect(rig.menu.pressedPaths.isEmpty)
        #expect(rig.menu.enabledReads == 0)
        let allowed = await rig.approvedDispatch(planned)
        #expect(allowed.outcome == .done)
        #expect(rig.menu.pressedPaths == [["Message", "Send"]])
    }

    @Test func aNavigationOrViewStepSkipsReview() async {
        let rig = Rig()
        rig.desk.menuBar.append(.init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: "ctrl+cmd+s", enabled: true))
        let planned = plan(AffordanceIntent(name: "Show Sidebar", menuPath: ["View", "Show Sidebar"]), desk: rig.desk)
        let result = await rig.actuator.dispatch(plan: planned)
        #expect(result.outcome == .done)
    }

    @Test func aHIDOnlyPlanReturnsNeedsFrameAndTouchesNothing() async {
        let rig = Rig()
        let planned = plan(AffordanceIntent(name: "Click the logo", hidDescription: "click (10, 10)"), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .needsFrame)
        #expect(result.tier == .hid)
        #expect(rig.desk.postedEvents.isEmpty)
        #expect(rig.desk.captureCount == 0)
    }

    @Test func aSecureFocusRefusesEveryKeyAndTextTier() async {
        let rig = Rig(withMenu: false)
        let actuator = LadderAffordanceActuator(backends: AffordanceBackends(
            keys: rig.keys, pid: rig.keys, isSecureInputActive: { true }
        ), approvals: rig.authority)
        let planned = plan(AffordanceIntent(name: "Type", typedText: "hunter2"), desk: rig.desk)
        let result = await actuator.dispatch(plan: planned, approval: rig.token(for: planned))
        #expect(result.outcome == .refused(.secureInput))
        #expect(rig.keys.pidPosts.isEmpty)
        #expect(rig.keys.chords.isEmpty)
    }

    @Test func aTypedAppleEventReachesTheSyntheticSinkWithItsVettedCodes() async {
        let rig = Rig()
        let target = AffordanceTarget(bundleID: "com.apple.finder", pid: nil)
        let request = AppleEventRequest(bundleID: "com.apple.finder", verb: "reveal", parameters: ["path": "/tmp/synthetic.txt"])
        let planned = plan(AffordanceIntent(name: "Reveal", appleEvent: request), desk: rig.desk, target: target)
        let result = await rig.actuator.dispatch(plan: planned)
        #expect(result.outcome == .done)
        #expect(result.tier == .typedAppleEvent)
        #expect(rig.desk.sentAppleEvents == [.init(bundleID: "com.apple.finder", eventClass: "misc", eventID: "mvis", parameters: ["path": "/tmp/synthetic.txt"])])
        #expect(rig.permission.questions == ["com.apple.finder"])
    }

    @Test func missingAutomationPermissionIsReportedAndNeverPrompted() async {
        let rig = Rig(permission: ["com.apple.Notes": .notDetermined])
        let target = AffordanceTarget(bundleID: "com.apple.Notes", pid: nil)
        let request = AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "n", "body": "b"])
        let planned = plan(AffordanceIntent(name: "Note", appleEvent: request), desk: rig.desk, target: target)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .refused(.needsAutomationPermission(bundleID: "com.apple.Notes")))
        #expect(rig.transport.sendCount == 0)
        #expect(rig.desk.sentAppleEvents.isEmpty)
    }

    @Test func aLowerTierStillWorksWhenAutomationPermissionIsMissingAndTheSkipIsRecorded() async {
        let rig = Rig(permission: ["com.apple.Notes": .denied])
        let request = AppleEventRequest(bundleID: "com.apple.Notes", verb: "activate", parameters: [:])
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Save", appleEvent: request, menuPath: ["File", "Save"]),
            target: AffordanceTarget(bundleID: "com.apple.Notes", pid: 1), graph: rig.desk.affordanceGraph(bundleID: "com.apple.Notes")
        )
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(result.tier == .menuCommand)
        #expect(result.skipped.map(\.tier) == [.typedAppleEvent])
        #expect(rig.transport.sendCount == 0)
    }

    @Test func aUserShortcutRunsByTheNameFromTheUsersOwnList() async {
        let rig = Rig()
        let planned = plan(AffordanceIntent(name: "Resize", shortcutName: "resize images"), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(result.tier == .userShortcut)
        #expect(rig.shortcuts.ran == ["Resize Images"])
    }

    @Test func aShortcutThatWasNeverRunFallsThroughToTheNextTier() async {
        let rig = Rig()
        rig.shortcuts.outcome = .notFound
        let planned = plan(AffordanceIntent(name: "Save", shortcutName: "Resize Images", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.tier == .menuCommand)
        #expect(result.skipped.map(\.tier) == [.userShortcut])
    }

    @Test func aFileOperationAndAURLAndAnAXActionEachGoThroughTheirOwnBackend() async {
        let rig = Rig()
        let file = await rig.approvedDispatch(
            plan(AffordanceIntent(name: "Reveal", fileOperation: .reveal(path: "/tmp/synthetic.txt")), desk: rig.desk)
        )
        #expect(file.tier == .fileOperation)
        #expect(rig.files.operations == [.reveal(path: "/tmp/synthetic.txt")])
        let linkPlan = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Open", url: "https://example.com/x", urlSource: .screenLink), target: Self.target,
            graph: rig.desk.affordanceGraph(lazy: []).withScreenLinks(["https://example.com/x"])
        )
        let url = await rig.actuator.dispatch(plan: linkPlan)
        #expect(url.tier == .urlScheme)
        #expect(rig.urls.opened.map(\.absoluteString) == ["https://example.com/x"])
        let ax = await rig.approvedDispatch(
            plan(AffordanceIntent(name: "Share", axElementID: "share", axAction: "AXPress"), desk: rig.desk)
        )
        #expect(ax.tier == .axAction)
        #expect(rig.ax.performed.map(\.elementID) == ["share"])
        #expect(rig.desk.captureCount == 0)
    }

    @Test func aPlanWithNoWorkingTierIsUnavailableNotDone() async {
        let desk = SyntheticDesktop()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: desk)
        let authority = AffordanceApprovalAuthority()
        let actuator = LadderAffordanceActuator(backends: AffordanceBackends(), approvals: authority)
        let result = await actuator.dispatch(plan: planned, approval: authority.mintAfterUserAllowed(for: planned))
        #expect(result.outcome == .unavailable)
    }

    @Test func aLazyUnindexedMenuItemIsPressedByPathNotByID() async {
        let rig = Rig()
        rig.desk.menuBar.append(.init(title: "As PDF", path: ["File", "Export", "As PDF"], shortcut: nil, enabled: true))
        let emptyIndex = AffordanceGraph(
            bundleID: "com.example.notes", version: "1", menuItems: [], lazySubmenus: [["File", "Export"]], userShortcutNames: [], urlSchemes: []
        )
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Export", menuPath: ["File", "Export", "As PDF"]), target: Self.target, graph: emptyIndex
        )
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(rig.menu.pressedPaths == [["File", "Export", "As PDF"]])
    }
}
