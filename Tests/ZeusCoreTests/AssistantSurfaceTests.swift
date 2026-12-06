import Foundation
import Testing
import ZeusCore

@Suite("Assistant surfaces")
struct AssistantSurfaceTests {
    private func turn(_ events: [AssistantTurnMachine.Event], from state: AssistantTurnMachine.State = .init()) -> AssistantTurnMachine.State {
        events.reduce(state) { AssistantTurnMachine.reduce($0, $1).0 }
    }

    @Test func aSpokenTurnReachesCompletionOnlyAfterAFullPresentation() {
        let state = turn([.activate(speechEnabled: true), .captureReady, .speechEnded, .finalTranscript, .planReady, .audioReady, .presentFinished(partial: false)])
        #expect(state.phase == .completed)
        #expect(state.sawPartial == false)
    }

    @Test func aTypedTurnSkipsListeningAndTranscription() {
        let state = turn([.activate(speechEnabled: true), .compose, .submitTyped, .planReady])
        #expect(state.phase == .buffering)
        let skipped = turn([.activate(speechEnabled: false), .compose, .submitTyped, .planReady])
        #expect(skipped.phase == .presenting)
    }

    @Test func speechDisabledSkipsAudioBuffering() {
        var state = turn([.activate(speechEnabled: true), .compose, .submitTyped])
        state.speechEnabled = false
        let (next, effects) = AssistantTurnMachine.reduce(state, .planReady)
        #expect(next.phase == .presenting)
        #expect(effects == [.skipAudio, .present])
    }

    @Test func aPartialReplyDoesNotCompleteTheTurn() {
        let state = turn([.activate(speechEnabled: false), .compose, .submitTyped, .planReady])
        let (next, effects) = AssistantTurnMachine.reduce(state, .presentFinished(partial: true))
        #expect(next.phase == .presenting)
        #expect(next.sawPartial)
        #expect(effects == [.blocked("A partial response is not a completed turn.")])
    }

    @Test func captureBeforeActivationIsBlocked() {
        let (state, effects) = AssistantTurnMachine.reduce(.init(), .captureReady)
        #expect(state.phase == .idle)
        #expect(effects == [.blocked("Capture cannot start before activation.")])
    }

    @Test func aSecondActivationWhileOneIsOpenIsBlocked() {
        let state = turn([.activate(speechEnabled: true)])
        let (next, effects) = AssistantTurnMachine.reduce(state, .activate(speechEnabled: true))
        #expect(next.phase == .activating)
        #expect(next.generation == state.generation)
        #expect(effects == [.blocked("Activation is already in progress.")])
    }

    @Test func restartDoesNotMarkAnUnfinishedTurnComplete() {
        let state = turn([.activate(speechEnabled: true), .captureReady, .speechEnded, .finalTranscript, .planReady, .audioReady])
        let (next, effects) = AssistantTurnMachine.reduce(state, .restart)
        #expect(next.phase == .interrupted)
        #expect(next.reason == "Zeus restarted before this turn finished.")
        #expect(effects == [.invalidate(state.generation)])
    }

    @Test func aLateFinishAfterCancelIsBlocked() {
        let state = turn([.activate(speechEnabled: true), .captureReady, .cancel])
        let (next, effects) = AssistantTurnMachine.reduce(state, .presentFinished(partial: false))
        #expect(next.phase == .canceled)
        #expect(effects == [.blocked("The turn is not presenting.")])
    }

    @Test func pauseAndResumeReturnToTheSamePhase() {
        let state = turn([.activate(speechEnabled: true), .compose])
        let (paused, _) = AssistantTurnMachine.reduce(state, .pause)
        #expect(paused.phase == .paused)
        let (resumed, _) = AssistantTurnMachine.reduce(paused, .resume)
        #expect(resumed.phase == .composing)
    }

    @Test func aPermissionGrantDoesNotStartCaptureUnlessTheUserAsked() {
        var state = AssistantInputMachine.State()
        state = AssistantInputMachine.reduce(state, .requestPermission).0
        let (granted, effects) = AssistantInputMachine.reduce(state, .permissionGranted)
        #expect(granted.phase == .ready)
        #expect(granted.showsListening == false)
        #expect(effects.isEmpty)
        let asked = AssistantInputMachine.reduce(.init(), .userRequestCapture).0
        #expect(asked.phase == .requestingPermission)
        #expect(asked.showsListening == false)
        let (live, liveEffects) = AssistantInputMachine.reduce(asked, .permissionGranted)
        #expect(live.showsListening)
        #expect(liveEffects == [.startCapture])
    }

    @Test func stoppedCaptureIsNotShownAsListening() {
        var state = AssistantInputMachine.reduce(.init(), .userRequestCapture).0
        state = AssistantInputMachine.reduce(state, .permissionGranted).0
        let (stopped, _) = AssistantInputMachine.reduce(state, .cancel)
        #expect(stopped.phase == .stopped)
        #expect(stopped.showsListening == false)
    }

    @Test func aFinalTranscriptReplacesThePartialWithoutDuplication() {
        var state = AssistantInputMachine.reduce(.init(), .beginCapture).0
        state.phase = .ready
        state = AssistantInputMachine.reduce(state, .beginCapture).0
        state = AssistantInputMachine.reduce(state, .partial("hel")).0
        state = AssistantInputMachine.reduce(state, .partial("hello")).0
        let (final, _) = AssistantInputMachine.reduce(state, .finalTranscript("hello"))
        #expect(final.displayText == "hello")
        #expect(final.partial.isEmpty)
        #expect(final.showsListening == false)
    }

