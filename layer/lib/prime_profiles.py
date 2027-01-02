"""Local desktop profiles and strictly data-only, portable gallery entries."""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import select
import stat
import subprocess
import sys
import tempfile

import prime_tokens

LAYER = Path(__file__).resolve().parents[1]
WALLS = LAYER / "wallpapers"
GALLERY = LAYER / "default/themes"
HOME = Path.home()
CFG = HOME / ".config/prime"
SAVED = CFG / "profiles"
LAST = CFG / "profile-previous.json"
PENDING = CFG / "profile-pending.json"
LIMIT = 16384
SECONDS = 20
LAYOUTS = {"classic": "Clock in the middle", "workspaces": "Workspaces in the middle",
           "media": "Music in the middle"}
CHOICES = {"layout": tuple(LAYOUTS), "mode": ("dark", "light", "high-contrast"),
           "density": ("standard", "compact", "sharp", "spacious"),
           "text": ("small", "default", "large", "larger")}
BOUNDS = {"gaps": (0, 40), "gaps_in": (0, 24), "gaps_out": (0, 32),
          "rounding": (0, 30), "border_size": (0, 4)}
MANAGED = ("appearance_mode", "look", "bar_layout", *BOUNDS)


def unique(pairs):
    obj = dict(pairs)
    if len(obj) != len(pairs):
        raise ValueError("A field appears twice.")
    return obj


def read_json(path):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as source:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError("Choose a regular file.")
        data = source.read(LIMIT + 1)
    if len(data) > LIMIT:
        raise ValueError("Theme files must be 16 KiB or smaller.")
    try:
        return json.loads(data.decode("utf-8"), object_pairs_hook=unique)
    except (ValueError, RecursionError):
        raise ValueError("Choose a valid Prime theme file.") from None


def name_of(name):
    if not isinstance(name, str) or not re.fullmatch(r"[\w][\w -]{0,47}", name) or name != name.strip():
        raise ValueError("Use 1–48 letters, numbers, spaces, underscores or hyphens.")
    return name


def check_geometry(geometry):
    if not isinstance(geometry, dict):
        raise ValueError("Invalid window spacing.")
    for k, v in geometry.items():
        if k not in BOUNDS or type(v) is not int or not BOUNDS[k][0] <= v <= BOUNDS[k][1]:
            raise ValueError("Invalid window spacing.")


def validate(item, *, local=False):
    """The portable format has no paths, URLs, code, CSS, archives or binary assets."""
    fields = {"name", "version", "wallpaper", "accent", "adaptive", *CHOICES}
    if not isinstance(item, dict) or set(item) not in (fields, fields | {"geometry"}):
        raise ValueError("Unexpected or missing theme fields.")
    name_of(item["name"])
    if type(item["version"]) is not int or item["version"] != 1:
        raise ValueError("This theme version is unsupported.")
    if type(item["adaptive"]) is not bool or not isinstance(item["accent"], str) or not re.fullmatch(
            "[0-9a-f]{6}", item["accent"]):
        raise ValueError("Invalid colour settings.")
    for field, allowed in CHOICES.items():
        if item[field] not in allowed:
            raise ValueError(f"Invalid {field}.")
    check_geometry(item.get("geometry", {}))
    wall = item["wallpaper"]
    if not isinstance(wall, str) or not wall.isprintable() or len(wall) > 4096:
        raise ValueError("Invalid wallpaper.")
    if local and Path(wall).is_absolute():
        if not Path(wall).is_file() or any(c in wall for c in "#$"):
            raise ValueError("Choose an available wallpaper with a simple name.")
    elif not re.fullmatch(r"prime-[a-z0-9-]+\.jpg", wall) or not (WALLS / wall).is_file() or (WALLS / wall).is_symlink():
        raise ValueError("Shared themes must use a wallpaper supplied with Prime.")
    return item


def load(path, *, local=False):
    return validate(read_json(path), local=local)


def save_new(path, data):
    """Publish only a complete file, without replacing an existing file or symlink."""
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, encoding="utf-8", delete=False) as out:
        tmp = Path(out.name)
        try:
            json.dump(data, out, indent=2, ensure_ascii=False)
            out.write("\n")
            out.flush()
            os.fsync(out.fileno())
            os.link(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)


