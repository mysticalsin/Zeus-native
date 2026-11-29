#!/bin/sh
# Print the llvm-objcopy used while libzeus_visual.a shares rust_eh_personality.
# tools/find-llvm-nm.sh reads the archive with llvm-nm from that same prefix.
#
# A Homebrew rust install (cargo and rustc, no rustup) does not put
# llvm-objcopy on PATH, and the rust formula does not ship the llvm-tools
# component. Search order:
#   1. An explicit ZEUS_LLVM_OBJCOPY, when that path is executable.
#   2. Homebrew llvm formula, which is keg-only:
#        $(brew --prefix llvm)/bin/llvm-objcopy
#        /opt/homebrew/opt/llvm/bin/llvm-objcopy
#        /usr/local/opt/llvm/bin/llvm-objcopy
#      ZEUS_LLVM_PREFIXES, when set, replaces that prefix list. The value is
#      space-separated Homebrew prefixes, not the llvm-objcopy path itself.
#   3. $(rustc --print sysroot)/lib/rustlib/<host>/bin/llvm-objcopy
#      (where `rustup component add llvm-tools` installs the binary)
#   4. llvm-objcopy on PATH
#   5. xcrun --find llvm-objcopy
# This script does not install a toolchain and does not call rustup.
# Install on a Homebrew Mac: brew install llvm
set -eu

emit() {
  printf '%s\n' "$1"
  exit 0
}

if [ -n "${ZEUS_LLVM_OBJCOPY:-}" ]; then
  if [ -x "$ZEUS_LLVM_OBJCOPY" ]; then
    emit "$ZEUS_LLVM_OBJCOPY"
  fi
  echo "ZEUS_LLVM_OBJCOPY is not executable: $ZEUS_LLVM_OBJCOPY" >&2
  exit 1
fi

if [ -n "${ZEUS_LLVM_PREFIXES+x}" ]; then
  prefix_list=$ZEUS_LLVM_PREFIXES
else
  prefix_list=""
  if command -v brew >/dev/null 2>&1; then
    prefix=$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 brew --prefix llvm 2>/dev/null || true)
    if [ -n "$prefix" ]; then
      prefix_list=$prefix
    fi
  fi
  prefix_list="${prefix_list} /opt/homebrew/opt/llvm /usr/local/opt/llvm"
fi

# Word splitting is the prefix list. Prefixes do not contain spaces.
# shellcheck disable=SC2086
for prefix in $prefix_list; do
  if [ -x "$prefix/bin/llvm-objcopy" ]; then
    emit "$prefix/bin/llvm-objcopy"
  fi
done

if command -v rustc >/dev/null 2>&1; then
  # A rustc that cannot answer --print sysroot must not hide PATH, xcrun, or
  # the Homebrew install message.
  host=$(rustc -vV 2>/dev/null | sed -n 's/^host: //p' || true)
  sysroot=$(rustc --print sysroot 2>/dev/null || true)
  tool="${sysroot}/lib/rustlib/${host}/bin/llvm-objcopy"
  if [ -n "$host" ] && [ -n "$sysroot" ] && [ -x "$tool" ]; then
    emit "$tool"
  fi
fi

if command -v llvm-objcopy >/dev/null 2>&1; then
  emit "$(command -v llvm-objcopy)"
fi

if command -v xcrun >/dev/null 2>&1; then
  tool=$(xcrun --find llvm-objcopy 2>/dev/null || true)
  if [ -n "$tool" ] && [ -x "$tool" ]; then
    emit "$tool"
  fi
fi

echo "llvm-objcopy is required to rename rust_eh_personality." >&2
echo "Homebrew Mac: brew install llvm" >&2
echo "The llvm formula is keg-only. This script uses:" >&2
echo "  \$(brew --prefix llvm)/bin/llvm-objcopy" >&2
echo "  /opt/homebrew/opt/llvm/bin/llvm-objcopy" >&2
echo "  /usr/local/opt/llvm/bin/llvm-objcopy" >&2
echo "Also accepted: llvm-objcopy on PATH, xcrun --find llvm-objcopy," >&2
echo "and \$(rustc --print sysroot)/lib/rustlib/<host>/bin/llvm-objcopy." >&2
echo "When rustup is already installed: rustup component add llvm-tools" >&2
exit 1