    @Test func silenceDoesNotSubmitATurn() {
        var state = AssistantInputMachine.State(phase: .ready)
        state = AssistantInputMachine.reduce(state, .beginCapture).0
        let (next, effects) = AssistantInputMachine.reduce(state, .endOfSpeech)
        #expect(next.phase == .stopped)
        #expect(next.showsListening == false)
        #expect(effects.contains(.noSubmit))
    }

    @Test func revokedAndMissingDevicesLeaveCapture() {
        var live = AssistantInputMachine.State(phase: .ready)
        live = AssistantInputMachine.reduce(live, .beginCapture).0
        let (revoked, _) = AssistantInputMachine.reduce(live, .permissionRevoked)
        #expect(revoked.phase == .revoked)
        #expect(revoked.showsListening == false)
        let (missing, _) = AssistantInputMachine.reduce(live, .deviceUnavailable)
        #expect(missing.phase == .deviceUnavailable)
        #expect(missing.showsListening == false)
    }

    @Test func recognitionFailureOffersTyping() {
        let (state, effects) = AssistantInputMachine.reduce(.init(phase: .ready), .recognitionUnavailable)
        #expect(state.phase == .stopped)
        #expect(effects == [.offerTyping])
    }

    @Test func aSecureOrChangedDestinationKeepsDictation() {
        let secure = AssistantDictation.decide(
            destination: .init(verified: true, secure: true, changed: false, editable: true), method: .accessibility)
        #expect(secure.inserts == false)
        #expect(secure.retainText && secure.offerCopy)
        #expect(secure.restoreClipboard == false)
        let changed = AssistantDictation.decide(
            destination: .init(verified: true, secure: false, changed: true, editable: true), method: .clipboard)
        #expect(changed.inserts == false)
        #expect(FocusedFieldWrite.choose(turnCurrent: true, fieldWritable: true, focusChanged: true) == .clipboard)
        #expect(FocusedFieldWrite.choose(turnCurrent: true, fieldWritable: true) == .writeField)
        #expect(FocusedFieldWrite.inserted(choice: .clipboard, fieldWriteLanded: true) == false)
        #expect(changed.restoreClipboard == false)
        let unverified = AssistantDictation.decide(
            destination: .init(verified: false, secure: false, changed: false, editable: true), method: .accessibility)
        #expect(unverified.inserts == false)
        let ok = AssistantDictation.decide(
            destination: .init(verified: true, secure: false, changed: false, editable: true), method: .clipboard)
        #expect(ok.inserts && ok.restoreClipboard)
        let field = AssistantDictation.decide(
            destination: .init(verified: true, secure: false, changed: false, editable: true), method: .accessibility)
        #expect(field.inserts && field.restoreClipboard == false)
    }

    @Test func aTypedFailureKeepsTheUnsentDraft() {
        #expect(AssistantTypedComposer.restore(current: "", submitted: "Hello", providerAccepted: false) == "Hello")
        #expect(AssistantTypedComposer.restore(current: "Newer", submitted: "Hello", providerAccepted: false) == "Newer")
        #expect(AssistantTypedComposer.restore(current: "", submitted: "Hello", providerAccepted: true) == "")
    }

    @Test func cancelingOutputDropsLateAudioCuesAndAssets() {
        let (started, _) = AssistantOutputMachine.reduce(.init(), .begin(1))
        let (playing, _) = AssistantOutputMachine.reduce(started, .buffered)
        let (canceled, effects) = AssistantOutputMachine.reduce(playing, .cancel)
        #expect(canceled.phase == .canceled)
        #expect(effects == [.invalidate(1)])
        let (same, late) = AssistantOutputMachine.reduce(canceled, .lateCue(generation: 1))
        #expect(same.phase == .canceled)
        #expect(late == [.dropLate(1)])
        let (asset, dropped) = AssistantOutputMachine.reduce(canceled, .lateAsset(generation: 1))
        #expect(asset == canceled)
        #expect(dropped == [.dropLate(1)])
    }

    @Test func aPartialClipDoesNotCompletePlayback() {
        var state = AssistantOutputMachine.reduce(.init(), .begin(2)).0
        state = AssistantOutputMachine.reduce(state, .buffered).0
        let (next, effects) = AssistantOutputMachine.reduce(state, .finished(generation: 2, partial: true))
        #expect(next.phase == .playing)
        #expect(effects == [.blocked("A partial clip is not a completed reply.")])
    }

    @Test func outputUnavailableIsDistinctFromPlayback() {
        let (state, _) = AssistantOutputMachine.reduce(.init(), .outputUnavailable("No device"))
        #expect(state.phase == .outputUnavailable)
        #expect(state.reason == "No device")
    }

