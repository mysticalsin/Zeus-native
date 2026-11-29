#!/usr/bin/env bash
# Produce the visual static library the Mac app links.
#
# Sources/CZeusVisual/lib is gitignored. A fresh checkout or scratch worktree has
# no libzeus_visual.a, and the Zeus link stops with: library 'zeus_visual' not found.
# scripts/bundle.sh runs this before it compiles the app. The macOS app job runs
# the same script before its own Swift build.
#
# What this does, in order:
#   1. cargo build --release --manifest-path crates/zeus-visual/Cargo.toml
#   2. copy target/release/libzeus_visual.a to Sources/CZeusVisual/lib/
#   3. tools/hide-visual-personality.sh renames rust_eh_personality inside that
#      archive so it can sit beside FluidAudio's Rust static library.
# Debug and release app configs both link this release archive. The binary is
# produced here and is not committed.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v cargo >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
fi

echo "build-visual-lib: cargo build --release crates/zeus-visual"
cargo build --release --manifest-path crates/zeus-visual/Cargo.toml
mkdir -p Sources/CZeusVisual/lib
cp crates/zeus-visual/target/release/libzeus_visual.a Sources/CZeusVisual/lib/
if ! command -v llvm-objcopy >/dev/null 2>&1 && ! xcrun --find llvm-objcopy >/dev/null 2>&1; then
  rustup component add llvm-tools
fi
sh tools/hide-visual-personality.sh Sources/CZeusVisual/lib/libzeus_visual.a
