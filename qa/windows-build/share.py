#!/usr/bin/env python3
"""What the Windows validation package shares with the macOS app target.

The lists live in Sources/ZeusCore/ZeusPaths.swift. This module reads them so a
doc or a test cannot drift from the source the app target compiles.

Packaging share limits live beside those names. A Windows path smoke does not
sign, notarize, or replace the macOS app and feature-map jobs.
"""

from __future__ import annotations

import re
from pathlib import Path


REPO = Path(__file__).resolve().parents[2]
PATHS = REPO / "Sources/ZeusCore/ZeusPaths.swift"
PACKAGE = REPO / "Package.swift"
WORKFLOW = REPO / ".github/workflows/build.yml"
DOC = REPO / "docs/WINDOWS-BUILD.md"

# Pinned installer. swift-actions/setup-swift@v2 reports that version "6.2" is
# not available on windows-latest.
SWIFT_ACTION = "compnerd/gha-setup-swift@57fe462cd3c7b05ae8fcff79b00719312e305257"

# Imports that keep a portable group off the Windows build. The windows-path
# group is the only group the Windows recipe prepares.
BLOCKING_IMPORTS = (
    "Darwin",
    "Glibc",
    "CoreGraphics",
    "AppKit",
    "SwiftUI",
    "IOKit",
    "Network",
    "AVFoundation",
    "CryptoKit",
    "Accelerate",
    "ObjectiveC",
    "CoreAudio",
    "Quartz",
    "ApplicationServices",
    "FoundationNetworking",
    "WinSDK",
)

# Packaging evidence the Windows job does not share with the Mac release path.
PACKAGING_NOT_SHARED = (
    "Developer ID signature",
    "notarization",
    "staple",
    "Gatekeeper assessment",
    "Zeus.app bundle",
    "S06.2 native release fixture",
    "S06.3 device proof",
)


def _array_strings(name: str) -> list[str]:
    text = PATHS.read_text()
    match = re.search(rf"public static let {name} = \[(.*?)\]", text, re.S)
    if match is None:
        raise ValueError(f"missing {name} in ZeusPaths.swift")
    return re.findall(r'"([^"\\]*)"', match.group(1))


def _string_constants() -> dict[str, str]:
    return dict(re.findall(r'public static let (\w+) = "([^"\\]*)"', PATHS.read_text()))


def mac_os_only_markers() -> list[str]:
    return _array_strings("macOSOnlyMarkers")


def shared_interior_names() -> list[str]:
    text = PATHS.read_text()
    match = re.search(r"public static let sharedInteriorNames = \[(.*?)\]", text, re.S)
    if match is None:
        raise ValueError("missing sharedInteriorNames in ZeusPaths.swift")
    constants = _string_constants()
    names = [constants[token] for token in re.findall(r"\b([A-Za-z_]\w*)\b", match.group(1))]
    if not names or any(name not in constants.values() for name in names):
        raise ValueError("shared interior names did not resolve to string constants")
    return names


def shared_source() -> str:
    text = PATHS.read_text()
    match = re.search(r'public static let sharedSource = "([^"]+)"', text)
    if match is None:
        raise ValueError("missing sharedSource")
    return match.group(1)


def production_package_text() -> str:
    return PACKAGE.read_text()


def blocking_imports(source_text: str) -> list[str]:
    found = []
    for name in BLOCKING_IMPORTS:
        if re.search(rf"^\s*import\s+{name}\b", source_text, re.M):
            found.append(name)
    return found