    @Test func aStaleOrUncertainTargetIsNotActionableAndNeverClicks() {
        var state = AssistantContextMachine.reduce(.init(), .request).0
        state = AssistantContextMachine.reduce(state, .permissionGranted).0
        let (low, _) = AssistantContextMachine.reduce(state, .ground(revision: 1, confidence: 0.2))
        #expect(low.confidentlyActionable == false)
        #expect(low.authorizesClick == false)
        let (shown, _) = AssistantContextMachine.reduce(
            AssistantContextMachine.reduce(state, .ground(revision: 2, confidence: 0.9)).0, .display)
        #expect(shown.confidentlyActionable)
        #expect(shown.authorizesClick == false)
        let (stale, _) = AssistantContextMachine.reduce(shown, .invalidate("The window moved."))
        #expect(stale.phase == .stale)
        #expect(stale.confidentlyActionable == false)
        let capturing = AssistantContextMachine.reduce(
            AssistantContextMachine.reduce(.init(), .request).0, .permissionGranted).0
        #expect(capturing.phase == .capturing)
        let (duringCapture, captureEffects) = AssistantContextMachine.reduce(capturing, .invalidate("The snapshot is stale."))
        #expect(duringCapture.phase == .stale)
        #expect(duringCapture.reason == "The snapshot is stale.")
        #expect(duringCapture.confidentlyActionable == false)
        #expect(duringCapture.authorizesClick == false)
        #expect(captureEffects.contains(.hideMarks))
        let (cancelled, _) = AssistantContextMachine.reduce(capturing, .invalidate("The snapshot was cancelled."))
        #expect(cancelled.phase == .stale)
        #expect(cancelled.reason == "The snapshot was cancelled.")
        let (blank, _) = AssistantContextMachine.reduce(capturing, .invalidate("  "))
        #expect(blank.phase == .stale)
        #expect(blank.reason?.isEmpty == false)
        let (denied, effects) = AssistantContextMachine.reduce(.init(phase: .permissionCheck), .permissionDenied)
        #expect(denied.phase == .cleared)
        #expect(effects.contains(.keepConversation))
    }

    @Test func aChangedApprovalMustBeGrantedAgainAndAnUnknownOutcomeIsChecked() {
        let binding = AssistantApprovalMachine.Binding(action: "send", target: "Ana", contentHash: "abc", scope: "message", revision: 1)
        var state = AssistantApprovalMachine.reduce(.init(), .propose(binding)).0
        state = AssistantApprovalMachine.reduce(state, .approve(binding)).0
        let changed = AssistantApprovalMachine.Binding(action: "send", target: "Ana", contentHash: "def", scope: "message", revision: 2)
        let (revised, effects) = AssistantApprovalMachine.reduce(state, .revise(changed))
        #expect(revised.phase == .awaitingApproval)
        #expect(revised.executed == false)
        #expect(effects == [.requestApproval])
        var running = AssistantApprovalMachine.reduce(revised, .approve(changed)).0
        running = AssistantApprovalMachine.reduce(running, .execute).0
        let (unknown, _) = AssistantApprovalMachine.reduce(running, .unknown)
        #expect(unknown.phase == .outcomeUnknown)
        let (retry, retryEffects) = AssistantApprovalMachine.reduce(unknown, .retry)
        #expect(retry.phase == .outcomeUnknown)
        #expect(retryEffects.contains(.checkDestination))
        #expect(retryEffects.contains(.blocked("Check the destination or receipt before retrying.")))
        let (found, _) = AssistantApprovalMachine.reduce(unknown, .receiptFound("receipt-1"))
        #expect(found.phase == .confirmed)
        #expect(found.receipt == "receipt-1")
        let again = AssistantApprovalMachine.reduce(running, .execute)
        #expect(again.1 == [.blocked("This action already ran.")])
    }

    @Test func aWaitingJobIsNotCompleteAndRestartKeepsProgress() {
        var state = AssistantJobMachine.reduce(.init(), .queue).0
        state = AssistantJobMachine.reduce(state, .start).0
        state = AssistantJobMachine.reduce(state, .progress(0.4)).0
        let (waiting, _) = AssistantJobMachine.reduce(state, .wait("Need the file name"))
        #expect(waiting.phase == .waitingForUser)
        let (blocked, effects) = AssistantJobMachine.reduce(waiting, .complete)
        #expect(blocked.phase == .waitingForUser)
        #expect(effects == [.blocked("A job waiting on you is not finished.")])
        let (interrupted, _) = AssistantJobMachine.reduce(waiting, .restart)
        #expect(interrupted.phase == .interrupted)
        #expect(interrupted.progress == 0.4)
        #expect(interrupted.resumeCondition == "Need the file name")
        let running = AssistantJobMachine.reduce(state, .irreversible("send-1")).0
        let (duplicate, duplicateEffects) = AssistantJobMachine.reduce(running, .irreversible("send-1"))
        #expect(running.issued == ["send-1"])
        #expect(duplicate.issued == ["send-1"])
        #expect(duplicateEffects == [.blocked("This effect already ran.")])
    }

    @Test func schedulingARoutineDoesNotRunItAndASlotRunsOnce() {
        let (scheduled, effects) = AssistantRoutineMachine.reduce(
            .init(), .schedule(slot: "2026-03-08T09:00-07:00", timeZoneID: "America/Los_Angeles", frequency: "Weekdays", missed: .skip))
        #expect(scheduled.phase == .scheduled)
        #expect(effects.isEmpty)
        #expect(scheduled.summary.contains("America/Los_Angeles"))
        let (notNow, blocked) = AssistantRoutineMachine.reduce(scheduled, .run(slot: "2026-03-09T09:00-07:00", userAskedNow: false))
        #expect(notNow.phase == .scheduled)
        #expect(blocked == [.blocked("Scheduling a future slot does not run it now.")])
        let (running, ran) = AssistantRoutineMachine.reduce(scheduled, .run(slot: "2026-03-08T09:00-07:00", userAskedNow: false))
        #expect(running.phase == .running)
        #expect(ran == [.execute("2026-03-08T09:00-07:00")])
        let (done, _) = AssistantRoutineMachine.reduce(running, .finish(nextSlot: "2026-03-09T09:00-07:00"))
        let (again, againEffects) = AssistantRoutineMachine.reduce(done, .run(slot: "2026-03-08T09:00-07:00", userAskedNow: true))
        #expect(again.phase == .scheduled)
        #expect(againEffects == [.blocked("That slot already ran.")])
    }

