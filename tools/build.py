#!/usr/bin/env python3
"""Build, validate, install, and package ForeverFX from JSON configs and assets."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
CONFIG_DIR = ROOT / "config"
ASSETS_DIR = ROOT / "assets"
SRC_DIR = ROOT / "src"
BUILD_ROOT = ROOT / "build"
CACHE_DIR = BUILD_ROOT / ".cache"
DIST_DIR = ROOT / "dist"

VALID_SPOTS = {"crit", "hurt", "tank", "kill"}
VALID_OUTLINES = {"NONE", "OUTLINE", "THICKOUTLINE", "MONOCHROME", ""}
VALID_CHANNELS = {"Master", "SFX", "Dialog", "Ambience"}
VALID_MODES = {"levels", "direct"}
VALID_TANK_USE = {"both", "dodge", "parry"}
AUDIO_EXTS = {".ogg", ".mp3", ".wav", ".flac", ".m4a"}
FONT_EXTS = {".ttf", ".otf"}
ACTION_ORDER = ["crit", "small", "hurt", "kill", "dodge", "death", "milestone", "streak"]


class ValidationError(Exception):
    pass


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise ValidationError(f"Missing required JSON file: {path}") from exc
    except json.JSONDecodeError as exc:
        raise ValidationError(f"Invalid JSON in {path}: {exc}") from exc


def validate_color(val: Any, ctx: str) -> None:
    if val is None:
        return
    if not isinstance(val, list) or len(val) not in (3, 4):
        raise ValidationError(f"{ctx}: color must be a 3- or 4-element RGB(A) list")
    for i, c in enumerate(val):
        if not isinstance(c, (int, float)) or c < 0.0 or c > 1.0:
            raise ValidationError(f"{ctx}: color[{i}] must be a number in [0, 1], got {c!r}")


def validate_config(force_direct: bool = False) -> tuple[dict, dict, list[dict], list[str]]:
    errors: list[str] = []

    addon = load_json(CONFIG_DIR / "addon.json")
    for req in ("name", "title", "version", "interface", "slashCommand", "savedVariables"):
        if not addon.get(req):
            errors.append(f"config/addon.json: missing required field '{req}'")

    name = str(addon.get("name", ""))
    if not re.match(r"^[A-Za-z][A-Za-z0-9_]*$", name):
        errors.append(f"config/addon.json: 'name' must be alphanumeric/underscore starting with a letter, got {name!r}")

    slash = str(addon.get("slashCommand", ""))
    if not slash.startswith("/") or len(slash) < 2 or " " in slash:
        errors.append(f"config/addon.json: 'slashCommand' must look like '/ffx', got {slash!r}")

    validate_color(addon.get("accentColor"), "config/addon.json accentColor")

    audio_cfg = addon.setdefault("audio", {})
    mode = "direct" if force_direct else audio_cfg.get("mode", "levels")
    if mode not in VALID_MODES:
        errors.append(f"config/addon.json: audio.mode must be 'levels' or 'direct', got {mode!r}")
    audio_cfg["effectiveMode"] = mode

    vol_step = int(audio_cfg.get("volumeStep", 20))
    if vol_step <= 0 or 100 % vol_step != 0:
        errors.append(f"config/addon.json: audio.volumeStep must evenly divide 100, got {vol_step}")

    channel = audio_cfg.get("channel", "Master")
    if channel not in VALID_CHANNELS:
        errors.append(f"config/addon.json: audio.channel must be one of {sorted(VALID_CHANNELS)}, got {channel!r}")

    # Fonts
    fonts_cfg = load_json(CONFIG_DIR / "fonts.json")
    fonts_list: list[dict] = list(fonts_cfg.get("fonts", []))
    known_font_ids = {f["id"] for f in fonts_list if "id" in f}

    fonts_dir = ASSETS_DIR / "fonts"
    if fonts_cfg.get("autoDiscoverFolder", True) and fonts_dir.exists():
        for fp in sorted(fonts_dir.iterdir()):
            if fp.is_file() and fp.suffix.lower() in FONT_EXTS:
                fid = re.sub(r"[^a-z0-9_]+", "_", fp.stem.lower()).strip("_") or "custom"
                if fid in known_font_ids:
                    # Update path to custom asset if user overrode a built-in id
                    for item in fonts_list:
                        if item["id"] == fid:
                            item["path"] = f"Interface\\AddOns\\{name}\\fonts\\{fp.name}"
                            item["assetFile"] = fp.name
                else:
                    known_font_ids.add(fid)
                    fonts_list.append({
                        "id": fid,
                        "label": fp.stem,
                        "path": f"Interface\\AddOns\\{name}\\fonts\\{fp.name}",
                        "assetFile": fp.name,
                    })

    # Icon texture check
    icon_name = str(addon.get("iconTexture", "Icon"))
    icon_file = icon_name if icon_name.lower().endswith(".tga") else f"{icon_name}.tga"
    if not (ASSETS_DIR / "textures" / icon_file).exists():
        errors.append(f"config/addon.json: iconTexture '{icon_file}' not found in assets/textures/")

    # Packs
    packs_dir = CONFIG_DIR / "packs"
    if not packs_dir.exists():
        errors.append("Missing config/packs directory")
        packs_dir_items: list[Path] = []
    else:
        packs_dir_items = sorted([p for p in packs_dir.iterdir() if p.is_dir()])

    # Order packs by explicit packOrder if provided, else defaultPack first then alphabetical
    pack_order = addon.get("packOrder")
    if isinstance(pack_order, list) and pack_order:
        order_map = {str(pid): idx for idx, pid in enumerate(pack_order)}
        packs_dir_items.sort(key=lambda p: (order_map.get(p.name, len(order_map)), p.name))
    else:
        default_pack = str(addon.get("defaultPack") or "default")
        packs_dir_items.sort(key=lambda p: (0 if p.name == default_pack else 1, p.name))

    packs: list[dict] = []
    seen_pack_ids: set[str] = set()
    used_textures: set[str] = {icon_file}

    for pdir in packs_dir_items:
        pjson = pdir / "pack.json"
        if not pjson.exists():
            continue
        pack_data = load_json(pjson)
        pid = pack_data.get("id") or pdir.name
        if pid in seen_pack_ids:
            errors.append(f"Duplicate pack id '{pid}' in {pjson}")
            continue
        seen_pack_ids.add(pid)
        pack_data["id"] = pid
        pack_data.setdefault("label", pid.title())
        pack_data.setdefault("includeInMix", True)
        validate_color(pack_data.get("accentColor"), f"{pjson} accentColor")

        group_ids = {g["id"] for g in pack_data.get("groups", []) if "id" in g}

        actions_dir = pdir / "actions"
        actions: dict[str, dict] = {}
        if actions_dir.exists():
            action_files = sorted(actions_dir.glob("*.json"))
            # Order known actions first
            action_files.sort(key=lambda f: (ACTION_ORDER.index(f.stem) if f.stem in ACTION_ORDER else 99, f.stem))
            for af in action_files:
                aid = af.stem
                act = load_json(af)
                spot = act.get("spot", "crit")
                if spot not in VALID_SPOTS:
                    errors.append(f"{af}: invalid spot {spot!r} (expected one of {sorted(VALID_SPOTS)})")

                style = act.get("style") or {}
                if style:
                    fref = style.get("font")
                    if fref and fref not in known_font_ids:
                        errors.append(f"{af}: style.font {fref!r} is not in fonts.json or assets/fonts/")
                    outline = style.get("outline", "THICKOUTLINE")
                    if outline not in VALID_OUTLINES:
                        errors.append(f"{af}: invalid style.outline {outline!r}")
                    validate_color(style.get("color"), f"{af} style.color")
                    validate_color(style.get("shadowColor"), f"{af} style.shadowColor")
                    for tex_key in ("icon", "accentIcon"):
                        tval = style.get(tex_key)
                        if tval:
                            tpath = ASSETS_DIR / "textures" / tval
                            if not tpath.exists():
                                errors.append(f"{af}: style.{tex_key} '{tval}' missing in assets/textures/")
                            else:
                                used_textures.add(tval)

                sprite = act.get("sprite")
                if sprite:
                    spath = ASSETS_DIR / "textures" / sprite
                    if not spath.exists():
                        errors.append(f"{af}: sprite '{sprite}' missing in assets/textures/")
                    else:
                        used_textures.add(sprite)

                # Resolve clips + auto-discovery
                declared_clips = list(act.get("clips", []))
                seen_files: set[str] = set()
                resolved_clips: list[dict] = []
                sound_action_dir = ASSETS_DIR / "sounds" / pid / aid

                for idx, clip in enumerate(declared_clips):
                    cfile = clip.get("file")
                    if not cfile:
                        errors.append(f"{af}: clip[{idx}] missing 'file'")
                        continue
                    cpath = sound_action_dir / cfile
                    if not cpath.exists():
                        errors.append(f"{af}: clip file '{cpath}' does not exist")
                        continue
                    if clip.get("group") and clip["group"] not in group_ids:
                        errors.append(f"{af}: clip '{cfile}' references unknown group '{clip['group']}'")
                    if clip.get("mode") and clip["mode"] not in VALID_MODES:
                        errors.append(f"{af}: clip '{cfile}' has invalid mode {clip['mode']!r}")
                    if clip.get("tankUse") and clip["tankUse"] not in VALID_TANK_USE:
                        errors.append(f"{af}: clip '{cfile}' has invalid tankUse {clip['tankUse']!r}")
                    validate_color(clip.get("color"), f"{af} clip '{cfile}' color")
                    seen_files.add(cfile.lower())
                    resolved = dict(clip)
                    resolved["_srcPath"] = str(cpath)
                    resolved_clips.append(resolved)

                if act.get("autoDiscoverFolder", True) and sound_action_dir.exists():
                    for sf in sorted(sound_action_dir.iterdir()):
                        if sf.is_file() and sf.suffix.lower() in AUDIO_EXTS and sf.name.lower() not in seen_files:
                            seen_files.add(sf.name.lower())
                            stem_label = re.sub(r"[-_]+", " ", sf.stem).strip().title()
                            resolved_clips.append({
                                "file": sf.name,
                                "label": stem_label,
                                "enabledByDefault": True,
                                "_srcPath": str(sf),
                            })

                act["clips"] = resolved_clips
                actions[aid] = act

        pack_data["actions"] = actions
        packs.append(pack_data)

    if not packs:
        errors.append("No packs found in config/packs/")

    if errors:
        raise ValidationError("\n".join(f"  - {e}" for e in errors))

    return addon, {"autoDiscoverFolder": fonts_cfg.get("autoDiscoverFolder", True), "fonts": fonts_list}, packs, sorted(used_textures)


def find_ffmpeg() -> str | None:
    return shutil.which("ffmpeg")


def measure_peak_db(ffmpeg: str, src: Path) -> float:
    res = subprocess.run(
        [ffmpeg, "-hide_banner", "-i", str(src), "-af", "volumedetect", "-f", "null", "-"],
        capture_output=True,
        text=True,
        check=False,
    )
    match = re.search(r"max_volume:\s*([-\d.]+|inf|-inf)\s*dB", res.stderr, re.IGNORECASE)
    if not match:
        return 0.0
    raw = match.group(1).lower()
    if raw in ("-inf", "inf"):
        return -60.0
    return float(raw)


def render_audio_clip(
    ffmpeg: str | None,
    src: Path,
    pack_id: str,
    action_id: str,
    clip_mode: str,
    audio_cfg: dict,
    addon_name: str,
    out_addon_dir: Path,
) -> tuple[str, bool]:
    """Process one clip into out_addon_dir and return (wow_path, has_levels)."""
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    st = src.stat()

    if clip_mode == "direct":
        dest_dir = out_addon_dir / "sounds" / pack_id / "direct" / action_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        if src.suffix.lower() in (".ogg", ".mp3"):
            out_name = src.name
            shutil.copy2(src, dest_dir / out_name)
        else:
            if not ffmpeg:
                raise ValidationError(f"ffmpeg required to convert {src} to .ogg in direct mode")
            out_name = f"{src.stem}.ogg"
            q = int(audio_cfg.get("oggQuality", 4))
            key = hashlib.sha256(f"direct|{src}|{st.st_mtime_ns}|{st.st_size}|{q}".encode()).hexdigest()[:16]
            cached = CACHE_DIR / f"{key}.ogg"
            if not cached.exists():
                subprocess.run(
                    [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-i", str(src), "-c:a", "libvorbis", "-q:a", str(q), str(cached)],
                    check=True,
                )
            shutil.copy2(cached, dest_dir / out_name)
        wow_path = f"Interface\\AddOns\\{addon_name}\\sounds\\{pack_id}\\direct\\{action_id}\\{out_name}"
        return wow_path, False

    # levels mode
    if not ffmpeg:
        raise ValidationError("ffmpeg is required for audio.mode='levels'. Install ffmpeg or run with --direct.")

    vol_step = int(audio_cfg.get("volumeStep", 20))
    norm_peak = float(audio_cfg.get("normalizePeakDb", -2.0))
    q = int(audio_cfg.get("oggQuality", 4))
    levels = list(range(vol_step, 101, vol_step))

    key_sig = f"levels|{src}|{st.st_mtime_ns}|{st.st_size}|{norm_peak}|{q}|{vol_step}"
    clip_hash = hashlib.sha256(key_sig.encode()).hexdigest()[:16]

    missing_cached = any(not (CACHE_DIR / f"{clip_hash}_{vol}.ogg").exists() for vol in levels)
    if missing_cached:
        max_vol = measure_peak_db(ffmpeg, src)
        base_gain = norm_peak - max_vol
        # Guard against boosting dead silence excessively
        base_gain = max(-30.0, min(24.0, base_gain))
        for vol in levels:
            level_db = 20.0 * math.log10(vol / 100.0)
            total_gain = base_gain + level_db
            cached = CACHE_DIR / f"{clip_hash}_{vol}.ogg"
            subprocess.run(
                [
                    ffmpeg,
                    "-y",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-i",
                    str(src),
                    "-af",
                    f"volume={total_gain:.3f}dB",
                    "-c:a",
                    "libvorbis",
                    "-q:a",
                    str(q),
                    str(cached),
                ],
                check=True,
            )

    out_name = f"{src.stem}.ogg"
    for vol in levels:
        dest_dir = out_addon_dir / "sounds" / pack_id / str(vol) / action_id
        dest_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(CACHE_DIR / f"{clip_hash}_{vol}.ogg", dest_dir / out_name)

    wow_path = f"Interface\\AddOns\\{addon_name}\\sounds\\{pack_id}\\%d\\{action_id}\\{out_name}"
    return wow_path, True


def lua_escape(s: str) -> str:
    return (
        s.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )


def to_lua(val: Any, indent: int = 0) -> str:
    pad = "\t" * indent
    next_pad = "\t" * (indent + 1)
    if val is None:
        return "nil"
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        if isinstance(val, float) and val.is_integer():
            return f"{int(val)}.0"
        return repr(val)
    if isinstance(val, str):
        return f'"{lua_escape(val)}"'
    if isinstance(val, list):
        if not val:
            return "{}"
        if all(isinstance(x, (int, float, str, bool)) for x in val) and len(val) <= 6:
            inner = ", ".join(to_lua(x, 0) for x in val)
            return "{ " + inner + " }"
        items = [f"{next_pad}{to_lua(x, indent + 1)}," for x in val]
        return "{\n" + "\n".join(items) + f"\n{pad}}}"
    if isinstance(val, dict):
        if not val:
            return "{}"
        lines: list[str] = []
        for k, v in val.items():
            if v is None:
                continue
            if re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", str(k)):
                k_lua = str(k)
            else:
                k_lua = f'["{lua_escape(str(k))}"]'
            lines.append(f"{next_pad}{k_lua} = {to_lua(v, indent + 1)},")
        if not lines:
            return "{}"
        return "{\n" + "\n".join(lines) + f"\n{pad}}}"
    raise TypeError(f"Unsupported type for Lua serialization: {type(val)}")


def build_manifest(addon: dict, fonts_cfg: dict, packs: list[dict], out_addon_dir: Path, ffmpeg: str | None) -> None:
    addon_name = addon["name"]
    audio_cfg = addon["audio"]
    effective_mode = audio_cfg["effectiveMode"]

    manifest_packs: list[dict] = []
    any_has_levels = False

    for pack in packs:
        pid = pack["id"]
        manifest_actions: dict[str, dict] = {}
        for aid, act in pack["actions"].items():
            act_copy = {
                k: v
                for k, v in act.items()
                if k not in ("clips", "autoDiscoverFolder")
            }
            if "style" in act_copy and isinstance(act_copy["style"], dict):
                style = dict(act_copy["style"])
                for tex_key in ("icon", "accentIcon"):
                    if style.get(tex_key):
                        style[tex_key] = f"Interface\\AddOns\\{addon_name}\\textures\\{style[tex_key]}"
                act_copy["style"] = style
            if act_copy.get("sprite"):
                act_copy["sprite"] = f"Interface\\AddOns\\{addon_name}\\textures\\{act_copy['sprite']}"

            manifest_clips: list[dict] = []
            for clip in act.get("clips", []):
                src_path = Path(clip["_srcPath"])
                clip_mode = clip.get("mode") or effective_mode
                wow_path, has_levels = render_audio_clip(
                    ffmpeg=ffmpeg,
                    src=src_path,
                    pack_id=pid,
                    action_id=aid,
                    clip_mode=clip_mode,
                    audio_cfg=audio_cfg,
                    addon_name=addon_name,
                    out_addon_dir=out_addon_dir,
                )
                if has_levels:
                    any_has_levels = True
                mc: dict[str, Any] = {
                    "id": f"{pid}:{aid}:{src_path.stem}",
                    "file": clip["file"],
                    "label": clip.get("label") or re.sub(r"[-_]+", " ", src_path.stem).strip().title(),
                    "path": wow_path,
                    "hasLevels": has_levels,
                    "enabledByDefault": clip.get("enabledByDefault", True),
                }
                for opt in ("caption", "color", "group", "tankUse"):
                    if clip.get(opt) is not None:
                        mc[opt] = clip[opt]
                manifest_clips.append(mc)

            act_copy["clips"] = manifest_clips
            manifest_actions[aid] = act_copy

        manifest_packs.append({
            "id": pid,
            "label": pack.get("label", pid),
            "description": pack.get("description", ""),
            "includeInMix": pack.get("includeInMix", True),
            "accentColor": pack.get("accentColor") or addon.get("accentColor") or [1.0, 0.78, 0.25],
            "groups": pack.get("groups", []),
            "actions": manifest_actions,
        })

    manifest = {
        "meta": {
            "name": addon["name"],
            "title": addon["title"],
            "notes": addon["notes"],
            "author": addon["author"],
            "version": addon["version"],
            "interface": addon["interface"],
            "slashCommand": addon["slashCommand"],
            "savedVariables": addon["savedVariables"],
            "accentColor": addon.get("accentColor", [1.0, 0.78, 0.25]),
            "iconTexture": f"Interface\\AddOns\\{addon_name}\\{Path(addon.get('iconTexture', 'Icon')).stem}",
        },
        "audio": {
            "mode": effective_mode,
            "hasLevels": any_has_levels,
            "volumeStep": int(audio_cfg.get("volumeStep", 20)),
            "defaultVolume": int(audio_cfg.get("defaultVolume", 60)),
            "channel": audio_cfg.get("channel", "Master"),
        },
        "fonts": [
            {"id": f["id"], "label": f["label"], "path": f["path"]}
            for f in fonts_cfg["fonts"]
        ],
        "packs": manifest_packs,
    }

    data_dir = out_addon_dir / "Data"
    data_dir.mkdir(parents=True, exist_ok=True)
    lua_body = (
        "-- Auto-generated by tools/build.py. Do not edit by hand; edit config/ instead.\n"
        "local _, ns = ...;\n"
        f"ns.MANIFEST = {to_lua(manifest, 0)};\n"
    )
    (data_dir / "Manifest.lua").write_text(lua_body, encoding="utf-8")


def write_toc(addon: dict, out_addon_dir: Path) -> None:
    name = addon["name"]
    icon_stem = Path(addon.get("iconTexture", "Icon")).stem
    lines = [
        f"## Interface: {addon['interface']}",
        f"## Title: {addon['title']}",
        f"## Notes: {addon['notes']}",
        f"## Author: {addon['author']}",
        f"## Version: {addon['version']}",
        f"## IconTexture: Interface\\AddOns\\{name}\\{icon_stem}",
        f"## SavedVariables: {addon['savedVariables']}",
        f"## X-License: {addon.get('license', 'MIT')}",
    ]
    if addon.get("curseProjectId"):
        lines.append(f"## X-Curse-Project-ID: {addon['curseProjectId']}")
    if addon.get("wagoId"):
        lines.append(f"## X-Wago-ID: {addon['wagoId']}")
    if addon.get("wowiId"):
        lines.append(f"## X-WoWI-ID: {addon['wowiId']}")

    lines.extend([
        "",
        "Data\\Manifest.lua",
        "Core.lua",
        "Popups.lua",
        "Streak.lua",
        "Counter.lua",
        "Placer.lua",
        "Preview.lua",
        "Options.lua",
    ])
    (out_addon_dir / f"{name}.toc").write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_pkgmeta(addon: dict, out_addon_dir: Path) -> None:
    content = (
        f"package-as: {addon['name']}\n"
        "enable-nolib-creation: no\n"
        "ignore:\n"
        "  - .pkgmeta\n"
    )
    (out_addon_dir / ".pkgmeta").write_text(content, encoding="utf-8")


def copy_assets_and_src(addon: dict, fonts_cfg: dict, used_textures: list[str], out_addon_dir: Path) -> None:
    # Icon at addon root
    icon_name = str(addon.get("iconTexture", "Icon"))
    icon_file = icon_name if icon_name.lower().endswith(".tga") else f"{icon_name}.tga"
    shutil.copy2(ASSETS_DIR / "textures" / icon_file, out_addon_dir / icon_file)

    # Textures
    tex_out = out_addon_dir / "textures"
    tex_out.mkdir(parents=True, exist_ok=True)
    for tex in used_textures:
        shutil.copy2(ASSETS_DIR / "textures" / tex, tex_out / tex)

    # Custom fonts and their license files (e.g. OFL-*.txt)
    font_files = [f["assetFile"] for f in fonts_cfg["fonts"] if f.get("assetFile")]
    fonts_src_dir = ASSETS_DIR / "fonts"
    license_files = [
        p.name for p in sorted(fonts_src_dir.iterdir())
        if p.is_file() and (p.name.upper().startswith("OFL") or "LICENSE" in p.name.upper())
    ] if fonts_src_dir.exists() else []
    if font_files:
        fonts_out = out_addon_dir / "fonts"
        fonts_out.mkdir(parents=True, exist_ok=True)
        for ff in font_files:
            shutil.copy2(fonts_src_dir / ff, fonts_out / ff)
        for lf in license_files:
            shutil.copy2(fonts_src_dir / lf, fonts_out / lf)

    # Lua source files
    for src_file in sorted(SRC_DIR.glob("*.lua")):
        shutil.copy2(src_file, out_addon_dir / src_file.name)

    # Docs / license
    for doc in ("LICENSE", "CHANGELOG.md"):
        if (ROOT / doc).exists():
            shutil.copy2(ROOT / doc, out_addon_dir / doc)


def package_zip(addon: dict, out_addon_dir: Path) -> Path:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    addon_name = addon["name"]
    version = addon["version"]
    zip_path = DIST_DIR / f"{addon_name}-{version}.zip"
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for file_path in sorted(out_addon_dir.rglob("*")):
            if file_path.is_file():
                arcname = Path(addon_name) / file_path.relative_to(out_addon_dir)
                zf.write(file_path, arcname.as_posix())
    return zip_path


def install_addon(addon: dict, out_addon_dir: Path, addons_dir_override: str | None) -> Path:
    target_root = Path(addons_dir_override or addon.get("wowAddonsDir") or "")
    if not str(target_root):
        raise ValidationError("No target AddOns directory configured (set wowAddonsDir in addon.json or pass --addons-dir)")
    target_root.mkdir(parents=True, exist_ok=True)
    dest = target_root / addon["name"]
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(out_addon_dir, dest)
    return dest


def main() -> int:
    parser = argparse.ArgumentParser(description="Build, validate, install, and package ForeverFX.")
    parser.add_argument("--validate", action="store_true", help="Validate JSON configs and asset paths only.")
    parser.add_argument("--direct", action="store_true", help="Force direct audio mode (skip volume-level rendering).")
    parser.add_argument("--clean", action="store_true", help="Clean build output folder before building.")
    parser.add_argument("--zip", action="store_true", help="Create distributable zip in dist/.")
    parser.add_argument("--install", action="store_true", help="Copy built addon into WoW AddOns folder.")
    parser.add_argument("--addons-dir", help="Override target WoW AddOns directory for --install.")
    args = parser.parse_args()

    try:
        addon, fonts_cfg, packs, used_textures = validate_config(force_direct=args.direct)
    except ValidationError as exc:
        print(f"Validation failed:\n{exc}", file=sys.stderr)
        return 1

    clip_total = sum(
        len(act.get("clips", []))
        for p in packs
        for act in p.get("actions", {}).values()
    )
    print(f"Validated '{addon['name']}' v{addon['version']}: {len(packs)} pack(s), {clip_total} clip(s), {len(fonts_cfg['fonts'])} font(s).")
    if args.validate:
        return 0

    out_addon_dir = BUILD_ROOT / addon["name"]
    if args.clean and out_addon_dir.exists():
        shutil.rmtree(out_addon_dir)
    out_addon_dir.mkdir(parents=True, exist_ok=True)

    ffmpeg = find_ffmpeg()
    try:
        copy_assets_and_src(addon, fonts_cfg, used_textures, out_addon_dir)
        build_manifest(addon, fonts_cfg, packs, out_addon_dir, ffmpeg)
        write_toc(addon, out_addon_dir)
        write_pkgmeta(addon, out_addon_dir)
    except ValidationError as exc:
        print(f"Build failed:\n{exc}", file=sys.stderr)
        return 1

    print(f"Built addon -> {out_addon_dir}")

    if args.zip:
        zp = package_zip(addon, out_addon_dir)
        print(f"Packaged zip -> {zp}")

    if args.install:
        try:
            dest = install_addon(addon, out_addon_dir, args.addons_dir)
            print(f"Installed addon -> {dest}")
        except ValidationError as exc:
            print(f"Install failed:\n{exc}", file=sys.stderr)
            return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
