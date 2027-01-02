"""Which app a Prime app shortcut opens (Super+M music, Super+N notes, …).

Every kind is answered the same way, first match wins:
  1. the app chosen for it in Settings → Apps → Shortcut apps
     (~/.config/prime/shortcut-apps.json, {"music": "spotify.desktop"})
  2. the user's matching default in Settings (music, notes, email)
  3. the best-known installed app of that kind (a streaming music app before a
     local player, Obsidian before a plain editor, …)
  4. any installed app whose desktop file says it is that kind
Nothing installed: the caller offers the App Store.

Desktop files are read directly (no GTK), so the shortcut is quick and this
works in tests with a throwaway XDG_DATA_HOME.
"""
from __future__ import annotations

import configparser
import json
import os
import shutil
import stat
import subprocess
import tempfile

KINDS = {
    "music": {"label": "Music", "keys": "Super+M", "cats": {"Music"},
              "defaults": ("audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav"),
              "prefer": ["spotify-launcher", "spotify", "com.spotify.Client", "tidal-hifi",
                         "com.mastermindzh.tidal-hifi", "org.gnome.Music", "io.bassi.Amberol",
                         "org.kde.elisa", "rhythmbox", "org.gnome.Rhythmbox3", "strawberry"]},
    "notes": {"label": "Notes", "keys": "Super+N", "cats": {"TextEditor"},
              "defaults": ("text/markdown", "text/plain"),
              "prefer": ["obsidian", "md.obsidian.Obsidian", "org.gnome.TextEditor", "org.kde.kate",
                         "org.gnome.gedit", "mousepad", "org.xfce.mousepad"]},
    "chat": {"label": "Chat", "keys": "Super+Shift+D", "cats": {"InstantMessaging", "Chat"},
             "prefer": ["discord", "com.discordapp.Discord", "vesktop", "dev.vencord.Vesktop",
                        "signal-desktop", "org.signal.Signal", "org.telegram.desktop",
                        "im.riot.Riot", "element-desktop", "slack", "com.slack.Slack"]},
    "mail": {"label": "Email", "keys": "Super+Ctrl+M", "cats": {"Email"},
             "mime": "x-scheme-handler/mailto", "defaults": ("x-scheme-handler/mailto",),
             "prefer": ["thunderbird", "org.mozilla.Thunderbird", "betterbird", "org.gnome.Evolution",
                        "org.gnome.Geary", "geary"]},
    "calculator": {"label": "Calculator", "keys": "Super+Ctrl+C", "cats": {"Calculator"},
                   "prefer": ["org.gnome.Calculator", "qalculate-gtk", "io.github.Qalculate",
                              "org.kde.kcalc", "galculator", "speedcrunch"]},
}


def _data_dirs() -> list[str]:
    home = _xdg("XDG_DATA_HOME", "~/.local/share")
    rest = [p for p in os.getenv("XDG_DATA_DIRS", "").split(":") if os.path.isabs(p)]
    dirs = [home] + (rest or ["/usr/local/share", "/usr/share"])
    dirs += ["/var/lib/flatpak/exports/share", os.path.join(home, "flatpak/exports/share")]
    return list(dict.fromkeys(dirs))


def _xdg(name, default):
    path = os.getenv(name, "")
    return path if os.path.isabs(path) else os.path.expanduser(default)


def _config_home() -> str:
    return _xdg("XDG_CONFIG_HOME", "~/.config")


def _read(path, limit):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_NOCTTY), "rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            raise ValueError("Expected a regular file")
        data = f.read(limit + 1)
    if len(data) > limit:
        raise ValueError("File too large")
    return data.decode("utf-8")


def _valid_id(name):
    return (isinstance(name, str) and name.endswith(".desktop") and name.isprintable() and "/" not in name
            and not name.startswith("-"))


def user_defaults():
    """Explicit choices only. Let GIO handle system, inherited and added associations on file open."""
    config = _config_home()
    desktops = os.getenv("XDG_CURRENT_DESKTOP", "").lower().split(":")
    paths = [os.path.join(config, d + "-mimeapps.list") for d in desktops
             if d and all(c.isalnum() or c in "_-" for c in d)]
    paths += [os.path.join(config, "mimeapps.list"),
              os.path.join(_data_dirs()[0], "applications/mimeapps.list")]
    result = {}
    for path in paths:
        try:
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            cp.read_string(_read(path, 1024 * 1024))
            for key, value in cp["Default Applications"].items():
                for name in value.split(";"):
                    if _valid_id(name.strip()):
                        result.setdefault(key, []).append(name.strip())
        except (configparser.Error, KeyError, OSError, ValueError):
            continue
    return result