    @Test func aScheduledSlotRunsOnceThroughAdmission() {
        #expect(AssistantRoutineAdmission.allows(slotID: "slot-a", timeZoneID: "America/Los_Angeles", alreadyRan: false))
        #expect(AssistantRoutineAdmission.allows(slotID: "slot-a", timeZoneID: "America/Los_Angeles", alreadyRan: true) == false)
        #expect(AssistantRoutineAdmission.allows(slotID: " ", timeZoneID: "America/Los_Angeles", alreadyRan: false) == false)
    }

    @Test func missedRoutinesSkipOrCatchUpOnceAcrossDaylightSavingSlots() {
        var skipped = AssistantRoutineMachine.reduce(
            .init(), .schedule(slot: "a", timeZoneID: "America/Los_Angeles", frequency: "Daily", missed: .skip)).0
        skipped = AssistantRoutineMachine.reduce(skipped, .missed(slot: "2026-11-01T01:30-07:00")).0
        #expect(skipped.phase == .scheduled)
        #expect(skipped.reason == "Missed 2026-11-01T01:30-07:00. It will not catch up.")
        let (duplicate, duplicateEffects) = AssistantRoutineMachine.reduce(skipped, .missed(slot: "2026-11-01T01:30-07:00"))
        #expect(duplicate.phase == .scheduled)
        #expect(duplicateEffects == [.blocked("That missed slot was already handled.")])
        let catchUp = AssistantRoutineMachine.reduce(
            .init(), .schedule(slot: "b", timeZoneID: "America/Los_Angeles", frequency: "Daily", missed: .catchUpOnce)).0
        let (first, firstEffects) = AssistantRoutineMachine.reduce(catchUp, .missed(slot: "2026-11-01T01:30-07:00"))
        #expect(first.phase == .running)
        #expect(firstEffects == [.execute("2026-11-01T01:30-07:00")])
        let (later, _) = AssistantRoutineMachine.reduce(first, .finish(nextSlot: "2026-11-01T01:30-08:00"))
        let (dst, dstEffects) = AssistantRoutineMachine.reduce(later, .run(slot: "2026-11-01T01:30-08:00", userAskedNow: false))
        #expect(dst.phase == .running)
        #expect(dstEffects == [.execute("2026-11-01T01:30-08:00")])
        let paused = AssistantRoutineMachine.reduce(later, .pause).0
        #expect(AssistantRoutineMachine.reduce(paused, .resume).0.phase == .scheduled)
        #expect(AssistantRoutineMachine.reduce(paused, .stop).0.phase == .stopped)
    }

    @Test func remoteAssetsRejectPrivateHostsRedirectsScriptsAndLateGenerations() {
        let allowed: Set<String> = ["cdn.example.com"]
        let good = URL(string: "https://cdn.example.com/car.png")!
        #expect(AssistantAssetPolicy.admit(url: good, redirects: [], mime: "image/png", decodedBytes: 10, elapsed: 0.2, allowedHosts: allowed) == .admitted)
        let loop = URL(string: "https://127.0.0.1/car.png")!
        #expect(AssistantAssetPolicy.admit(url: loop, redirects: [], mime: "image/png", decodedBytes: 10, elapsed: 0.2, allowedHosts: ["127.0.0.1"]) == .refused("That host is on a private network."))
        let redirect = URL(string: "https://10.1.1.5/secret.png")!
        #expect(AssistantAssetPolicy.admit(url: good, redirects: [redirect], mime: "image/png", decodedBytes: 10, elapsed: 0.2, allowedHosts: allowed) == .refused("That host is on a private network."))
        let password = URL(string: "https://user:pass@cdn.example.com/car.png")!
        #expect(AssistantAssetPolicy.admit(url: password, redirects: [], mime: "image/png", decodedBytes: 10, elapsed: 0.2, allowedHosts: allowed) == .refused("An asset URL cannot carry a username or password."))
        let svg = "<svg><script>alert(1)</script></svg>"
        #expect(AssistantAssetPolicy.admit(url: good, redirects: [], mime: "image/svg+xml", decodedBytes: svg.utf8.count, elapsed: 0.1, allowedHosts: allowed, svg: svg) == .refused("That SVG contains a script or an external reference."))
        let plain = "<svg><rect width='1' height='1'/></svg>"
        #expect(AssistantAssetPolicy.admit(url: good, redirects: [], mime: "image/svg+xml", decodedBytes: plain.utf8.count, elapsed: 0.1, allowedHosts: allowed, svg: plain) == .admitted)
        var cache = AssistantAssetCache()
        cache.beginGeneration(3)
        let record = AssistantAssetRecord(id: "car", kind: .licensedPhoto, contentHash: String(repeating: "a", count: 64),
                                          width: 10, height: 10, mime: "image/png", source: "https://cdn.example.com/car.png",
                                          creator: "Studio", license: "CC-BY", attribution: "Studio", retrievedAt: "2026-12-05",
                                          retention: "session", bytes: 10)
        #expect(cache.store(record, generation: 2) == "That asset belongs to a generation that is no longer active.")
        #expect(cache.records.isEmpty)
        #expect(cache.placeholder(for: "car") == AssistantAssetPlaceholder.unavailable)
        #expect(cache.store(record, generation: 3) == nil)
        #expect(cache.placeholder(for: "car").isEmpty)
        cache.delete(id: "car")
        #expect(cache.records.isEmpty)
        #expect(AssistantGeneratedImagePolicy.admit(consent: false, spendApproved: true) != nil)
        #expect(AssistantGeneratedImagePolicy.admit(consent: true, spendApproved: false) != nil)
        #expect(AssistantGeneratedImagePolicy.admit(consent: true, spendApproved: true) == nil)
    }

