# Authorized parity capture

`qa/parity-capture/evidence.py` is the evidence path in front of `qa/beat-compare/report.py`. It does not capture the screen, the microphone, or system audio. It does not prompt for permission, and it does not start a capture program.

Soft Digests are void. Pull #754 is untouched. Open pull #953 is not imported. This file is not a tip-exact result and it is not a merge receipt.

## Checkout evidence

This checkout has no authorized capture and no authorized recording. `qa/parity-capture/f38-capture-posture.json` is the evidence for that fact.

- F38 `status` is `unmeasured`.
- `capturePerformed` is false. `captureRequested` is false.
- Each channel is `not-authorized`.
- `studyVerdict` is `unmeasured`. The nested beat-compare report has empty `deltas`.
- `matched` is false, and the evidence has no match score.
- `claimParity` and `exactClone` are false.
- `tipExact` is `not-run` and `tipExactPass` is false.
- `softDigests` is `void`.
- `pull754` is `untouched`.
- `pull953Harness` is `not-used`.

```sh
python3 qa/parity-capture/evidence.py --check-posture
```

## What a request may say

A consent flag is not a recording. `screenConsent`, `microphoneConsent`, and `systemAudioConsent` are recorded as `authorized-not-captured` or `not-authorized`. They never become `captured`.

Any of these refuses the request and leaves the files unread: `beginCapture`, a `capturePerformed` claim, `captureCommand`, `deviceID`, or `displayID`.

When Tony supplies two files and does not ask this tool to capture, the path forwards the request to the beat-compare report. The files must be absolute paths outside this checkout, must not be symlinks, and must not be empty. A path string is not a recording. A file inside this checkout is not scored.

Only these beat ids are forwarded: `audible-phrase-onset`, `first-visual-onset`, `stroke-completion`, `label-appearance`, `ramp-departure`, `landing`, `hover-transition`, `downward-air-arrows`, `upward-thrust-arrow`, `target-bounds`, `clearing`, and `user-action`. Any other id is listed in `rejectedBeatIDs` and is not a delta. This checkout does not invent those times from a picture or from audio.

```sh
python3 qa/parity-capture/evidence.py --request /path/to/request.json --output /tmp/parity-capture-evidence.json
```

A paired named onset can set `studyVerdict` to `measured` and store `deltaSeconds`. F38 stays `unmeasured`. Ten complete takes clear only the `preliminary` flag on that study. They do not set `matched`, `claimParity`, `exactClone`, `capturePerformed`, or a tip-exact result. A field on the request that claims any of those is dropped.
