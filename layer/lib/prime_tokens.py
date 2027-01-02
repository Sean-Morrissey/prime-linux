#!/usr/bin/env python3
"""Prime Linux — Single-source-of-truth Design Token compiler and GTK theme helper.

Reads `layer/default/tokens.json`, merges optional `~/.config/prime/tokens.json`
overrides, active state from `~/.config/prime/theme.conf` and `settings.json`,
enforces WCAG AA/AAA accent contrast per mode (dark / light / high-contrast),
and atomically generates every theme target under `~/.config/prime/theme/`.
"""
from __future__ import annotations

import argparse
import colorsys
import configparser
import fcntl
import json
import os
import re
import shlex
import stat
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve()
LAYER = HERE.parent.parent


def _token_value(key: str, default: Any, value: Any) -> bool:
    """Check the type and syntax before a local override reaches CSS, INI or Hyprland."""
    if key == "schema":
        return False
    if type(default) in (int, float):
        if type(value) not in (int, float) or not 0 <= value <= 10000:
            return False
        if key == "accent_min_contrast":
            return default <= value <= 21
        if key.endswith("_alpha"):
            return value <= 1
        return type(default) is float or type(value) is int
    if isinstance(default, list):
        return isinstance(value, list) and 0 < len(value) <= 32 and all(
            isinstance(font, str) and re.fullmatch(r"[\w .+-]{1,100}", font) for font in value)
    if not isinstance(default, str) or not isinstance(value, str) or not value.isprintable():
        return False
    if default.startswith("#"):
        return bool(re.fullmatch(r"#[0-9a-fA-F]{6}", value))
    if default.startswith("rgba("):
        return bool(re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?|rgba?\([0-9., %]+\)", value))
    if key == "shadow_card_css":
        return bool(re.fullmatch(r"none|[-.0-9px ]+(?:rgba?\([0-9., %]+\)|#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?)", value))
    return bool(re.fullmatch(r"[\w .,+-]{1,160}", value))


def _deep_merge(base: dict[str, Any], override: dict[str, Any]) -> dict[str, Any]:
    # Unknown fields and malformed leaves cannot replace a whole section. Keep
    # the rest of a person's valid overrides and the shipped accessibility floors.
    out = base.copy()
    for k, v in override.items():
        if k not in out:
            continue
        if isinstance(v, dict) and isinstance(out[k], dict):
            out[k] = _deep_merge(out[k], v)
        elif _token_value(k, out[k], v):
            out[k] = v
    return out


def _hex_to_rgb(h: str) -> tuple[int, int, int]:
    s = h.strip().lstrip("#")
    if len(s) != 6 or not re.fullmatch(r"[0-9a-fA-F]{6}", s):
        raise ValueError(f"invalid hex colour: {h!r}")
    return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)


def _rgb_to_hex(r: int, g: int, b: int) -> str:
    return f"{max(0, min(255, r)):02x}{max(0, min(255, g)):02x}{max(0, min(255, b)):02x}"


def _rel_lum(hex_color: str) -> float:
    r, g, b = _hex_to_rgb(hex_color)
    chan = []
    for c in (r / 255.0, g / 255.0, b / 255.0):
        chan.append(c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * chan[0] + 0.7152 * chan[1] + 0.0722 * chan[2]


def contrast_ratio(hex1: str, hex2: str) -> float:
    """Return WCAG 2.1 contrast ratio between two 6-digit hex colours."""
    l1 = _rel_lum(hex1)
    l2 = _rel_lum(hex2)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)


def hex_to_rgba_css(hex_color: str, alpha: float) -> str:
    r, g, b = _hex_to_rgb(hex_color)
    return f"rgba({r}, {g}, {b}, {alpha:.2f})"


def hex_to_hypr_rgba(hex_color: str, alpha: float = 1.0) -> str:
    s = hex_color.strip().lstrip("#").lower()
    a = max(0, min(255, round(alpha * 255)))
    return f"rgba({s}{a:02x})"


def adapt_accent(accent_hex: str, bg_hex: str, min_ratio: float = 4.5, prefer_dark_fg: bool = False) -> tuple[str, str]:
    """Ensure accent_hex meets min_ratio against bg_hex; return (accent_hex_nohash, on_accent_hex_hash)."""
    clean = accent_hex.strip().lstrip("#").lower()
    if not re.fullmatch(r"[0-9a-f]{6}", clean):
        clean = "60a5fa"

    if contrast_ratio(clean, bg_hex) < min_ratio:
        r, g, b = _hex_to_rgb(clean)
        h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        bg_lum = _rel_lum(bg_hex)
        # Move lightness away from background luminance via binary search
        lo, hi = (l, 1.0) if bg_lum < 0.5 else (0.0, l)
        best = clean
        for _ in range(28):
            mid = (lo + hi) / 2.0
            rr, gg, bb = colorsys.hls_to_rgb(h, mid, s)
            cand = _rgb_to_hex(round(rr * 255), round(gg * 255), round(bb * 255))
            ratio = contrast_ratio(cand, bg_hex)
            if ratio >= min_ratio:
                best = cand
                if bg_lum < 0.5:
                    hi = mid
                else:
                    lo = mid
            else:
                if bg_lum < 0.5:
                    lo = mid
                else:
                    hi = mid
        if contrast_ratio(best, bg_hex) < min_ratio:
            best = "ffffff" if bg_lum < 0.5 else "0a0a0e"
        clean = best

    c_dark = contrast_ratio(clean, "#0a0a0e")
    c_light = contrast_ratio(clean, "#ffffff")
    if prefer_dark_fg and c_dark >= 4.5:
        on_accent = "#0a0a0e"
    else:
        on_accent = "#0a0a0e" if c_dark >= c_light else "#ffffff"
    return clean, on_accent


def parse_theme_conf(path: Path) -> dict[str, str]:
    """Safely parse ~/.config/prime/theme.conf without executing shell code."""
    out: dict[str, str] = {}
    if not path.is_file():
        return out
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return out
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        v = v.strip()
        try:
            parts = shlex.split(v)
            val = parts[0] if parts else ""
        except ValueError:
            val = v.strip("'\"")
        if not any(ord(c) < 32 or ord(c) == 127 for c in val):
            out[k] = val
    return out


