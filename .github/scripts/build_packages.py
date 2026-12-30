#!/usr/bin/env python3
"""Build and validate deterministic .unitypackage and VPM .zip archives."""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import sys
import tarfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

from unitypackage_validator import parse_meta_guid, validate_unitypackage

SKIP_DIRS = {
    ".git",
    ".github",
    ".agents",
    ".garde-fou-cache",
    "Library",
    "Temp",
    "Obj",
    "Logs",
    "UserSettings",
}

UNITYPKG_SKIP_FILES = {
    "garde-fou.toml",
    "garde.lock",
    "AGENTS.md",
    "lefthook.yml",
    "Taskfile.yml",
    "mise.toml",
    "package.json",
    "README.md",
}

VPM_SKIP_FILES = {
    "garde-fou.toml",
    "garde-fou.toml.meta",
    "garde.lock",
    "garde.lock.meta",
    "AGENTS.md",
    "AGENTS.md.meta",
    "lefthook.yml",
    "lefthook.yml.meta",
    "Taskfile.yml",
    "Taskfile.yml.meta",
    "mise.toml",
    "mise.toml.meta",
}


@dataclass(frozen=True)
class PackedAsset:
    guid: str
    pathname: str
    asset_path: Path
    meta_path: Path


@dataclass(frozen=True)
class CollectionResult:
    assets: list[PackedAsset]
    errors: list[str]


def is_skippable_dir(entry: Path) -> bool:
    name = entry.name
    return name in SKIP_DIRS or name.startswith(".") or name.endswith("~")


def iter_visible_files(directory: Path) -> list[Path]:
    collected: list[Path] = []
    for entry in sorted(directory.iterdir(), key=lambda p: p.name):
        if entry.is_dir():
            if not is_skippable_dir(entry):
                collected.extend(iter_visible_files(entry))
        elif entry.is_file() and not entry.name.startswith("."):
            collected.append(entry)
    return collected


def add_tar_bytes(tf: tarfile.TarFile, arcname: str, data: bytes) -> None:
    info = tarfile.TarInfo(name=arcname)
    info.size = len(data)
    info.mode = 0o644
    info.mtime = 0
    tf.addfile(info, io.BytesIO(data))


def inspect_asset_file(
    fpath: Path, root_dir: Path, prefix: str, seen_guids: dict[str, str]
) -> tuple[PackedAsset | None, str | None]:
    rel = fpath.relative_to(root_dir).as_posix()
    mpath = Path(f"{fpath}.meta")
    if not mpath.is_file():
        return None, f"missing-meta:{rel}"

    guid = parse_meta_guid(mpath)
    if not guid:
        return None, f"invalid-guid:{rel}.meta"
    if guid in seen_guids:
        return None, f"duplicate-guid:{guid}:{rel}:{seen_guids[guid]}"

    seen_guids[guid] = rel
    return PackedAsset(guid=guid, pathname=f"{prefix}/{rel}", asset_path=fpath, meta_path=mpath), None


def collect_unitypackage_assets(root_dir: Path, prefix: str) -> CollectionResult:
    assets: list[PackedAsset] = []
    errors: list[str] = []
    seen_guids: dict[str, str] = {}

    for fpath in iter_visible_files(root_dir):
        if fpath.name.endswith(".meta") or fpath.name in UNITYPKG_SKIP_FILES:
            continue
        asset, err = inspect_asset_file(fpath, root_dir, prefix, seen_guids)
        if err:
            errors.append(err)
        elif asset is not None:
            assets.append(asset)

    return CollectionResult(assets=assets, errors=errors)


def build_unitypackage(root_dir: Path, pkg_name: str, out_path: Path) -> int:
    result = collect_unitypackage_assets(root_dir, f"Assets/{pkg_name}")
    if result.errors or not result.assets:
        raise RuntimeError(f"UnityPackage collection failed: {result.errors or ['no-assets']}")

    with tarfile.open(out_path, "w:gz") as tf:
        for item in result.assets:
            add_tar_bytes(tf, f"{item.guid}/pathname", (item.pathname + "\n").encode("utf-8"))
            add_tar_bytes(tf, f"{item.guid}/asset.meta", item.meta_path.read_bytes())
            add_tar_bytes(tf, f"{item.guid}/asset", item.asset_path.read_bytes())

    val_errors = validate_unitypackage(out_path)
    if val_errors:
        raise RuntimeError(f"UnityPackage validation failed: {val_errors}")
    return len(result.assets)


def build_vpm_zip(root_dir: Path, out_path: Path) -> tuple[int, str]:
    file_count = 0
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for fpath in iter_visible_files(root_dir):
            if fpath.name in VPM_SKIP_FILES:
                continue
            rel = fpath.relative_to(root_dir).as_posix()
            info = zipfile.ZipInfo(filename=rel)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            zf.writestr(info, fpath.read_bytes())
            file_count += 1

    sha256 = hashlib.sha256(out_path.read_bytes()).hexdigest()
    return file_count, sha256


def main() -> int:
    parser = argparse.ArgumentParser(description="Build .unitypackage and VPM .zip archives")
    parser.add_argument("--root", default=".", help="Package root directory")
    parser.add_argument("--out", default="dist", help="Output directory")
    args = parser.parse_args()

    root_dir = Path(args.root).resolve()
    out_dir = Path(args.out).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    manifest = json.loads((root_dir / "package.json").read_text(encoding="utf-8"))
    pkg_name: str = manifest["name"]
    version: str = manifest["version"]

    unitypkg_path = out_dir / f"{pkg_name}-v{version}.unitypackage"
    vpm_zip_path = out_dir / f"{pkg_name}-{version}.zip"

    asset_count = build_unitypackage(root_dir, pkg_name, unitypkg_path)
    zip_count, zip_sha256 = build_vpm_zip(root_dir, vpm_zip_path)

    metadata = {
        "name": pkg_name,
        "version": version,
        "unitypackage": unitypkg_path.name,
        "unitypackage_assets": asset_count,
        "unitypackage_bytes": unitypkg_path.stat().st_size,
        "vpm_zip": vpm_zip_path.name,
        "vpm_zip_files": zip_count,
        "vpm_zip_bytes": vpm_zip_path.stat().st_size,
        "vpm_zip_sha256": zip_sha256,
    }
    (out_dir / "build-metadata.json").write_text(
        json.dumps(metadata, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps(metadata, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