    @Test func aHotkeyActivatesOnceAndAConflictHasARecovery() {
        var key = AssistantHotkey(chord: "⌃⌥", scope: .appLocal)
        let (down, first) = key.press(down: true)
        #expect(first == .once)
        key = down
        #expect(key.press(down: true).1 == .blocked("This shortcut already activated. Release it before pressing again."))
        key = key.press(down: false).0
        #expect(key.press(down: true).1 == .once)
        let conflict = AssistantHotkey(chord: "⌃⌥", scope: .global, conflict: "VoiceOver")
        #expect(conflict.needsInputMonitoring)
        if case .blocked(let reason) = conflict.press(down: true).1 {
            #expect(reason.contains("VoiceOver"))
        } else {
            Issue.record("A conflicting shortcut activated")
        }
        let missing = AssistantHotkey(chord: "Fn", scope: .appLocal, available: false)
        #expect(missing.needsInputMonitoring == false)
    }

    @Test func deniedOnboardingPermissionStillLeavesTyping() {
        var guide = AssistantOnboardingGuide.reduce(.init(), .advance)
        #expect(guide.step == .capabilities)
        guide = AssistantOnboardingGuide.reduce(guide, .denyPermission)
        #expect(guide.typingAvailable)
        let skipped = AssistantOnboardingGuide.reduce(.init(), .skipPermissions)
        #expect(skipped.step == .completion)
        #expect(skipped.typingAvailable)
        let recovered = AssistantOnboardingGuide.reduce(skipped, .recover)
        #expect(recovered.step == .welcome)
    }

    @Test func theNotchFallsBackAndDoesNotClaimListeningWhileCaptureIsOff() {
        let idle = AssistantPresence.make(turn: .init(), input: .init(), hasHardwareNotch: false, onExternalDisplay: false)
        #expect(idle.layout == .pill)
        #expect(idle.showsListening == false)
        #expect(idle.title == "Ready · microphone off")
        let external = AssistantPresence.make(turn: .init(phase: .activating), input: .init(), hasHardwareNotch: true, onExternalDisplay: true)
        #expect(external.layout == .pill)
        #expect(external.title == "Activation requested · microphone off")
        let lying = AssistantPresence.make(turn: .init(phase: .listening), input: .init(phase: .stopped), hasHardwareNotch: true, onExternalDisplay: false)
        #expect(lying.layout == .notch)
        #expect(lying.showsListening == false)
        #expect(lying.title == "Activation requested · microphone off")
        let live = AssistantPresence.make(turn: .init(phase: .listening), input: .init(mode: .talk, phase: .capturing), hasHardwareNotch: true, onExternalDisplay: false)
        #expect(live.showsListening)
        #expect(live.title == "Listening · release to send")
    }

    @Test func theSessionDoesNotListenUntilCaptureAndKeepsAFailedTypedDraft() {
        let state = AssistantSession.State()
        let (armed, _) = AssistantSession.reduce(state, .pressTalk)
        #expect(armed.turn.phase == .activating)
        #expect(armed.input.showsListening == false)
        let (live, _) = AssistantSession.reduce(armed, .permissionGranted)
        #expect(live.turn.phase == .listening)
        #expect(live.input.showsListening)
        let (offline, offlineEffects) = AssistantSession.reduce(state, .submitTyped(text: "Message Zeus", connected: false))
        #expect(offline.draft == "Message Zeus")
        #expect(offline.turn.phase == .idle)
        #expect(offlineEffects == [.preserveDraft("Message Zeus")])
        let (sent, _) = AssistantSession.reduce(state, .submitTyped(text: "Message Zeus", connected: true))
        #expect(sent.turn.phase == .planning)
        #expect(sent.draft.isEmpty)
        let (failed, failedEffects) = AssistantSession.reduce(sent, .providerFailed)
        #expect(failed.draft == "Message Zeus")
        #expect(failed.turn.phase == .failed)
        #expect(failedEffects.contains(.preserveDraft("Message Zeus")))
        let secure = AssistantDictation.Destination(verified: true, secure: true, changed: false, editable: true)
        let (kept, keptEffects) = AssistantSession.reduce(state, .dictate(secure, method: .accessibility, text: "secret"))
        #expect(kept.draft == "secret")
        #expect(kept.dictation?.inserts == false)
        #expect(keptEffects == [.retainDictation("That field is secure. The text stays here for you to copy.")])
    }

