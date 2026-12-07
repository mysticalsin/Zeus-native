#!/usr/bin/env bash
# Builds ZEUS and assembles build/Zeus.app (app + helpers), signed with hardened runtime.
#   scripts/bundle.sh                  signs with "Zeus Local Dev" when scripts/make-dev-identity.sh
#                                      has created it, otherwise ad hoc
#   SIGN_IDENTITY="Developer ID Application: …" scripts/bundle.sh
# The stable local identity keeps the same designated requirement on every rebuild, so Keychain
# access and privacy permissions survive rebuilds (an ad-hoc signature changes every build).
#
# Before the app is compiled, scripts/build-visual-lib.sh builds crates/zeus-visual
# and writes libzeus_visual.a under Sources/CZeusVisual/lib. That directory is
# gitignored, so a scratch worktree does not contain the archive until this runs.
# The script then shares rust_eh_personality in the archive. See that script for
# the cargo invocation. The archive is not vendored into git.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
if [ "${RELEASE:-0}" = 1 ] && [ "$CONFIG" != release ]; then
  echo "Release builds must use CONFIG=release (CONFIG=$CONFIG)." >&2
  exit 1
fi
if [ "${RELEASE:-0}" = 1 ] && { [ -z "${SIGN_IDENTITY:-}" ] || [ "${SIGN_IDENTITY:-}" = - ]; }; then
  echo "Release builds require an explicit Developer ID Application signing identity." >&2
  exit 1
fi
DEV_KC="$HOME/Library/Keychains/zeus-dev.keychain-db"
DEV_PASS_FILE="$HOME/.zeus/devkeychain.pass"
[ -f "$DEV_PASS_FILE" ] || DEV_PASS_FILE="$HOME/.zeus-dev/codesign/keychain-pass"
KC_ARGS=()
LOCAL_IDENTITY=0
if [ -z "${SIGN_IDENTITY:-}" ] && [ -f "$DEV_KC" ] && [ -f "$DEV_PASS_FILE" ]; then
  security unlock-keychain -p "$(cat "$DEV_PASS_FILE")" "$DEV_KC"
  SIGN_IDENTITY="$(security find-identity -p codesigning "$DEV_KC" | awk '/"Zeus Local Dev"/{print $2; exit}')"
  [ -n "$SIGN_IDENTITY" ] && KC_ARGS=(--keychain "$DEV_KC") && LOCAL_IDENTITY=1 && echo "Signing with Zeus Local Dev"
fi
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
TIMESTAMP_ARGS=(--timestamp)
if [ "$SIGN_IDENTITY" = - ] || [ "$LOCAL_IDENTITY" = 1 ]; then
  TIMESTAMP_ARGS=(--timestamp=none)
fi
APP="build/Zeus.app"

# Gitignored staticlib. A scratch worktree has none until this step writes it.
bash scripts/build-visual-lib.sh

# ZEUS_POINTING_SYMBOLS=1 keeps a release-optimization build (-O, not -O0) but emits DWARF
# and does not strip local symbols. An exclusivity trap can then name the real function.
# The ordinary bundle still strips. The dSYM is written beside Zeus.app, never inside it.
SWIFT_ARGS=()
if [ "${ZEUS_POINTING_SYMBOLS:-0}" = 1 ]; then
  SWIFT_ARGS+=(-Xswiftc -g)
fi
if [ "${ZEUS_BUNDLE_BUILD_TESTS:-0}" = 1 ] && [ "$CONFIG" = debug ] && [ "${RELEASE:-0}" != 1 ]; then
  SWIFT_ARGS+=(--build-tests --jobs "${ZEUS_BUILD_JOBS:-4}")
fi
swift build -c "$CONFIG" ${SWIFT_ARGS[@]+"${SWIFT_ARGS[@]}"}
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :ZeusBuildStamp string $(date +%Y%m%d%H%M%S)-$$" "$APP/Contents/Info.plist" >/dev/null
cp Resources/AppIcon.icns Resources/Logo.png Resources/Logo.pdf Resources/MenuBarTemplate.png Resources/MenuBarTemplate@2x.png \
  Resources/NOTICES.txt \
  LICENSES/jarvis2.0-LICENSE \
  "$APP/Contents/Resources/"
