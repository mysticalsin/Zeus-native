#!/bin/sh
# FluidAudio's libtext_processing_rs.a and this archive both define
# rust_eh_personality. Two global definitions fail the Mac link. A second
# global name for the visual copy also fails it: ld64 compact unwind encodes
# at most three personality routines, and the Zeus-product link already has
# FluidAudio's rust_eh_personality, ___objc_personality_v0, and
# ___gxx_personality_v0. This script drops the visual definition and leaves
# every reference undefined under the original name. FluidAudio's definition
# is the one Rust personality. The product link stays at three.
#
# llvm-objcopy comes from tools/find-llvm-objcopy.sh. On a Homebrew Mac,
# install it with: brew install llvm
# The formula is keg-only. The finder reads $(brew --prefix llvm)/bin.
#
# The symbol scan uses tools/find-llvm-nm.sh. Homebrew rustc 1.96 writes
# LLVM 22.1.6 objects. Apple nm from Xcode exits with Unknown attribute
# kind (105) on those objects, and this script stops before the share.
# llvm-nm from the same prefix as the resolved llvm-objcopy can read them.
# nm on PATH is only the fallback when the llvm-nm lookups miss.
#
# llvm-objcopy on the archive file itself can exit 0 while llvm-nm still
# shows T _rust_eh_personality. That happens for thin archives and for
# universal (fat) archives whose slices are archives. This script extracts
# each member, drops the defined symbol in that object, and rebuilds the
# archive so the table of contents matches. llvm-ar beside llvm-objcopy is
# preferred. ar on PATH is the fallback. A universal archive is split with
# llvm-lipo from that same prefix.
#
# A member pass can also exit 0 while llvm-nm still prints
# `---------------- T _rust_eh_personality`. The dashes mean the definition
# llvm-nm is showing is LLVM IR, from the Mach-O section __LLVM,__bitcode
# (or .llvm.lto). llvm-nm prefers that IR over the native symbol table.
# The script asks llvm-objcopy to drop those sections and then clears any
# defined native symbol the section drop left in place.
# tools/rename-personality-object.py does that. N_EXT stays set on the
# undefined reference, and the symbol index stays, so compact-unwind
# relocations still name rust_eh_personality.
#
# macOS llvm-ar writes a thick BSD archive. Its first member is the symbol
# index, stored as #1/N with the name __.SYMDEF (or __.SYMDEF SORTED) in the
# payload, not in the 16-byte header. That payload is not a Mach-O. Running
# the rewrite on it makes llvm-nm report "The file was not recognized as a
# valid object file" and the share stops on m000001.o. The index is skipped.
# ar s rebuilds it from the rewritten objects.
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

if ! objcopy=$(sh "$root/find-llvm-objcopy.sh"); then
  exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/zeus-hide-personality.XXXXXX")
trap 'rm -rf "$work"' EXIT
slot_seq=0
ZEUS_LLVM_BIN=$(dirname "$objcopy")
export ZEUS_LLVM_BIN

if ! "$nm_tool" -g "$archive" >"$work/scan.txt" 2>"$work/scan.err"; then
  cat "$work/scan.err" >&2
  echo "nm failed ($nm_tool) reading $archive" >&2
  exit 1
fi
if grep -Eq '(^|[[:space:]])_rust_eh_personality$' "$work/scan.txt"; then
  from=_rust_eh_personality
elif grep -Eq '(^|[[:space:]])rust_eh_personality$' "$work/scan.txt"; then
  from=rust_eh_personality
else
  echo "visual archive has no rust_eh_personality"
  exit 0
fi

decimal() {
  number=$(printf '%s' "$1" | tr -cd '0-9')
  number=$(printf '%s' "$number" | sed 's/^0*//;s/^$/0/')
  case $number in
    ''|*[!0-9]*)
      echo "archive member size is not decimal: $1" >&2
      exit 1
      ;;
  esac
  printf '%s\n' "$number"
}

read_at() {
  src=$1
  start=$(($2 + 1))
  length=$3
  dest=$4
  if [ "$length" -eq 0 ]; then
    : > "$dest"
    return 0
  fi
  tail -c +"$start" "$src" | head -c "$length" > "$dest"
  got=$(wc -c < "$dest" | tr -d ' ')
  if [ "$got" -ne "$length" ]; then
    echo "short read from $src at offset $2" >&2
    exit 1
  fi
}

file_kind() {
  magic=$(dd if="$1" bs=8 count=1 2>/dev/null || true)
  case $magic in
    '!<arch>')
      printf '%s\n' thick
      return
      ;;
    '!<thin>')
      printf '%s\n' thin
      return
      ;;
  esac
  sig=$(od -An -N 4 -t x1 "$1" 2>/dev/null | tr -d ' \n' || true)
  case $sig in
    cafebabe|bebafeca)
      printf '%s\n' fat
      ;;
    *)
      printf '%s\n' object
      ;;
  esac
}

