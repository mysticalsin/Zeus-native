#!/bin/sh
# FluidAudio's libtext_processing_rs.a and this archive both define
# rust_eh_personality. The Mac link fails on that duplicate. Rename the copy
# inside libzeus_visual.a so each archive keeps its own.
#
# llvm-objcopy comes from tools/find-llvm-objcopy.sh. On a Homebrew Mac,
# install it with: brew install llvm
# The formula is keg-only. The finder reads $(brew --prefix llvm)/bin.
#
# The symbol scan uses tools/find-llvm-nm.sh. Homebrew rustc 1.96 writes
# LLVM 22.1.6 objects. Apple nm from Xcode exits with Unknown attribute
# kind (105) on those objects, and this script stops before the rename.
# llvm-nm from the same prefix as the resolved llvm-objcopy can read them.
# nm on PATH is only the fallback when the llvm-nm lookups miss.
set -eu
archive=${1:?usage: hide-visual-personality.sh libzeus_visual.a}

if [ ! -f "$archive" ]; then
  echo "missing archive: $archive" >&2
  exit 1
fi

root=$(dirname "$0")

if ! nm_tool=$(sh "$root/find-llvm-nm.sh"); then
  exit 1
fi

redefine() {
  from=$1
  to=$2
  if ! tool=$(sh "$root/find-llvm-objcopy.sh"); then
    exit 1
  fi
  "$tool" --redefine-sym "$from=$to" "$archive"
}

if ! symbols=$("$nm_tool" -g "$archive"); then
  echo "nm failed ($nm_tool) reading $archive" >&2
  exit 1
fi
if printf '%s\n' "$symbols" | grep -Eq '(^|[[:space:]])_rust_eh_personality$'; then
  redefine _rust_eh_personality _zeus_visual_eh_personality
elif printf '%s\n' "$symbols" | grep -Eq '(^|[[:space:]])rust_eh_personality$'; then
  redefine rust_eh_personality zeus_visual_eh_personality
else
  echo "visual archive has no rust_eh_personality"
  exit 0
fi

if ! symbols=$("$nm_tool" -g "$archive"); then
  echo "nm failed ($nm_tool) reading $archive" >&2
  exit 1
fi
if printf '%s\n' "$symbols" | grep -Eq ' [TDS] _?rust_eh_personality$'; then
  echo "rust_eh_personality is still public in $archive" >&2
  exit 1
fi
echo "renamed rust_eh_personality in $archive"