    @Test func telemetryAndSceneEditsRejectContentAndConflictingOwners() {
        var telemetry = AssistantTelemetry()
        #expect(telemetry.record("hello this is a transcript") != nil)
        #expect(telemetry.counts.isEmpty)
        #expect(telemetry.record("cancel") == nil)
        #expect(telemetry.counts["cancel"] == 1)
        var scene = AssistantSceneReducer()
        #expect(scene.upsert(.init(id: "frame", revision: 1, owner: "user")) == nil)
        #expect(scene.upsert(.init(id: "frame", revision: 2, owner: "assistant")) == "A user edit takes precedence.")
        #expect(scene.objects.first?.owner == "user")
        var memory = AssistantMemoryStore()
        #expect(memory.remember(.init(scope: .conversation, key: "screen", value: "pixels")) != nil)
        #expect(memory.remember(.init(scope: .preference, key: "voice", value: "quiet")) == nil)
        let snapshot = memory
        memory.delete(key: "voice")
        #expect(memory.restore(snapshot: snapshot) != nil)
        #expect(memory.items.isEmpty)
        let store = AssistantConversationMemory()
        #expect(store.save(.init(id: "s1", messages: ["Hello"])) == nil)
        #expect(store.records().map(\.id) == ["s1"])
    }

    @Test func screenAssistanceDoesNotUseTheCameraAndSystemAudioStaysOff() {
        #expect(AssistantPermissionGuide.screenUsesCamera == false)
        #expect(AssistantPermissionGuide.systemAudioEnabled(optIn: false) == false)
        #expect(AssistantPermissionGuide.requestStartsCapture(.granted) == false)
        let rows = AssistantPermissionGuide.rows(statuses: [.microphone: .denied, .camera: .notDetermined])
        let microphone = rows.first { $0.kind == .microphone }
        #expect(microphone?.recovery.contains("Typing still works") == true)
        let camera = rows.first { $0.kind == .camera }
        #expect(camera?.why == "Screen assistance does not use the camera.")
        let audio = rows.first { $0.kind == .systemAudio }
        #expect(audio?.why.contains("separate opt-in") == true)
        #expect(AssistantAssetPolicy.isPrivate("fdroid.org") == false)
        #expect(AssistantAssetPolicy.isPrivate("fd00::1"))
        #expect(AssistantAssetPolicy.isPrivate("fe80::1"))
        #expect(AssistantAssetPolicy.isPrivate("::ffff:127.0.0.1"))
        #expect(AssistantAssetPolicy.isPrivate("0177.0.0.1"))
        #expect(AssistantAssetPolicy.isPrivate("1.2.3.4") == false)
    }

    @Test func aHeldShortcutDoesNotStartASecondCaptureUntilItIsReleased() {
        let key = AssistantHotkey(chord: "Command-Shift-Space", scope: .appLocal)
        let (first, _) = AssistantSession.reduce(.init(), .hotkey(key, down: true))
        #expect(first.turn.phase == .activating)
        #expect(first.shortcutLatched)
        #expect(first.input.showsListening == false)
        let (again, effects) = AssistantSession.reduce(first, .hotkey(key, down: true))
        #expect(again.turn.generation == first.turn.generation)
        #expect(effects == [.blocked("This shortcut already activated. Release it before pressing again.")])
        let (up, _) = AssistantSession.reduce(again, .hotkey(key, down: false))
        #expect(up.shortcutLatched == false)
        #expect(up.turn.generation == first.turn.generation)
        let (canceled, _) = AssistantSession.reduce(up, .cancel)
        let (next, _) = AssistantSession.reduce(canceled, .hotkey(key, down: true))
        #expect(next.turn.phase == .activating)
        #expect(next.turn.generation == canceled.turn.generation &+ 1)
    }

    @Test func recognitionLossAndAMissingDeviceLeaveTypingInsteadOfListening() {
        var state = AssistantSession.reduce(.init(), .pressTalk).0
        state = AssistantSession.reduce(state, .permissionGranted).0
        #expect(state.turn.phase == .listening)
        let (silent, _) = AssistantSession.reduce(state, .recognitionUnavailable)
        #expect(silent.turn.phase == .failed)
        #expect(silent.input.showsListening == false)
        #expect(silent.turn.reason == "Speech recognition is unavailable. You can type instead.")
        let (missing, _) = AssistantSession.reduce(state, .deviceUnavailable)
        #expect(missing.turn.phase == .failed)
        #expect(missing.input.showsListening == false)
    }

    @Test func pressTalkActivatesBeforeCaptureAndDoesNotOrphanATypedTurn() {
        var ready = AssistantSession.State()
        ready.input = .init(mode: .talk, phase: .ready)
        let (live, effects) = AssistantSession.reduce(ready, .pressTalk)
        #expect(live.turn.phase == .listening)
        #expect(live.input.showsListening)
        let acknowledge = effects.firstIndex(of: .turn(.acknowledge))
        let capture = effects.firstIndex(of: .input(.startCapture))
        #expect(acknowledge != nil && capture != nil && acknowledge! < capture!)
        let typed = AssistantSession.reduce(.init(), .submitTyped(text: "Message Zeus", connected: true)).0
        #expect(typed.turn.phase == .planning)
        var midFlight = typed
        midFlight.input = .init(mode: .talk, phase: .ready)
        let (held, heldEffects) = AssistantSession.reduce(midFlight, .pressTalk)
        #expect(held.turn.phase == .planning)
        #expect(held.turn.generation == typed.turn.generation)
        #expect(held.input.phase == .ready)
        #expect(heldEffects == [.blocked("A turn is already in progress.")])
        #expect(!heldEffects.contains(.input(.startCapture)))
    }

