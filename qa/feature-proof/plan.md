# Plan

The product gap that blocked a Canopy twin was a second `EarbudsPart` in
`EarbudsDisplay.swift`. The battery file keeps the one declaration, so the
earbud sources compile together.

`CanopySlot` is the missing seam. Presence cues become overlay requests, and
`offer` applies `EarbudsCuePolicy`. A refusal changes nothing and queues nothing.
TopBar and Notch are left unwired; `scripts/canopy-notch-proof.sh` exits 3 until
a call exists, and even then it does not accept a pixel receipt.

HeyClicky proof replays `PointingKeyGesture` and `PointingSession`. `PointingSession`
admits a `PointerGuidePlan`, so the twin also compiles that file and the production
sources it names. It does not reimplement them. The Mac device path stays
`scripts/pointing-selftest.sh` plus `qa/closed-loop/pointing_receipt.py`.

`qa/feature-proof/run.sh` is the lane. It runs the Python rejections, compiles
the twins with `swiftc`, and writes `matrix.json` bound to the tip and the tree.
