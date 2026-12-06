# Beat-compare evidence, pass 2

`qa/beat-compare/pass2.py` is the second evidence pass for F38. It hashes two recordings Tony has already supplied and subtracts onsets that share a named beat id. It does not capture the screen, the microphone, or system audio, and it does not watch a picture to invent an onset.

Soft Digests are void. Pull #754 is untouched. Open pull #968 is the first beat-compare report and is not updated here. Open pull #953 is not imported. This file is not a tip-exact result and it is not a merge receipt.

## Checkout posture

This checkout has no authorized recording. `qa/beat-compare/f38-pass2-posture.json` is the pass-2 report for that fact.

- `evidencePass` is 2.
- F38 `status` is `unmeasured`.
- `studyVerdict` is `unmeasured`.
- `deltas` is empty. `distribution.sampleCount` is 0.
- `matched` is false, and the report has no match score.
- `claimParity` and `exactClone` are false.
- `deviceProven` is false. `deviceConditions` is `not-a-device`.
- `tipExact` is `not-run` and `tipExactPass` is false.
- `softDigests` is `void`.
- `pull754` is `untouched`.
- `pull968Report` is `not-updated`.
- Each uncertainty component is `unmeasured`.

```sh
python3 qa/beat-compare/pass2.py --check-posture
```

## When Tony supplies recordings

System-audio consent is required before a take is scored. Consent is recorded as `authorized-not-captured`. It does not start a capture. A request to begin capture is refused, and the named files are not read.

Only these beat ids can become a delta: `audible-phrase-onset`, `first-visual-onset`, `stroke-completion`, `label-appearance`, `ramp-departure`, `landing`, `hover-transition`, `downward-air-arrows`, `upward-thrust-arrow`, `target-bounds`, `clearing`, and `user-action`. Any other id is listed in `rejectedBeatIDs` and is not a delta. This checkout does not invent those times.

The manifest names `suppliedBy` as `tony`, sets `authorized`, `recordingsAttested`, and `systemAudioConsent` to true, and gives absolute paths outside this checkout:

```sh
python3 qa/beat-compare/pass2.py --manifest /path/to/manifest.json --output /tmp/beat-compare-pass2.json
```

```json
{
  "suppliedBy": "tony",
  "authorized": true,
  "recordingsAttested": true,
  "systemAudioConsent": true,
  "referenceRecording": "/absolute/path/reference.mov",
  "zeusRecording": "/absolute/path/zeus.mov",
  "takes": [
    {
      "index": 1,
      "reference": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.0}],
      "zeus": [{"beatID": "audible-phrase-onset", "onsetSeconds": 1.25}]
    }
  ]
}
```

A paired named onset sets `studyVerdict` to `measured` and stores `deltaSeconds` as Zeus onset minus reference onset. The distribution stores the sample count, the nearest-rank p50, the nearest-rank p95, and the widest delta. `devicePercentile` stays false. F38 stays `unmeasured`. Ten complete takes clear only the `preliminary` flag. They do not set `matched`, `claimParity`, `exactClone`, `deviceProven`, or a tip-exact result.

A field on the manifest that claims any of those is dropped. Supplied uncertainty seconds for frame quantization, capture offset, and output-device latency are stored and are not subtracted from the deltas. A missing component stays `unmeasured`. A prior report is compared by hash and delta. When it disagrees, its deltas are not used. A path string for a prior report is not opened.

An empty file, a symlink, a path with no file, and any file inside this checkout stay unscored.
