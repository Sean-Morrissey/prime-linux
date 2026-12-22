"""Portable actions alongside the existing Prime desktop add-on format."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

SHIPPED = Path(__file__).resolve().parents[1] / "addons"
PERSONAL = Path(os.environ.get("PRIME_PERSONAL_ADDONS") or Path.home() / ".config/prime/addons.d")
NAME = re.compile(r"[a-z0-9][a-z0-9_-]{0,40}")


def directory(name):
    if not NAME.fullmatch(name):
        raise ValueError("Use a lower-case name with letters, digits, hyphens or underscores.")
    shipped = SHIPPED / name
    if (shipped / "addon.conf").is_file() or (shipped / "portable.json").is_file():
        return shipped
    return PERSONAL / name


def names():
    return sorted({p.parent.name for root in (SHIPPED, PERSONAL)
                   for p in root.glob("*/portable.json") if NAME.fullmatch(p.parent.name)})


def read(name, roles):
    path = directory(name) / "portable.json"
    if not path.is_file():
        raise ValueError(f"No portable actions for {name}. See prime-core list.")
    return validate(json.loads(path.read_text(encoding="utf-8")), name, roles)


def validate(data, name, roles):
    path = f"{name}/portable.json"
    if isinstance(data, dict) and data.get("version") == 2:
        import prime_addon_kit   # format 2 (docs/ADDON-DEVELOPMENT.md) lives in the toolkit
        manifest = prime_addon_kit.validate(data, name, roles)
        return manifest["title"], manifest["actions"]
    if not isinstance(data, dict) or type(data.get("version")) is not int or data["version"] != 1:
        raise ValueError(f"{name} needs a version 1 manifest.")
    title = data.get("title")
    actions = data.get("actions")
    if not isinstance(title, str) or not title.strip() or not title.isprintable():
        raise ValueError(f"Invalid title in {path}")
    if not isinstance(actions, dict) or not actions:
        raise ValueError(f"Expected named actions in {path}")
    for key, action in actions.items():
        if not NAME.fullmatch(key) or not isinstance(action, list) or len(action) < 2 or not all(
                isinstance(part, str) and part and part.isprintable() for part in action):
            raise ValueError(f"Invalid action {key!r} in {path}")
        verb, target, *args = action
        if verb == "open" and target in roles and not args:
            continue
        if verb == "exec" and re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.+-]*", target):
            continue
        if verb == "launch" and NAME.fullmatch(target) and len(args) == 1 and re.fullmatch(
                r"[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+){2,}", args[0]):
            continue
        raise ValueError(f"Unsupported action {key!r} in {path}")
    return title, actions


def create(name, action, roles):
    # Reserve the bundled names even when only the Core archive is present.
    target = directory(name)
    if name in {"gaming", "creator", "coding", "student", "ai"} or target.parent == SHIPPED:
        raise ValueError(f"{name} is a shipped add-on. Choose another name.")
    title = name.replace("-", " ").replace("_", " ").title()
    manifest = {"version": 1, "title": title, "actions": {"start": action}}
    validate(manifest, name, roles)
    menu = {"sections": [{"id": name, "label": title, "items": [
        {"id": f"{name}.start", "label": title, "kind": "run",
         "cmd": f"exec prime-core run {name} start"}]}]}
    # Reserve the directory first. Write addon.conf last so the desktop only
    # discovers the new entry once the menu and action are in place.
    target.mkdir(mode=0o700, parents=True)
    created = []
    try:
        for filename, content in [("menu.json", json.dumps(menu, indent=2)),
                                  ("portable.json", json.dumps(manifest, indent=2)),
                                  ("addon.conf", f'TITLE="{title}"\nDESCRIPTION="Personal Prime action"')]:
            path = target / filename
            with path.open("x", encoding="utf-8") as stream:
                created.append(path)
                stream.write(content + "\n")
    except OSError:
        for path in created:
            path.unlink(missing_ok=True)
        target.rmdir()
        raise
    return target


def command(action, desktop_command):
    verb, target, *args = action
    if verb == "open":
        return desktop_command(target)
    if verb == "exec":
        return action[1:]
    if shutil.which(target):
        return [target]
    if shutil.which("flatpak") and subprocess.run(
            ["flatpak", "info", args[0]], stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL).returncode == 0:
        return ["flatpak", "run", args[0]]
    raise ValueError(f"Install {target} or the Flatpak {args[0]} to use this action.")