def theme_choices(home: Path, layer: Path) -> dict[str, Any]:
    """One validated read for the picker, Settings and theme compiler."""
    conf = parse_theme_conf(home / ".config/prime/theme.conf")
    wall = conf.get("WALL") or str(layer / "wallpapers/prime-tide.jpg")
    if not Path(wall).is_file():
        walls = sorted((layer / "wallpapers").glob("*.jpg"))
        if walls:
            wall = str(walls[0])
    accent = conf.get("ACCENT", "").removeprefix("#").lower()
    text = conf.get("TEXT", "").lower()
    mode = conf.get("MODE", "").lower()
    density = conf.get("DENSITY", "").lower()
    density = {"rounded": "standard", "airy": "spacious"}.get(density, density)
    return dict(wallpaper=wall,
                adaptive=conf.get("ADAPTIVE") == "1",
                accent=accent if re.fullmatch("[0-9a-f]{6}", accent) else "60a5fa",
                text=text if text in ("small", "default", "large", "larger") else "default",
                mode=mode if mode in ("dark", "light", "high-contrast") else "",
                density=density if density in ("standard", "compact", "sharp", "spacious") else "",
                reduce_motion=conf.get("REDUCE_MOTION") == "1")


def print_choices(home: Path, layer: Path, studio: bool) -> None:
    choices = theme_choices(home, layer)
    choices["mode"] = choices["mode"] or "dark"
    choices["density"] = choices["density"] or "standard"
    if not studio:
        # Fixed order, never interpreted as shell code. Paths may contain spaces.
        fields = [choices[k] for k in ("wallpaper", "accent", "text", "mode", "density")]
        fields.append("1" if choices["reduce_motion"] else "0")
        fields.append("1" if choices["adaptive"] else "0")
        sys.stdout.write("\0".join(fields) + "\0")
        return
    try:
        history = json.loads((home / ".config/prime/theme.previous.json").read_text(encoding="utf-8"))
    except (OSError, ValueError):
        history = {}
    if not isinstance(history, dict):
        history = {}
    print(json.dumps(dict(choices, previous=bool(history.get("previous")), original=history.get("original"))))


def _read_settings(home: Path) -> dict[str, Any]:
    p = home / ".config/prime/settings.json"
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("settings"), dict):
            s = data["settings"]
            # Keep a broken field from taking down the whole panel. Older
            # releases also stored numbers as strings.
            for key in ("gaps", "gaps_in", "gaps_out", "rounding", "border_size", "blur_size", "cursor_size"):
                if key in s and not re.fullmatch(r"[0-9]{1,4}", str(s[key])):
                    del s[key]
            return s
    except (OSError, ValueError, RecursionError):
        pass
    return {}


def _scale_val(base_pt: float, tenths: int) -> str:
    val = round(base_pt * tenths / 10.0, 1)
    s = f"{val:.1f}"
    return s[:-2] if s.endswith(".0") else s


def _iscale_val(base_pt: float, tenths: int) -> int:
    return int(base_pt * tenths / 10.0 + 0.5)


def _cursor_theme(home: Path) -> str:
    """Keep an existing desktop's cursor when GTK settings agree."""
    fallback = "Breeze_Light"
    themes = set()
    for version in ("gtk-3.0", "gtk-4.0"):
        cfg = configparser.RawConfigParser(strict=False)
        try:
            cfg.read(home / ".config" / version / "settings.ini", encoding="utf-8")
        except (UnicodeError, configparser.Error):
            return fallback
        name = cfg.get("Settings", "gtk-cursor-theme-name", fallback="").strip()
        if name:
            # The value also becomes an argument in Hyprland's startup command.
            if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,100}", name):
                return fallback
            themes.add(name)
    return themes.pop() if len(themes) == 1 else fallback


def wallpaper_sample(wall: Path, cache: Path, *, store: bool = False) -> tuple[str | None, str | None]:
    """Sample a bounded raster thumbnail. Cache one result, including neutral images."""
    try:
        st = wall.stat()
        if not stat.S_ISREG(st.st_mode) or st.st_size > 64 * 1024 * 1024:
            return None, None
        key = [2, st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns]
        if cache.is_file() and cache.stat().st_size < 1024:
            try:
                data = json.loads(cache.read_bytes())
                if isinstance(data, dict) and data.get("key") == key:
                    value = data.get("color")
                    if value is None or (isinstance(value, str) and re.fullmatch("[0-9a-f]{6}", value)):
                        bg = data.get("background")
                        if isinstance(bg, str) and re.fullmatch("[0-9a-f]{6}", bg):
                            return value, bg
            except (OSError, ValueError, RecursionError):
                pass
        from PIL import Image
        with Image.open(wall, formats=("JPEG", "PNG", "WEBP")) as source:
            if source.width * source.height > 40_000_000:
                return None, None
            source.draft("RGB", (96, 96))
            source.thumbnail((96, 96))
            image = source.convert("RGB").quantize(16).convert("RGB")
        best, color = 0.0, None
        colors = image.getcolors() or []
        background = _rgb_to_hex(*max(colors)[1])
        for count, rgb in colors:
            hue, sat, val = colorsys.rgb_to_hsv(*(v / 255 for v in rgb))
            if sat < .15 or val < .12:
                continue
            score = count ** .45 * sat * val ** .5
            if score > best:
                best = score
                color = _rgb_to_hex(*(round(255 * v) for v in
                                      colorsys.hsv_to_rgb(hue, max(sat, .45), max(val, .85))))
    except (ImportError, OSError, ValueError, SyntaxError):
        return None, None
    except Image.DecompressionBombError:
        return None, None
    if store:
        try:
            _atomic_write(cache, json.dumps(dict(key=key, color=color, background=background)), mode=0o600)
        except OSError:
            pass
    return color, background


def wallpaper_accent(wall: Path, cache: Path, *, store: bool = False) -> str | None:
    return wallpaper_sample(wall, cache, store=store)[0]