def windows_package_rejects(package_text: str, copied_sources: list[str]) -> list[str]:
    """Reasons this generated package is not the macOS app target. Empty means it stayed inside the slice."""
    problems = []
    if 'platforms: [.macOS("14.2")]' in package_text:
        problems.append("Windows manifest still lists the macOS deployment floor")
    if '.executable(name: "Zeus"' in package_text:
        problems.append("Windows manifest declares the macOS app executable")
    for marker in mac_os_only_markers():
        if marker.startswith("Sources/") or marker[:1].isupper():
            if marker in package_text:
                problems.append(f"Windows manifest names {marker}")
    for source in copied_sources:
        if source == "Sources/Zeus" or source.startswith("Sources/Zeus/"):
            problems.append(f"Windows package copied the app target: {source}")
        if source.startswith("Sources/ZeusFling/") or source.startswith("Sources/ZeusObjCGuard/"):
            problems.append(f"Windows package copied an Apple-only target: {source}")
        if source.startswith("Sources/ZeusWhisperKit/") or source.startswith("Sources/CZeusVisual/"):
            problems.append(f"Windows package copied an Apple-only target: {source}")
        text = (REPO / source).read_text() if (REPO / source).is_file() else ""
        for name in blocking_imports(text):
            problems.append(f"{source} imports {name}")
    return problems


def windows_job_text() -> str:
    workflow = WORKFLOW.read_text()
    marker = "  windows-support:\n"
    if marker not in workflow:
        raise ValueError("build.yml has no windows-support job")
    return workflow.split(marker, 1)[1].split("\n  required-checks:", 1)[0]


def windows_workflow_problems() -> list[str]:
    """Reasons the Windows job would sit on a Mac runner or cancel a tip-exact Mac job."""
    workflow = WORKFLOW.read_text()
    job = windows_job_text()
    problems = []
    if "cancel-in-progress: false" not in workflow:
        problems.append("workflow can cancel an in-progress run")
    if "cancel-in-progress: true" in workflow:
        problems.append("workflow sets cancel-in-progress true")
    if workflow.count("runs-on: macos-15") != 2:
        problems.append("macOS runner count changed; app and feature-map are the tip-exact Mac jobs")
    if "runs-on: windows-latest" not in job:
        problems.append("windows-support is not on windows-latest")
    if "runs-on: macos-15" in job:
        problems.append("windows-support uses a macOS runner")
    if "\n    needs:" in job:
        problems.append("windows-support waits on another job")
    if "ref: ${{ github.sha }}" not in job:
        problems.append("windows-support does not check out github.sha")
    if "test_packaging_paths.py" not in job:
        problems.append("windows-support does not run the packaging path smoke")
    if "qa/windows-build/run.py" not in job:
        problems.append("windows-support does not run the support-path package")
    if re.search(r"uses:\s*swift-actions/setup-swift\b", workflow):
        problems.append("workflow uses swift-actions/setup-swift, which has no Windows 6.2")
    if SWIFT_ACTION not in job:
        problems.append("windows-support does not pin the swift.org Windows installer")
    if "swift-version: swift-6.2.4-release" not in job or "swift-build: 6.2.4-RELEASE" not in job:
        problems.append("windows-support does not request Swift 6.2.4")
    if "  mac-path:" in workflow:
        problems.append("a separate mac-path job would queue beside the tip-exact Mac jobs")
    needs = re.search(r"^    needs: \[(.+)\]$", workflow.split("  required-checks:\n", 1)[1], re.M)
    if needs is None or "windows-support" not in {part.strip() for part in needs.group(1).split(",")}:
        problems.append("required-checks does not wait for windows-support")
    return problems


def document_problems() -> list[str]:
    text = DOC.read_text()
    problems = []
    required = (
        "f808aa660e778c5aecc8c0e64328ca9e9a8651ea",
        "tip-exact PASS",
        "Soft digests are void",
        "754",
        "separate program",
        "Library/Application Support/Zeus",
        "%APPDATA%\\Zeus",
        "windows-latest",
        "macos-15",
        "Developer ID",
        "notarization",
        "Gatekeeper",
        "S06.2",
        "S06.3",
        "drive",
        "UNC",
    )
    for phrase in required:
        if phrase not in text:
            problems.append(f"WINDOWS-BUILD.md is missing {phrase}")
    if "tip_exact_pass: true" in text or "tip-exact PASS of `f808aa66`" in text and "does not record" not in text:
        problems.append("WINDOWS-BUILD.md records a tip-exact PASS")
    if "does not record a tip-exact PASS" not in text:
        problems.append("WINDOWS-BUILD.md does not keep the tip-exact PASS withheld")
    return problems
