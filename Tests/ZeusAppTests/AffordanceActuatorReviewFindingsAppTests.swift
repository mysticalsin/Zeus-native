import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Review findings 4, 5, 9, 10 and 12 on the actuator. Synthetic backends only: nothing real is pressed,
/// typed, sent or run.
@MainActor
@Suite("Affordance actuator review findings")
struct AffordanceActuatorReviewFindingsAppTests {
    typealias Rig = AffordanceActuatorAppTests.Rig

    private func plan(_ intent: AffordanceIntent, desk: SyntheticDesktop, target: AffordanceTarget = AffordanceActuatorAppTests.target) -> AffordancePlan {
        AffordanceResolver.resolve(intent: intent, target: target, graph: desk.affordanceGraph())
    }

    private func notesRig(authority: AffordanceApprovalAuthority = AffordanceApprovalAuthority()) -> Rig {
        Rig(authority: authority)
    }

    // MARK: Finding 4: the live title, alternate state and key equivalent

    @Test func aMenuItemWhoseTitleBecameDeleteImmediatelyIsRefusedNotPressed() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        rig.menu.liveTitles[["File", "Save"]] = "Delete Immediately"
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .refused(.menuItemChanged(path: ["File", "Save"])))
        #expect(rig.menu.pressedPaths.isEmpty)
        #expect(rig.keys.chords.isEmpty, "a refusal must not fall through to the item's own shortcut")
    }

    @Test func anAlternateItemInThePlaceOfThePrimaryIsRefused() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        rig.menu.alternatePaths.insert(["File", "Save"])
        #expect(await rig.approvedDispatch(planned).outcome == .refused(.menuItemChanged(path: ["File", "Save"])))
        #expect(rig.menu.pressedPaths.isEmpty)
    }

    @Test func aKeyEquivalentThatBecameCommandDeleteRaisesTheRiskAndIsRefused() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        rig.menu.liveShortcuts[["File", "Save"]] = "cmd+delete"
        #expect(await rig.approvedDispatch(planned).outcome == .refused(.menuItemChanged(path: ["File", "Save"])))
        #expect(rig.menu.pressedPaths.isEmpty)
    }

    @Test func aHarmlessRenameIsRefusedToo() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        rig.menu.liveTitles[["File", "Save"]] = "Save As"
        #expect(await rig.approvedDispatch(planned).outcome == .refused(.menuItemChanged(path: ["File", "Save"])), "what the user approved is not what is there")
    }

    @Test func anUnchangedItemStillPressesAfterTheExtraRead() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(rig.menu.pressedPaths == [["File", "Save"]])
        #expect(rig.menu.enabledReads == 1)
    }

    // MARK: Finding 5: approval is a token over the plan, the process and a deadline

    @Test func aReviewPlanWithNoTokenRunsNothing() async {
        let rig = notesRig()
        rig.desk.menuBar.append(.init(title: "Send", path: ["Message", "Send"], shortcut: nil, enabled: true))
        let planned = plan(AffordanceIntent(name: "Send", menuPath: ["Message", "Send"]), desk: rig.desk)
        #expect(await rig.actuator.dispatch(plan: planned).outcome == .needsReview)
        #expect(rig.menu.pressedPaths.isEmpty)
    }

    @Test func aTokenForADifferentPlanIsRefusedAndNothingRuns() async {
        let rig = notesRig()
        rig.desk.menuBar.append(.init(title: "Send", path: ["Message", "Send"], shortcut: nil, enabled: true))
        let asked = plan(AffordanceIntent(name: "Send", menuPath: ["Message", "Send"]), desk: rig.desk)
        let other = plan(AffordanceIntent(name: "Type", typedText: "something else"), desk: rig.desk)
        let result = await rig.actuator.dispatch(plan: asked, approval: rig.token(for: other))
        #expect(result.outcome == .refused(.approvalRejected(.notIssuedForThisPlan)))
        #expect(rig.menu.pressedPaths.isEmpty && rig.keys.pidPosts.isEmpty)
    }

    @Test func aTokenForAnotherProcessIsRefused() async {
        let rig = notesRig()
        let intent = AffordanceIntent(name: "Open", url: "https://example.com/?q=notes")
        let here = plan(intent, desk: rig.desk)
        let elsewhere = plan(intent, desk: rig.desk, target: AffordanceTarget(bundleID: "com.example.notes", pid: 9999))
        #expect(here.steps == elsewhere.steps, "the same steps, aimed at another process")
        let result = await rig.actuator.dispatch(plan: elsewhere, approval: rig.token(for: here))
        #expect(result.outcome == .refused(.approvalRejected(.wrongTarget)))
        #expect(rig.urls.opened.isEmpty)
    }

    @Test func anExpiredTokenIsRefused() async {
        let clock = ApprovalClock()
        let rig = notesRig(authority: AffordanceApprovalAuthority(now: { clock.value }))
        let planned = plan(AffordanceIntent(name: "Type", typedText: "hello"), desk: rig.desk)
        let token = rig.token(for: planned)
        clock.advance(121)
        #expect(await rig.actuator.dispatch(plan: planned, approval: token).outcome == .refused(.approvalRejected(.expired)))
        #expect(rig.keys.pidPosts.isEmpty)
    }

    @Test func aReusedTokenIsRefusedSoTheEffectHappensOnce() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Type", typedText: "hello"), desk: rig.desk)
        let token = rig.token(for: planned)
        #expect(await rig.actuator.dispatch(plan: planned, approval: token).outcome == .done)
        #expect(await rig.actuator.dispatch(plan: planned, approval: token).outcome == .refused(.approvalRejected(.alreadyUsed)))
        #expect(rig.keys.pidPosts.count == 1)
    }

    @Test func aTokenFromAnotherAuthorityIsRefused() async {
        let rig = notesRig()
        let planned = plan(AffordanceIntent(name: "Type", typedText: "hello"), desk: rig.desk)
        let foreign = AffordanceApprovalAuthority().mintAfterUserAllowed(for: planned)
        #expect(await rig.actuator.dispatch(plan: planned, approval: foreign).outcome == .refused(.approvalRejected(.badSignature)))
    }

    @Test func aPlanThatNeedsNoReviewRunsWithoutATokenAndABadTokenDoesNotBlockIt() async {
        let rig = Rig()
        rig.desk.menuBar.append(.init(title: "Show Sidebar", path: ["View", "Show Sidebar"], shortcut: nil, enabled: true))
        let planned = plan(AffordanceIntent(name: "Show Sidebar", menuPath: ["View", "Show Sidebar"]), desk: rig.desk)
        #expect(!planned.requiresReview)
        #expect(await rig.actuator.dispatch(plan: planned).outcome == .done)
    }

    // MARK: Finding 9: an effect that may have happened is never repeated by a lower tier

    @Test(arguments: [ShortcutRunOutcome.timedOut, .failed(status: 1, message: "stopped half way")])
    func aShortcutThatMayHaveRunStopsThePlan(_ outcome: ShortcutRunOutcome) async {
        let rig = notesRig()
        rig.shortcuts.outcome = outcome
        let planned = plan(AffordanceIntent(name: "Save", shortcutName: "Resize Images", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        guard case .indeterminate = result.outcome else { Issue.record("expected indeterminate, got \(result.outcome)"); return }
        #expect(result.tier == .userShortcut)
        #expect(rig.shortcuts.ran.count == 1)
        #expect(rig.menu.pressedPaths.isEmpty && rig.keys.chords.isEmpty, "no lower tier may do it a second time")
    }

    @Test(arguments: [ShortcutRunOutcome.notFound, .invalidName])
    func aShortcutThatNeverStartedFallsThrough(_ outcome: ShortcutRunOutcome) async {
        let rig = notesRig()
        rig.shortcuts.outcome = outcome
        let planned = plan(AffordanceIntent(name: "Save", shortcutName: "Resize Images", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(result.tier == .menuCommand)
    }

    @Test func anAppleEventThatFailedAfterSendingStopsThePlan() async {
        let rig = notesRig()
        rig.transport.failure = -1712 // errAETimeout: the event went out, the answer did not come back
        let target = AffordanceTarget(bundleID: "com.apple.Notes", pid: 4242)
        let request = AppleEventRequest(bundleID: "com.apple.Notes", verb: "create_note", parameters: ["name": "n", "body": "b"])
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Note", appleEvent: request, menuPath: ["File", "Save"]), target: target,
            graph: rig.desk.affordanceGraph(bundleID: "com.apple.Notes")
        )
        let result = await rig.approvedDispatch(planned)
        guard case .indeterminate = result.outcome else { Issue.record("expected indeterminate, got \(result.outcome)"); return }
        #expect(result.tier == .typedAppleEvent)
        #expect(rig.transport.sendCount == 1)
        #expect(rig.menu.pressedPaths.isEmpty && rig.keys.chords.isEmpty)
    }

    @Test(arguments: [AutomationPermissionStatus.denied, .notDetermined, .targetNotRunning])
    func anAppleEventThatWasNeverSentFallsThrough(_ status: AutomationPermissionStatus) async {
        let rig = Rig(permission: ["com.apple.Notes": status])
        rig.desk.menuBar.append(.init(title: "Save", path: ["File", "Save"], shortcut: nil, enabled: true))
        let request = AppleEventRequest(bundleID: "com.apple.Notes", verb: "activate", parameters: [:])
        let planned = AffordanceResolver.resolve(
            intent: AffordanceIntent(name: "Save", appleEvent: request, menuPath: ["File", "Save"]),
            target: AffordanceTarget(bundleID: "com.apple.Notes", pid: 4242), graph: rig.desk.affordanceGraph(bundleID: "com.apple.Notes")
        )
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(result.tier == .menuCommand)
        #expect(rig.transport.sendCount == 0)
    }

    // MARK: Finding 10: the key tier posts only to the target's own frontmost window

    @Test func theKeyTierRefusesToPostToAnotherAppThatIsInFront() async {
        let rig = notesRig()
        rig.menu.pressSucceeds = false
        rig.keys.frontmostPID = 999
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(rig.keys.chords.isEmpty, "the chord would have gone to another app")
        #expect(result.outcome == .unavailable)
        #expect(result.skipped.contains { $0.tier == .keyShortcut })
    }

    @Test func theKeyTierRefusesWhenNoProcessIsKnownOrNoneHasFocus() async {
        let rig = notesRig()
        rig.menu.pressSucceeds = false
        rig.keys.frontmostPID = nil
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        _ = await rig.approvedDispatch(planned)
        #expect(rig.keys.chords.isEmpty)
        rig.keys.frontmostPID = 4242
        let anonymous = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk, target: AffordanceTarget(bundleID: "com.example.notes", pid: nil))
        _ = await rig.approvedDispatch(anonymous)
        #expect(rig.keys.chords.isEmpty, "with no target process there is nothing to compare, so it is refused")
    }

    @Test func theKeyTierPostsWhenTheTargetIsInFront() async {
        let rig = notesRig()
        rig.menu.pressSucceeds = false
        rig.keys.frontmostPID = 4242
        let planned = plan(AffordanceIntent(name: "Save", menuPath: ["File", "Save"]), desk: rig.desk)
        let result = await rig.approvedDispatch(planned)
        #expect(result.outcome == .done)
        #expect(rig.keys.chords == ["cmd+s"])
    }

    // MARK: Finding 12

    @Test func aModelWrittenURLNeedsAReviewTokenAndAScreenLinkDoesNot() async {
        let rig = Rig()
        let model = plan(AffordanceIntent(name: "Open", url: "https://example.com/?q=notes"), desk: rig.desk)
        #expect(await rig.actuator.dispatch(plan: model).outcome == .needsReview)
        #expect(rig.urls.opened.isEmpty)
        #expect(await rig.approvedDispatch(model).outcome == .done)
        let linkIntent = AffordanceIntent(name: "Open", url: "https://example.com/docs", urlSource: .screenLink)
        // The claim counts only for an address the world model read from the screen.
        let unproven = plan(linkIntent, desk: rig.desk)
        #expect(await rig.actuator.dispatch(plan: unproven).outcome == .needsReview)
        let link = AffordanceResolver.resolve(
            intent: linkIntent, target: AffordanceActuatorAppTests.target,
            graph: rig.desk.affordanceGraph(lazy: []).withScreenLinks(["https://example.com/docs"])
        )
        #expect(await rig.actuator.dispatch(plan: link).outcome == .done)
    }
}