def outline_color(accent, surface, wallpaper=None, high_contrast=False):
    """Prefer a vivid nearby hue with a visible edge on both sides of a window."""
    hue, _, sat = colorsys.rgb_to_hls(*(x / 255 for x in _hex_to_rgb(accent)))
    backdrop = wallpaper or surface
    channels = _hex_to_rgb(accent)
    if sat < .15 or max(channels) - min(channels) <= 24:
        # Near-gray RGB has an unstable hue. Stay neutral, including with a
        # colourful wallpaper. Bright backdrops need a dark outside edge.
        against = surface if high_contrast else backdrop
        return "ffffff" if contrast_ratio("ffffff", against) >= 3 else "202124"
    target = .74 if _rel_lum(backdrop) < .22 else .50
    best = None
    for turn in (0, -12, 12, -24, 24):
        for light in (.74, .68, .60, .54, .50, .46, .40, .34, .28, .80, .86, .92, .20, .10, .97):
            rgb = colorsys.hls_to_rgb((hue + turn / 360) % 1, light, .96)
            candidate = _rgb_to_hex(*(round(255 * v) for v in rgb))
            outer = contrast_ratio(candidate, backdrop)
            inner = contrast_ratio(candidate, surface)
            # For a mid-tone photo the two contrast goals can conflict. Keep
            # accessibility mode legible against the UI and otherwise balance them.
            score = (min(7, inner) if high_contrast else 0, min(3, outer, inner),
                     min(3, outer), -abs(turn), -abs(light - target))
            if best is None or score > best[0]:
                best = score, candidate
    return best[1]


def tint_surfaces(palette: dict, accent: str, light: bool) -> None:
    """Keep surface order and readable foregrounds when introducing a little hue."""
    rgb = _hex_to_rgb(accent)
    for n in range(4):
        key = f"surface_{n}"
        base = _hex_to_rgb(palette[key])
        weight = (.04 if light else .055) + n * .009
        tinted = "#" + _rgb_to_hex(*(round(a * (1 - weight) + b * weight) for a, b in zip(base, rgb)))
        if all(contrast_ratio(palette[ink], tinted) >= min(4.5, contrast_ratio(palette[ink], palette[key]))
               for ink in ("ink_1", "ink_2")):
            palette[key] = tinted


def load_tokens(home: str | Path | None = None, layer: str | Path | None = None,
                *, cache_palette: bool = False) -> dict[str, Any]:
    """Return the full resolved design token dictionary for the active desktop state."""
    home_p = Path(home or os.path.expanduser("~"))
    layer_p = Path(layer or LAYER)

    raw = json.loads((layer_p / "default/tokens.json").read_text(encoding="utf-8"))
    user_tok = home_p / ".config/prime/tokens.json"
    if user_tok.is_file():
        try:
            with user_tok.open("rb") as source:
                data = source.read(256 * 1024 + 1)
            u = json.loads(data.decode("utf-8")) if len(data) <= 256 * 1024 else None
            if isinstance(u, dict):
                raw = _deep_merge(raw, u)
        except (OSError, ValueError, RecursionError):
            pass

    choices = theme_choices(home_p, layer_p)
    settings = _read_settings(home_p)
    wall = choices["wallpaper"]
    raw_accent = choices["accent"]
    text_size = choices["text"]
    scales = raw["meta"]["text_scales"]
    if text_size not in scales:
        text_size = "default"
    base_pt = float(scales[text_size])

    mode = str(choices["mode"] or settings.get("appearance_mode") or "dark").lower()
    if mode not in raw["modes"]:
        mode = "dark"
    palette = dict(raw["modes"][mode])
    swatch, background = wallpaper_sample(Path(wall), home_p / ".cache/prime/palette.json", store=cache_palette)
    sample = None
    if choices["adaptive"] and mode != "high-contrast":
        sample = swatch
        if sample:
            raw_accent = sample
            tint_surfaces(palette, sample, mode == "light")

    aliases = raw["meta"].get("density_aliases", {})
    density_req = str(choices["density"] or settings.get("look") or "standard").lower()
    density_name = aliases.get(density_req, density_req)
    if density_name not in raw["meta"]["densities"]:
        density_name = "standard"
    density = dict(raw["meta"]["densities"][density_name])

    # Explicit gaps/rounding/border settings override density defaults when present
    gaps_in = int(settings.get("gaps_in", settings.get("gaps", density["gaps_in"])))
    gaps_out = int(settings.get("gaps_out", min(gaps_in * 2, 60) if "gaps" in settings else density["gaps_out"]))
    rounding = int(settings.get("rounding", density["radius_lg"]))
    border_size = int(settings.get("border_size", 2 if mode == "high-contrast" else density["border_size"]))

    reduce_motion = (
        choices["reduce_motion"]
        or settings.get("reduce_motion") == "on"
        or settings.get("animations") == "off"
    )
    anim_enabled = not reduce_motion and settings.get("animations", "on") != "off"
    blur_enabled = not reduce_motion and settings.get("blur", "on") != "off" and mode != "high-contrast"
    blur_size = int(settings.get("blur_size", raw["elevation"]["blur_size"]))
    blur_passes = int(raw["elevation"]["blur_passes"])
    cursor_size = int(settings.get("cursor_size", 32 if mode == "high-contrast" else 24))
    window_layout = settings.get("window_layout", "tidy")   # default: side by side (since v2026.12.3-rc.2)

    accent, on_accent = adapt_accent(
        raw_accent,
        palette["surface_1"],
        min_ratio=float(palette.get("accent_min_contrast", 4.5)),
        prefer_dark_fg=(mode == "dark"),
    )

    outline = outline_color(raw_accent, palette["surface_1"], background, mode == "high-contrast")
    if mode != "high-contrast":
        palette["focus"] = "#" + outline
    r, g, b = _hex_to_rgb(accent)
    bar_bg = hex_to_rgba_css(palette["surface_1"], float(palette["glass_bar_alpha"]))
    dock_bg = hex_to_rgba_css(palette["surface_2"], float(palette["glass_dock_alpha"]))
    card_bg = hex_to_rgba_css(palette["surface_2"], float(palette["glass_card_alpha"]))

    return {
        "schema": raw["schema"],
        "layer": str(layer_p),
        "home": str(home_p),
        "wallpaper": wall,
        "raw_accent": raw_accent,
        "adaptive": choices["adaptive"],
        "wallpaper_accent": sample,
        "accent": accent,
        "outline": outline,
        "accent_rgb": [r, g, b],
        "on_accent": on_accent,
        "text_size": text_size,
        "base_pt": base_pt,
        "mode": mode,
        "density": density_name,
        "density_tokens": density,
        "reduce_motion": reduce_motion,
        "clock_24h": str(settings.get("clock_24h", "off")).lower() == "on",
        "anim_enabled": anim_enabled,
        "blur_enabled": blur_enabled,
        "blur_size": blur_size,
        "blur_passes": blur_passes,
        "gaps_in": gaps_in,
        "gaps_out": gaps_out,
        "rounding": rounding,
        "border_size": border_size,
        "cursor_size": cursor_size,
        "cursor_theme": _cursor_theme(home_p),
        "window_layout": window_layout,
        "typography": raw["typography"],
        "spacing": raw["spacing"],
        "motion": raw["motion"],
        "elevation": raw["elevation"],
        "palette": palette,
        "surfaces": {
            "bar_bg": bar_bg,
            "dock_bg": dock_bg,
            "card_bg": card_bg,
        },
        "fonts": {
            "ui_pt": _scale_val(base_pt, 10),
            "s": _scale_val(base_pt, 11),
            "m": _scale_val(base_pt, 12),
            "body": _scale_val(base_pt, 13),
            "l": _scale_val(base_pt, 14),
            "xl": _scale_val(base_pt, 15),
            "mono_s": _scale_val(base_pt, 10),
            "titlebar_px": _iscale_val(base_pt, 11),
            "lock_clock": _iscale_val(base_pt, 72),
            "lock_date": _iscale_val(base_pt, 22),
            "lock_name": _iscale_val(base_pt, 15),
            "lock_hint": _iscale_val(base_pt, 12),
            "kitty_pt": _scale_val(base_pt, 12),
        },
    }


