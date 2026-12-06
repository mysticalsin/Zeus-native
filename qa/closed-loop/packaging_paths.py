"""Packaging path rules shared by the Linux gate and the Windows path smoke.

A receipt name is POSIX-relative. On Linux, `C:\\...` and `C:/...` are not
absolute, so the gate rejects drive, UNC, and backslash forms itself.
A package stage has to stay a real directory inside its parent on this machine.
This module does not build, sign, or notarize Zeus.app.
"""
from __future__ import annotations

from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import tempfile

_DRIVE = re.compile(r"^[A-Za-z]:")


def receipt_relative(relative: str) -> str:
    if not isinstance(relative, str) or relative == "" or "\x00" in relative:
        raise ValueError("artifact path is missing")
    if "\\" in relative or relative.startswith("/") or _DRIVE.match(relative):
        raise ValueError("artifact path escapes its receipt")
    path = PurePosixPath(relative)
    if path.is_absolute() or not path.parts or any(part in ("", ".", "..") for part in path.parts):
        raise ValueError("artifact path escapes its receipt")
    return relative


def staged_install_app(path: str) -> bool:
    if not isinstance(path, str) or path == "":
        return False
    text = path.replace("\\", "/")
    return ".zeus-install." in text and text.endswith("/Zeus.app")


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
    stage = Path(tempfile.mkdtemp(prefix=".zeus-package.", dir=build_root))
    if not stage_inside(build_root, stage):
        raise ValueError("package stage escaped the build directory")
    marker = stage / "ZEUS-stage.txt"
    marker.write_text("stage\n")
    if marker.resolve().parent != stage.resolve():
        raise ValueError("package stage marker left the stage directory")
    return stage


def windows_stage_inside(parent: str, stage: str) -> bool:
    if not isinstance(parent, str) or not isinstance(stage, str) or parent == "" or stage == "":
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
    return bool(relative.parts)


def packaging_script_problems(repo: Path) -> list[str]:
    problems = []
    package = (repo / "scripts/package.sh").read_text()
    install = (repo / "scripts/install.sh").read_text()
    if "mktemp -d build/.zeus-package." not in package:
        problems.append("package stage is not under build/.zeus-package")
    if 'mktemp -d "$DEST_PARENT/.zeus-install.' not in install:
        problems.append("install stage is not under the destination parent")
    for name, text in (("package.sh", package), ("install.sh", install)):
        if re.search(r"[A-Za-z]:[\\/]", text):
            problems.append(f"{name} contains a drive path")
        if "\\\\" in text:
            problems.append(f"{name} contains a UNC path")
    mock = (repo / "qa/release-scripts/test_release_scripts.py").read_text()
    if 'staged = args[-2].replace("\\\\", "/")' not in mock or ".zeus-install." not in mock:
        problems.append("install failure mock does not match a Windows-separated stage")
    return problems
