"""Packaging path rules shared by the Linux gate and cross-platform path validation.

A receipt name is POSIX-relative. On Linux, `C:\\...` and `C:/...` are not
absolute, so the gate rejects drive, UNC, and backslash forms itself.
This module does not build, sign, notarize, or install Zeus.app.
"""
from __future__ import annotations

from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import tempfile

_DRIVE = re.compile(r"^[A-Za-z]:")


def receipt_relative(relative: str) -> str:
    if not isinstance(relative, str) or relative == "" or "\x00" in relative:
        raise ValueError("artifact path is missing")
    if "\\" in relative or relative.startswith("/") or _DRIVE.match(relative) or relative.startswith("//"):
        raise ValueError("artifact path escapes its receipt")
    if any(part in ("", ".", "..") for part in relative.split("/")):
        raise ValueError("artifact path escapes its receipt")
    path = PurePosixPath(relative)
    if path.is_absolute() or not path.parts or any(part in ("", ".", "..") for part in path.parts):
        raise ValueError("artifact path escapes its receipt")
    return relative


def stage_inside(parent: Path, stage: Path) -> bool:
    if not parent.is_dir() or parent.is_symlink() or not stage.is_dir() or stage.is_symlink():
        return False
    parent_resolved = parent.resolve()
    stage_resolved = stage.resolve()
    if parent_resolved == stage_resolved:
        return False
    try:
        relative = stage_resolved.relative_to(parent_resolved)
    except ValueError:
        return False
    return bool(relative.parts) and ".." not in relative.parts


def make_package_stage(build_root: Path) -> Path:
    build_root.mkdir(parents=True, exist_ok=True)
    if build_root.is_symlink():
        raise ValueError("package stage escaped the build directory")
    stage = Path(tempfile.mkdtemp(prefix=".zeus-package.", dir=build_root))
    if not stage_inside(build_root, stage) or not stage.name.startswith(".zeus-package."):
        raise ValueError("package stage escaped the build directory")
    marker = stage / "ZEUS-stage.txt"
    marker.write_text("stage\n")
    if marker.resolve().parent != stage.resolve():
        raise ValueError("package stage marker left the stage directory")
    return stage


def windows_stage_inside(parent: str, stage: str) -> bool:
    if not isinstance(parent, str) or not isinstance(stage, str) or parent == "" or stage == "":
        return False
    if "\x00" in parent or "\x00" in stage:
        return False
    for raw in (parent, stage):
        parts = re.split(r"[\\/]", raw)
        if any(part in (".", "..") for part in parts):
            return False
    parent_path = PureWindowsPath(parent)
    stage_path = PureWindowsPath(stage)
    if not parent_path.is_absolute() or not stage_path.is_absolute():
        return False
    if parent_path.drive.lower() != stage_path.drive.lower():
        return False
    if any(part in ("", ".", "..") for part in parent_path.parts + stage_path.parts):
        return False
    try:
        relative = stage_path.relative_to(parent_path)
    except ValueError:
        return False
    return bool(relative.parts) and relative.parts[0].startswith(".zeus-package.")
