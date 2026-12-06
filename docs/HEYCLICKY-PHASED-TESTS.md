# Phased test plan

`AssistantPhasePlan` records the eight phases from section 25. `contractTested` means a deterministic check on this branch passed. `siblingReported` means the named pull request reported tests that this branch did not re-run. `blocked` means the phase is not accepted.

| Phase | State on this branch | Where the work lives |
| --- | --- | --- |
| 1 Baseline | contractTested | This matrix and the delivery record |
| 2 Contracts | siblingReported | Landed on main at 634a75d1 (PR #947). Scene protocol and fake clock. Those tests were not re-run here |
| 3 Screen guidance | siblingReported | PR #951 composer outline. Those tests were not executed |
| 4 Voice and timing | siblingReported | PR #948 speech clock. Live playback not run |
| 5 Rich visuals | siblingReported | PR #950 Roadster fixture. Its clock stub is not authoritative |
| 6 Interaction and persistence | siblingReported | Landed on main at c5f5263e (PR #949). Walkthrough, approvals, and snapshots. Those tests were not re-run here |
| 7 Product surfaces | blocked | Onboarding, notch, dictation, and settings exist on main and were not re-proven as one journey |
| 8 Hardening | blocked | Reference parity is unmeasured. A proposed pass is rejected while that stays true |

## Automated on this branch

`AssistantDeliveryHarnessTests` covers the matrix, the required general-explain row, the Roadster and Message Zeus golden-fixture labels, the void Soft Digest row, the clock seam, cue poses, proposed budgets, the measurement hook, geometry, latency stages that stay empty instead of zero, the parity refusal, feature flags, building blocks, the ten-section record, and `AssistantSpecChecklist` for sections 22-27.

```sh
python3 qa/portable-core/prepare.py --group assistant-delivery --output /tmp/zeus-assistant-delivery-NEW --run --jobs 4
```

An earlier tip recorded 43 tests in 1 suite passed on Swift 6.2.1, Linux, output `/tmp/zeus-assistant-delivery-8`. That count is not this commit. Swift is not on this host, so this commit was not executed as a suite. Totos and Mac were not used.

## Not run

Live provider, microphone and screen-recording permission, VoiceOver on a Mac, signed app, automation of another app, and any side-by-side recording. Those stay not run. The portable result does not mark them passed.

## Failure paths the suite locks

- A Roadster stub source cannot become the delivery clock.
- A 51 ms fake-clock series fails the 50 ms proposal.
- Fewer than 10 samples stay preliminary.
- Unauthorized or missing recordings stay unmeasured.
- Generated images, camera-for-screen, and Zeus Desk cannot be turned on by a raw flag.
- An observed test pass string does not move F38 off blocked.
