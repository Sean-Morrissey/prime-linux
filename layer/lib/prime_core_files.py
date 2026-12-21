"""What an extracted Prime Core folder holds, and how to remove it cleanly.

Core writes nothing outside its own folder except what the user asks for:
personal add-ons (~/.config/prime/addons.d/NAME, from `prime-core create`) and apps
installed with the native package manager or Flatpak. Removal deletes the Core
folder only; personal add-ons go too only when asked; apps are never touched.
"""
from __future__ import annotations

import fnmatch
from pathlib import Path
import shutil

from prime_distro import CoreError

# Every path the Core and add-on archives contain (tools/package-core.sh), plus
# bytecode Python may write beside the modules.
EXPECTED = ["LICENSE", "docs/CORE.md", "docs/PACKS.md", "docs/COMPATIBILITY.md",
            "layer/bin/prime-core", "layer/lib/prime_*.py", "layer/lib/prime_catalogue.json",
            "layer/lib/__pycache__/*", "layer/addons/*"]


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
    if (root / ".git").exists():
        raise CoreError(f"{root} is a source checkout, not an extracted Core folder. Nothing removed.")
    if root == managed or managed in root.parents:
        raise CoreError("This Core belongs to the Prime desktop. Use prime-uninstall to remove the desktop.")
    if root in (home, Path("/")) or root in home.parents or not (root / "layer/bin/prime-core").is_file():
        raise CoreError(f"{root} does not look like an extracted Core folder. Nothing removed.")
    extra = unexpected(root)
    if extra:
        listed = ", ".join(extra[:5]) + (" …" if len(extra) > 5 else "")
        raise CoreError(f"{root} holds files Core didn't ship ({listed}). Move them out first. "
                        "Nothing removed.")
    targets = [root]
    if with_personal and personal.is_dir():
        targets.extend(sorted(p for p in personal.iterdir() if (p / "portable.json").is_file()))
    return targets


def remove(targets):
    for target in targets:
        if target.is_symlink() or target.is_file():
            target.unlink()
        else:
            shutil.rmtree(target)
    for target in targets[1:]:
        parent = target.parent
        while parent.name in ("addons.d", "prime") and parent.is_dir() and not any(parent.iterdir()):
            parent.rmdir()
            parent = parent.parent
    return targets


def kept(personal, with_personal):
    lines = []
    if not with_personal and personal.is_dir() and any(personal.glob("*/portable.json")):
        lines.append(f"Personal add-ons stay in {personal}. Add --personal-addons to remove them too.")
    lines.append("Apps you installed stay installed. Remove them with your package manager or Flatpak.")
    return lines