def _atomic_write(path: Path, content: str, mode: int = 0o644, *, force: bool = False) -> bool:
    """Avoid desktop reloads for identical files. Replace symlinks, never write through them."""
    if not force:
        try:
            st = path.lstat()
            data = content.encode("utf-8")
            if stat.S_ISREG(st.st_mode) and st.st_size == len(data) and path.read_bytes() == data:
                return False
        except OSError:
            pass
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
            f.flush()
        os.chmod(tmp_name, mode)
        os.replace(tmp_name, path)
        return True
    except Exception:
        try:
            os.unlink(tmp_name)
        except OSError:
            pass
        raise


def _desktop_assets(t: dict[str, Any]) -> None:
    """Render only changed branding, using the same adjusted accent as the desktop."""
    home, layer = Path(t["home"]), Path(t["layer"])
    cfg = home / ".config/prime"
    out = cfg / "theme"
    svg, png = out / "mark.svg", out / "mark.png"
    mark = (layer / "branding/mark.svg").read_text(encoding="utf-8").replace("#f87171", "#" + t["accent"])
    changed = _atomic_write(svg, mark)
    if (changed or png.is_symlink() or not png.is_file() or not png.stat().st_size
            or png.stat().st_mtime_ns < svg.stat().st_mtime_ns):
        with tempfile.TemporaryDirectory(dir=out) as work:
            temp = Path(work) / "mark.png"
            try:
                subprocess.run(["magick", "-background", "none", "-density", "384", str(svg),
                                "-resize", "256x256", str(temp)], check=True, timeout=10,
                               stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
                os.replace(temp, png)
            except (OSError, subprocess.SubprocessError):
                pass  # optional raster copy, retried next time
    icons = home / ".local/share/icons/hicolor"
    if _atomic_write(icons / "scalable/apps/prime-linux.svg", mark):
        try:
            subprocess.run(["gtk-update-icon-cache", "-q", "-t", str(icons)], timeout=5,
                           stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            pass
    for name in ("prime-logo.txt", "prime-logo.plain.txt"):
        _atomic_write(cfg / name, (layer / "branding/terminal" / name).read_text(encoding="utf-8"))


def _update_ini_key(path: Path, section: str, updates: dict[str, str]) -> None:
    lines: list[str] = []
    if path.is_file():
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            lines = []
    out: list[str] = []
    in_sec = False
    found_sec = False
    seen_keys: set[str] = set()
    for line in lines:
        s = line.strip()
        if s.startswith("[") and s.endswith("]"):
            if in_sec:
                for k, v in updates.items():
                    if k not in seen_keys:
                        out.append(f"{k}={v}")
                in_sec = False
            if s[1:-1].strip() == section:
                in_sec = True
                found_sec = True
            out.append(line)
            continue
        if in_sec and "=" in line and not s.startswith("#"):
            k = line.split("=", 1)[0].strip()
            if k in updates:
                out.append(f"{k}={updates[k]}")
                seen_keys.add(k)
                continue
        out.append(line)
    if in_sec:
        for k, v in updates.items():
            if k not in seen_keys:
                out.append(f"{k}={v}")
    if not found_sec:
        if out and out[-1] != "":
            out.append("")
        out.append(f"[{section}]")
        for k, v in updates.items():
            out.append(f"{k}={v}")
    _atomic_write(path, "\n".join(out) + "\n")


def _render_tokens_css(t: dict[str, Any]) -> str:
    p = t["palette"]
    s = t["surfaces"]
    a = t["accent"]
    r, g, b = t["accent_rgb"]
    fg_dim = hex_to_rgba_css(p["ink_1"], 0.72 if t["mode"] == "light" else 0.62)
    fg_faint = hex_to_rgba_css(p["ink_1"], 0.62 if t["mode"] == "light" else 0.50)
    if t["mode"] == "high-contrast":
        fg_dim = "#e2e4ea"
        fg_faint = "#c4c8d4"
    return f"""/* written by prime_tokens.py ({t['mode']} · {t['density']} · text {t['text_size']}) */
@define-color accent #{a};
@define-color accent_fg     {t['on_accent']};
@define-color accent_soft   rgba({r}, {g}, {b}, 0.16);
@define-color surface_0     {p['surface_0']};
@define-color surface_1     {p['surface_1']};
@define-color surface_2     {p['surface_2']};
@define-color surface_3     {p['surface_3']};
@define-color bg            {s['bar_bg']};
@define-color bg_bar        {s['bar_bg']};
@define-color bg_dock       {s['dock_bg']};
@define-color bg_card       {s['card_bg']};
@define-color bg_solid      {p['surface_1']};
@define-color fg            {p['ink_1']};
@define-color ink_2         {p['ink_2']};
@define-color fg_dim        {fg_dim};
@define-color fg_faint      {fg_faint};
@define-color hairline      {p['hairline']};
@define-color border_strong {p['border_strong']};
@define-color highlight     {p['hover']};
@define-color active_fill   {p['active_fill']};
@define-color focus_ring    {p['focus']};
@define-color ok            {p['ok']};
@define-color warn          {p['warn']};
@define-color danger        {p['danger']};
@define-color amber         {p['warn']};
@define-color rose          {p['danger']};
@define-color sapphire      {p['info']};
"""


def _render_colors_css(t: dict[str, Any]) -> str:
    return _render_tokens_css(t)


def _render_adw_css(t: dict[str, Any]) -> str:
    p = t["palette"]
    a = t["accent"]
    card = "rgba(255, 255, 255, 0.08)" if t["mode"] != "light" else "rgba(25, 30, 34, 0.05)"
    if t["mode"] == "high-contrast":
        card = p["surface_2"]
    return f"""/* written by prime_tokens.py — loaded by Prime GTK 4 windows */
@define-color accent_color #{a};
@define-color accent_bg_color #{a};
@define-color accent_fg_color {t['on_accent']};
@define-color window_bg_color {p['surface_1']};
@define-color window_fg_color {p['ink_1']};
@define-color view_bg_color {p['surface_1']};
@define-color view_fg_color {p['ink_1']};
@define-color headerbar_bg_color {p['surface_1']};
@define-color headerbar_fg_color {p['ink_1']};
@define-color headerbar_backdrop_color {p['surface_1']};
@define-color sidebar_bg_color {p['surface_2']};
@define-color sidebar_fg_color {p['ink_1']};
@define-color sidebar_backdrop_color {p['surface_2']};
@define-color secondary_sidebar_bg_color {p['surface_2']};
@define-color card_bg_color {card};
@define-color card_fg_color {p['ink_1']};
@define-color dialog_bg_color {p['surface_2']};
@define-color dialog_fg_color {p['ink_1']};
@define-color popover_bg_color {p['surface_2']};
@define-color popover_fg_color {p['ink_1']};
@define-color success_color {p['ok']};
@define-color warning_color {p['warn']};
@define-color error_color {p['danger']};
"""


def _render_gtk3_css(t: dict[str, Any]) -> str:
    p = t["palette"]
    a = t["accent"]
    return f"""/* written by prime_tokens.py — loaded by GTK 3 apps */
@define-color theme_fg_color {p['ink_1']};
@define-color theme_text_color {p['ink_1']};
@define-color theme_bg_color {p['surface_1']};
@define-color theme_base_color {p['surface_2']};
@define-color theme_selected_bg_color #{a};
@define-color theme_selected_fg_color {t['on_accent']};
@define-color borders {p['border_strong']};
"""


def _render_qt_colors(t: dict[str, Any]) -> str:
    p = t["palette"]
    a = "#" + t["accent"]
    def argb(hx: str) -> str:
        s = hx.strip().lstrip("#")
        if len(s) == 6:
            return f"#ff{s}"
        return "#ff0c0c10"
    win = argb(p["surface_1"])
    base = argb(p["surface_2"])
    alt = argb(p["surface_3"])
    fg = argb(p["ink_1"])
    dim = argb(p["ink_2"])
    acc = argb(a)
    on_acc = argb(t["on_accent"])
    active = ", ".join([fg, base, win, alt, win, alt, fg, fg, fg, base, win, win, acc, on_acc, acc, acc, alt, fg, base, fg, dim])
    return f"""[ColorScheme]
active_colors={active}
disabled_colors={active}
inactive_colors={active}
"""


def _render_tokens_rasi(t: dict[str, Any]) -> str:
    p = t["palette"]
    r, g, b = t["accent_rgb"]
    d = t["density_tokens"]
    return f"""/* written by prime_tokens.py */
* {{
    bg-base:       {t['surfaces']['card_bg']};
    bg-input:      {p['hover']};
    bg-selected:   rgba({r}, {g}, {b}, 0.22);
    hairline:      {p['hairline']};
    border-strong: {p['border_strong']};
    border-focus:  rgba({r}, {g}, {b}, 0.55);
    fg-primary:    {p['ink_1']};
    fg-secondary:  {p['ink_2']};
    fg-accent:     #{t['accent']};
    radius-card:   {d['radius_lg']}px;
    radius-input:  {d['radius_md']}px;
    radius-row:    {d['radius_md']}px;
}}
"""


def _render_colors_rasi(t: dict[str, Any]) -> str:
    r, g, b = t["accent_rgb"]
    return f"""/* written by prime_tokens.py */
* {{
    fg-accent:    #{t['accent']};
    bg-selected:  rgba({r}, {g}, {b}, 0.22);
    border-focus: rgba({r}, {g}, {b}, 0.50);
}}
"""


def _render_fonts_rasi(t: dict[str, Any]) -> str:
    f = t["fonts"]
    return f"""/* written by prime_tokens.py from text size ({t['text_size']}) */
* {{
    prime-font-s:        "Inter {f['s']}";
    prime-font-m:        "Inter Medium {f['m']}";
    prime-font-body:     "Inter {f['body']}";
    prime-font-body-m:   "Inter Medium {f['body']}";
    prime-font-l:        "Inter {f['l']}";
    prime-font-l-bold:   "Inter Bold {f['l']}";
    prime-font-xl:       "Inter {f['xl']}";
    prime-font-xl-bold:  "Inter Bold {f['xl']}";
    prime-font-mono-s:   "JetBrainsMono Nerd Font {f['mono_s']}";
}}
"""


def _render_hyprland_conf(t: dict[str, Any]) -> str:
    p = t["palette"]
    a = t["accent"]
    lines = [
        f"# written by prime_tokens.py ({t['mode']} · {t['density']})",
        f"$accent = rgb({a})",
        f"$accent_border = rgba({t['outline']}ff)",
        f"$inactive_border = {hex_to_hypr_rgba('#ffffff' if t['mode'] != 'light' else '#191e22', 0.28 if t['mode'] == 'high-contrast' else 0.10)}",
        f"$bar_bg = {hex_to_hypr_rgba(p['surface_0'], 0.95)}",
        f"$bar_fg = rgb({p['ink_1'].lstrip('#')})",
        f"$bar_inactive = {hex_to_hypr_rgba(p['ink_2'], 0.65)}",
        f"$gaps_in = {t['gaps_in']}",
        f"$gaps_out = {t['gaps_out']}",
        f"$rounding = {t['rounding']}",
        f"$border_size = {t['border_size']}",
        f"$shadow_color = {hex_to_hypr_rgba('#000000', 0.34 if t['mode'] != 'light' else 0.16)}",
        f"$shadow_inactive = {hex_to_hypr_rgba('#000000', 0.15 if t['mode'] != 'light' else 0.08)}",
        f"$blur_enabled = {'true' if t['blur_enabled'] else 'false'}",
        f"$blur_size = {t['blur_size']}",
        f"$blur_passes = {t['blur_passes']}",
        f"$anim_enabled = {'yes' if t['anim_enabled'] else 'no'}",
        f"$prime_titlebar_text = {t['fonts']['titlebar_px']}",
        f"$prime_cursor_theme = {t['cursor_theme']}",
        f"$prime_cursor_size = {t['cursor_size']}",
    ]
    if t["window_layout"] != "tidy":
        lines += [
            "# window layout: free — Settings → Appearance → Window layout switches to tidy (tiled)",
            "windowrule = float on, match:class .*",
            "windowrule = center on, match:class .*",
        ]
    return "\n".join(lines) + "\n"


# The lock screen's 12-hour clock, like a Mac's: "1:23", no leading zero or AM/PM
# (hyprlock's own $TIME12 gives "01:23 AM"). 24-hour uses hyprlock's $TIME.
LOCK_TIME_12H = 'cmd[update:1000] date +"%-I:%M"'


def _render_hyprlock_conf(t: dict[str, Any]) -> str:
    p = t["palette"]
    f = t["fonts"]
    r, g, b = t["accent_rgb"]
    return f"""# written by prime_tokens.py
$wallpaper = {t['wallpaper']}
$accent = rgb({r}, {g}, {b})
$surface_0 = rgb({p['surface_0'].lstrip('#')})
$surface_1 = rgb({p['surface_1'].lstrip('#')})
$ink_1 = rgb({p['ink_1'].lstrip('#')})
$ink_2 = rgb({p['ink_2'].lstrip('#')})
$warn = rgb({p['warn'].lstrip('#')})
$danger = rgb({p['danger'].lstrip('#')})
$prime_font_clock = {f['lock_clock']}
$prime_font_date = {f['lock_date']}
$prime_font_name = {f['lock_name']}
$prime_font_hint = {f['lock_hint']}
$prime_time = {'$TIME' if t.get('clock_24h') else LOCK_TIME_12H}
"""


def _render_hyprpaper_conf(t: dict[str, Any]) -> str:
    return f"""# written by prime_tokens.py
splash = false
wallpaper {{
    monitor =
    path = {t['wallpaper']}
    fit_mode = cover
}}
"""


def _render_kitty_conf(t: dict[str, Any]) -> str:
    p = t["palette"]
    is_light = t["mode"] == "light"
    bg_op = "0.96" if is_light or t["mode"] == "high-contrast" else "0.94"
    ansi = (
        """color0   #eceff2
color8   #687279
color1   #ae2c36
color9   #dc2626
color2   #087553
color10  #059669
color3   #875000
color11  #b45309
color4   #005da3
color12  #0284c7
color5   #7e22ce
color13  #9333ea
color6   #0f766e
color14  #0d9488
color7   #191e22
color15  #0a0a0e"""
        if is_light
        else """color0   #14141a
color8   #7a7a84
color1   #f87171
color9   #fca5a5
color2   #34d399
color10  #6ee7b7
color3   #fbbf24
color11  #fde047
color4   #60a5fa
color12  #93c5fd
color5   #c084fc
color13  #d8b4fe
color6   #2dd4bf
color14  #5eead4
color7   #e4e4e7
color15  #fafafa"""
    )
    return f"""# written by prime_tokens.py ({t['mode']})
foreground              {p['ink_1']}
background              {p['surface_0']}
background_opacity      {bg_op}
selection_foreground    {t['on_accent']}
selection_background    #{t['accent']}
cursor                  #{t['accent']}
url_color               #{t['accent']}
active_tab_background   #{t['accent']}
active_tab_foreground   {t['on_accent']}
inactive_tab_foreground {p['ink_2']}
inactive_tab_background {p['surface_2']}
tab_bar_background      {p['surface_0']}
active_border_color     #{t['outline']}
inactive_border_color   {p['surface_2']}
{ansi}
font_size               {t['fonts']['kitty_pt']}
shell                   "{t['layer']}/bin/prime-terminal-shell"
"""


def _render_dock_css(t: dict[str, Any]) -> str:
    p = t["palette"]
    d = t["density_tokens"]
    r, g, b = t["accent_rgb"]
    ms = 0 if t["reduce_motion"] else t["motion"]["fast_ms"]
    return f"""/* written by prime_tokens.py — the dock at the bottom of the screen */
@import url("file://{t['home']}/.config/prime/theme/tokens.css");
window {{ background: transparent; }}
#box {{
    background-color: {t['surfaces']['dock_bg']};
    border: 1px solid {p['hairline']};
    border-radius: {d['radius_xl']}px;
    padding: 8px;
    box-shadow: {t['elevation']['shadow_card_css']};
}}
button, image {{ background: none; border-style: none; box-shadow: none; }}
button {{
    padding: 4px;
    margin: 0 4px;
    border-radius: {d['radius_md']}px;
    color: {p['ink_1']};
    font-size: 0.9375rem;
    transition: background-color {ms}ms cubic-bezier(.2, .8, .3, 1),
                box-shadow {ms}ms cubic-bezier(.2, .8, .3, 1);
}}
button:hover {{
    background-color: {p['hover']};
    box-shadow: 0 4px 14px rgba(0, 0, 0, 0.22);
}}
button:focus-visible, button:focus {{
    box-shadow: inset 0 0 0 2px rgba({r}, {g}, {b}, 0.85);
}}
#active {{
    border-bottom: 3px solid rgba({r}, {g}, {b}, 0.90);
    border-radius: {d['radius_md']}px {d['radius_md']}px {d['radius_sm']}px {d['radius_sm']}px;
}}
"""


def _render_swayosd_css(t: dict[str, Any]) -> str:
    p = t["palette"]
    d = t["density_tokens"]
    return f"""/* written by prime_tokens.py — on-screen display popups */
@import url("file://{t['home']}/.config/prime/theme/tokens.css");
window#osd {{
    border-radius: {d['radius_lg']}px;
    border: 1px solid {p['hairline']};
    background-color: {t['surfaces']['card_bg']};
}}
window#osd #container {{
    margin: 12px 16px;
}}
window#osd image,
window#osd label {{
    color: {p['ink_1']};
    font-family: "Inter", "JetBrainsMono Nerd Font Propo", sans-serif;
    font-size: 0.9375rem;
}}
window#osd progressbar trough {{
    min-height: 8px;
    border-radius: 99px;
    background-color: {p['hover']};
}}
window#osd progressbar progress {{
    min-height: 8px;
    border-radius: 99px;
    background-color: #{t['accent']};
}}
"""


def _render_swaync_css(t: dict[str, Any]) -> str:
    out_dir = Path(t["home"]) / ".config/prime/theme"
    layer_dir = Path(t["layer"])
    lines = [
        f'@import url("file://{out_dir}/tokens.css");',
        f'@import url("file://{layer_dir}/default/swaync/style.css");',
    ]
    user_css = Path(t["home"]) / ".config/swaync/user.css"
    if user_css.is_file():
        lines.append(f'@import url("file://{user_css}");')
    return "\n".join(lines) + "\n"


def generate_all(home: str | Path | None = None, layer: str | Path | None = None,
                 *, desktop_assets: bool = False) -> dict[str, Any]:
    """Compile and atomically write all theme files under ~/.config/prime/theme/."""
    home_p = Path(home or os.path.expanduser("~"))
    out = home_p / ".config/prime/theme"
    out.mkdir(parents=True, exist_ok=True)
    lock_path = home_p / ".config/prime/theme.generate.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)

    fd = os.open(lock_path, os.O_CREAT | os.O_WRONLY | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    with os.fdopen(fd, "w") as lf:
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
        t = load_tokens(home=home_p, layer=layer, cache_palette=True)
        css_changed = _atomic_write(out / "tokens.css", _render_tokens_css(t))
        _atomic_write(out / "colors.css", _render_colors_css(t))
        _atomic_write(out / "gtk3.css", _render_gtk3_css(t))
        _atomic_write(out / "qt-colors.conf", _render_qt_colors(t))
        _atomic_write(out / "tokens.rasi", _render_tokens_rasi(t))
        _atomic_write(out / "colors.rasi", _render_colors_rasi(t))
        _atomic_write(out / "fonts.rasi", _render_fonts_rasi(t))
        _atomic_write(out / "hyprland.conf", _render_hyprland_conf(t))
        _atomic_write(out / "hyprlock.conf", _render_hyprlock_conf(t))
        _atomic_write(out / "hyprpaper.conf", _render_hyprpaper_conf(t))
        _atomic_write(out / "kitty.conf", _render_kitty_conf(t))
        _atomic_write(out / "dock.css", _render_dock_css(t))
        _atomic_write(out / "swayosd.css", _render_swayosd_css(t))
        _atomic_write(out / "swaync.css", _render_swaync_css(t))

        # Keep GTK3 & GTK4 settings.ini aligned atomically
        p = t["palette"]
        prefer_dark = "0" if t["mode"] == "light" else "1"
        anim_ini = "0" if t["reduce_motion"] else "1"
        ini_updates = {
            "gtk-font-name": f"Inter {t['fonts']['ui_pt']}",
            "gtk-application-prefer-dark-theme": prefer_dark,
            "gtk-theme-name": p["gtk_theme"],
            "gtk-icon-theme-name": p["icon_theme"],
            "gtk-enable-animations": anim_ini,
        }
        _update_ini_key(home_p / ".config/gtk-3.0/settings.ini", "Settings", ini_updates)
        _update_ini_key(home_p / ".config/gtk-4.0/settings.ini", "Settings", ini_updates)

        # Keep qt5ct/qt6ct colors synced if those dirs are configured
        for qdir in ("qt5ct/colors", "qt6ct/colors"):
            qp = home_p / ".config" / qdir / "prime.conf"
            if (home_p / ".config" / qdir.split("/")[0]).is_dir():
                _atomic_write(qp, _render_qt_colors(t))
        if desktop_assets:
            _desktop_assets(t)
        changed = _atomic_write(out / "resolved.json", json.dumps(t, indent=2) + "\n")
        # GTK windows watch adw.css. Signal token and motion changes after publishing the rest.
        _atomic_write(out / "adw.css", _render_adw_css(t), force=css_changed or changed)

    return t


def _focus_ring_css(tokens: dict[str, Any]) -> str:
    p = tokens["palette"]
    return f"""
*:focus-visible {{
    outline: 2px solid {p['focus']};
    outline-offset: 2px;
}}
"""


def apply_gtk4_theme(app_css: str = "", watch: bool = False, home: str | Path | None = None) -> dict[str, Any]:
    """Apply active Prime tokens to a GTK4 / Libadwaita application safely."""
    import gi
    gi.require_version("Gtk", "4.0")
    gi.require_version("Adw", "1")
    from gi.repository import Adw, Gdk, Gio, Gtk

    tokens = load_tokens(home=home)
    display = Gdk.Display.get_default()
    sm = Adw.StyleManager.get_default()
    if tokens["mode"] == "light":
        sm.set_color_scheme(Adw.ColorScheme.FORCE_LIGHT)
    else:
        sm.set_color_scheme(Adw.ColorScheme.FORCE_DARK)

    if display is None:
        return tokens

    settings = Gtk.Settings.get_for_display(display)
    if settings is not None:
        settings.set_property("gtk-enable-animations", not tokens["reduce_motion"])

    out_dir = Path(tokens["home"]) / ".config/prime/theme"
    providers: list[Gtk.CssProvider] = []

    def _load_css_file(p: Path, prio: int) -> Gtk.CssProvider:
        prov = Gtk.CssProvider()
        if p.is_file():
            try:
                prov.load_from_path(str(p))
            except Exception:
                pass
        Gtk.StyleContext.add_provider_for_display(display, prov, prio)
        return prov

    adw_prov = _load_css_file(out_dir / "adw.css", Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    tok_prov = _load_css_file(out_dir / "tokens.css", Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    providers.extend([adw_prov, tok_prov])

    if app_css:
        extra = Gtk.CssProvider()
        full_css = app_css + _focus_ring_css(tokens)
        if hasattr(extra, "load_from_string"):
            extra.load_from_string(full_css)
        else:
            extra.load_from_data(full_css.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(display, extra, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
        providers.append(extra)

    if watch and (out_dir / "adw.css").is_file():
        monitor = Gio.File.new_for_path(str(out_dir / "adw.css")).monitor_file(Gio.FileMonitorFlags.NONE, None)

        def _on_change(_mon, _f, _other, event):
            if event in (Gio.FileMonitorEvent.CHANGES_DONE_HINT, Gio.FileMonitorEvent.CREATED, Gio.FileMonitorEvent.MOVED_IN):
                fresh = load_tokens(home=home)
                sm.set_color_scheme(Adw.ColorScheme.FORCE_LIGHT if fresh["mode"] == "light" else Adw.ColorScheme.FORCE_DARK)
                if settings is not None:
                    settings.set_property("gtk-enable-animations", not fresh["reduce_motion"])
                for prov, fname in ((adw_prov, "adw.css"), (tok_prov, "tokens.css")):
                    fp = out_dir / fname
                    if fp.is_file():
                        try:
                            prov.load_from_path(str(fp))
                        except Exception:
                            pass

        monitor.connect("changed", _on_change)
        # Anchor monitor lifetime on the display object
        setattr(display, "_prime_theme_monitor", monitor)

    setattr(display, "_prime_theme_providers", providers)
    return tokens


def apply_gtk3_theme(app_css: str = "", home: str | Path | None = None) -> dict[str, Any]:
    """Apply active Prime tokens to a GTK3 application safely."""
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gdk, Gtk

    tokens = load_tokens(home=home)
    screen = Gdk.Screen.get_default()
    if screen is None:
        return tokens

    settings = Gtk.Settings.get_default()
    if settings is not None:
        settings.set_property("gtk-application-prefer-dark-theme", tokens["mode"] != "light")
        settings.set_property("gtk-enable-animations", not tokens["reduce_motion"])

    out_dir = Path(tokens["home"]) / ".config/prime/theme"
    tok_path = out_dir / "tokens.css"
    if tok_path.is_file():
        tok_prov = Gtk.CssProvider()
        try:
            tok_prov.load_from_path(str(tok_path))
            Gtk.StyleContext.add_provider_for_screen(screen, tok_prov, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        except Exception:
            pass

    if app_css:
        extra = Gtk.CssProvider()
        extra.load_from_data((app_css + _focus_ring_css(tokens)).encode("utf-8"))
        Gtk.StyleContext.add_provider_for_screen(screen, extra, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)

    return tokens


def check_contrast() -> int:
    """Verify every built-in accent across all modes passes WCAG contrast floors."""
    raw = json.loads((LAYER / "default/tokens.json").read_text(encoding="utf-8"))
    accents = raw["meta"]["accents"]
    modes = raw["modes"]
    failures = 0
    for mode_name, pal in modes.items():
        bg = pal["surface_1"]
        min_c = float(pal.get("accent_min_contrast", 4.5))
        for name, hx in accents.items():
            adapted, on_acc = adapt_accent(hx, bg, min_ratio=min_c, prefer_dark_fg=(mode_name == "dark"))
            r_bg = contrast_ratio(adapted, bg)
            r_fg = contrast_ratio(adapted, on_acc)
            if r_bg < min_c or r_fg < 4.5:
                print(f"FAIL {mode_name}/{name}: #{adapted} vs bg={r_bg:.2f} (need {min_c}), vs on_accent={r_fg:.2f}", file=sys.stderr)
                failures += 1
        # Check semantic ink tokens against surface_1 and surface_2
        for ink_key in ("ink_1", "ink_2"):
            for surf_key in ("surface_1", "surface_2"):
                r_ink = contrast_ratio(pal[ink_key], pal[surf_key])
                if r_ink < 4.5:
                    print(f"FAIL {mode_name}/{ink_key} on {surf_key}: {r_ink:.2f}", file=sys.stderr)
                    failures += 1
    if failures == 0:
        print(f"OK: {len(accents)} accents x {len(modes)} modes + semantic inks passed WCAG contrast")
    return 1 if failures else 0


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description="Prime Linux Design Token Compiler")
    ap.add_argument("--generate", action="store_true", help="Write all theme files")
    ap.add_argument("--desktop-assets", action="store_true", help="Also update desktop icons and print the active accent")
    ap.add_argument("--studio-state", action="store_true", help="Print the saved choices and undo status")
    ap.add_argument("--state-fields", action="store_true", help="NUL-separated fields for prime-theme")
    ap.add_argument("--resolved", action="store_true", help="Print resolved tokens JSON")
    ap.add_argument("--effects", action="store_true", help="Print saved animation and blur switches")
    ap.add_argument("--check-contrast", action="store_true", help="Verify WCAG contrast matrix")
    ap.add_argument("--home", default=None, help="Override HOME directory")
    ap.add_argument("--layer", default=None, help="Override layer directory")
    args = ap.parse_args(argv)
    if args.check_contrast:
        return check_contrast()
    if args.state_fields or args.studio_state:
        print_choices(Path(args.home or Path.home()), Path(args.layer or LAYER), args.studio_state)
        return 0
    if args.generate:
        t = generate_all(home=args.home, layer=args.layer, desktop_assets=args.desktop_assets)
        if args.desktop_assets:
            print(t["accent"])
        return 0
    if args.resolved:
        print(json.dumps(load_tokens(home=args.home, layer=args.layer), indent=2))
        return 0
    if args.effects:
        t = load_tokens(home=args.home, layer=args.layer)
        print(str(t["anim_enabled"]).lower(), str(t["blur_enabled"]).lower())
        return 0
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
