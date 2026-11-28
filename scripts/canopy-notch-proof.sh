#!/usr/bin/env bash
# Canopy notch pixel proof. Decision proofs are qa/feature-proof/run.sh.
# This script does not open Bluetooth, draw a window, or accept a pixel receipt.
# Exit 3: the notch still does not call CanopySlot.offer (pending, not a pass).
# Exit 2: a call exists, and this script still has no pixel receipt to accept.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if grep -R -n --include='*.swift' -e 'CanopySlot.offer' "$ROOT/Sources/Zeus/TopBar" "$ROOT/Sources/Zeus/Notch" >/dev/null 2>&1; then
  echo "canopy-notch-proof: a notch call exists. No pixel receipt is accepted here." >&2
  exit 2
fi
echo "canopy-notch-proof: pending. TopBar and Notch do not call CanopySlot.offer."
echo "Decision proof, on Linux or on the Mac: bash qa/feature-proof/run.sh --output <new-absolute-dir>"
exit 3
