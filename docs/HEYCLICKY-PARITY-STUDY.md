# Authorized side-by-side parity study

`AssistantParityStudy` is the harness for section 24. It does not record the screen, the microphone, or system audio. A person records the reference and Zeus separately, with consent, and then passes paths and beat annotations in.

## What the harness requires before it says measured

- `authorized` is true.
- Both recording paths are non-empty.
- `recordingsAttested` is set. A path string is not a recording.
- `systemAudioConsent` is set. The harness does not capture system audio. Without consent it does not score the takes.
- The two paths are different after trimming. A blank path, or the same path on both sides, is not a comparison.
- At least one paired beat is annotated. A blank id is not a beat. An onset before zero is not an onset.

Otherwise the verdict is `unmeasured`, deltas are empty, and nothing is scored. Ten attested takes with no beats stay unmeasured. A measured verdict with fewer than ten takes stays preliminary. Section 9 stays unfinished while the study is preliminary. Phase 8 stays blocked on this harness even when the beat math is measured, because the files are not opened.

## How beats are compared

Each annotation has a `beatID` and an optional onset. The harness trims the id and subtracts reference onset from Zeus onset for the same id. It does not line the videos up by their start time. A missing onset, a blank id, or an onset before zero stays nil and counts as a missing beat. It is not filled in.

Beats the specification names for the golden fixtures: audible phrase onset, first visual onset, stroke completion, label appearance, ramp departure, landing, hover transition, downward-air arrows, upward-thrust arrow, target bounds, clearing, and the user action.

## What a result is allowed to say

Ten or more takes, complete conditions, and no missing beats clear the preliminary flag. Fewer takes stay preliminary. The report always sets `exactClone` and `claimParity` to false. The uncertainty line keeps one-frame quantization, capture offset, and output-device latency in view.

Conditions to store with a real run: hardware, macOS version, display scale, refresh rate, provider and model, network, sample count, p50, p95, worst, failures. This checkout has none of those device fields. `MeasurementConditions.notADevice` is the fixture label.

## What was not done

No reference recording and no Zeus recording were captured. F38 in `qa/heyclicky-product-matrix.json` stays blocked. A passing budget test is not this study. A host named Totos, or any Mac, stays unmeasured. A path string is not a recording: the study stays unmeasured until `recordingsAttested` is set. System audio consent does not start a capture. This agent does not merge the pull request. Soft Digests are void. Pull #754 is hold forever.
