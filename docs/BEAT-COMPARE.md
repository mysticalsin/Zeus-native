# Beat-compare report

`qa/beat-compare/report.py` compares authorized Zeus and reference recordings by semantic beat. It does not capture the screen, the microphone, or system audio, and it does not watch a picture to invent an onset.

Soft Digests are void. Pull #754 is untouched. This file is not a tip-exact PASS and it is not a merge receipt.

## Checkout posture

This checkout has no authorized recording. `qa/beat-compare/f38-posture.json` is the report for that fact.

- F38 `status` is `unmeasured`.
- `studyVerdict` is `unmeasured`.
- `deltas` is empty.
- `matched` is false, and the report has no match score.
- `claimParity` and `exactClone` are false.
- `tipExact` is `not-run` and `tipExactPass` is false.
- `softDigests` is `void`.
- `pull754` is `untouched`.
- Open pull #953 may contain a parity harness. This report does not read that branch and does not treat a harness path as a recording.

```sh
python3 qa/beat-compare/report.py --check-posture
```

## When Tony supplies recordings

Pass a manifest only after Tony has supplied the two files and their beat annotations. The tool reads the files, records each SHA-256, and subtracts onsets that share a `beatID`. It does not line the files up by their start time. A missing onset stays missing. A duplicate beat id is not a measurement. An empty file, a symlink, a path with no file, and any file inside this checkout stay unscored.

```sh
python3 qa/beat-compare/report.py --manifest /path/to/manifest.json --output /tmp/beat-compare-report.json
```

The manifest names `suppliedBy` as `tony`, sets `authorized` and `recordingsAttested` to true, and gives absolute paths outside this checkout:

```json
{
  "suppliedBy": "tony",
  "authorized": true,
  "recordingsAttested": true,
  "referenceRecording": "/absolute/path/reference.mov",
  "zeusRecording": "/absolute/path/zeus.mov",
  "takes": [
    {
      "index": 1,
      "reference": [{"beatID": "phrase", "onsetSeconds": 1.0}],
      "zeus": [{"beatID": "phrase", "onsetSeconds": 1.25}]
    }
  ]
}
```

A paired onset sets `studyVerdict` to `measured` and stores `deltaSeconds` as Zeus onset minus reference onset. F38 stays `unmeasured`. Ten complete takes clear only the `preliminary` flag. They do not set `matched`, `claimParity`, `exactClone`, or a tip-exact PASS. A field on the manifest that claims any of those is dropped.

Words the harness can annotate, when Tony supplies them: audible phrase onset, first visual onset, stroke completion, label appearance, ramp departure, landing, hover transition, downward-air arrows, upward-thrust arrow, target bounds, clearing, and the user action. This checkout does not invent those times.

## Capture evidence

`qa/parity-capture/evidence.py` sits in front of this report. It does not capture the screen, the microphone, or system audio. A request to begin capture is refused, and the files are not read. Consent stays `authorized-not-captured` or `not-authorized`. Only the named beat ids are forwarded. F38 stays unmeasured. The checkout evidence is `qa/parity-capture/f38-capture-posture.json`.
