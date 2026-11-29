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
#   3. tools/hide-visual-personality.sh drops the visual definition of
#      rust_eh_personality and leaves undefined references to that name, so
#      FluidAudio's copy is the one compact-unwind personality.
#      The share is applied to each object member, then the archive is
#      rebuilt. llvm-objcopy on the .a itself can exit 0 while the defined
#      symbol is still public. llvm-nm prints a dashed address for a
#      definition that lives in embedded LLVM bitcode (__LLVM,__bitcode).
#      That copy is removed, and a native definition that remains is cleared
#      in the member. A new global personality name is not created.
#      A macOS archive's first member is the BSD __.SYMDEF index, not an
#      object. It is skipped, and ar s rebuilds the index afterwards.
#      llvm-objcopy is resolved by tools/find-llvm-objcopy.sh: the Homebrew
#      llvm formula (keg-only; brew install llvm), the rustc sysroot, PATH,
#      or xcrun. rustup component add llvm-tools runs only when rustup is
#      already on PATH and those locations have no llvm-objcopy yet.
#      tools/find-llvm-nm.sh then prefers llvm-nm beside that llvm-objcopy
#      so the personality scan can read Homebrew rustc / LLVM 22 objects.
#      nm on PATH is used only when the llvm-nm lookups miss. When the
#      Homebrew llvm keg already supplied llvm-objcopy, llvm-nm is beside
#      it and brew install llvm is not required again.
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
# Homebrew rust provides cargo and rustc. rustup component add llvm-tools runs
# when rustup is already on PATH and the finder missed. The finder prints
# `brew install llvm` when the tool is still missing.
if ! llvm_objcopy=$(sh tools/find-llvm-objcopy.sh 2>/dev/null); then
  if command -v rustup >/dev/null 2>&1; then
    rustup component add llvm-tools || printf 'build-visual-lib: rustup component add llvm-tools failed\n' >&2
  fi
  if ! llvm_objcopy=$(sh tools/find-llvm-objcopy.sh); then
    exit 1
  fi
fi
printf 'build-visual-lib: llvm-objcopy %s\n' "$llvm_objcopy"
export ZEUS_LLVM_OBJCOPY="$llvm_objcopy"
if ! nm_tool=$(sh tools/find-llvm-nm.sh); then
  exit 1
fi
printf 'build-visual-lib: nm %s\n' "$nm_tool"
export ZEUS_LLVM_NM="$nm_tool"
sh tools/hide-visual-personality.sh Sources/CZeusVisual/lib/libzeus_visual.a
