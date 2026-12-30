"""Validate generated .unitypackage tar.gz archives."""

from __future__ import annotations

import re
import tarfile
from pathlib import Path

GUID_RE = re.compile(r"^guid:\s*([0-9a-f]{32})\s*$", re.MULTILINE)
GUID_DIR_RE = re.compile(r"^[0-9a-f]{32}$")


def parse_meta_guid(meta_path: Path) -> str | None:
    match = GUID_RE.search(meta_path.read_text(encoding="utf-8", errors="replace"))
    return match.group(1) if match else None


def record_tar_member(
    tf: tarfile.TarFile,
    member: tarfile.TarInfo,
    entries: dict[str, dict[str, str | None]],
) -> str | None:
    if not member.isfile():
        return None
    parts = member.name.lstrip("./").split("/", 1)
    if len(parts) != 2:
        return None

    guid_dir, leaf = parts
    if not GUID_DIR_RE.fullmatch(guid_dir):
        return f"invalid-guid-dir:{guid_dir}"

    stream = tf.extractfile(member)
    if stream is None:
        return None

    text = stream.read().decode("utf-8", errors="replace")
    bucket = entries.setdefault(guid_dir, {})
    if leaf == "pathname":
        bucket["pathname"] = text.splitlines()[0].strip() if text else ""
    elif leaf == "asset.meta":
        match = GUID_RE.search(text)
        bucket["meta_guid"] = match.group(1) if match else None
    return None


def validate_tar_entries(entries: dict[str, dict[str, str | None]]) -> list[str]:
    if not entries:
        return ["empty-archive"]

    errs: list[str] = []
    seen_paths: set[str] = set()
    for guid_dir, entry in entries.items():
        pathname = entry.get("pathname") or ""
        if not pathname or pathname.startswith("/") or ".." in pathname.split("/"):
            errs.append(f"unsafe-pathname:{guid_dir}:{pathname}")
        elif pathname in seen_paths:
            errs.append(f"duplicate-pathname:{pathname}")
        else:
            seen_paths.add(pathname)
        if entry.get("meta_guid") != guid_dir:
            errs.append(f"guid-mismatch:{guid_dir}")
    return errs


def validate_unitypackage(pkg_path: Path) -> list[str]:
    entries: dict[str, dict[str, str | None]] = {}
    errs: list[str] = []
    with tarfile.open(pkg_path, "r:gz") as tf:
        for member in tf.getmembers():
            err = record_tar_member(tf, member, entries)
            if err:
                errs.append(err)
    return errs + validate_tar_entries(entries)
