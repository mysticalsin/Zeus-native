#!/usr/bin/env bash
# Canopy + HeyClicky feature-proof lane.
# Runs the fail-closed Python checks, then the tip-exact Swift twins.
# --output must be a new absolute directory. A dirty tree is refused.
set -euo pipefail
cd "$(dirname "$0")/../.."
if ! command -v swiftc >/dev/null 2>&1; then
  if [[ -x "${HOME}/swift-6.2.1/usr/bin/swiftc" ]]; then
    export PATH="${HOME}/swift-6.2.1/usr/bin:${PATH}"
  fi
fi
python3 -m unittest discover -s qa/closed-loop/tests -p 'test_feature_proof.py' -v
exec python3 qa/feature-proof/runner.py "$@"