def _entry(folder, name):
    """None means absent. An unusable override must still mask the system copy."""
    path = os.path.join(folder, "applications", name)
    try:
        cp = configparser.ConfigParser(interpolation=None, strict=False)
        cp.read_string(_read(path, 1024 * 1024))
        e = cp["Desktop Entry"]
        if (e.get("Hidden", "").lower() == "true" or e.get("NoDisplay", "").lower() == "true"
                or e.get("Type", "Application") != "Application"):
            return {}
        program = e.get("TryExec", "").strip()
        if program and (("/" in program and not os.path.isabs(program)) or not shutil.which(program)):
            return {}
        desktops = set(os.getenv("XDG_CURRENT_DESKTOP", "").split(":")) - {""}
        if desktops and ((e.get("OnlyShowIn") and desktops.isdisjoint(e["OnlyShowIn"].split(";")))
                         or desktops.intersection(e.get("NotShowIn", "").split(";"))):
            return {}
        return {"name": e.get("Name", name[:-8]), "exec": e.get("Exec", ""),
                "icon": e.get("Icon", ""), "comment": e.get("Comment", ""),
                "cats": {c for c in e.get("Categories", "").split(";") if c}}
    except FileNotFoundError:
        return None
    except (configparser.Error, KeyError, OSError, ValueError):
        return {}


def installed() -> dict[str, dict]:
    """{desktop id: {"name", "cats"}} for the apps shown in the menu. A user's own
    file hides the system one with the same id, as in every menu."""
    apps: dict[str, dict] = {}
    for d in _data_dirs():
        folder = os.path.join(d, "applications")
        try:
            names = sorted(os.listdir(folder))
        except OSError:
            continue
        for fn in names:
            if not _valid_id(fn) or fn in apps:
                continue
            candidate = _entry(d, fn)
            if candidate is not None:
                apps[fn] = candidate
    return {k: v for k, v in apps.items() if v}


def choices(kind: str, apps: dict | None = None) -> list[str]:
    """Installed apps of this kind, best first."""
    spec, apps = KINDS[kind], installed() if apps is None else apps
    out = [p + ".desktop" for p in spec["prefer"] if p + ".desktop" in apps]
    out += sorted((i for i, a in apps.items() if a["cats"] & spec["cats"] and i not in out),
                  key=lambda i: apps[i]["name"].casefold())
    return out


def chosen() -> dict[str, str]:
    try:
        data = json.loads(_read(os.path.join(_config_home(), "prime/shortcut-apps.json"), 65536))
        return {k: v for k, v in data.items() if k in KINDS and isinstance(v, str)} if isinstance(data, dict) else {}
    except (OSError, ValueError, RecursionError):
        return {}


def choose(kind: str, app_id: str) -> None:
    """Remember the app for a kind ("" = let Prime pick again)."""
    data = chosen()
    if app_id:
        data[kind] = app_id
    else:
        data.pop(kind, None)
    path = os.path.join(_config_home(), "prime/shortcut-apps.json")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=1)
            f.write("\n")
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def _mime_default(mime: str) -> str:
    try:
        return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True,
                              timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def launch_command(app):
    """Launch by desktop ID or absolute desktop file. Never interpret an Exec line as shell."""
    if _valid_id(app):
        if shutil.which("gtk-launch"):
            return ["gtk-launch", app]
        if shutil.which("gio"):
            for folder in _data_dirs():
                entry = _entry(folder, app)
                if entry is not None:
                    if entry:
                        return ["gio", "launch", os.path.join(folder, "applications", app)]
                    break
    return []


def resolve(kind: str, apps: dict | None = None, use_choice: bool = True, *, defaults=None) -> str:
    """The desktop id the shortcut opens, or "" when nothing fits is installed.
    use_choice=False: what Automatic would pick."""
    def visible(name):
        if apps is not None:
            return name in apps
        if _valid_id(name):
            for folder in _data_dirs():
                candidate = _entry(folder, name)
                if candidate is not None:
                    return bool(candidate)
        return False

    pick = chosen().get(kind, "") if use_choice else ""
    if visible(pick):
        return pick
    types = KINDS[kind].get("defaults")
    if types:
        if defaults is None:
            defaults = user_defaults()
        for key in types:
            for name in defaults.get(key, ()):
                if visible(name):
                    return name
    mime = KINDS[kind].get("mime")
    if mime:
        d = _mime_default(mime)
        if visible(d):
            return d
    # Typical shortcut presses need only one desktop entry. Scan every category
    # only when no configured or known app is available.
    if apps is None:
        for preferred in KINDS[kind]["prefer"]:
            if visible(preferred + ".desktop"):
                return preferred + ".desktop"
    found = choices(kind, apps)
    return found[0] if found else ""
