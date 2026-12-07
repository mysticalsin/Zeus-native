#!/usr/bin/env bash
# Installs a prepared app only after making and checking a rollback copy. Does not build or launch it.
# Usage: scripts/install.sh [build/Zeus.app] [/Applications/Zeus.app]
# Set ZEUS_ROLLBACK_DIR to choose a different backup folder. Never deletes prior rollback copies.
# This is the macOS bundle installer. A Windows drive, UNC, or backslash path is not a destination.
set -euo pipefail
cd "$(dirname "$0")/.."

refuse_windows_path() {
  local label="$1"
  local value="$2"
  case "$value" in
    *\\*|[A-Za-z]:*|//*)
      echo "$label is not a macOS path. Windows drive, UNC, and backslash paths are refused." >&2
      exit 1
      ;;
  esac
}

strip_trailing_slashes() {
  local value="$1"
  while [ "${#value}" -gt 1 ] && [ "${value%/}" != "$value" ]; do
    value="${value%/}"
  done
  printf '%s' "$value"
}

SOURCE="${1:-build/Zeus.app}"
DESTINATION="${2:-/Applications/Zeus.app}"
ROLLBACK_ROOT="${ZEUS_ROLLBACK_DIR:-$HOME/Library/Application Support/Zeus/Rollbacks}"

refuse_windows_path "The app to install" "$SOURCE"
refuse_windows_path "The install destination" "$DESTINATION"
refuse_windows_path "The rollback folder" "$ROLLBACK_ROOT"
SOURCE="$(strip_trailing_slashes "$SOURCE")"
DESTINATION="$(strip_trailing_slashes "$DESTINATION")"
ROLLBACK_ROOT="$(strip_trailing_slashes "$ROLLBACK_ROOT")"
if [ -L "$ROLLBACK_ROOT" ] || { [ -e "$ROLLBACK_ROOT" ] && [ ! -d "$ROLLBACK_ROOT" ]; }; then
  echo "The rollback folder must be a real directory, not a symlink or file." >&2
  exit 1
fi
if [ ! -d "$SOURCE" ] || [ -L "$SOURCE" ] || [ ! -x "$SOURCE/Contents/MacOS/Zeus" ]; then
  echo "Choose an existing Zeus.app bundle to install." >&2; exit 1
fi
if [ -L "$DESTINATION" ] || { [ -e "$DESTINATION" ] && [ ! -d "$DESTINATION" ]; }; then
  echo "The install destination must be an app folder, not a symlink or file." >&2; exit 1
fi
dest_parent="$(dirname "$DESTINATION")"
if [ -L "$dest_parent" ]; then
  echo "The install destination parent must be a real directory, not a symlink." >&2
  exit 1
fi
SOURCE="$(cd "$SOURCE" && pwd -P)"
DEST_PARENT="$(cd "$dest_parent" && pwd -P)"
DESTINATION="$DEST_PARENT/$(basename "$DESTINATION")"
if [ -L "$DESTINATION" ]; then
  echo "The install destination must be an app folder, not a symlink or file." >&2; exit 1
fi
if [ "$SOURCE" = "$DESTINATION" ] || [ "$(basename "$DESTINATION")" != Zeus.app ]; then
  echo "Choose a different destination named Zeus.app." >&2; exit 1
fi
if pgrep -x Zeus >/dev/null; then
  echo "Quit Zeus before installing. The installed copy has not been changed." >&2; exit 1
fi
codesign --verify --deep --strict "$SOURCE"

STAGE="$(mktemp -d "$DEST_PARENT/.zeus-install.XXXXXX")"
OLD_MOVED=0
NEW_INSTALLED=0
cleanup() {
  local result=$?
  if [ "$OLD_MOVED" = 1 ] && [ "$NEW_INSTALLED" = 0 ]; then
    if [ ! -e "$DESTINATION" ]; then
      mv "$STAGE/previous.app" "$DESTINATION" || {
        echo "Automatic restore failed. The previous app remains at $STAGE/previous.app." >&2
        return 1
      }
    else
      echo "The destination changed during install. The previous app remains at $STAGE/previous.app." >&2
      return 1
    fi
  fi
  rm -rf "$STAGE"
  return "$result"
}
trap cleanup EXIT
if [ -L "$STAGE" ]; then
  echo "Install stage escaped the destination parent." >&2
  exit 1
fi
STAGE_REAL="$(cd "$STAGE" && pwd -P)"
case "$STAGE_REAL" in
  "$DEST_PARENT"/.zeus-install.*) ;;
  *) echo "Install stage escaped the destination parent." >&2; exit 1 ;;
esac
ditto "$SOURCE" "$STAGE/Zeus.app"
codesign --verify --deep --strict "$STAGE/Zeus.app"
if ! diff -qr "$SOURCE" "$STAGE/Zeus.app" >/dev/null; then
  echo "The staged app does not match the source. The installed copy has not been changed." >&2
  exit 1
fi

if [ -d "$DESTINATION" ]; then
  mkdir -p "$ROLLBACK_ROOT"
  if [ -L "$ROLLBACK_ROOT" ] || [ ! -d "$ROLLBACK_ROOT" ]; then
    echo "The rollback folder must be a real directory, not a symlink or file." >&2
    exit 1
  fi
  chmod 700 "$ROLLBACK_ROOT"
  ROLLBACK_REAL="$(cd "$ROLLBACK_ROOT" && pwd -P)"
  BACKUP_PARENT="$(mktemp -d "$ROLLBACK_ROOT/$(date +%Y%m%d-%H%M%S).XXXXXX")"
  if [ -L "$BACKUP_PARENT" ]; then
    echo "Rollback copy escaped the rollback folder." >&2
    exit 1
  fi
  BACKUP_PARENT_REAL="$(cd "$BACKUP_PARENT" && pwd -P)"
  case "$BACKUP_PARENT_REAL" in
    "$ROLLBACK_REAL"/*) ;;
    *) echo "Rollback copy escaped the rollback folder." >&2; exit 1 ;;
  esac
  BACKUP="$BACKUP_PARENT/Zeus.app"
  ditto "$DESTINATION" "$BACKUP"
  diff -qr "$DESTINATION" "$BACKUP" >/dev/null
  echo "Rollback copy verified: $BACKUP"
  mv "$DESTINATION" "$STAGE/previous.app"
  OLD_MOVED=1
fi
mv "$STAGE/Zeus.app" "$DESTINATION"
NEW_INSTALLED=1
echo "Installed $DESTINATION. Launch it yourself to answer any macOS permission prompts."
