# Beat-compare evidence, pass 3

`qa/beat-compare/pass3.py` is the third evidence pass for F38. It hashes two recordings Tony has already supplied and subtracts sample onsets that share a named beat id. It does not capture the screen, the microphone, or system audio, and it does not watch a picture to invent an onset.

A report with no authorized recording stays unmeasured. `measuredPass` stays false on every report, including one that stored a delta. A caller field cannot turn that delta into a measured pass.

Soft Digests are void. Pull #754 is untouched. Open pull #968 is the first beat-compare report and is not updated here. Open pull #1046 is evidence pass 2 and is not updated here. Open pull #953 is not imported. This file is not a tip-exact result and it is not a merge receipt.

## Checkout posture

This checkout has no authorized recording. `qa/beat-compare/f38-pass3-posture.json` is the pass-3 report for that fact.

- `evidencePass` is 3.
- F38 `status` is `unmeasured`.
- `studyVerdict` is `unmeasured`.
- `measuredPass` is false.
- `deltas` is empty. `distribution.sampleCount` is 0.
- `matched` is false, and the report has no match score.
- `claimParity` and `exactClone` are false.
- `deviceProven` is false. `deviceConditions` is `not-a-device`.
- `tipExact` is `not-run` and `tipExactPass` is false.
- `softDigests` is `void`.
- `pull754` is `untouched`.
- `pull968Report` is `not-updated`. `pull1046Report` is `not-updated`.
- Each uncertainty component is `unmeasured`.

```sh
python3 qa/beat-compare/pass3.py --check-posture
```

## When Tony supplies recordings

Each recording is an object with `path`, `authorizedBy` set to `tony`, and `supplied` set to true. A path string is not an authorized recording, and the file is not read. System-audio consent is required before a take is scored. Consent is recorded as `authorized-not-captured`. It does not start a capture. A request to begin capture is refused, and the named files are not read.

The two files must be different paths and different bytes. The same bytes are not a Zeus and reference pair, so no onset is subtracted.

Only these beat ids can become a delta: `audible-phrase-onset`, `first-visual-onset`, `stroke-completion`, `label-appearance`, `ramp-departure`, `landing`, `hover-transition`, `downward-air-arrows`, `upward-thrust-arrow`, `target-bounds`, `clearing`, and `user-action`. Any other id is listed in `rejectedBeatIDs` and is not a delta. This checkout does not invent those times.

A beat is scored only from `onsetSamples` on both sides and one positive `sampleRate` on the take. `deltaSeconds` is the Zeus sample onset minus the reference sample onset, divided by that rate. Wall-clock `onsetSeconds` are not used. A repeated take index is listed in `rejectedTakeIndexes` and does not count toward ten takes.

```sh
python3 qa/beat-compare/pass3.py --manifest /path/to/manifest.json --output /tmp/beat-compare-pass3.json
```

```json
{
  "suppliedBy": "tony",
  "authorized": true,
  "recordingsAttested": true,
  "systemAudioConsent": true,
  "referenceRecording": {
    "path": "/absolute/path/reference.mov",
    "authorizedBy": "tony",
    "supplied": true
  },
  "zeusRecording": {
    "path": "/absolute/path/zeus.mov",
    "authorizedBy": "tony",
    "supplied": true
  },
  "takes": [
    {
      "index": 1,
      "sampleRate": 48000,
      "reference": [{"beatID": "audible-phrase-onset", "onsetSamples": 48000}],
      "zeus": [{"beatID": "audible-phrase-onset", "onsetSamples": 60000}]
    }
  ]
}
```

A paired sample onset sets `studyVerdict` to `measured` and stores `deltaSeconds`. That is not a measured pass. `measuredPass` stays false and F38 stays `unmeasured`. The distribution stores the sample count, the nearest-rank p50, the nearest-rank p95, and the widest delta. `devicePercentile` stays false. Ten distinct complete takes clear only the `preliminary` flag. They do not set `measuredPass`, `matched`, `claimParity`, `exactClone`, `deviceProven`, or a tip-exact result.

A field on the manifest that claims any of those is listed in `refusedClaims` and is not copied. A field whose name contains a score is dropped and is not stored. A prior-report path is not opened. Supplied uncertainty seconds for frame quantization, capture offset, and output-device latency are stored and are not subtracted from the deltas. A missing component stays `unmeasured`. A prior report is compared by hash and delta. When it disagrees, its deltas are not used.

An empty file, a symlink, a path with no file, and any file inside this checkout stay unscored.