is_index_name() {
  # BSD ar puts NULs after __.SYMDEF because the name lives in the payload
  # of a #1/N member. The header itself only says #1/N.
  trimmed=$(printf '%s' "$1" | tr -d '\000' | sed 's/ *$//')
  case $trimmed in
    /|//|/SYM64/|__.SYMDEF|__SYMDEF|"__.SYMDEF SORTED")
      return 0
      ;;
  esac
  return 1
}

header_name() {
  trimmed=$(printf '%s' "$1" | sed 's/ *$//')
  case $trimmed in
    '#1/'*)
      printf '%s\n' "$trimmed"
      ;;
    '/'[0-9]*)
      offset=$(decimal "$(printf '%s' "$trimmed" | sed 's|^/||')")
      if [ ! -f "$strtab" ]; then
        echo "archive string table missing for member /$offset" >&2
        exit 1
      fi
      # The table is often shorter than one member name slot. Take the
      # remainder, then the first record, instead of requiring 4096 bytes.
      tail -c +$((offset + 1)) "$strtab" | head -c 4096 > "$slot/nametmp" || true
      line=$(head -n 1 "$slot/nametmp" || true)
      printf '%s\n' "${line%/}"
      ;;
    */)
      printf '%s\n' "${trimmed%/}"
      ;;
    *)
      printf '%s\n' "$trimmed"
      ;;
  esac
}

archive_tool() {
  candidate=$(dirname "$objcopy")/llvm-ar
  if [ -x "$candidate" ]; then
    printf '%s\n' "$candidate"
    return 0
  fi
  if command -v llvm-ar >/dev/null 2>&1; then
    command -v llvm-ar
    return 0
  fi
  if command -v ar >/dev/null 2>&1; then
    command -v ar
    return 0
  fi
  echo "ar is required to rebuild the visual archive after sharing $from." >&2
  echo "llvm-ar beside llvm-objcopy is preferred." >&2
  return 1
}

lipo_tool() {
  candidate=$(dirname "$objcopy")/llvm-lipo
  if [ -x "$candidate" ]; then
    printf '%s\n' "$candidate"
    return 0
  fi
  if command -v llvm-lipo >/dev/null 2>&1; then
    command -v llvm-lipo
    return 0
  fi
  if command -v lipo >/dev/null 2>&1; then
    command -v lipo
    return 0
  fi
  echo "llvm-lipo is required to share $from in a universal archive." >&2
  echo "It sits beside llvm-objcopy in the Homebrew llvm formula." >&2
  return 1
}

next_slot() {
  slot_seq=$((slot_seq + 1))
  slot=$work/s$slot_seq
  mkdir -p "$slot"
}

# grep on a file, not a pipe. grep -q closes a pipe early and printf then
# reports "write error: Broken pipe" under set -e.
# Uppercase letters are global definitions. Lowercase letters other than w
# are local definitions (u is a GNU unique global). U and w are references.
personality_defined() {
  target=$1
  if ! "$nm_tool" "$target" >"$slot/nm.out" 2>"$slot/nm.err"; then
    cat "$slot/nm.err" >&2
    echo "nm failed ($nm_tool) reading $target" >&2
    exit 1
  fi
  grep -Eq '[[:space:]][ABCDGINRSTVWabcdginrstvu][[:space:]]'"$from"'$' "$slot/nm.out"
}

share_object() {
  input=$1
  output=$2
  stage=$slot/stage.o
  # Drop the IR copy llvm-nm prefers. A missing section is not an error.
  # When this command fails, the native share below still runs on the
  # original member. Do not pass --redefine-sym: a new global name is a
  # fourth compact-unwind personality.
  if ! "$objcopy" \
      --remove-section=.llvmbc \
      --remove-section=.llvm.lto \
      --remove-section='__LLVM,__bitcode' \
      "$input" "$stage" 2>"$slot/objcopy.err"; then
    cp "$input" "$stage"
  fi
  if ! python3 "$root/rename-personality-object.py" --share "$from" "$stage" "$output"; then
    cat "$slot/objcopy.err" >&2
    echo "failed to share $from in a member of $archive" >&2
    exit 1
  fi
  if personality_defined "$output"; then
    echo "rust_eh_personality is still defined in a member of $archive" >&2
    exit 1
  fi
}

rebuild_archive() {
  srcdir=$1
  dest=$2
  list=$slot/members.list
  find "$srcdir" -type f | sort > "$list"
  count=$(wc -l < "$list" | tr -d ' ')
  if [ "$count" -eq 0 ]; then
    echo "visual archive has no object members: $archive" >&2
    exit 1
  fi
  ar_tool=$(archive_tool)
  first=$(head -n 1 "$list")
  "$ar_tool" rc "$dest" "$first"
  if [ "$count" -gt 1 ]; then
    tail -n +2 "$list" | xargs "$ar_tool" q "$dest"
  fi
  "$ar_tool" s "$dest"
}