    @Test func aSecondConnectedSubmitWhilePlanningKeepsTheDraft() {
        let (sent, _) = AssistantSession.reduce(.init(), .submitTyped(text: "Message Zeus", connected: true))
        #expect(sent.turn.phase == .planning)
        #expect(sent.draft.isEmpty)
        #expect(sent.submitted == "Message Zeus")
        let (again, effects) = AssistantSession.reduce(sent, .submitTyped(text: "Still typing", connected: true))
        #expect(again.turn.phase == .planning)
        #expect(again.turn.generation == sent.turn.generation)
        #expect(again.submitted == "Message Zeus")
        #expect(again.draft == "Still typing")
        #expect(effects.contains(.preserveDraft("Still typing")))
        #expect(effects.contains(.blocked("A turn is already in progress.")))
    }

    @Test func aMissingCapturedFieldIsNotAChangedField() {
        let missing = AssistantDictation.classify(captured: false, focused: true, sameElement: false, secure: false, editable: true)
        #expect(missing.changed == false)
        #expect(missing.absence == .missingCapture)
        let decision = AssistantDictation.decide(destination: missing, method: .accessibility)
        #expect(decision.inserts == false)
        #expect(decision.retainText && decision.offerCopy)
        #expect(!decision.reason.contains("changed"))
        #expect(decision.reason.contains("not captured"))
        let gone = AssistantDictation.classify(captured: true, focused: false, sameElement: false, secure: false, editable: true)
        #expect(gone.changed == false)
        #expect(gone.absence == .missingFocus)
        let goneDecision = AssistantDictation.decide(destination: gone, method: .clipboard)
        #expect(goneDecision.inserts == false)
        #expect(goneDecision.reason.contains("gone"))
        #expect(FocusedFieldWrite.choose(turnCurrent: true, fieldWritable: true, focusChanged: false, fieldCaptured: false) == .clipboard)
        #expect(FocusedFieldWrite.choose(turnCurrent: true, fieldWritable: true, focusChanged: true, fieldCaptured: true) == .clipboard)
        let same = AssistantDictation.classify(captured: true, focused: true, sameElement: true, secure: false, editable: true)
        #expect(same.changed == false && same.absence == .none)
        #expect(AssistantDictation.decide(destination: same, method: .accessibility).inserts)
    }

    @Test func anUnroutedSendDoesNotStoreAFailedNotice() {
        let refused = AssistantUnroutedSend.record(routed: false, reason: "Zeus isn't connected to Claude yet. Open Setup to connect it.")
        #expect(refused.storeUserLine == false)
        #expect(refused.storeAssistantNotice == false)
        #expect(refused.restoreDraft)
        #expect(refused.notice.contains("isn't connected"))
        let routed = AssistantUnroutedSend.record(routed: true, reason: "ignored")
        #expect(routed.storeUserLine)
        #expect(routed.storeAssistantNotice == false)
        #expect(routed.restoreDraft == false)
        #expect(routed.notice.isEmpty)
    }

    @Test func spacedSvgHandlersObfuscatedHostsAndUnresolvedNamesStayRefused() {
        #expect(AssistantAssetPolicy.resolvesNames == false)
        #expect(AssistantAssetPolicy.isPrivate("127.1"))
        #expect(AssistantAssetPolicy.isPrivate("10.1"))
        #expect(AssistantAssetPolicy.isPrivate("2130706433"))
        #expect(AssistantAssetPolicy.isPrivate("0x7f000001"))
        #expect(AssistantAssetPolicy.isPrivate("::ffff:7f00:1"))
        #expect(AssistantAssetPolicy.isPrivate("::ffff:1.2.3.4") == false)
        #expect(AssistantAssetPolicy.isPrivate("8.8.8.8") == false)
        #expect(AssistantAssetPolicy.isPrivate("224.0.0.1"))
        #expect(AssistantAssetPolicy.isPrivate("::"))
        let spaced = "<svg on error = \"alert(1)\"></svg>"
        #expect(AssistantAssetPolicy.unsafeSVG(spaced) != nil)
        #expect(AssistantAssetPolicy.unsafeSVG("<svg o&#110;load=\"alert(1)\"></svg>") != nil)
        #expect(AssistantAssetPolicy.unsafeSVG("<svg><scr&#105;pt>alert(1)</script></svg>") != nil)
        #expect(AssistantAssetPolicy.unsafeSVG("<svg><scr<!--x-->ipt>alert(1)</script></svg>") != nil)
        #expect(AssistantAssetPolicy.unsafeSVG("<svg><image href=\"https://evil.test/a.png\"/></svg>") != nil)
        #expect(AssistantAssetPolicy.unsafeSVG("<svg><use href=\"#glyph\"/></svg>") == nil)
        let allowed: Set<String> = ["cdn.example.com"]
        let good = URL(string: "https://cdn.example.com/mark.svg")!
        #expect(AssistantAssetPolicy.admit(url: good, redirects: [], mime: "image/svg+xml", decodedBytes: spaced.utf8.count, elapsed: 0.1, allowedHosts: allowed, svg: spaced) == .refused("That SVG contains a script or an external reference."))
        let dword = URL(string: "https://2130706433/car.png")!
        #expect(AssistantAssetPolicy.admit(url: dword, redirects: [], mime: "image/png", decodedBytes: 10, elapsed: 0.1, allowedHosts: ["2130706433"]) == .refused("That host is on a private network."))
    }

