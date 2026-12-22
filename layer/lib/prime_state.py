"""The settings files Prime writes for you: telling a missing one from a damaged one.

A missing file is fine — it means "nothing chosen yet", so the defaults apply. A file
that is there but can't be read, or doesn't make sense, is not: carrying on with the
defaults and saving would replace everything that was in it. So nothing is written over
such a file (guard), and only the person decides what happens to it — keep it, or start
fresh, which moves it untouched to ~/.config-backups/damaged (set_aside).
"""
from __future__ import annotations

import datetime
import json
import os

HOME = os.path.expanduser("~")
KEPT = os.path.join(HOME, ".config-backups/damaged")

# kind -> (file name, what it is called, what it holds, the parts it must have if
# present, follows XDG_CONFIG_HOME) — the last as the tool that owns the file does it
FILES = {
    "settings": ("settings.json", "settings file",
                 "your desktop settings: windows, dock, bar, keyboard, mouse, power, shortcuts and app rules",
                 {"settings": dict, "shortcuts": list, "shortcut_changes": list, "window_rules": list}, False),
    "notifications": ("notifications.json", "notifications file", "what each app's notifications may do",
                      {"apps": dict}, True),
    "shortcut-apps": ("shortcut-apps.json", "shortcut apps file", "the apps you chose for the app shortcuts", {}, True),
    "backup": ("backup.json", "backup settings file",
               "which drive you back up to (the backups themselves are not affected)", {}, True),
    "timetable": ("timetable.json", "timetable file", "your classes and reminders",
                  {"classes": list, "reminders": list}, False),
}


class Damaged(Exception):
    """The file is there but can't be used. The message is for the person; why is the
    short form of it ("is damaged", "can't be opened")."""

    def __init__(self, name, why):
        super().__init__(f"Your {name} {why}, so nothing was changed. Open Settings to keep it or start fresh.")
        self.why = why


def path(kind):
    name, *_, xdg = FILES[kind]
    base = (os.environ.get("XDG_CONFIG_HOME") if xdg else "") or os.path.join(HOME, ".config")
    return os.path.join(base, "prime", name)


def read(kind):
    """What the file holds; {} when there is no file. Raises Damaged, never guesses."""
    file, name, parts = path(kind), FILES[kind][1], FILES[kind][3]
    try:
        with open(file, encoding="utf-8") as f:
            data = json.load(f)
    except FileNotFoundError:
        if not os.path.islink(file):
            return {}
        why = "can't be opened"                     # a link to something that isn't there now
    except OSError:
        why = "can't be opened"
    except (ValueError, RecursionError):            # not JSON, or not even text
        why = "is damaged"
    else:
        if isinstance(data, dict) and all(isinstance(data.get(k, t()), t) for k, t in parts.items()):
            return data
        why = "is damaged"
    raise Damaged(name, why)


def guard(kind):
    """Call before saving: raises Damaged when saving would replace a file that can't be used."""
    read(kind)


def damaged():
    """The kinds of file that need the person's decision, and what is wrong: {kind: why}."""
    out = {}
    for kind in FILES:
        try:
            read(kind)
        except Damaged as e:
            out[kind] = e.why
    return out


def set_aside(kind):
    """Move the file, exactly as it is, out of the way. Returns where it is kept. It goes
    outside ~/.config: a file that can't be opened there would stop every desktop backup."""
    os.makedirs(KEPT, mode=0o700, exist_ok=True)
    base = os.path.join(KEPT, f"{FILES[kind][0]}.damaged-{datetime.datetime.now():%Y%m%d-%H%M%S}")
    kept, n = base, 1
    while os.path.lexists(kept):
        n += 1
        kept = f"{base}-{n}"
    os.rename(path(kind), kept)
    return kept
