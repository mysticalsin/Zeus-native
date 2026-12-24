#!/usr/bin/env bash
# Offscreen preview of Live Lesson fixtures: writes <slug>-light.png, -dark.png, -motion-a.png,
# -motion-b.png and <slug>.json (frame-time budget) for each fixture. Builds the debug binary and runs
# its `--visualize-preview` early-exit mode. Installs nothing, opens no window, asks for no permission.
# Usage: tools/visualize-preview.sh [out-dir] [slug,slug,...]
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-${TMPDIR:-/tmp}/visualize-preview}"
slugs="${2:-}"
fixtures="Tests/ZeusCoreTests/Fixtures/visualize-lessons"
mkdir -p "$out"
swift build >/dev/null
binary="$(swift build --show-bin-path)/Zeus"
if [[ -n "$slugs" ]]; then
  "$binary" --visualize-preview "$fixtures" "$out" --slugs "$slugs"
else
  "$binary" --visualize-preview "$fixtures" "$out"
fi
