# SPDX-FileCopyrightText: 2026 Elan8
# SPDX-License-Identifier: MIT
"""Locate the Run42 release this repository pins in config/run42.json.

The release package holds the run42 executable and the Run42 SysML library (`run42-library/`, with the
`Run42Controller` LabWired mappings the verification scenarios use). Spec42 needs the library to check the model;
the verification scripts need the executable. Set RUN42 to use another run42 executable (a development build): its
library is the `run42-library` beside it or in a directory above it, as run42 itself finds it.
"""
from __future__ import annotations

import hashlib
import json
import os
import platform
import tarfile
import zipfile
from pathlib import Path

from _spec42 import REPO_ROOT, _cache_root, _download

CONFIG = REPO_ROOT / "config" / "run42.json"


def _platform() -> tuple[str, str, str]:
    system, machine = platform.system(), platform.machine().lower()
    if system == "Linux" and machine in ("x86_64", "amd64"):
        return "linux-x64", "tar.gz", "run42"
    if system == "Windows" and machine in ("x86_64", "amd64"):
        return "windows-x64", "zip", "run42.exe"
    raise SystemExit(f"Run42 is released for Linux x64 and Windows x64, not {system}/{machine}. Set RUN42.")


def _package() -> Path:
    """Download, check and unpack the pinned release once; return its directory."""
    config = json.loads(CONFIG.read_text(encoding="utf-8"))
    version, repository = config["version"], config["repository"].removesuffix(".git")
    tag, extension, _ = _platform()
    name = f"run42-{version}-{tag}"
    root = _cache_root().parent / "run42" / version
    package = root / name
    if package.is_dir():
        return package
    root.mkdir(parents=True, exist_ok=True)
    base = f"{repository}/releases/download/v{version}"
    archive = root / f"{name}.{extension}"
    sums = root / "SHA256SUMS.txt"
    print(f"downloading Run42 {version} from {base}", flush=True)
    _download(f"{base}/{archive.name}", archive)
    _download(f"{base}/SHA256SUMS.txt", sums)
    published = {line.split()[1]: line.split()[0] for line in sums.read_text(encoding="utf-8").splitlines()
                 if len(line.split()) == 2}
    if hashlib.sha256(archive.read_bytes()).hexdigest() != published.get(archive.name):
        archive.unlink()
        raise SystemExit(f"{archive.name} does not match the checksum the Run42 {version} release publishes")
    if extension == "zip":
        with zipfile.ZipFile(archive) as unpacked:
            unpacked.extractall(root)
    else:
        with tarfile.open(archive) as unpacked:
            unpacked.extractall(root, filter="data")
    archive.unlink()
    return package


def run42_executable() -> str:
    explicit = os.environ.get("RUN42")
    if explicit:
        return explicit
    return str(_package() / _platform()[2])


def run42_library() -> Path:
    """The Run42 SysML library of the executable `run42_executable` names."""
    explicit = os.environ.get("RUN42")
    directory = Path(explicit).resolve().parent if explicit else _package()
    for candidate in (directory, *directory.parents):
        if (candidate / "run42-library" / "Run42Controller.sysml").is_file():
            return candidate / "run42-library"
    raise SystemExit(f"No run42-library beside or above {directory}")