rewrite_members() {
  file=$1
  kind=$2
  next_slot
  strtab=$slot/strtab
  mkdir -p "$slot/in" "$slot/out"
  filesize=$(wc -c < "$file" | tr -d ' ')
  off=8
  index=0
  while [ "$off" -lt "$filesize" ]; do
    if [ $((off + 60)) -gt "$filesize" ]; then
      echo "truncated archive header in $file" >&2
      exit 1
    fi
    read_at "$file" "$off" 60 "$slot/hdr"
    magic=$(od -An -t x1 -j 58 -N 2 "$slot/hdr" | tr -d ' \n')
    if [ "$magic" != "600a" ]; then
      echo "archive member header is not an ar record in $file" >&2
      exit 1
    fi
    rawname=$(dd if="$slot/hdr" bs=1 count=16 2>/dev/null || true)
    size=$(decimal "$(dd if="$slot/hdr" bs=1 skip=48 count=10 2>/dev/null || true)")
    if [ "$kind" = thin ] && ! is_index_name "$rawname"; then
      member_name=$(header_name "$rawname")
      index=$((index + 1))
      extracted=$(printf '%s/in/m%06d.o' "$slot" "$index")
      if [ -f "$member_name" ]; then
        cp "$member_name" "$extracted"
      elif [ -f "$(dirname "$file")/$member_name" ]; then
        cp "$(dirname "$file")/$member_name" "$extracted"
      else
        echo "thin archive member is missing: $member_name" >&2
        exit 1
      fi
      off=$((off + 60))
    else
      read_at "$file" $((off + 60)) "$size" "$slot/payload"
      off=$((off + 60 + size + (size % 2)))
      trimmed=$(printf '%s' "$rawname" | sed 's/ *$//')
      member_name=$trimmed
      body=$slot/payload
      case $trimmed in
        '#1/'*)
          nlen=$(decimal "$(printf '%s' "$trimmed" | sed 's/^#1\///')")
          if [ "$nlen" -gt "$size" ]; then
            echo "archive member name is longer than its payload in $file" >&2
            exit 1
          fi
          # The member name is the first nlen bytes. __.SYMDEF is only
          # visible here; the 16-byte header says #1/N.
          read_at "$slot/payload" 0 "$nlen" "$slot/bsdname"
          member_name=$(tr -d '\000' < "$slot/bsdname" | sed 's/ *$//')
          body=$slot/body
          read_at "$slot/payload" "$nlen" $((size - nlen)) "$body"
          ;;
      esac
      if is_index_name "$trimmed" || is_index_name "$member_name"; then
        if [ "$trimmed" = "//" ]; then
          cp "$slot/payload" "$strtab"
        fi
        continue
      fi
      index=$((index + 1))
      extracted=$(printf '%s/in/m%06d.o' "$slot" "$index")
      cp "$body" "$extracted"
    fi
  done
  # Member names are renumbered. Rust staticlibs repeat short names, and
  # extracting those names in place would drop the defined symbol. The link
  # resolves rust_eh_personality from the symbol table, not the member name.
  index=0
  for input in "$slot/in"/m*.o; do
    if [ ! -f "$input" ]; then
      break
    fi
    index=$((index + 1))
    output=$(printf '%s/out/m%06d.o' "$slot" "$index")
    share_object "$input" "$output"
  done
  rebuild_archive "$slot/out" "$slot/rebuilt.a"
  mv "$slot/rebuilt.a" "$file"
}

rewrite_fat() {
  # Nested rewrite calls share globals. Keep the caller's path in destination.
  destination=$1
  if ! lipo=$(lipo_tool); then
    exit 1
  fi
  archs=$("$lipo" -archs "$destination")
  if [ -z "$archs" ]; then
    echo "universal archive has no slices: $destination" >&2
    exit 1
  fi
  next_slot
  fat_slot=$slot
  set --
  for arch in $archs; do
    slice=$fat_slot/$arch.a
    "$lipo" "$destination" -thin "$arch" -output "$slice"
    rewrite "$slice"
    set -- "$@" "$slice"
  done
  "$lipo" -create "$@" -output "$fat_slot/universal.a"
  mv "$fat_slot/universal.a" "$destination"
}

rewrite() {
  file=$1
  kind=$(file_kind "$file")
  case $kind in
    fat)
      rewrite_fat "$file"
      ;;
    thick|thin)
      rewrite_members "$file" "$kind"
      ;;
    object)
      next_slot
      share_object "$file" "$slot/object.out"
      mv "$slot/object.out" "$file"
      ;;
  esac
}

rewrite "$archive"

if ! "$nm_tool" "$archive" >"$work/verify.txt" 2>"$work/verify.err"; then
  cat "$work/verify.err" >&2
  echo "nm failed ($nm_tool) reading $archive" >&2
  exit 1
fi
if grep -Eq '[[:space:]][ABCDGINRSTVWabcdginrstvu][[:space:]]'"$from"'$' "$work/verify.txt"; then
  echo "rust_eh_personality is still defined in $archive" >&2
  exit 1
fi
# Callers in this archive must still reference the shared name. FluidAudio
# defines it. A definition here would be a second personality.
if ! grep -Eq '[[:space:]]U[[:space:]]'"$from"'$' "$work/verify.txt"; then
  echo "shared reference $from is missing in $archive" >&2
  exit 1
fi
echo "shared rust_eh_personality in $archive"
