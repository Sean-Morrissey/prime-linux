#!/usr/bin/env python3
"""Validate layer/default/tokens.json, WCAG contrast, and generated theme outputs."""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
LAYER = REPO / "layer"
TOKENS_JSON = LAYER / "default/tokens.json"
PRIME_TOKENS = LAYER / "lib/prime_tokens.py"

sys.path.insert(0, str(LAYER / "lib"))
import prime_tokens  # noqa: E402

REQUIRED_TOP_KEYS = ("schema", "meta", "typography", "spacing", "motion", "elevation", "modes")
REQUIRED_DENSITY_KEYS = (
    "gaps_in",
    "gaps_out",
    "border_size",
    "radius_sm",
    "radius_md",
    "radius_lg",
    "radius_xl",
)
REQUIRED_MODE_KEYS = (
    "color_scheme",
    "gtk_theme",
    "icon_theme",
    "surface_0",
    "surface_1",
    "surface_2",
    "surface_3",
    "glass_bar_alpha",
    "glass_dock_alpha",
    "glass_card_alpha",
    "ink_1",
    "ink_2",
    "ink_3",
    "on_accent",
    "hairline",
    "border_strong",
    "hover",
    "active_fill",
    "selection_bg",
    "selection_fg",
    "focus",
    "ok",
    "warn",
    "danger",
    "info",
    "accent_min_contrast",
)
EXPECTED_THEME_FILES = (
    "tokens.css",
    "colors.css",
    "adw.css",
    "gtk3.css",
    "qt-colors.conf",
    "tokens.rasi",
    "colors.rasi",
    "fonts.rasi",
    "hyprland.conf",
    "hyprlock.conf",
    "hyprpaper.conf",
    "kitty.conf",
    "dock.css",
    "swayosd.css",
    "swaync.css",
    "resolved.json",
)


def validate_schema() -> None:
    data = json.loads(TOKENS_JSON.read_text(encoding="utf-8"))
    assert isinstance(data, dict), "tokens.json root must be an object"
    for k in REQUIRED_TOP_KEYS:
        assert k in data, f"tokens.json missing top-level key: {k}"
    assert data["schema"] == 1, f"unexpected schema version: {data['schema']!r}"

    meta = data["meta"]
    assert isinstance(meta.get("accents"), dict) and meta["accents"], "meta.accents must be non-empty"
    for name, hx in meta["accents"].items():
        assert isinstance(hx, str) and re.fullmatch(r"[0-9a-fA-F]{6}", hx), (
            f"accent {name!r} must be 6 hex digits, got {hx!r}"
        )

    assert isinstance(meta.get("presets"), dict) and meta["presets"], "meta.presets must be non-empty"
    for pname, spec in meta["presets"].items():
        assert isinstance(spec, dict) and spec.get("wallpaper") and spec.get("accent"), (
            f"preset {pname!r} must specify wallpaper and accent"
        )

    assert isinstance(meta.get("densities"), dict) and meta["densities"], "meta.densities must be non-empty"
    for dname, dspec in meta["densities"].items():
        for dk in REQUIRED_DENSITY_KEYS:
            assert isinstance(dspec.get(dk), (int, float)), f"density {dname!r} missing numeric {dk}"

    assert isinstance(meta.get("text_scales"), dict) and meta["text_scales"], "meta.text_scales must be non-empty"
    for tname, val in meta["text_scales"].items():
        assert isinstance(val, (int, float)) and val > 0, f"text_scale {tname!r} must be > 0"

    for tkey in ("ui", "ui_icons", "mono"):
        assert isinstance(data["typography"].get(tkey), list) and data["typography"][tkey], (
            f"typography.{tkey} must be a non-empty list"
        )

    modes = data["modes"]
    for mname in ("dark", "light", "high-contrast"):
        assert isinstance(modes.get(mname), dict), f"missing mode {mname!r}"
        for mk in REQUIRED_MODE_KEYS:
            assert mk in modes[mname], f"mode {mname!r} missing key {mk!r}"
    print("  PASS  tokens.json schema valid")


def check_contrast() -> None:
    res = subprocess.run(
        [sys.executable, str(PRIME_TOKENS), "--check-contrast"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode == 0, f"--check-contrast failed:\n{res.stdout}\n{res.stderr}"
    print(f"  PASS  {res.stdout.strip()}")


def check_generate_all() -> None:
    font_size_px_pt = re.compile(r"font-size:\s*[0-9.]+(px|pt)\b", re.I)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        home = root / "home"
        home.mkdir(parents=True, exist_ok=True)
        saved_env = {k: os.environ.get(k) for k in ("HOME", "XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME")}
        try:
            os.environ["HOME"] = str(home)
            os.environ["XDG_CONFIG_HOME"] = str(home / ".config")
            os.environ["XDG_STATE_HOME"] = str(home / ".local/state")
            os.environ["XDG_CACHE_HOME"] = str(home / ".cache")
            os.environ["XDG_DATA_HOME"] = str(home / ".local/share")
            resolved = prime_tokens.generate_all(home=home, layer=LAYER)
        finally:
            for k, v in saved_env.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v

        assert isinstance(resolved, dict) and resolved.get("schema") == 1
        theme_dir = home / ".config/prime/theme"
        # a fresh account that never chose a layout gets Tidy (side by side), not floating windows
        assert resolved.get("window_layout") == "tidy", resolved.get("window_layout")
        assert "float on, match:class .*" not in (theme_dir / "hyprland.conf").read_text(encoding="utf-8"), \
            "fresh account: every window floats"
        for fname in EXPECTED_THEME_FILES:
            p = theme_dir / fname
            assert p.is_file(), f"missing generated file: {fname}"
            text = p.read_text(encoding="utf-8")
            assert text.strip(), f"empty generated file: {fname}"
            if fname.endswith(".css"):
                if fname in ("tokens.css", "colors.css"):
                    assert ":root" not in text, f"GTK3-incompatible :root selector found in {fname}"
                hits = [
                    f"{fname}:{n}: {line.strip()}"
                    for n, line in enumerate(text.splitlines(), 1)
                    if font_size_px_pt.search(line)
                ]
                assert not hits, f"px/pt font-size found in generated CSS: {hits}"

        for ini in (home / ".config/gtk-3.0/settings.ini", home / ".config/gtk-4.0/settings.ini"):
            assert ini.is_file() and ini.read_text(encoding="utf-8").strip(), f"missing/empty {ini}"

        parsed = json.loads((theme_dir / "resolved.json").read_text(encoding="utf-8"))
        assert parsed.get("schema") == 1
    print(f"  PASS  generate_all() wrote {len(EXPECTED_THEME_FILES)} non-empty theme files with zero px/pt font sizes")


def main() -> int:
    validate_schema()
    check_contrast()
    check_generate_all()
    print("\nALL PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
