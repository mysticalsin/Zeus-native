#!/bin/sh
# Print an nm that can read objects from Homebrew rustc (LLVM 22).
#
# Apple nm (Xcode LLVM) fails on those objects:
#   Unknown attribute kind (105)
#   (Producer: 'LLVM22.1.6' Reader: 'LLVM APPLE_1_2100.4.1.1_0')
# Prefer llvm-nm from the same prefix as the llvm-objcopy that
# tools/find-llvm-objcopy.sh resolved, then the same lookups that finder
# uses, and only then nm on PATH.
#
# Search order:
#   1. An explicit ZEUS_LLVM_NM, when that path is executable.
#   2. llvm-nm beside the resolved llvm-objcopy (ZEUS_LLVM_OBJCOPY, or
#      tools/find-llvm-objcopy.sh). That is the Homebrew llvm keg when
#      llvm-objcopy came from brew --prefix llvm, /opt/homebrew/opt/llvm,
#      or /usr/local/opt/llvm.
#   3. The same Homebrew prefix list, for llvm-nm:
#        $(brew --prefix llvm)/bin/llvm-nm
#        /opt/homebrew/opt/llvm/bin/llvm-nm
#        /usr/local/opt/llvm/bin/llvm-nm
#      ZEUS_LLVM_PREFIXES, when set, replaces that prefix list.
#   4. $(rustc --print sysroot)/lib/rustlib/<host>/bin/llvm-nm
#   5. llvm-nm on PATH
#   6. xcrun --find llvm-nm
#   7. nm on PATH (Apple nm on macOS)
# This script does not install a toolchain and does not call rustup.
# When llvm-objcopy already comes from the Homebrew llvm keg, llvm-nm is
# beside it. brew install llvm is not required again.
set -eu

emit() {
  printf '%s\n' "$1"
  exit 0
}

if [ -n "${ZEUS_LLVM_NM:-}" ]; then
  if [ -x "$ZEUS_LLVM_NM" ]; then
    emit "$ZEUS_LLVM_NM"
  fi
  echo "ZEUS_LLVM_NM is not executable: $ZEUS_LLVM_NM" >&2
  exit 1
fi

resolved_objcopy=${ZEUS_LLVM_OBJCOPY:-}
if [ -z "$resolved_objcopy" ]; then
  resolved_objcopy=$(sh "$(dirname "$0")/find-llvm-objcopy.sh" 2>/dev/null || true)
fi
if [ -n "$resolved_objcopy" ] && [ -x "$resolved_objcopy" ]; then
  candidate=$(dirname "$resolved_objcopy")/llvm-nm
  if [ -x "$candidate" ]; then
    emit "$candidate"
  fi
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
  if [ -x "$prefix/bin/llvm-nm" ]; then
    emit "$prefix/bin/llvm-nm"
  fi
done

if command -v rustc >/dev/null 2>&1; then
  # A rustc that cannot answer --print sysroot must not hide PATH, xcrun, or nm.
  host=$(rustc -vV 2>/dev/null | sed -n 's/^host: //p' || true)
  sysroot=$(rustc --print sysroot 2>/dev/null || true)
  tool="${sysroot}/lib/rustlib/${host}/bin/llvm-nm"
  if [ -n "$host" ] && [ -n "$sysroot" ] && [ -x "$tool" ]; then
    emit "$tool"
  fi
fi

if command -v llvm-nm >/dev/null 2>&1; then
  emit "$(command -v llvm-nm)"
fi

if command -v xcrun >/dev/null 2>&1; then
  tool=$(xcrun --find llvm-nm 2>/dev/null || true)
  if [ -n "$tool" ] && [ -x "$tool" ]; then
    emit "$tool"
  fi
fi

if command -v nm >/dev/null 2>&1; then
  emit "$(command -v nm)"
fi

echo "nm is required to scan rust_eh_personality." >&2
echo "Homebrew Mac: llvm-nm sits beside llvm-objcopy in the llvm formula." >&2
echo "  \$(brew --prefix llvm)/bin/llvm-nm" >&2
echo "  /opt/homebrew/opt/llvm/bin/llvm-nm" >&2
echo "  /usr/local/opt/llvm/bin/llvm-nm" >&2
echo "Also accepted: llvm-nm on PATH, xcrun --find llvm-nm," >&2
echo "and \$(rustc --print sysroot)/lib/rustlib/<host>/bin/llvm-nm." >&2
echo "nm on PATH is the last fallback." >&2
exit 1