def profiles():
    for folder in (GALLERY, SAVED):
        if folder.is_symlink():
            continue
        for p in sorted(folder.glob("*.json")):
            try:
                entry = load(p, local=folder == SAVED)
                if p.stem == entry["name"]:
                    yield dict(entry, built_in=folder == GALLERY)
            except (ValueError, OSError):
                continue  # a damaged entry must not hide the other profiles


def saved(name):
    name = name_of(name)
    for folder in (GALLERY, SAVED):
        path = folder / (name + ".json")
        if not folder.is_symlink() and path.exists():
            entry = load(path, local=folder == SAVED)
            if entry["name"] == name:
                return entry
    raise ValueError("That profile isn't available.")


def current(settings):
    choices = prime_tokens.theme_choices(HOME, LAYER)
    wall = Path(choices["wallpaper"]).resolve()
    # Match the compiler when a direct Studio edit follows a Settings preset.
    density = choices["density"] or settings.get("look") or "standard"
    if density in ("rounded", "airy"):
        density = "standard" if density == "rounded" else "spacious"
    return validate(dict(name="Current", version=1, wallpaper=wall.name if wall.parent == WALLS else str(wall),
                         accent=choices["accent"], adaptive=choices["adaptive"], text=choices["text"],
                         mode=choices["mode"] or settings.get("appearance_mode", "dark"),
                         density=density,
                         layout=settings.get("bar_layout", "classic"),
                         geometry={k: settings[k] for k in BOUNDS if k in settings}), local=True)


def capture(settings):
    return {"profile": current(settings), "settings": {k: settings[k] for k in MANAGED if k in settings}}


def destination(profile):
    s = dict(profile.get("geometry", {}), bar_layout=profile["layout"], appearance_mode=profile["mode"],
             look=profile["density"])
    return {"profile": profile, "settings": s}


def validate_snapshot(snapshot):
    if (not isinstance(snapshot, dict) or set(snapshot) not in (
            {"profile", "settings"}, {"profile", "settings", "layout_only"})
            or type(snapshot.get("layout_only", False)) is not bool):
        raise ValueError("Invalid restore point.")
    validate(snapshot["profile"], local=True)
    values = snapshot["settings"]
    if not isinstance(values, dict) or set(values) - set(MANAGED):
        raise ValueError("Invalid saved settings.")
    for key, field in (("appearance_mode", "mode"), ("bar_layout", "layout"), ("look", "density")):
        if key == "look" and values.get(key) in ("rounded", "airy"):
            continue
        if key in values and values[key] not in CHOICES[field]:
            raise ValueError("Invalid saved appearance.")
    check_geometry({k: v for k, v in values.items() if k in BOUNDS})


def install(api, snapshot):
    validate_snapshot(snapshot)
    state = api.load_state()
    settings = state["settings"]
    before = current(settings)
    p = snapshot["profile"]
    # A bar-only preview needs no compositor or theme rewrites. Keep the
    # standalone keyboard route usable even when Hyprland's file is damaged.
    if snapshot.get("layout_only"):
        settings.pop("bar_layout", None)
        if "bar_layout" in snapshot["settings"]:
            settings["bar_layout"] = snapshot["settings"]["bar_layout"]
        api.save_state(state)
        if api.live() and api.run([str(LAYER / "bin/prime-bar"), "reload"], timeout=15).returncode:
            raise ValueError("The bar did not reload.")
        if api.load_state()["settings"].get("bar_layout", "classic") != p["layout"]:
            raise ValueError("The bar layout could not be saved.")
        return
    for key in MANAGED:
        settings.pop(key, None)
    settings.update(snapshot["settings"])
    api.write_hypr(state)
    api.save_state(state)
    theme = str(LAYER / "bin/prime-theme")
    args = [theme, "--studio-apply", str(WALLS / p["wallpaper"]), p["accent"], p["text"],
            p["mode"], p["density"], str(int(p["adaptive"]))]
    result = api.run(args, timeout=45)
    if result.returncode:
        raise ValueError(result.stderr.strip() or "Could not apply the theme.")
    same_theme = all(before[k] == p[k] for k in ("wallpaper", "accent", "mode", "density", "text", "adaptive"))
    # Studio generated the new assets with the saved geometry unless the theme
    # was unchanged. Only geometry-only updates need a separate generation.
    if ((same_theme and before["geometry"] != p.get("geometry", {}))
            or not (CFG / "theme/resolved.json").is_file()):
        if api.run([theme, "--apply"], timeout=45).returncode:
            raise ValueError("Could not generate the appearance.")
    if api.live():
        if api.run(["hyprctl", "reload"], timeout=10).returncode:
            raise ValueError("The window manager did not reload.")
        # The Studio already reloads Waybar for theme changes. A layout alone
        # doesn't trigger Studio's reload, so explicitly refresh in that case.
        if same_theme and api.run([str(LAYER / "bin/prime-bar"), "reload"], timeout=15).returncode:
            raise ValueError("The bar did not reload.")
    actual = current(api.load_state()["settings"])
    if actual != dict(p, name="Current", geometry=p.get("geometry", {})):
        raise ValueError("The desktop did not save the requested profile.")


