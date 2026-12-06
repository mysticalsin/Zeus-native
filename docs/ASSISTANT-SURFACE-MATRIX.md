# Assistant surface matrix

Sections owned here: product surfaces (§3), state machines (§4), architecture seams (§5), talk / type / dictate (§6), permissions and hotkeys (§7), and asset lifecycle (§14).

Reference evidence for this work is **proposed** or **user-described**. No authorized HeyClicky recording was available, so reference parity is **unmeasured**. Linux ran the portable contract suite only. Microphone, screen capture, playback devices, and a signed Mac build were not run.

Sibling work is left in place: scene protocol and Tesla drawing (#947), playback clock (#948), walkthrough and policy ledger (#949), Roadster fixture (#950), composer outline (#951), Claude Code card (#952). Soft Digests stay off. #754 stays on hold. #944 and #946 are not edited.

| ID | Capability | Evidence | Implementation | Normal test | Failure test | Accessibility | Measurement | Status |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| S3-onboarding | Welcome, skip, denied permission, later recovery | proposed | `OnboardingFlow.skipStep` and `windowClosed` record that typing stays available; the settings card reads that flag | `deniedOnboardingPermissionStillLeavesTyping` | deny and skip still allow typing | card text is a VoiceOver label | not measured | tested; the guide window was not rebuilt |
| S3-home | Idle, listening, thinking, notch and pill | proposed | `AssistantPresence` drives the explanation status line and the Assistant settings card | `theNotchFallsBackAndDoesNotClaimListeningWhileCaptureIsOff` | listening copy is withheld while capture is off | readout includes Notch or Pill plus the state | not measured | tested |
| S3-notch-chrome | Closed-notch drawing | proposed | Existing `PTTIndicatorOverlay` | existing PTT indicator tests | — | existing mark label | not measured | deferred: `NotchView` is already edited by #946 and #952 |
| S3-conversation | Composer, failure keeps unsent text, retry | proposed | `AssistantTypedComposer` in Chat send and explanation `fail` | `aTypedFailureKeepsTheUnsentDraft` | disconnected submit and provider failure restore the draft | composer remains a text field | not measured | implemented; Chat and explanation paths not executed on Linux |
| S3-voice | Talk control and truthful listening | proposed | `beginListening` acknowledges immediately; the status stays "Activation requested" until `microphone.state` is listening | session test plus presence test | permission wait is not "Listening" | existing talk button identifier | not measured | wired; live mic not run |
| S3-screen | Context lease | proposed | `captureDisplay` writes `AssistantContextMachine`: denial keeps a reason and does not mark the target actionable; a successful capture is displayed and still does not click | `aStaleOrUncertainTargetIsNotActionableAndNeverClicks` | denial keeps non-screen conversation | marks do not click | not measured | wired; live ScreenCaptureKit not run |
| S3-visuals | Scene marks and image fallback | proposed | Existing canvas; missing image uses `AssistantAssetPlaceholder.unavailable` | asset placeholder test | late generation is not stored | placeholder text is drawn in the image bounds | not measured | tested for the label; renderer not executed here |
| S3-approval | Proposed action, renewed approval, receipt | proposed | `AssistantApprovalMachine` | `aChangedApprovalMustBeGrantedAgainAndAnUnknownOutcomeIsChecked` | unknown outcome blocks retry until a receipt | reason strings are the status | not measured | tested. #949 `ApprovalLedger` is the sibling store and was not copied |
| S3-jobs | Queue, wait, resume, restart | proposed | Chat send opens `AssistantJobMachine` and completes it only when reply text arrived. Cancel and provider failure do not complete it | `aWaitingJobIsNotCompleteAndRestartKeepsProgress` | waiting is not completion; irreversible key runs once | reason keeps the resume condition | not measured | wired in Chat; other job runners stay with #949 |
| S3-routines | Schedule, pause, miss, daylight saving | proposed | `RoutineRunner.runDue` asks `AssistantRoutineAdmission` before starting a slot | `aScheduledSlotRunsOnceThroughAdmission` | a repeated slot does not run | `summary` includes timezone and next slot | not measured | wired |
| S3-settings | Permissions, hotkeys, local versus remote | proposed | `AssistantIntegrationCard` on Settings → Assistant | permission guide test | denied microphone copy says typing still works | each row is a title and note | not measured | implemented; Settings window not opened on Linux |
| S4-turn | Conversation turn machine | proposed | `AssistantTurnMachine` | spoken and typed paths | partial reply, duplicate activation, restart, cancel race | phase is the accessible status | not measured | tested |
| S4-input | Capture machine | proposed | `AssistantInputMachine` | grant, final transcript | silence, revoke, missing device, recognition unavailable | `showsListening` is the listening bit | not measured | tested |
| S4-output | Playback generation | proposed | `AssistantOutputMachine` | pause is covered on the turn; output cancel drops late cues | partial clip, missing device | failure reason is stored | not measured | tested. Sample-accurate clock remains #948 |
| S4-context | Overlay context | proposed | `AssistantContextMachine` | ground and display | low confidence, stale, denial | `authorizesClick` is always false | not measured | tested |
| S5-seams | Stores, scene edits, telemetry | proposed | `AssistantArchitecture` | memory, scene conflict, conversation save, telemetry category | content is not a telemetry category; user edits win | — | counts only | tested |
| S5-clock-scene-policy | Playback clock, scene protocol, policy engine | proposed | existing Explanation types and sibling PRs #947–#950 | those PRs | — | — | not measured | deferred so this branch does not fork those files |
| S6-talk | Push to talk | user-described | `AssistantSession.pressTalk` | session stays activating until permission and capture | denied mic fails the turn and offers typing | status is not Listening early | not measured | tested |
| S6-type | Type without a microphone | proposed | `AssistantSession.submitTyped` and Chat / explanation restore | disconnected draft is kept | provider failure restores the submitted text | text field stays editable | not measured | tested for the rule; app targets not built here |
| S6-dictate | Verified insertion | proposed | `TextInserter.insert` and `type` ask `AssistantDictation` with the captured field before any keystroke. A refusal leaves the text for copy | `aSecureOrChangedDestinationKeepsDictation` | secure, changed, or unverified keeps the text | retained text can be copied by the person | not measured | wired; OS insertion not run |
| S7-permissions | Microphone, screen, camera, system audio | proposed | `AssistantPermissionGuide` | camera is off for screen help; system audio defaults off | denied, restricted, and revoked recovery copy | rows name the System Settings pane | not measured | tested |
| S7-hotkey | One activation and a conflict path | proposed | Settings shows the explanation shortcut as app-local, so it does not request Input Monitoring | `aHotkeyActivatesOnceAndAConflictHasARecovery` | conflict and unavailable shortcut | recovery names the other shortcut | not measured | tested. No new global event tap |
| S14-assets | Provenance, fetch policy, cache, deletion | proposed | `AssistantAssetPolicy`, `AssistantAssetCache` | HTTPS allow-listed PNG and plain SVG | private hosts, redirects, passwords, scripts, late generation | placeholder label | not measured | tested. No production host list or live download |

Commands run on this Linux host:

```sh
python3 qa/portable-core/prepare.py --group assistant-surface --run --jobs 2 --output /tmp/zeus-assistant-surface-2
```

Result: exit 0, 32 tests passed in `AssistantSurfaceTests`. The feature map and regression registry validated. `swift build` of the app was not run: this host has no macOS SDK. Live permission prompts, microphone capture, screen capture, and audio output were not run.
