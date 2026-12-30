#!/usr/bin/env python3
"""Generate a VCC / ALCOM VPM repository (index.json + static landing page) for GitHub Pages."""

from __future__ import annotations

import argparse
import html
import json
import shutil
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from string import Template
from typing import Any

TEMPLATE_PATH = Path(__file__).with_name("vpm_page.html")


@dataclass(frozen=True)
class PageAssets:
    hero_src: str | None
    gif_src: str | None


@dataclass(frozen=True)
class RepoBuildContext:
    manifest: dict[str, Any]
    build_meta: dict[str, Any]
    base_url: str
    assets: PageAssets


def fetch_existing_index(index_url: str) -> dict[str, Any]:
    req = urllib.request.Request(index_url, headers={"User-Agent": "DarkRelativity-VPM-Builder/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"[info] Starting fresh VPM index (could not fetch {index_url}: {exc})", file=sys.stderr)
        return {}


def build_index_json(ctx: RepoBuildContext, existing: dict[str, Any]) -> dict[str, Any]:
    pkg_name = ctx.manifest["name"]
    version = ctx.manifest["version"]
    author_obj = ctx.manifest.get("author", {})
    author_name = author_obj.get("name", "etoile") if isinstance(author_obj, dict) else str(author_obj)

    index_url = f"{ctx.base_url}/index.json"
    zip_url = f"{ctx.base_url}/packages/{ctx.build_meta['vpm_zip']}"

    version_entry = dict(ctx.manifest)
    version_entry["url"] = zip_url
    version_entry["zipSHA256"] = ctx.build_meta["vpm_zip_sha256"]

    packages: dict[str, Any] = existing.get("packages", {}) if isinstance(existing, dict) else {}
    pkg_bucket = packages.get(pkg_name, {})
    versions = dict(pkg_bucket.get("versions", {}))
    versions[version] = version_entry
    packages[pkg_name] = {"versions": versions}

    return {
        "name": f"{ctx.manifest.get('displayName', pkg_name)} VPM Repository",
        "author": author_name,
        "url": index_url,
        "id": f"{pkg_name}.vpm",
        "packages": packages,
    }


def render_landing_page(ctx: RepoBuildContext) -> str:
    index_url = f"{ctx.base_url}/index.json"
    vcc_link = f"vcc://vpm/addRepo?url={urllib.parse.quote(index_url, safe='')}"
    hero_html = (
        f'<img class="hero-img" src="{ctx.assets.hero_src}" alt="DarkRelativity Black Hole in Lil Starship v2">'
        if ctx.assets.hero_src
        else ""
    )
    gif_html = (
        f'<img class="gif-img" src="{ctx.assets.gif_src}" alt="Real-time gravitational lensing orbit">'
        if ctx.assets.gif_src
        else ""
    )

    tmpl = Template(TEMPLATE_PATH.read_text(encoding="utf-8"))
    return tmpl.substitute(
        display_name=html.escape(ctx.manifest.get("displayName", ctx.manifest["name"])),
        pkg_name=html.escape(ctx.manifest["name"]),
        version=html.escape(ctx.manifest["version"]),
        description=html.escape(ctx.manifest.get("description", "")),
        unity_ver=html.escape(ctx.manifest.get("unity", "2022.3")),
        index_url=html.escape(index_url),
        vcc_link=vcc_link,
        upkg_href=f"packages/{urllib.parse.quote(ctx.build_meta['unitypackage'])}",
        zip_href=f"packages/{urllib.parse.quote(ctx.build_meta['vpm_zip'])}",
        hero_html=hero_html,
        gif_html=gif_html,
    )


def copy_site_media(root_dir: Path, media_out: Path) -> PageAssets:
    media_src = root_dir / "Documentation~" / "media"
    hero_src: str | None = None
    gif_src: str | None = None

    if (media_src / "hero_blackhole.png").is_file():
        shutil.copy2(media_src / "hero_blackhole.png", media_out / "hero_blackhole.png")
        hero_src = "media/hero_blackhole.png"
    if (media_src / "blackhole_orbit.gif").is_file():
        shutil.copy2(media_src / "blackhole_orbit.gif", media_out / "blackhole_orbit.gif")
        gif_src = "media/blackhole_orbit.gif"

    return PageAssets(hero_src=hero_src, gif_src=gif_src)


def main() -> int:
    parser = argparse.ArgumentParser(description="Build GitHub Pages VPM repository")
    parser.add_argument("--root", default=".", help="Package root directory")
    parser.add_argument("--dist", default="dist", help="Directory containing built packages")
    parser.add_argument("--out", default="_site", help="Output GitHub Pages directory")
    parser.add_argument("--base-url", required=True, help="Public GitHub Pages base URL")
    parser.add_argument("--merge-live", action="store_true", help="Merge existing versions from live index.json")
    args = parser.parse_args()

    root_dir = Path(args.root).resolve()
    dist_dir = Path(args.dist).resolve()
    out_dir = Path(args.out).resolve()
    base_url = args.base_url.rstrip("/")

    manifest = json.loads((root_dir / "package.json").read_text(encoding="utf-8"))
    build_meta = json.loads((dist_dir / "build-metadata.json").read_text(encoding="utf-8"))

    packages_dir = out_dir / "packages"
    media_out = out_dir / "media"
    packages_dir.mkdir(parents=True, exist_ok=True)
    media_out.mkdir(parents=True, exist_ok=True)

    shutil.copy2(dist_dir / build_meta["vpm_zip"], packages_dir / build_meta["vpm_zip"])
    shutil.copy2(dist_dir / build_meta["unitypackage"], packages_dir / build_meta["unitypackage"])

    assets = copy_site_media(root_dir, media_out)
    ctx = RepoBuildContext(manifest=manifest, build_meta=build_meta, base_url=base_url, assets=assets)

    existing = fetch_existing_index(f"{base_url}/index.json") if args.merge_live else {}
    index_data = build_index_json(ctx, existing)

    (out_dir / "index.json").write_text(json.dumps(index_data, indent=2) + "\n", encoding="utf-8")
    (out_dir / "index.html").write_text(render_landing_page(ctx), encoding="utf-8")
    (out_dir / ".nojekyll").write_text("", encoding="utf-8")

    print(f"Built VPM site in {out_dir} for {base_url}/index.json")
    return 0


if __name__ == "__main__":
    sys.exit(main())
