"""Which app a Prime app shortcut opens (Super+M music, Super+N notes, …).

Every kind is answered the same way, first match wins:
  1. the app chosen for it in Settings → Apps → Shortcut apps
     (~/.config/prime/shortcut-apps.json, {"music": "spotify.desktop"})
  2. for email, the default email app (also Settings → Apps)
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
import subprocess

KINDS = {
    "music": {"label": "Music", "keys": "Super+M", "cats": {"Music"},
              "prefer": ["spotify-launcher", "spotify", "com.spotify.Client", "tidal-hifi",
                         "com.mastermindzh.tidal-hifi", "org.gnome.Music", "io.bassi.Amberol",
                         "org.kde.elisa", "rhythmbox", "org.gnome.Rhythmbox3", "strawberry"]},
    "notes": {"label": "Notes", "keys": "Super+N", "cats": {"TextEditor"},
              "prefer": ["obsidian", "md.obsidian.Obsidian", "org.gnome.TextEditor", "org.kde.kate",
                         "org.gnome.gedit", "mousepad", "org.xfce.mousepad"]},
    "chat": {"label": "Chat", "keys": "Super+Shift+D", "cats": {"InstantMessaging", "Chat"},
             "prefer": ["discord", "com.discordapp.Discord", "vesktop", "dev.vencord.Vesktop",
                        "signal-desktop", "org.signal.Signal", "org.telegram.desktop",
                        "im.riot.Riot", "element-desktop", "slack", "com.slack.Slack"]},
    "mail": {"label": "Email", "keys": "Super+Ctrl+M", "cats": {"Email"},
             "mime": "x-scheme-handler/mailto",
             "prefer": ["thunderbird", "org.mozilla.Thunderbird", "betterbird", "org.gnome.Evolution",
                        "org.gnome.Geary", "geary"]},
    "calculator": {"label": "Calculator", "keys": "Super+Ctrl+C", "cats": {"Calculator"},
                   "prefer": ["org.gnome.Calculator", "qalculate-gtk", "io.github.Qalculate",
                              "org.kde.kcalc", "galculator", "speedcrunch"]},
}


def _data_dirs() -> list[str]:
    home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    rest = os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    dirs = [home] + [d for d in rest.split(":") if d]
    dirs += ["/var/lib/flatpak/exports/share", os.path.join(home, "flatpak/exports/share")]
    return list(dict.fromkeys(dirs))


def _config_home() -> str:
    return os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")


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
            if not fn.endswith(".desktop") or fn in apps:
                continue
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read(os.path.join(folder, fn), encoding="utf-8")
                e = cp["Desktop Entry"]
            except (configparser.Error, KeyError, UnicodeDecodeError, OSError):
                continue
            hidden = e.get("NoDisplay", "false").lower() == "true" or e.get("Hidden", "false").lower() == "true"
            apps[fn] = {"name": e.get("Name", fn[:-8]), "hidden": hidden or e.get("Type", "Application") != "Application",
                        "cats": {c for c in e.get("Categories", "").split(";") if c}}
    return {k: v for k, v in apps.items() if not v["hidden"]}


def choices(kind: str, apps: dict | None = None) -> list[str]:
    """Installed apps of this kind, best first."""
    spec, apps = KINDS[kind], installed() if apps is None else apps
    out = [p + ".desktop" for p in spec["prefer"] if p + ".desktop" in apps]
    out += sorted((i for i, a in apps.items() if a["cats"] & spec["cats"] and i not in out),
                  key=lambda i: apps[i]["name"].casefold())
    return out


def chosen() -> dict[str, str]:
    try:
        with open(os.path.join(_config_home(), "prime/shortcut-apps.json"), encoding="utf-8") as f:
            data = json.load(f)
        return {k: v for k, v in data.items() if k in KINDS and isinstance(v, str)} if isinstance(data, dict) else {}
    except (OSError, ValueError):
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
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)
        f.write("\n")
    os.replace(tmp, path)


def _mime_default(mime: str) -> str:
    try:
        return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True,
                              timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def resolve(kind: str, apps: dict | None = None, use_choice: bool = True) -> str:
    """The desktop id the shortcut opens, or "" when nothing fits is installed.
    use_choice=False: what Automatic would pick."""
    apps = installed() if apps is None else apps
    pick = chosen().get(kind, "") if use_choice else ""
    if pick in apps:
        return pick
    mime = KINDS[kind].get("mime")
    if mime:
        d = _mime_default(mime)
        if d in apps:
            return d
    found = choices(kind, apps)
    return found[0] if found else ""