    @Test func silenceAfterTalkLetsTheNextPressStart() {
        var state = AssistantSession.reduce(.init(), .pressTalk).0
        state = AssistantSession.reduce(state, .permissionGranted).0
        #expect(state.turn.phase == .listening)
        let (quiet, effects) = AssistantSession.reduce(state, .endSpeech)
        #expect(quiet.turn.phase == .failed)
        #expect(quiet.turn.acceptsNewTurn)
        #expect(quiet.input.showsListening == false)
        #expect(quiet.turn.reason == "No speech was heard.")
        #expect(effects.contains(.input(.noSubmit)))
        let (again, _) = AssistantSession.reduce(quiet, .pressTalk)
        #expect(again.turn.phase == .activating)
        #expect(again.turn.generation != quiet.turn.generation)
        let (empty, _) = AssistantSession.reduce(state, .finalTranscript("   "))
        #expect(empty.turn.phase == .failed)
        #expect(empty.turn.acceptsNewTurn)
        #expect(empty.turn.reason == "No speech was recognized.")
    }

    @Test func aTranscriptWhileListeningPlansInsteadOfSticking() {
        var state = AssistantSession.reduce(.init(), .pressTalk).0
        state = AssistantSession.reduce(state, .permissionGranted).0
        state = AssistantSession.reduce(state, .partial("hel")).0
        let (heard, _) = AssistantSession.reduce(state, .finalTranscript("hello"))
        #expect(heard.turn.phase == .planning)
        #expect(heard.input.finalText == "hello")
        #expect(heard.input.showsListening == false)
        #expect(heard.turn.phase != .activating)
    }

    @Test func typingDoesNotOpenTheMicrophoneAndAGrantlessDeviceDoesNotBecomeReady() {
        let typed = AssistantInputMachine.reduce(.init(), .select(.type)).0
        #expect(typed.mode == .type)
        #expect(typed.phase == .off)
        let (capture, captureEffects) = AssistantInputMachine.reduce(typed, .beginCapture)
        #expect(capture.phase == .off)
        #expect(capture.showsListening == false)
        #expect(captureEffects == [.blocked("Typing does not use the microphone.")])
        let (ask, askEffects) = AssistantInputMachine.reduce(typed, .userRequestCapture)
        #expect(ask.phase == .off)
        #expect(askEffects == [.blocked("Typing does not use the microphone.")])
        let talk = AssistantInputMachine.reduce(.init(), .select(.talk)).0
        #expect(talk.mode == .talk)
        #expect(talk.phase == .off)
        #expect(talk.microphoneGranted == false)
        let (asked, askedEffects) = AssistantInputMachine.reduce(talk, .userRequestCapture)
        #expect(asked.phase == .requestingPermission)
        #expect(asked.showsListening == false)
        #expect(askedEffects == [.askSystem])
        let lost = AssistantInputMachine.reduce(.init(), .deviceUnavailable).0
        let back = AssistantInputMachine.reduce(lost, .deviceReady).0
        #expect(back.phase == .off)
        #expect(back.showsListening == false)
        let (blocked, blockedEffects) = AssistantInputMachine.reduce(back, .beginCapture)
        #expect(blocked.phase == .off)
        #expect(blockedEffects == [.blocked("Capture waits until microphone permission is ready.")])
        var granted = AssistantInputMachine.reduce(.init(), .requestPermission).0
        granted = AssistantInputMachine.reduce(granted, .permissionGranted).0
        #expect(granted.phase == .ready)
        #expect(granted.microphoneGranted)
        #expect(granted.showsListening == false)
        let gone = AssistantInputMachine.reduce(granted, .deviceUnavailable).0
        let returned = AssistantInputMachine.reduce(gone, .deviceReady).0
        #expect(returned.phase == .ready)
        #expect(returned.showsListening == false)
    }

    @Test func interruptStopsTheMicrophoneAndCancelRestoresTheTypedDraft() {
        var live = AssistantSession.reduce(.init(), .pressTalk).0
        live = AssistantSession.reduce(live, .permissionGranted).0
        #expect(live.turn.phase == .listening)
        let (interrupted, interruptEffects) = AssistantSession.reduce(live, .interrupt)
        #expect(interrupted.turn.phase == .interrupted)
        #expect(interrupted.input.showsListening == false)
        #expect(interrupted.input.phase == .stopped)
        #expect(interruptEffects.contains(.input(.stopCapture)))
        var finishing = AssistantSession.reduce(live, .partial("hello")).0
        finishing = AssistantSession.reduce(finishing, .endSpeech).0
        #expect(finishing.turn.phase == .transcribing)
        #expect(finishing.input.phase == .finalizing)
        let (restarted, _) = AssistantSession.reduce(finishing, .restart)
        #expect(restarted.turn.phase == .interrupted)
        #expect(restarted.input.phase == .stopped)
        #expect(restarted.input.showsListening == false)
        let sent = AssistantSession.reduce(.init(), .submitTyped(text: "Message Zeus", connected: true)).0
        #expect(sent.turn.phase == .planning)
        #expect(sent.input.mode == .type)
        #expect(sent.draft.isEmpty)
        let (canceled, cancelEffects) = AssistantSession.reduce(sent, .cancel)
        #expect(canceled.turn.phase == .canceled)
        #expect(canceled.draft == "Message Zeus")
        #expect(cancelEffects.contains(.preserveDraft("Message Zeus")))
        let secure = AssistantDictation.Destination(verified: true, secure: true, changed: false, editable: true)
        let (kept, _) = AssistantSession.reduce(live, .dictate(secure, method: .accessibility, text: "secret"))
        #expect(kept.input.mode == .talk)
        #expect(kept.input.showsListening)
        #expect(kept.dictation?.inserts == false)
        #expect(kept.draft == "secret")
    }
}
