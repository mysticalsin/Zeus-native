#!/usr/bin/env python3
"""What the Windows validation package shares with the macOS app target.

The lists live in Sources/ZeusCore/ZeusPaths.swift. This module reads them so a
doc or a test cannot drift from the source the app target compiles.
"""

from __future__ import annotations

import re
from pathlib import Path


REPO = Path(__file__).resolve().parents[2]
PATHS = REPO / "Sources/ZeusCore/ZeusPaths.swift"
PACKAGE = REPO / "Package.swift"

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
    return problems
