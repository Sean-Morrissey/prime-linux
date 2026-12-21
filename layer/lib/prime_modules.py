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
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict) or data.get("version") != 1:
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