def confirmed():
    """EOF (including a crashed Settings window), Escape and timeout all mean revert."""
    print("preview", flush=True)
    ready, _, _ = select.select([sys.stdin], [], [], SECONDS)
    return bool(ready) and os.read(sys.stdin.fileno(), 32) == b"keep\n"


def change(api, action, value):
    with api.settings_lock():
        old = capture(api.load_state()["settings"])
        validate_snapshot(old)
        if action == "undo":
            source = PENDING if PENDING.exists() else LAST
            if not source.is_file():
                raise ValueError("There is no previous profile.")
            target = read_json(source)
        elif action in ("layout", "preview-layout"):
            if value not in LAYOUTS:
                raise ValueError("Choose a known layout.")
            target = {"profile": dict(old["profile"], layout=value), "layout_only": True,
                      "settings": dict(old["settings"], bar_layout=value)}
        else:
            target = destination(saved(value))
        validate_snapshot(target)
        if target.get("layout_only"):
            old["layout_only"] = True
        if action != "undo" and PENDING.exists():
            raise ValueError("Restore the previous desktop before trying another profile.")
        if (target["profile"]["layout"] != old["profile"]["layout"]
                and (HOME / ".config/waybar/config.jsonc").is_file()):
            raise ValueError("Your own Waybar configuration controls the layout.")
        if not api.backup("desktop-profile"):
            raise ValueError("Could not back up the desktop. Check free space.")
        if action != "undo":
            api._atomic_write_text(PENDING, json.dumps(old, ensure_ascii=False), 0o600)
        try:
            install(api, target)
            keep = not action.startswith("preview") or confirmed()
            if keep:
                if action == "undo":
                    source.unlink()
                else:
                    os.replace(PENDING, LAST)
        except (Exception, KeyboardInterrupt):
            install(api, old)
            if action != "undo":
                PENDING.unlink(missing_ok=True)
            raise
        if not keep:
            install(api, old)
            PENDING.unlink(missing_ok=True)
        api.audit({"actor": "user", "tool": "desktop_profile", "status": "done",
                   "summary": "restored the previous desktop" if action == "undo" or not keep
                   else "changed the desktop profile"})
        print("kept" if keep else "reverted")


def command(api, args):
    try:
        action = args[0] if args else "list"
        if action in ("list", "current", "undo") and len(args) <= 1:
            if action == "list":
                print(json.dumps(list(profiles())))
            elif action == "current":
                print(json.dumps(current(api.load_state()["settings"])))
            else:
                change(api, action, None)
        elif action == "export" and len(args) == 3:
            save_new(Path(args[2]), validate(saved(args[1])))
        elif len(args) == 2 and action in ("preview", "apply", "layout", "preview-layout"):
            change(api, action, args[1])
        elif len(args) == 2 and action in ("import", "save", "remove", "inspect"):
            if action == "inspect":
                print(json.dumps(load(Path(args[1]))))
                return 0
            if SAVED.is_symlink():
                raise ValueError("The profiles folder cannot be a symbolic link.")
            SAVED.mkdir(mode=0o700, parents=True, exist_ok=True)
            if action == "remove":
                (SAVED / (name_of(args[1]) + ".json")).unlink()
                return 0
            item = (load(Path(args[1])) if action == "import" else
                    dict(current(api.load_state()["settings"]), name=name_of(args[1])))
            if (GALLERY / (item["name"] + ".json")).exists():
                raise ValueError("That name belongs to a built-in profile.")
            save_new(SAVED / (item["name"] + ".json"), item)
        else:
            raise ValueError("Use list, current, save, remove, import, inspect, export, preview, apply, layout or undo.")
        return 0
    except (ValueError, OSError, api.Refuse, subprocess.TimeoutExpired) as exc:
        print(str(exc), file=sys.stderr)
        return 1