cp "$BIN/Zeus" "$APP/Contents/MacOS/Zeus"
cp "$BIN/zeus-hook" "$BIN/zeus-bridge" "$APP/Contents/Helpers/"
cp "$BIN/zeus-cli" "$APP/Contents/Helpers/zeus"
# SwiftPM resource bundles (Zeus avatar art + dependencies like FluidAudio) live under Resources so the app signature stays sealed.
# Test-target resource bundles (*Tests.bundle) hold fixtures only and never ship in the app.
for bundle in "$BIN"/*.bundle; do
  [[ -e "$bundle" ]] || continue
  [[ "$(basename "$bundle")" == *Tests.bundle ]] && continue
  cp -R "$bundle" "$APP/Contents/Resources/"
done

# The Chrome extension ships inside the app; "Connect Chrome" copies it out for Load unpacked.
if command -v npm >/dev/null; then
  zeus_sha256_stream() {
    if command -v shasum >/dev/null 2>&1; then
      shasum -a 256 | awk '{print $1}'
    else
      sha256sum | awk '{print $1}'
    fi
  }
  EXT_STAMP_FILE="extension/node_modules/.zeus-extension.stamp"
  EXT_LOCK_STAMP_FILE="extension/node_modules/.zeus-lock.stamp"
  EXT_STAMP=""
  EXT_LOCK_STAMP=""
  if [ -d extension/src ] && [ -f extension/package.json ]; then
    EXT_STAMP="$({
      while IFS= read -r file; do
        [ -f "$file" ] || continue
        printf '%s\0' "$file"
        cat "$file"
        printf '\0'
      done < <(
        {
          printf '%s\n' extension/package.json extension/package-lock.json extension/manifest.json extension/tsconfig.json extension/popup.html
          find extension/src -type f 2>/dev/null || true
          find extension/icons -type f 2>/dev/null || true
        } | LC_ALL=C sort -u
      )
    } | zeus_sha256_stream)"
    if [ -f extension/package-lock.json ]; then
      EXT_LOCK_STAMP="$(zeus_sha256_stream < extension/package-lock.json)"
    fi
  fi
  if [ -n "$EXT_STAMP" ] && [ -d extension/dist ] && [ -n "$(ls -A extension/dist 2>/dev/null)" ] && [ -f "$EXT_STAMP_FILE" ] && [ "$(cat "$EXT_STAMP_FILE")" = "$EXT_STAMP" ] && { [ -z "$EXT_LOCK_STAMP" ] || { [ -f "$EXT_LOCK_STAMP_FILE" ] && [ "$(cat "$EXT_LOCK_STAMP_FILE")" = "$EXT_LOCK_STAMP" ]; }; }; then
    printf 'bundle: extension up to date (%s)\n' "${EXT_STAMP:0:12}"
  else
    rm -f "$EXT_STAMP_FILE"
    NEED_NPM_CI=0
    if [ ! -d extension/node_modules ]; then
      NEED_NPM_CI=1
    elif [ -n "$EXT_LOCK_STAMP" ] && { [ ! -f "$EXT_LOCK_STAMP_FILE" ] || [ "$(cat "$EXT_LOCK_STAMP_FILE")" != "$EXT_LOCK_STAMP" ]; }; then
      NEED_NPM_CI=1
    fi
    (
      cd extension
      if [ "$NEED_NPM_CI" = 1 ]; then
        rm -f node_modules/.zeus-lock.stamp
        npm ci --silent
      fi
      npm run -s build
    )
    if [ -n "$EXT_LOCK_STAMP" ] && [ -d extension/node_modules ]; then
      printf '%s\n' "$EXT_LOCK_STAMP" > "$EXT_LOCK_STAMP_FILE"
    fi
    if [ -n "$EXT_STAMP" ] && [ -d extension/node_modules ]; then
      printf '%s\n' "$EXT_STAMP" > "$EXT_STAMP_FILE"
    fi
  fi
else
  if [ ! -d extension/dist ] || [ -z "$(ls -A extension/dist 2>/dev/null)" ]; then
    echo "bundle: npm is required to build extension/dist (not found on PATH)." >&2
    exit 1
  fi
  echo "bundle: warning: npm not found on PATH; bundling existing extension/dist as-is." >&2
fi
mkdir -p "$APP/Contents/Resources/ChromeExtension"
cp extension/manifest.json "$APP/Contents/Resources/ChromeExtension/"
cp -R extension/dist extension/icons extension/popup.html "$APP/Contents/Resources/ChromeExtension/"

# Lean install: debug info and local symbols are not needed to run. Dynamic symbols stay, so behaviour is
# unchanged; dSYMs are never copied into the app. Done before signing, which seals the stripped files.
# ZEUS_KEEP_SYMBOLS=1 keeps them for a profiling build.
# ZEUS_POINTING_SYMBOLS=1 also keeps them and writes Zeus.app.dSYM beside the app for atos.
if [ "${ZEUS_POINTING_SYMBOLS:-0}" = 1 ]; then
  xcrun dsymutil "$APP/Contents/MacOS/Zeus" -o "$APP.dSYM"
  echo "Pointing symbols: local symbols kept in $APP/Contents/MacOS/Zeus; dSYM at $APP.dSYM"
elif [ "${ZEUS_KEEP_SYMBOLS:-0}" != 1 ]; then
  for bin in "$APP/Contents/MacOS/Zeus" "$APP/Contents/Helpers/"*; do
    xcrun strip -S -x "$bin"
  done
fi

for helper in "$APP/Contents/Helpers/"*; do
  codesign --force --options runtime "${TIMESTAMP_ARGS[@]}" ${KC_ARGS[@]+"${KC_ARGS[@]}"} --sign "$SIGN_IDENTITY" "$helper"
done
codesign --force --options runtime "${TIMESTAMP_ARGS[@]}" --entitlements Resources/Zeus.entitlements \
  ${KC_ARGS[@]+"${KC_ARGS[@]}"} --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
if [ "${RELEASE:-0}" = 1 ]; then scripts/verify-release-signature.sh "$APP"; fi

# Local identity only: macOS pins Keychain items made by a binary without a Team ID to its cdhash.
# Add this build's cdhashes (app and helpers) to the partition list of every com.zeus.app item in
# the zeus-dev keychain, using that keychain's own password: silent, and the login keychain is
# never touched. The last 16 builds stay trusted so worktrees can share the items.
if [ "$LOCAL_IDENTITY" = 1 ]; then
  HASHES="$HOME/.zeus-dev/codesign/cdhashes"
  touch "$HASHES"
  for bin in "$APP/Contents/MacOS/Zeus" "$APP/Contents/Helpers/"*; do
    codesign -dvvv "$bin" 2>&1 | awk -F= '/^CDHash=/{print "cdhash:"$2}' >> "$HASHES"
  done
  tail -n 16 "$HASHES" | awk '!seen[$0]++' > "$HASHES.tmp" && mv "$HASHES.tmp" "$HASHES"
  LIST="apple-tool:,apple:,$(paste -sd, "$HASHES")"
  PASS="$(cat "$DEV_PASS_FILE")"
  count=0
  while IFS= read -r acct; do
    [ -n "$acct" ] || continue
    security set-generic-password-partition-list -S "$LIST" -s com.zeus.app -a "$acct" -k "$PASS" "$DEV_KC" >/dev/null 2>&1 && count=$((count+1))
  done < <(security dump-keychain "$DEV_KC" 2>/dev/null | awk '/^keychain:/{a=""} /"acct"<blob>=/{a=$0; sub(/.*"acct"<blob>="/,"",a); sub(/"$/,"",a)} /"svce"<blob>="com.zeus.app"/{if(a!="")print a}' | sort -u)
  unset PASS
  echo "Keychain: this build trusted on $count com.zeus.app items in zeus-dev"
fi
echo "Built $APP"
