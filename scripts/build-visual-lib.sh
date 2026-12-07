#!/usr/bin/env bash
# Produce the visual static library the Mac app links.
#
# Sources/CZeusVisual/lib is gitignored. A fresh checkout or scratch worktree has
# no libzeus_visual.a, and the Zeus link stops with: library 'zeus_visual' not found.
# scripts/bundle.sh runs this before it compiles the app. The macOS app job runs
# the same script before its own Swift build. The full-mode native compiler
# barrier runs it before `swift build --build-tests`, and the feature-map job
# runs it first so that barrier is not a cold Rust build.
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

STAMP_FILE="Sources/CZeusVisual/lib/.zeus-visual.stamp"
ARCHIVE="Sources/CZeusVisual/lib/libzeus_visual.a"

zeus_visual_hash_stream() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | awk '{print $1}'
  elif command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  else
    return 1
  fi
}

zeus_visual_stamp() {
  [ -f crates/zeus-visual/Cargo.toml ] || return 1
  {
    uname -sm
    if command -v rustc >/dev/null 2>&1; then
      rustc -vV 2>/dev/null || true
    fi
    while IFS= read -r file; do
      [ -f "$file" ] || continue
      printf '%s\0' "$file"
      cat "$file"
      printf '\0'
    done < <(
      {
        printf '%s\n' \
          crates/zeus-visual/Cargo.toml \
          crates/zeus-visual/Cargo.lock \
          crates/zeus-utils/Cargo.toml \
          crates/zeus-utils/Cargo.lock \
          scripts/build-visual-lib.sh \
          tools/hide-visual-personality.sh \
          tools/rename-personality-object.py
        if [ -d crates/zeus-visual/src ]; then
          find crates/zeus-visual/src -type f -name '*.rs'
        fi
        if [ -d crates/zeus-utils/src ]; then
          find crates/zeus-utils/src -type f -name '*.rs'
        fi
      } | LC_ALL=C sort -u
    )
  } | zeus_visual_hash_stream
}

CURRENT_STAMP=""
if [ "${ZEUS_VISUAL_FORCE_REBUILD:-0}" != 1 ]; then
  if CURRENT_STAMP="$(zeus_visual_stamp 2>/dev/null)" && [ -n "$CURRENT_STAMP" ] && [ -f "$ARCHIVE" ] && [ -f "$STAMP_FILE" ]; then
    if [ "$(cat "$STAMP_FILE")" = "$CURRENT_STAMP" ]; then
      printf 'build-visual-lib: up to date (%s)\n' "${CURRENT_STAMP:0:12}"
      exit 0
    fi
  fi
fi

rm -f "$STAMP_FILE"

if ! command -v cargo >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable
  # shellcheck disable=SC1091
  . "$HOME/.cargo/env"
fi

BUILD_STAMP="$(zeus_visual_stamp 2>/dev/null || true)"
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
if [ -n "$BUILD_STAMP" ]; then
  printf '%s\n' "$BUILD_STAMP" > "$STAMP_FILE"
fi
