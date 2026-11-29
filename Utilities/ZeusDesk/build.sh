#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Builds Zeus Desk, assembles the .app bundle, signs it and (with --install)
# installs it into /Applications.
#
# The bundle is staged in a temporary directory outside ~/Documents: folders synced
# by File Provider gain xattrs (com.apple.provenance etc.) that invalidate codesign.
set -euo pipefail
cd "$(dirname "$0")"

# The icon catalog and the bundle are staged in temp dirs; sweep both however
# the script ends.
ICON_TMP=""
STAGE_TMP=""

cleanup() {
    [[ -n "$ICON_TMP" ]] && rm -rf "$ICON_TMP"
    [[ -n "$STAGE_TMP" ]] && rm -rf "$STAGE_TMP"
    return 0
}
trap cleanup EXIT
# zsh runs the EXIT trap when the script is hung up, but not when it is
# interrupted or terminated; route those through exit so a Ctrl-C partway
# into the build sweeps like any other ending.
trap 'exit 1' INT TERM HUP

# Flags: --dev builds the local-only "Zeus Desk (Developer)" variant (its own
# bundle id, so it coexists with the official app); --install puts it in /Applications.
DEV=0
INSTALL=0
TEST=0
TEST_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --dev)     DEV=1 ;;
        --install) INSTALL=1 ;;
        --test)    TEST=1 ;;
        --test-suite=*) TEST=1; TEST_ARGS+=("--suite=${arg#*=}") ;;
        --list-tests) TEST=1; TEST_ARGS+=(--list) ;;
    esac
done

if (( DEV )); then
    APP_NAME="Zeus Desk (Developer)"
    EXECUTABLE="ZeusDeskDeveloper"
    APP_BUNDLE_ID="app.zeus.desk.dev"
    BUILD_VARIANT_FLAGS=(-D VORSSAINT_DEVELOPMENT)
    APP_OPTIMIZATION_FLAGS=(-Onone)
    BUILD_CONFIGURATION="debug"
else
    APP_NAME="Zeus Desk"
    EXECUTABLE="ZeusDesk"
    APP_BUNDLE_ID="app.zeus.desk"
    BUILD_VARIANT_FLAGS=()
    APP_OPTIMIZATION_FLAGS=(-O)
    BUILD_CONFIGURATION="release"
fi
FAN_HELPER_ID="$APP_BUNDLE_ID.fan-control"
# Now Playing is read through /usr/bin/perl loading this library; see
# Sources/NowPlayingAdapter. Staged under Contents/Frameworks, signed on its own.
NOW_PLAYING_ADAPTER_ID="$APP_BUNDLE_ID.now-playing"
NOW_PLAYING_ADAPTER="libZeusDeskNowPlaying.dylib"
TARGET="arm64-apple-macosx14.0"
ENTITLEMENTS="Resources/ZeusDesk.entitlements"
LEGACY_IDENTITY="Zeus Desk Local"

developer_id_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep 'Developer ID Application' \
        | head -1 \
        | sed -E 's/.*"(.*)".*/\1/' || true
}

# A find-identity listing also names certificates codesign then rejects (an
# expired one fails the build with errSecInternalComponent), and -v excludes
# every self-signed one; ask codesign itself with a throwaway copy of /bin/echo.
legacy_identity_installed() {
    local probe signed=1
    # A locked keychain still lists its identities but cannot sign with them,
    # and this one is locked after every reboot; unlock it before asking.
    security unlock-keychain -p vorssaint-signing \
        "$HOME/Library/Keychains/vorssaint-signing.keychain-db" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$probe" \
        >/dev/null 2>&1 && signed=0
    rm -f "$probe"
    return $signed
}

# Any build that lands in /Applications needs a stable signature, not just the
# Developer one: macOS ties Accessibility and Screen Recording grants to the
# exact binary hash, so an ad-hoc rebuild orphans them while System Settings
# keeps showing them as granted, and no new prompt ever appears. A plain
# --install strands them under the released bundle id, on the app the user
# actually relies on. When no identity is installed, create the stable local one
# up front instead of falling through to ad-hoc — setup-signing.sh is free,
# offline and idempotent. Gating on the install rather than the variant keeps
# this off CI, where neither ci.yml nor release.yml passes --install.
if (( DEV || INSTALL )) && [[ -z "$(developer_id_identity)" ]] \
    && ! legacy_identity_installed; then
    echo "▸ No signing identity installed; creating the stable local one…"
    if ! ./Tools/setup-signing.sh; then
        echo "  ⚠ Tools/setup-signing.sh failed; signing ad-hoc instead." >&2
        echo "    Accessibility and Screen Recording grants will not survive rebuilds:" >&2
        echo "    System Settings will show them as granted while the app is not trusted." >&2
        echo "    After fixing the identity, clear the stale grant once with:" >&2
        echo "      tccutil reset Accessibility $APP_BUNDLE_ID" >&2
    fi
fi

codesign_with_timestamp_retry() {
    local attempt
    for attempt in 1 2 3; do
        if /usr/bin/codesign "$@"; then
            return 0
        fi
        if (( attempt < 3 )); then
            echo "  Developer ID signing failed; retrying ($((attempt + 1))/3)"
            sleep "$attempt"
        fi
    done
    return 1
}

write_swift_output_file_map() {
    local output_file="$1"
    local object_dir="$2"
    shift 2
    local source artifact

    {
        print -r -- "{"
        print -r -- "  \"\": {"
        print -r -- "    \"swift-dependencies\": \"$object_dir/master.swiftdeps\""
        print -r -- "  }"
        for source in "$@"; do
            artifact="${source//\//__}"
            artifact="${artifact%.swift}"
            print -r -- ","
            print -r -- "  \"$source\": {"
            print -r -- "    \"object\": \"$object_dir/$artifact.o\","
            print -r -- "    \"swift-dependencies\": \"$object_dir/$artifact.swiftdeps\""
            print -r -- "  }"
        done
        print -r -- "}"
    } > "$output_file"
}

