"""What an extracted Prime Core folder holds, and how to remove it cleanly.

Core writes nothing outside its own folder except what the user asks for:
personal add-ons (~/.config/prime/addons.d/NAME, from `prime-core create`) and apps
installed with the native package manager or Flatpak. Removal deletes the Core
folder only; personal add-ons go too only when asked; apps are never touched.
"""
from __future__ import annotations

import datetime
import fnmatch
import json
import os
import re
from pathlib import Path
import shutil
import subprocess

from prime_distro import CoreError

# What tools/package-core.sh puts in each archive. It reads these two lists from the
# committed copy of this file, so the archives and the removal check can't disagree.
# A trailing / marks a folder (everything in it).
CORE_ARCHIVE = [
    "LICENSE", "docs/CORE.md", "docs/COMPATIBILITY.md", "docs/ADDON-DEVELOPMENT.md",
    "docs/schemas/", "examples/addons/",
    "layer/bin/prime-core", "layer/lib/prime_apps.py", "layer/lib/prime_modules.py",
    "layer/lib/prime_distro.py", "layer/lib/prime_roles.py", "layer/lib/prime_core_files.py",
    "layer/lib/prime_catalogue.json", "layer/lib/prime_addon_kit.py", "layer/lib/prime_addon_cli.py",
]
ADDONS_ARCHIVE = ["docs/PACKS.md", "layer/addons/"]
# What Core itself adds inside its folder: bytecode beside the modules, and the
# previous collection that `addon install-collection` keeps.
WRITTEN = ["layer/lib/__pycache__/", "layer/.addons-previous/"]
EXPECTED = [p + "*" if p.endswith("/") else p for p in (*CORE_ARCHIVE, *ADDONS_ARCHIVE, *WRITTEN)]
MARKER = "# Written by Prime Core for the add-on "


def unexpected(root):
    """Files in root that neither archive put there."""
    found = []
    for path in sorted(p for p in root.rglob("*") if not p.is_dir() or p.is_symlink()):
        relative = path.relative_to(root).as_posix()
        if not any(fnmatch.fnmatchcase(relative, pattern) for pattern in EXPECTED):
            found.append(relative)
    return found


def removal_plan(root, personal, with_personal=False):
    root = Path(root).resolve()
    home = Path.home().resolve()
    managed = (home / ".local/share/prime-linux").resolve()
    if root == managed or managed in root.parents:
        raise CoreError("This Core belongs to the Prime desktop. Use prime-uninstall to remove the desktop.")
    if (root / ".git").exists():
        raise CoreError(f"{root} is a source checkout, not an extracted Core folder. Nothing removed.")
    if root in (home, Path("/")) or root in home.parents or not (root / "layer/bin/prime-core").is_file():
        raise CoreError(f"{root} does not look like an extracted Core folder. Nothing removed.")
    extra = unexpected(root)
    if extra:
        listed = ", ".join(extra[:5]) + (" …" if len(extra) > 5 else "")
        raise CoreError(f"{root} holds files Core didn't ship ({listed}). Move them out first. "
                        "Nothing removed.")
    targets = [root, *integration_files(root)]
    if with_personal and personal.is_dir():
        targets.extend(sorted(p for p in personal.iterdir() if (p / "portable.json").is_file()))
    return targets


INTEGRATION = re.compile(r"applications/prime-addon-[A-Za-z0-9_-]+--[A-Za-z0-9_-]+\.desktop"
                         r"|nemo/actions/prime-addon-[A-Za-z0-9_-]+--[A-Za-z0-9_-]+\.nemo_action", re.ASCII)


def _xdg(variable, default):
    return Path(os.environ.get(variable) or Path.home() / default)


def integration_files(root):
    """The menu entries and file actions this Core folder wrote for add-ons (they run
    root/layer/bin/prime-core, so they would be left pointing at nothing), and the
    records of them. Files someone else wrote are never listed."""
    core = str(Path(root) / "layer/bin/prime-core")
    data = _xdg("XDG_DATA_HOME", ".local/share")
    records = _xdg("XDG_STATE_HOME", ".local/state") / "prime/addon-integrations"
    found = []
    for record in sorted(records.glob("*.json")) if records.is_dir() else []:
        try:
            listed = json.loads(record.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            continue
        ours, theirs = [], 0
        for rel in listed if isinstance(listed, list) else []:
            # only the two places Core writes integrations to, by the names it uses
            if not (isinstance(rel, str) and INTEGRATION.fullmatch(rel)):
                continue
            path = data / rel
            if path.is_symlink() or not path.is_file():
                continue
            try:
                text = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError):
                continue
            if text.startswith(MARKER) and core in text:
                ours.append(path)
            else:
                theirs += 1
        found.extend(ours)
        if ours and not theirs:
            found.append(record)
    return found


def backup_folder(personal_folder):
    """Where --personal-addons moves a personal add-on instead of deleting it."""
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    return _xdg("XDG_DATA_HOME", ".local/share") / "prime/addon-backups" / f"{personal_folder.name}--removed-{stamp}"


def remove(targets, personal=None):
    """Delete targets; personal add-ons (folders in personal) are moved to a backup."""
    for target in targets:
        if personal is not None and target.parent == personal and target.is_dir() and not target.is_symlink():
            backup = backup_folder(target)
            backup.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(target), str(backup))
        elif target.is_symlink() or target.is_file():
            target.unlink()
        else:
            shutil.rmtree(target)
    for target in targets[1:]:
        parent = target.parent
        while parent.name in ("addons.d", "prime", "addon-integrations") and parent.is_dir() \
                and not any(parent.iterdir()):
            parent.rmdir()
            parent = parent.parent
    apps = _xdg("XDG_DATA_HOME", ".local/share") / "applications"
    if any(t.parent == apps for t in targets) and shutil.which("update-desktop-database"):
        subprocess.run(["update-desktop-database", str(apps)], stdout=subprocess.DEVNULL,
                       stderr=subprocess.DEVNULL)
    return targets


def kept(personal, with_personal):
    lines = []
    if not with_personal and personal.is_dir() and any(personal.glob("*/portable.json")):
        lines.append(f"Personal add-ons stay in {personal}. Add --personal-addons to move them to a backup as well.")
    lines.append("Apps you installed stay installed. Remove them with your package manager or Flatpak.")
    return lines