finalize_installed_bundle_after_child() {
    local bundle="$1"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
    local devid
    devid="$(developer_id_identity)"

    echo "▸ Finalizing installed signature…"
    sleep 3
    if [[ -n "$devid" ]]; then
        [[ -f "$helper" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$FAN_HELPER_ID" --sign "$devid" "$helper"
        [[ -f "$adapter" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$devid" "$adapter"
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$ENTITLEMENTS" --sign "$devid" "$bundle"
    elif legacy_identity_installed; then
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign "$LEGACY_IDENTITY" "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$LEGACY_IDENTITY" "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$bundle"
    else
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign - "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$adapter"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign - "$bundle"
    fi
    [[ -f "$helper" ]] && /usr/bin/codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && /usr/bin/codesign --verify --strict "$adapter"
    /usr/bin/codesign --verify --deep --strict "$bundle"
    echo "✓ Signature ready: $bundle"
}

if (( INSTALL && ! TEST )) && [[ "${VORSSAINT_INSTALL_CHILD:-0}" != "1" ]]; then
    VORSSAINT_INSTALL_CHILD=1 "$0" "$@"
    child_status=$?
    if (( child_status != 0 )); then
        exit "$child_status"
    fi
    finalize_installed_bundle_after_child "/Applications/$APP_NAME.app"
    exit 0
fi

# Prefer the macOS 26 SDK when present: the 27 SDK turns SwiftUI property wrappers
# into macros (SwiftUIMacros plugin) that the Command Line Tools cannot load yet.
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
if [[ -n "${DEVELOPER_DIR:-}" ]]; then
    SDK="$(xcrun --show-sdk-path)"
elif [[ -d "$PINNED_SDK" ]]; then
    SDK="$PINNED_SDK"
else
    SDK="$(xcrun --show-sdk-path)"
fi
SDK_COMPAT_FLAGS=()
VM_STATISTICS_COMPAT_FLAGS=(-I Sources/VMStatisticsCompat)
HID_EVENT_SYSTEM_FLAGS=(-I Sources/HIDEventSystem)
CORE_AUDIO_TAP_FLAGS=(-I Sources/CoreAudioTapCompat)
GIF_CODEC_FLAGS=(-I Sources/RecorderGIFCodec)
GIF_CODEC_OBJECTS=(build/objects/recorder-gif-codec/RecorderGIFCodec.o
                   build/objects/recorder-gif-codec/cgif_raw.o)
if [[ "$SDK" == "$PINNED_SDK" ]]; then
    # Swift 6.4 can read the SDK 26 interfaces when given their compiler version.
    SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend 6.3.2)
fi

# The defaults migrations under test need a real UserDefaults suite, and every
# suite leaves an empty plist in ~/Library/Preferences. The tests already clear
# the domains, but cfprefsd writes the emptied file back out around the time the
# process that owned it exits, so only a caller that outlives the run can remove
# them. `PreferenceNamespaceTests` scans every compiled Swift test file against
# these namespaces, which keeps this sweep complete without a second list.
discard_test_preferences() {
    local preferences="${1:-$HOME/Library/Preferences}" name attempt
    local survivors=0 quiet_passes=0
    # cfprefsd can recreate an emptied domain after the first removal. Require
    # two quiet checks, but keep a hard limit so persistent failures still fail CI.
    for attempt in {1..10}; do
        for name in "vorss.tests." "app.zeus.desk.tests."; do
            rm -f "$preferences"/$name*.plist(N)
        done
        rm -f "$preferences/metrics-tests.plist"
        sleep 0.2
        survivors=$(find "$preferences" -maxdepth 1 \
            \( -name "vorss.tests.*.plist" -o -name "app.zeus.desk.tests.*.plist" \
               -o -name "metrics-tests.plist" \) 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$survivors" == "0" ]]; then
            quiet_passes=$((quiet_passes + 1))
            if (( quiet_passes == 2 )); then return 0; fi
        else
            quiet_passes=0
        fi
    done
    echo "✗ test preferences did not settle in $preferences ($survivors remaining)" >&2
    return 1
}

# Standalone automated tests: pure contracts plus isolated disk, subprocess,
# keyboard-data and media fixtures. No application windows or device capture.
mkdir -p build/objects/recorder-gif-codec
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/RecorderGIFCodec.c -o "$GIF_CODEC_OBJECTS[1]"
xcrun clang -O3 -std=c99 -target "$TARGET" -isysroot "$SDK" \
    -c Sources/RecorderGIFCodec/vendor/cgif/cgif_raw.c -o "$GIF_CODEC_OBJECTS[2]"

if (( TEST )); then
    python3 Tests/generate_sources.py
    TEST_OBJECT_DIR="build/objects/tests"
    mkdir -p "$TEST_OBJECT_DIR"
    TEST_SOURCES=(
        Sources/Desk/Services/Media/MediaSupport.swift
        Sources/Desk/Core/QuitProtectionSupport.swift
        Sources/Desk/Core/QuitProtectionStrings.swift
        Sources/Desk/Core/Defaults.swift
        Sources/Desk/Core/NotchStrings.swift
        Sources/Desk/Core/NotchTourStrings.swift
        Sources/Desk/Core/NotchEditorStrings.swift
        Sources/Desk/UI/Settings/NotchSettingsTabRow.swift
        Sources/Desk/Core/NotchActivityStrings.swift
        Sources/Desk/Services/Notch/NotchTimerSupport.swift
        Sources/Desk/Services/Notch/NotchAppFullscreen.swift
        Sources/Desk/Services/Notch/NotchTimerAlert.swift
        Sources/Desk/UI/Notch/NotchIslandAlert.swift
        Sources/Desk/Services/Notch/NotchAccessorySupport.swift
        Sources/Desk/Services/Notch/NotchAccessoryConnectionMonitor.swift
        Sources/Desk/Services/QuickTools/CameraPreviewSupport.swift
        Sources/Desk/Core/NotchMusicExtrasStrings.swift
        Sources/Desk/Core/NotchClipboardSizeStrings.swift
        Sources/Desk/Services/Notch/NotchLyricsSupport.swift
        Sources/Desk/Services/Notch/NotchQueueSupport.swift
        Sources/Desk/Services/Notch/NotchPreferredPlayer.swift
        Sources/Desk/Core/NotchFilesStrings.swift
        Sources/Desk/Core/NotchWatchStrings.swift
        Sources/Desk/Services/Notch/NotchWatchSupport.swift
        Sources/Desk/Core/NotchMascotStrings.swift
        Sources/Desk/Services/Notch/NotchMascotSupport.swift
        Sources/Desk/Services/CommandBar/CommandBarDropletMotion.swift
        Sources/Desk/Services/Notch/NotchFileToolsSupport.swift
        Sources/Desk/Services/Notch/NotchDownloadSupport.swift
        Sources/Desk/Services/Notch/NotchDownloadProgressObserver.swift
        Sources/Desk/Core/NotchCalendarStrings.swift
        Sources/Desk/Core/NotchNotificationStrings.swift
        Sources/Desk/Core/NotchGestureStrings.swift
        Sources/Desk/Core/NotchAgentStrings.swift
        Sources/Desk/Core/CodexAccountStrings.swift
        Sources/Desk/Core/ClaudeAccountStrings.swift
        Sources/Desk/Services/Notch/NotchAgentSupport.swift
        Sources/Desk/Core/NotchLockScreenStrings.swift
        Sources/Desk/Services/Notch/NotchLockScreenSupport.swift
        Sources/Desk/Services/AgentUsage/AgentUsageModels.swift
        Sources/Desk/Services/AgentUsage/AgentPricing.swift
        Sources/Desk/Services/AgentUsage/AgentLogObject.swift
        Sources/Desk/Services/AgentUsage/AgentLogParser.swift
        Sources/Desk/Services/AgentUsage/Harness/AgentHarnessReader.swift
        Sources/Desk/Services/AgentUsage/Harness/ClaudeReader.swift
        Sources/Desk/Services/AgentUsage/Harness/CodexReader.swift
        Sources/Desk/Services/AgentUsage/Harness/OpenCodeReader.swift
        Sources/Desk/Services/AgentUsage/Harness/CopilotReader.swift
        Sources/Desk/Services/AgentUsage/Harness/CursorReader.swift
        Sources/Desk/Services/AgentUsage/Harness/CursorTranscriptAccess.swift
        Sources/Desk/Services/AgentUsage/AgentUsageSummary.swift
        Sources/Desk/Services/AgentUsage/AgentUsageStore.swift
        Sources/Desk/Services/AgentUsage/AgentUsageArchive.swift
        Sources/Desk/Services/AgentUsage/AgentClaudeAppUsage.swift
        Sources/Desk/Services/AgentUsage/AgentCLIConversation.swift
        Sources/Desk/Services/AgentUsage/AgentClaudeServer.swift
        Sources/Desk/Services/AgentUsage/ClaudeAccountProfile.swift
        Sources/Desk/Services/AgentUsage/AgentCodexServer.swift
        Sources/Desk/Services/AgentUsage/CodexAccountLimits.swift
        Sources/Desk/Services/AgentUsage/CodexProfileLimitsService.swift
        Sources/Desk/Services/AgentUsage/AgentOpenCodeReader.swift
        Sources/Desk/Services/Notch/NotchGestureSupport.swift
        Sources/Desk/Services/Notch/NotchSectionPaging.swift
        Sources/Desk/Services/Notch/NotchSliderEditing.swift
        Sources/Desk/Services/Notch/NotchNotificationSupport.swift
        Sources/Desk/Services/Notch/NotchNotificationReaderCore.swift
        Sources/Desk/Services/Notch/NotchCalendarSupport.swift
        Sources/Desk/Services/Notch/NotchKeepAwakeSupport.swift
        Sources/Desk/Services/Notch/NotchSupport.swift
        Sources/Desk/Services/Notch/NotchMenuBarSpace.swift
        Sources/Desk/Services/Notch/NotchAudioLevelSupport.swift
        Sources/Desk/Services/Notch/NotchVolumeKeyGate.swift
        Sources/Desk/Services/Notch/NotchMusicSupport.swift
        Sources/Desk/UI/Notch/NotchDecorativeClock.swift
        Sources/Desk/Services/Notch/NotchBrowserArtworkSupport.swift
        Sources/Desk/UI/Notch/NotchEqualizerBars.swift
        Sources/Desk/UI/Notch/NotchScrollEdgeFade.swift
        Sources/Desk/UI/Notch/NotchAgentComponents.swift
        Sources/Desk/UI/Notch/NotchAgentAnimationView.swift
        Sources/Desk/UI/WindowVisibilityReader.swift
        Sources/Desk/Services/Notch/NotchMusicAutomationSupport.swift
        Sources/Desk/Services/Notch/NotchMusicAutomation.swift
        Sources/Desk/Services/Notch/NotchPlaybackSource.swift
        Sources/Desk/Services/Notch/NotchPlaybackCommand.swift
        Sources/Desk/Services/Notch/NotchMusicCommandWriter.swift
        Sources/Desk/Core/FeatureCatalog.swift
        Sources/Desk/Core/FeaturePresets.swift
        Sources/Desk/Core/FeatureHubStrings.swift
        Sources/Desk/Core/MixerScreenSharingStrings.swift
        Sources/Desk/Core/ShortcutSettingsStrings.swift
        Sources/Desk/Core/SwitcherShortcutStrings.swift
        Sources/Desk/Core/SettingsBackupSupport.swift
        Sources/Desk/Core/BackupStrings.swift
        Sources/Desk/Core/SnippetStrings.swift
        Sources/Desk/Core/AlertSoundStrings.swift
        Sources/Desk/Core/BrightnessStrings.swift
        Sources/Desk/Core/MediaImageStrings.swift
        Sources/Desk/Core/QuickToggleStrings.swift
        Sources/Desk/Core/ScreenshotStrings.swift
        Sources/Desk/Core/RecentCaptureStrings.swift
        Sources/Desk/Core/RecorderStrings.swift
        Sources/Desk/Core/RecorderShareStrings.swift
        Sources/Desk/Core/CameraPreviewStrings.swift
        Sources/Desk/Core/WallpaperStrings.swift
        Sources/Desk/Services/Wallpaper/WallpaperSupport.swift
        Sources/Desk/UI/MenuPanel/WallpaperThumbnailView.swift
        Sources/Desk/Core/ScratchpadStrings.swift
        Sources/Desk/Core/FinderRenameStrings.swift
        Sources/Desk/Core/CommandBarStrings.swift
        Sources/Desk/Core/FeedbackStrings.swift
        Sources/Desk/Core/RadialMenuStrings.swift
        Sources/Desk/Core/MenuBarAppearanceStrings.swift
        Sources/Desk/Core/AppAppearance.swift
        Sources/Desk/Core/AppearanceStrings.swift
        Sources/Desk/Core/GeneralSettingsStrings.swift
        Sources/Desk/Core/SettingsPageStrings.swift
        Sources/Desk/Core/BatteryTimeStrings.swift
        Sources/Desk/Core/CPUCoreStrings.swift
        Sources/Desk/Core/MonitorLayoutStrings.swift
        Sources/Desk/Core/KeepAwakeStrings.swift
        Sources/Desk/Core/BluetoothSleepStrings.swift
        Sources/Desk/Core/PermissionGuideStrings.swift
        Sources/Desk/Core/FanControlStrings.swift
        Sources/Desk/Core/ConnectedDevicesStrings.swift
        Sources/Desk/Services/FanControl/FanControlSupport.swift
        Sources/Desk/Services/FanControl/FanControlResumeSupport.swift
        Sources/Desk/Services/Snippets/TextSnippetSupport.swift
        Sources/Desk/Services/RadialMenu/RadialMenuSupport.swift
        Sources/Desk/Services/QuickTools/ScratchpadSupport.swift
        Sources/Desk/Services/QuickTools/ScratchpadStore.swift
        Sources/Desk/Services/KillProcess/KillProcessSupport.swift
        Sources/Desk/Services/Recorder/RecorderSupport.swift
        Sources/Desk/Services/Recorder/RecorderSampleTiming.swift
        Sources/Desk/Services/Recorder/RecorderWriter.swift
        Sources/Desk/Services/Recorder/RecorderCaptureEngine.swift
        Sources/Desk/Core/RecorderExportStrings.swift
        Sources/Desk/Core/RecorderExportFormatStrings.swift
        Sources/Desk/Services/Recorder/RecorderComposer.swift
        Sources/Desk/Services/Recorder/RecorderComposerPlan.swift
        Sources/Desk/Services/Recorder/RecorderCursorSprite.swift
        Sources/Desk/Services/Recorder/RecorderTextRenderer.swift
        Sources/Desk/Services/Recorder/RecorderImageRenderer.swift
        Sources/Desk/Services/Recorder/RecorderExporter.swift
        Sources/Desk/Services/Recorder/RecorderGIFClipboard.swift
        Sources/Desk/Services/Recorder/RecorderGIFWriter.swift
        Sources/Desk/Services/Recorder/RecorderFastGIFWriter.swift
        Sources/Desk/Services/Recorder/RecorderGIFWorkspace.swift
        Sources/Desk/Services/Recorder/RecorderComposition.swift
        Sources/Desk/Services/Recorder/RecordingSharingSupport.swift
        Sources/Desk/Services/PrivateFileStore.swift
        Sources/Desk/Services/Recorder/RecorderTakeStore.swift
        Sources/Desk/Services/Recorder/RecorderPresetImageStore.swift
        Sources/Desk/Services/Recorder/RecorderMotion.swift
        Sources/Desk/Services/Recorder/RecorderPointerTrack.swift
        Sources/Desk/Services/Recorder/RecorderTypingTrack.swift
        Sources/Desk/Services/Recorder/RecorderTimeline.swift
        Sources/Desk/Services/Recorder/RecorderTextOverlay.swift
        Sources/Desk/Services/Recorder/RecorderImageOverlay.swift
        Sources/Desk/Services/Recorder/RecorderBlurRegion.swift
        Sources/Desk/Services/Recorder/RecorderEditDocument.swift
        Sources/Desk/Core/AppInfo.swift
        Sources/Desk/Core/GlobalShortcut.swift
        Sources/Desk/Core/SymbolicHotKeys.swift
        Sources/Desk/Services/SystemShortcutTakeoverSupport.swift
        Sources/Desk/Core/Localization.swift
        Sources/Desk/Core/Localizations/Strings+*.swift
        Sources/Desk/Core/FeatureStrings.swift
        Sources/Desk/Core/KillProcessStrings.swift
        Sources/Desk/Core/PortManagerStrings.swift
        Sources/Desk/Core/WhatsAppDownloadStrings.swift
        Sources/Desk/Core/WhatsAppOrganizerStrings.swift
        Sources/Desk/Core/ReleaseNotes.swift
        Sources/Desk/Core/ReleaseDigest.swift
        Sources/Desk/Core/ReleaseChangeAliases.swift
        Sources/Desk/Core/WhatsNewStrings.swift
        Sources/Desk/Core/URLCleaning.swift
        Sources/Desk/Services/URLCleanerLinkMetadata.swift
        Sources/Desk/Services/GeneralPasteboardAccess.swift
        Sources/Desk/Services/Clipboard/ClipboardHistoryWrite.swift
        Sources/Desk/Services/Audio/AirPlayRouteManager.swift
        Sources/Desk/Services/Audio/MixerRoutingSupport.swift
        Sources/Desk/Services/Audio/MusicLaunchSupport.swift
        Sources/Desk/Services/Bluetooth/BluetoothSleepSupport.swift
        Sources/Desk/UI/MenuPanel/MixerPercentNativeTextField.swift
        Sources/Desk/UI/MenuPanel/MixerAppDragSource.swift
        Sources/Desk/Services/Audio/BoostLimiter.swift
        Sources/Desk/Services/Audio/MixerRender.swift
        Sources/Desk/Services/Audio/PreciseVolumeRollerSupport.swift
        Sources/Desk/Services/DockPreview/DockPreviewSupport.swift
        Sources/Desk/Services/DockPreview/DockAutohideHold.swift
        Sources/Desk/Services/SpacesOrder/SpacesOrderHold.swift
        Sources/Desk/Services/Homebrew/HomebrewSupport.swift
        Sources/Desk/Services/Homebrew/HomebrewEnvironment.swift
        Sources/Desk/Services/Homebrew/HomebrewManager.swift
        Sources/Desk/UI/MenuPanel/PanelHomebrewFilterPicker.swift
        Sources/Desk/UI/HomebrewOperationStatusView.swift
        Sources/Desk/Services/AppUpdates/AppUpdatesSupport.swift
        Sources/Desk/Services/AppUpdates/AppUpdateFeedSupport.swift
        Sources/Desk/Core/AppUpdateStrings.swift
        Sources/Desk/Core/DiskImageInstallerStrings.swift
        Sources/Desk/Services/DiskImageInstaller/DiskImageInstallerSupport.swift
        Sources/Desk/UI/NonModalAlert.swift
        Sources/Desk/Services/Clipboard/ClipboardHistorySupport.swift
        Sources/Desk/Core/ColorValue.swift
        Sources/Desk/Services/Clipboard/ClipboardAutoClearSupport.swift
        Sources/Desk/Services/AutoQuit/AutoQuitSupport.swift
        Sources/Desk/Core/AutoQuitDockAppsStrings.swift
        Sources/Desk/Services/Shelf/ShelfSupport.swift
        Sources/Desk/Services/Shelf/ShelfFilePromiseTransfer.swift
        Sources/Desk/Core/ShelfPromiseDeliveryStrings.swift
        Sources/Desk/Services/Finder/FinderRenameSupport.swift
        Sources/Desk/Services/Update/UpdateInstallerSupport.swift
        Sources/Desk/Services/Update/UpdateServiceSupport.swift
        Sources/Desk/Services/InstalledApps.swift
        Sources/Desk/Services/LaunchAtLoginSupport.swift
        Sources/Desk/UI/Settings/SettingsSearchSupport.swift
        Sources/Desk/UI/Settings/SettingsSidebarSupport.swift
        Sources/Desk/UI/Settings/FeatureVisibilitySupport.swift
        Sources/Desk/UI/Onboarding/WhatsNewSupport.swift
        Sources/Desk/UI/Settings/SettingsWindow.swift
        Sources/Desk/Core/SettingsNavigationStrings.swift
        Sources/Desk/App/MenuBarSpacingSupport.swift
        Sources/Desk/App/MenuBarAllowanceSupport.swift
        Sources/Desk/App/ReopenRequestSupport.swift
        Sources/Desk/App/StatusItemAnchorSupport.swift
        Sources/Desk/Services/DockClick/DockClickSupport.swift
        Sources/Desk/Services/Finder/CutPasteProgressSupport.swift
        Sources/Desk/Services/Finder/CutPastePrivilegeSupport.swift
        Sources/Desk/Services/Finder/FinderPasteImageSupport.swift
        Sources/Desk/Services/MiddleClick/MiddleClickSupport.swift
        Sources/Desk/Services/MouseNavigation/MouseNavigationSupport.swift
        Sources/Desk/Services/MouseNavigation/MouseNavigationKeys.swift
        Sources/Desk/Services/MouseButtons/MouseButtonShortcutSupport.swift
        Sources/Desk/Services/MouseButtons/MouseSpacesGestureSupport.swift
        Sources/Desk/Services/MouseClickDebounce/MouseClickDebounceSupport.swift
        Sources/Desk/Services/MouseExceptions/MouseAppExceptionSupport.swift
        Sources/Desk/Services/MouseExceptions/MouseAppExceptions.swift
        Sources/Desk/Services/WindowServerSupport.swift
        Sources/Desk/Services/WindowMaximizerSupport.swift
        Sources/Desk/Core/MouseButtonStrings.swift
        Sources/Desk/Core/MouseClickDebounceStrings.swift
        Sources/Desk/Core/MouseExceptionStrings.swift
        Sources/Desk/Core/ClipboardIgnoredAppsStrings.swift
        Sources/Desk/Core/ClipboardRetentionStrings.swift
        Sources/Desk/Core/WindowLayoutIgnoredAppsStrings.swift
        Sources/Desk/Services/WindowLayout/WindowLayoutIgnoredApps.swift
        Sources/Desk/Core/WindowPreviewExclusionStrings.swift
        Sources/Desk/Core/WindowMaximizerExclusionStrings.swift
        Sources/Desk/Core/DiskExclusionStrings.swift
        Sources/Desk/Core/SwitcherAppRulesStrings.swift
        Sources/Desk/Services/QuickTools/QuickToolsSupport.swift
        Sources/Desk/Services/CommandBar/CommandBarSupport.swift
        Sources/Desk/Services/CommandBar/CommandBarPreferences.swift
        Sources/Desk/Services/CommandBar/CommandBarUnitCatalog.swift
        Sources/Desk/Services/CommandBar/CommandBarExpressions.swift
        Sources/Desk/Services/CommandBar/CommandBarCalculator.swift
        Sources/Desk/Services/CommandBar/CommandBarColors.swift
        Sources/Desk/Services/CommandBar/CommandBarEmoji.swift
        Sources/Desk/Services/CommandBar/CommandBarLinks.swift
        Sources/Desk/Services/CommandBar/CommandBarDates.swift
        Sources/Desk/Services/CommandBar/CommandBarRowShortcuts.swift
        Sources/Desk/Services/CommandBar/CommandBarSystemSettingsSupport.swift
        Sources/Desk/Services/CommandBar/CommandBarFileSearchSupport.swift
        Sources/Desk/Services/CommandBar/CommandBarQueryMemory.swift
        Sources/Desk/Services/SpotlightNamesSupport.swift
        Sources/Desk/Services/QuickTools/MicMuteSupport.swift
        Sources/Desk/Services/QuickTools/QuickTogglesSupport.swift
        Sources/Desk/Services/QuickTools/ScreenshotCapturePolicy.swift
        Sources/Desk/Services/QuickTools/ScreenshotSupport.swift
        Sources/Desk/Services/QuickTools/ScreenshotCanvasSupport.swift
        Sources/Desk/Services/QuickTools/ScreenshotImageImport.swift
        Sources/Desk/Services/Media/MediaImageProcessing.swift
        Sources/Desk/Services/QuickTools/ScreenshotImageFile.swift
        Sources/Desk/UI/Settings/ScreenCaptureToolPicker.swift
        Sources/Desk/UI/Settings/MonitorToken.swift
        Sources/Desk/Services/QuickTools/ScreenshotRenderer.swift
        Sources/Desk/Services/QuickTools/ScreenshotImageLayerRendering.swift
        Sources/Desk/Services/QuickTools/RecentCaptureStore.swift
        Sources/Desk/Services/QuickTools/ScreenshotSharingSupport.swift
        Sources/Desk/Services/QuickTools/WindowActivationPolicy.swift
        Sources/Desk/Services/KeyboardDebounce/KeyboardDebounceSupport.swift
        Sources/Desk/Services/SuperKey/SuperKeySupport.swift
        Sources/Desk/Services/SuperKey/SuperKeyMappingGuard.swift
        Sources/Desk/Core/SuperKeyStrings.swift
        Sources/Desk/Core/InputSourceSelection.swift
        Sources/Desk/Services/SessionActivity.swift
        Sources/Desk/Services/SessionActivitySupport.swift
        Sources/Desk/Services/EventTimestamp.swift
        Sources/Desk/Services/OwnKeyEvent.swift
        Sources/Desk/Services/ScrollWheelSupport.swift
        Sources/Desk/Services/HorizontalWheelScrolling.swift
        Sources/Desk/Services/SmoothScrollSupport.swift
        Sources/Desk/Services/MouseAcceleration/MouseAccelerationSupport.swift
        Sources/Desk/Services/FocusFollowsMouse/FocusFollowsMouseSupport.swift
        Sources/Desk/Services/AssistiveKeyboard.swift
        Sources/Desk/Services/Switcher/SwitcherModels.swift
        Sources/Desk/Services/Switcher/WindowServerCaptureQueue.swift
        Sources/Desk/Services/Switcher/SwitcherSupport.swift
        Sources/Desk/Services/Switcher/SwitcherExclusiveFullscreenWatch.swift
        Sources/Desk/Services/Switcher/SpaceHopSupport.swift
        Sources/Desk/Services/Switcher/WindowUseOrder.swift
        Sources/Desk/Services/Switcher/WindowEnumeratorAccessibilityPrefetch.swift
        Sources/Desk/Services/Metrics/MetricFormat.swift
        Sources/Desk/Services/Metrics/VMStatisticsDecoder.swift
        Sources/Desk/Services/KeepAwakeAutomationSupport.swift
        Sources/Desk/Services/SudoersSupport.swift
        Sources/Desk/Services/Metrics/BatteryTimeSupport.swift
        Sources/Desk/Services/Metrics/BatteryPowerSupport.swift
        Sources/Desk/Services/BoundedProcessRunner.swift
        Sources/Desk/Services/DetachedProcess.swift
        Sources/Desk/Services/ShellSupport.swift
        Sources/Desk/Services/PortManager/PortManagerSupport.swift
        Sources/Desk/Services/Metrics/NetworkProcessSupport.swift
        Sources/Desk/Services/Metrics/NetworkSampler.swift
        Sources/Desk/Services/Metrics/NetworkAddressService.swift
        Sources/Desk/Services/Metrics/SpeedTest.swift
        Sources/Desk/Services/Metrics/PeripheralBatterySampler.swift
        Sources/Desk/Services/Metrics/PeripheralBatterySupport.swift
        Sources/Desk/Services/Metrics/DiskSupport.swift
        Sources/Desk/Services/Metrics/MonitorSamplingPolicy.swift
        Sources/Desk/Services/Metrics/USBDeviceSampler.swift
        Sources/Desk/Services/Metrics/CPUCoreSampler.swift
        Sources/Desk/Services/Metrics/MaxCapacityProbe.swift
        Sources/Desk/Services/Metrics/TemperatureSensorSelector.swift
        Sources/Desk/Services/Metrics/SustainedAlertGate.swift
        Sources/Desk/Services/WindowLayout/WindowLayoutSupport.swift
        Sources/Desk/Services/WindowLayout/WindowStageManagerSupport.swift
        Sources/Desk/Core/WindowStageManagerStrings.swift
        Sources/Desk/Core/WindowEdgeSnapRestoreStrings.swift
        Sources/Desk/Services/WindowLayout/WindowGestureSupport.swift
        Sources/Desk/Core/WindowDirectionalStrings.swift
        Sources/Desk/Core/PointerDisplayStrings.swift
        Sources/Desk/Core/GraphScaleStrings.swift
        Sources/Desk/Core/NotchLowBatteryStrings.swift
        Sources/Desk/Services/CleaningMode/CleaningUnlockCounter.swift
        Sources/Desk/Services/CleaningMode/CleaningMouseReleaseGate.swift
        Sources/Desk/Services/Display/ExtraBrightnessSupport.swift
        Sources/Desk/Services/Display/BrightnessSupport.swift
        Sources/Desk/Services/Display/MonitorVolumeKeySettings.swift
        Sources/Desk/Services/Display/LidDimmingSupport.swift
        Sources/Desk/Services/Cleaner/CleanerSupport.swift
        Sources/Desk/Services/Cleaner/CleanerPolicy.swift
        Sources/Desk/Services/Cleaner/CleanerSchedule.swift
        Sources/Desk/Services/Uninstall/UninstallerSupport.swift
        Sources/Desk/Services/ManagedDownloads/WhatsAppDownloadSupport.swift
        Sources/Desk/Core/SecureInputSupport.swift
        Tests/*.swift
        build/generated-tests/*.swift
    )
    TEST_OUTPUT_FILE_MAP="$TEST_OBJECT_DIR/output-file-map.json"
    write_swift_output_file_map "$TEST_OUTPUT_FILE_MAP" "$TEST_OBJECT_DIR" "${TEST_SOURCES[@]}"
    echo "▸ Building & running tests against $(basename "$SDK")…"
    swiftc -Onone -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
        -module-name Zeus DeskTests -output-file-map "$TEST_OUTPUT_FILE_MAP" \
        -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
        "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
        "${TEST_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o build/metrics-tests
    test_status=0
    ./build/metrics-tests "${TEST_ARGS[@]}" || test_status=$?
    if (( ${#TEST_ARGS} == 0 )); then
        ./Tests/PreferenceCleanupTests.sh || test_status=1
        ./Tests/UninstallSpacesTests.sh || test_status=1
        ./Tests/DeveloperInstallIsolationTests.sh || test_status=1
    fi
    discard_test_preferences || test_status=1
    exit $test_status
fi

echo "▸ Compiling ($BUILD_CONFIGURATION) against $(basename "$SDK")…"
APP_SOURCES=(Sources/Desk/**/*.swift)
if (( ! DEV )); then
    # A release starts from an empty build directory, so nothing an earlier
    # build left behind (an old icon catalog, a staged bundle) can reach it.
    # Only the compiler's incremental records stay: they rebuild whatever
    # changed since, and a fresh checkout has none.
    find build -mindepth 1 -maxdepth 1 ! -name objects -exec rm -rf {} + 2>/dev/null || true
fi
APP_OBJECT_DIR="build/objects/$EXECUTABLE"
mkdir -p build "$APP_OBJECT_DIR"
APP_OUTPUT_FILE_MAP="$APP_OBJECT_DIR/output-file-map.json"
write_swift_output_file_map "$APP_OUTPUT_FILE_MAP" "$APP_OBJECT_DIR" "${APP_SOURCES[@]}"
# Without -j the driver compiles one file at a time, and without batch mode
# each file's compiler parses the whole module again: a clean release took a
# quarter of an hour. Batches share that work and run on every core, and the
# optimization stays per file, as before.
swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -incremental -enable-batch-mode -j "$(sysctl -n hw.logicalcpu)" \
    -output-file-map "$APP_OUTPUT_FILE_MAP" \
    -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" \
    "${CORE_AUDIO_TAP_FLAGS[@]}" "${GIF_CODEC_FLAGS[@]}" \
    "${BUILD_VARIANT_FLAGS[@]}" \
    "${APP_SOURCES[@]}" "${GIF_CODEC_OBJECTS[@]}" -o "build/$EXECUTABLE"
xcrun dyld_info -imports "build/$EXECUTABLE" | awk -f Tests/AudioTapImports.awk

echo "▸ Compiling protected fan helper…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    Sources/Desk/Services/FanControl/FanControlSupport.swift \
    Sources/Desk/Services/FanControl/FanControlXPC.swift \
    Sources/Desk/Services/SystemMonitor/SMCClient.swift \
    Sources/Desk/Services/Metrics/TemperatureSensorSelector.swift \
    Sources/Desk/Services/FanControl/FanControlHardware.swift \
    Sources/FanControlHelper/main.swift \
    -o "build/$FAN_HELPER_ID"
"build/$FAN_HELPER_ID" --selftest

echo "▸ Compiling Now Playing adapter…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" -emit-library \
    -module-name Zeus DeskNowPlaying \
    Sources/NowPlayingAdapter/NowPlayingAdapter.swift \
    Sources/NowPlayingAdapter/NowPlayingQueue.swift \
    Sources/NowPlayingAdapter/NowPlayingSelection.swift \
    Sources/Desk/Services/Notch/NotchPlaybackSource.swift \
    Sources/Desk/Services/Notch/NotchPlaybackCommand.swift \
    -o "build/$NOW_PLAYING_ADAPTER"

echo "▸ Generating app icon…"
# Use the same pinned SDK as the app build: the default MacOSX.sdk may be 27,
# whose Command Line Tools copy is missing Foundation headers MakeIcon needs.
swift -sdk "$SDK" Tools/MakeIcon.swift build/AppIcon.iconset
xattr -c -r build/AppIcon.iconset build/AppIcon.icns build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png 2>/dev/null || true
ACTOOL_BIN="$(xcrun --find actool 2>/dev/null || true)"
ICON_TMP="$(mktemp -d)"
ADAPTIVE_SKIP=""
if [[ -z "$ACTOOL_BIN" ]]; then
    ADAPTIVE_SKIP="actool not found (adaptive icons need Xcode 26+)"
else
    echo "▸ Compiling adaptive icon catalog…"
    # actool crashes on File Provider-synced paths, so compile a local copy.
    ditto "Resources/Brand/AppIcon.icon" "$ICON_TMP/AppIcon.icon"
    # Xcode 27 beta actool requires the --compile target directory to already exist.
    mkdir -p "$ICON_TMP/catalog"
    if "$ACTOOL_BIN" "$ICON_TMP/AppIcon.icon" \
            --compile "$ICON_TMP/catalog" \
            --app-icon AppIcon \
            --platform macosx \
            --target-device mac \
            --minimum-deployment-target 14.0 \
            --enable-on-demand-resources NO \
            --output-partial-info-plist "$ICON_TMP/partial-info.plist" \
            >"$ICON_TMP/actool.log" 2>&1 && [[ -s "$ICON_TMP/catalog/Assets.car" ]]; then
        mv "$ICON_TMP/catalog/Assets.car" build/Assets.car
    else
        ADAPTIVE_SKIP="actool could not compile the catalog"
    fi
fi
if [[ -n "$ADAPTIVE_SKIP" ]]; then
    cp "$ICON_TMP/actool.log" build/actool-failure.log 2>/dev/null || true
    echo "  adaptive icon skipped: $ADAPTIVE_SKIP (Dock falls back to AppIcon.icns)"
fi
echo "▸ Assembling and signing bundle…"
STAGE_TMP="$(mktemp -d)"
STAGE="$STAGE_TMP/$APP_NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" \
    "$STAGE/Contents/Library/LaunchDaemons" "$STAGE/Contents/Library/LaunchServices"
cp "build/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
cp "build/$FAN_HELPER_ID" "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID"
mkdir -p "$STAGE/Contents/Frameworks"
cp "build/$NOW_PLAYING_ADAPTER" "$STAGE/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
cp Resources/now-playing.pl "$STAGE/Contents/Resources/now-playing.pl"
cp Resources/agent-prices.json "$STAGE/Contents/Resources/agent-prices.json"
cp Resources/app.zeus.desk.fan-control.plist \
    "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
cp CHANGELOG.md "$STAGE/Contents/Resources/CHANGELOG.md"
for lproj in Resources/*.lproj(N); do
    cp -R "$lproj" "$STAGE/Contents/Resources/"
done
if (( DEV )); then
    # A distinct identity so the Developer build installs and runs next to the
    # official app, with its own permissions, preferences and login item.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE" "$STAGE/Contents/Info.plist"
    FAN_PLIST="$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
    /usr/libexec/PlistBuddy -c "Set :Label $FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Set :BundleProgram Contents/Library/LaunchServices/$FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :MachServices:app.zeus.desk.fan-control" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Add :MachServices:$FAN_HELPER_ID bool true" "$FAN_PLIST"
    # Stamp the source commit + build time so the running dev app shows (in About)
    # exactly which code it was compiled from. Lets you verify it matches HEAD before
    # testing, instead of unknowingly running a stale build. Dev-only; never shipped.
    SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    [[ -n "$(git status --porcelain 2>/dev/null)" ]] && SHA="$SHA-dirty"
    /usr/libexec/PlistBuddy -c "Add :Zeus DeskBuildCommit string '$SHA · $(date '+%Y-%m-%d %H:%M')'" "$STAGE/Contents/Info.plist"
    echo "  stamped dev build: $SHA"
fi
FAN_HELPER_VERSION="$(
    export LC_ALL=C
    /usr/bin/shasum -a 256 \
        "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID" \
        "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist" \
        | /usr/bin/awk '{print $1}' | /usr/bin/shasum -a 256 \
        | /usr/bin/awk '{print $1}'
)"
/usr/libexec/PlistBuddy -c "Add :Zeus DeskFanControlHelperVersion string '$FAN_HELPER_VERSION'" \
    "$STAGE/Contents/Info.plist"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
cp build/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
cp Sources/RecorderGIFCodec/vendor/cgif/LICENSE "$STAGE/Contents/Resources/cgif-LICENSE.txt"
cp build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png "$STAGE/Contents/Resources/"
if [[ -f build/Assets.car ]]; then
    cp build/Assets.car "$STAGE/Contents/Resources/Assets.car"
fi
if [[ -d Resources/Gifs ]]; then
    mkdir -p "$STAGE/Contents/Resources/Gifs"
    cp Resources/Gifs/*.gif "$STAGE/Contents/Resources/Gifs/"
fi
if ! cmp -s Resources/Gifs/highlights-notch.gif "$STAGE/Contents/Resources/Gifs/highlights-notch.gif"; then
    echo "Dynamic Island tour GIF is missing or differs from the bundled copy" >&2
    exit 1
fi
if [[ -d Resources/Images ]]; then
    mkdir -p "$STAGE/Contents/Resources/Images"
    cp Resources/Images/* "$STAGE/Contents/Resources/Images/"
fi
xattr -c -r "$STAGE" 2>/dev/null || true

# Signing, in order of preference:
#   1. Developer ID Application — the real, Apple-issued identity used for
#      notarized releases. Signed with the hardened runtime (required for
#      notarization), the app's entitlements and a secure timestamp. Gives a
#      stable, team-based designated requirement, so permissions persist across
#      updates AND Gatekeeper shows no "unverified developer" warning.
#   2. "Zeus Desk Utils Signing" — the legacy stable self-signed identity, kept
#      as a fallback so contributors without a Developer ID still get a constant
#      designated requirement across their local builds.
#   3. Ad-hoc — fresh clone with no identity at all.
DEVID="$(developer_id_identity)"
codesign_app() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$ENTITLEMENTS" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --sign - "$target"
    fi
}

codesign_fan_helper() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$FAN_HELPER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" --sign - "$target"
    fi
}

codesign_now_playing_adapter() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$target"
    fi
}

sign_bundle() {
    local bundle="$1"
    local executable="$bundle/Contents/MacOS/$EXECUTABLE"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"

    if [[ -n "$DEVID" ]]; then
        echo "  signing with Developer ID (hardened runtime): $DEVID"
    elif legacy_identity_installed; then
        echo "  signing with legacy self-signed identity: $LEGACY_IDENTITY"
    else
        echo "  signing ad-hoc (no identity installed — run Tools/setup-signing.sh)"
    fi
    [[ -f "$helper" ]] && codesign_fan_helper "$helper"
    [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
    codesign_app "$bundle"

    # If local filesystem metadata invalidates the first signature, sign once
    # more. The installed Developer bundle is signed again after the final copy.
    if ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        echo "  re-signing after filesystem metadata settled"
        xattr -c -r "$bundle" 2>/dev/null || true
        [[ -f "$helper" ]] && codesign_fan_helper "$helper"
        [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
        codesign_app "$bundle"
    fi
    [[ -f "$executable" ]] && codesign --verify --strict "$executable"
    [[ -f "$helper" ]] && codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && codesign --verify --strict "$adapter"
    codesign --verify --deep --strict "$bundle"
}

sign_installed_bundle() {
    local bundle="$1"
    wait_for_install_metadata "$bundle"
    sign_bundle "$bundle"
}

sign_bundle "$STAGE"

process_is_running() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pgrep -f "/Contents/MacOS/$proc" >/dev/null 2>&1
    else
        pgrep -x "$proc" >/dev/null 2>&1
    fi
}

stop_process() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pkill -f "/Contents/MacOS/$proc" 2>/dev/null || true
    else
        pkill -x "$proc" 2>/dev/null || true
    fi
    for _ in {1..50}; do
        if ! process_is_running "$proc"; then
            return 0
        fi
        sleep 0.1
    done
    echo "✗ $proc is still running — quit it and retry" >&2
    return 1
}

wait_for_install_metadata() {
    local bundle="$1"
    local missing
    for _ in {1..50}; do
        missing=0
        while IFS= read -r file; do
            if ! xattr -p com.apple.provenance "$file" >/dev/null 2>&1; then
                missing=1
                break
            fi
        done < <(find "$bundle/Contents" -type f ! -path "*/_CodeSignature/*")
        if (( missing == 0 )); then
            return 0
        fi
        sleep 0.1
    done
}

# Installed development builds only need the copy in /Applications. Retaining
# another app in each checkout pollutes application search with stale builds.
if (( DEV )); then
    for old_bundle in "build/stage/$APP_NAME.app" "build/stage.noindex/$APP_NAME.app"; do
        if [[ -d "$old_bundle" ]]; then
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
                -u "$PWD/$old_bundle" >/dev/null 2>&1 || true
            rm -rf "$old_bundle"
        fi
    done
fi

if (( !DEV || !INSTALL )); then
    STAGE_DIRECTORY="build/stage"
    (( DEV )) && STAGE_DIRECTORY="build/stage.noindex"
    mkdir -p "$STAGE_DIRECTORY"
    BUILD_STAGE="$STAGE_DIRECTORY/$APP_NAME.app"
    rm -rf "$BUILD_STAGE"
    ditto --noextattr --noqtn "$STAGE" "$BUILD_STAGE"
    xattr -c -r "$BUILD_STAGE" 2>/dev/null || true
    if ! codesign --verify --deep --strict "$BUILD_STAGE" >/dev/null 2>&1; then
        if xattr -lr "$BUILD_STAGE" 2>/dev/null | grep -Eq 'com\.apple\.(FinderInfo|ResourceFork|provenance|fileprovider)'; then
            echo "  staging copy has local filesystem metadata; temp bundle was verified"
        else
            codesign --verify --deep --strict "$BUILD_STAGE"
        fi
    fi
    echo "✓ Bundle ready: $BUILD_STAGE"
fi

if (( INSTALL )); then
    echo "▸ Installing into /Applications…"
    stop_process "$EXECUTABLE"
    # Only an official install replaces the pre-rename official apps. The
    # Developer variant must coexist with them just as it does with Zeus Desk.
    if (( ! DEV )); then
        for legacy in "Vorss:Vorss" "Zeus Desk Utils:Zeus DeskUtils"; do
            name="${legacy%%:*}"; proc="${legacy##*:}"
            if [[ -d "/Applications/$name.app" ]]; then
                stop_process "$proc"
                rm -rf "/Applications/$name.app"
                echo "  (legacy $name.app removed)"
            fi
        done
    fi
    INSTALL_DEST="/Applications/$APP_NAME.app"
    rm -rf "$INSTALL_DEST"
    ditto --noextattr --noqtn "$STAGE" "$INSTALL_DEST"
    sign_installed_bundle "$INSTALL_DEST"
    echo "✓ Installed: $INSTALL_DEST"
fi
