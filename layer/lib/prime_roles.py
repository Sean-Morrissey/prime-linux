"""Desktop roles for Prime Core: "open terminal", "open files PATH", "open display".

Each role lists, per desktop, the commands that do it with tools the desktop
already ships, then generic fallbacks. The first installed one wins. Nothing is
launched here; callers get an argument list.
"""
from __future__ import annotations

import os
from pathlib import Path
import shutil

import prime_apps
from prime_distro import CoreError, MISSING

ROLES = ["files", "terminal", "display", *prime_apps.KINDS]

DESKTOPS = {"hyprland": "Hyprland", "gnome": "GNOME", "kde": "KDE Plasma", "xfce": "Xfce",
            "cinnamon": "Cinnamon", "mate": "MATE", "lxqt": "LXQt", "sway": "Sway",
            "niri": "Niri", "cosmic": "COSMIC"}

TERMINALS = {
    "hyprland": ["kitty", "foot", "alacritty"],
    "gnome": ["ptyxis", "kgx", "gnome-terminal"],
    "kde": ["konsole"],
    "xfce": ["xfce4-terminal"],
    "cinnamon": ["gnome-terminal", "xterm"],
    "mate": ["mate-terminal"],
    "lxqt": ["qterminal"],
    "sway": ["foot", "alacritty"],
    "niri": ["alacritty", "foot"],
    "cosmic": ["cosmic-term"],
}
GENERIC_TERMINALS = ["xdg-terminal-exec", "x-terminal-emulator", "kitty", "konsole", "gnome-terminal",
                     "kgx", "ptyxis", "xfce4-terminal", "alacritty", "foot", "xterm"]
FILE_MANAGERS = {
    "hyprland": ["nemo", "nautilus", "thunar", "dolphin", "pcmanfm-qt"],
    "gnome": ["nautilus"],
    "kde": ["dolphin"],
    "xfce": ["thunar"],
    "cinnamon": ["nemo"],
    "mate": ["caja"],
    "lxqt": ["pcmanfm-qt"],
    "cosmic": ["cosmic-files"],
}


def desktop(env=None):
    """Choose a desktop adapter, preferring specific sessions over compatibility tokens."""
    env = os.environ if env is None else env
    names = ":".join(env.get(key, "") for key in ("XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP",
                                                  "DESKTOP_SESSION")).lower().replace(";", ":")
    tokens = {token for token in names.split(":") if token}
    if env.get("HYPRLAND_INSTANCE_SIGNATURE") or "hyprland" in tokens or "prime" in tokens:
        return "hyprland"
    if tokens & {"cinnamon", "x-cinnamon"}:
        return "cinnamon"
    for key in ("mate", "lxqt", "sway", "niri", "cosmic"):
        if key in tokens:
            return key
    for key in ("kde", "gnome", "xfce"):
        if key in tokens or any(token.startswith(key) for token in tokens):
            return key
    if tokens & {"ubuntu", "unity", "pop", "zorin"}:
        return "gnome"
    if "plasma" in tokens:
        return "kde"
    return "other"


def choices(role, path=None, env=None):
    """Candidate commands for a role, best first, whether installed or not."""
    which = desktop(env)
    if role == "files":
        target = str(path or Path.home())
        return [["xdg-open", target], ["gio", "open", target],
                *([program, target] for program in FILE_MANAGERS.get(which, []))]
    if role == "terminal":
        programs = ["xdg-terminal-exec", *TERMINALS.get(which, [])]
        return [[program] for program in dict.fromkeys(programs + GENERIC_TERMINALS)]
    if role == "display":
        if which == "kde":
            return [["systemsettings", "kcm_kscreen"], ["kcmshell6", "kcm_kscreen"],
                    ["kcmshell5", "kcm_kscreen"]]
        if which == "gnome":
            return [["gnome-control-center", "display"]]
        if which == "xfce":
            return [["xfce4-display-settings"]]
        if which == "cinnamon":
            return [["cinnamon-settings", "display"]]
        if which == "mate":
            return [["mate-display-properties"]]
        if which == "lxqt":
            return [["lxqt-config-monitor"]]
        if which == "sway":
            return [["wdisplays"], ["nwg-displays"]]
        if which == "hyprland":
            settings = Path.home() / ".local/share/prime-linux/layer/bin/prime-system-settings"
            return [["prime-system-settings", "--page", "display"],
                    [str(settings), "--page", "display"], ["nwg-displays"]]
        return []
    raise CoreError(f"Unknown role {role}. Choose from {', '.join(ROLES)}.")


def _installed(program):
    return shutil.which(program) or (os.path.isabs(program) and os.access(program, os.X_OK))


def command(role, path=None):
    if path is not None and role != "files":
        raise CoreError("Only the files role opens a path.")
    if path is not None:
        try:
            path = Path(path).expanduser().resolve(strict=True)
        except (OSError, RuntimeError, ValueError):
            raise CoreError(f"{path} does not exist or cannot be accessed.", MISSING)
        if not (path.is_dir() or path.is_file()):
            raise CoreError("Choose a regular file or folder.", MISSING)
        if path.is_file() and (path.suffix.lower() == ".desktop" or os.access(path, os.X_OK)):
            raise CoreError("Use your file manager to inspect a launcher or executable.", MISSING)
    if role in prime_apps.KINDS:
        app = prime_apps.resolve(role)
        if not app:
            raise CoreError(f"No {prime_apps.KINDS[role]['label'].lower()} app is installed. Install "
                            "one with your app store.", MISSING)
        launch = prime_apps.launch_command(app)
        if launch:
            return launch
        raise CoreError(f"{app} is installed but neither gtk-launch nor gio is available to open it.",
                        MISSING)
    options = choices(role, path)
    if role == "files" and path is not None and path.is_file():
        # Only the MIME-aware openers can handle a document.
        options = options[:2]
    for argv in options:
        if _installed(argv[0]):
            return argv
    name = DESKTOPS.get(desktop(), "this session")
    if not options:
        raise CoreError(f"Core has no {role} settings tool for {name}. Open your desktop's own "
                        "settings app.", MISSING)
    tried = ", ".join(dict.fromkeys(argv[0].rsplit("/", 1)[-1] for argv in options))
    raise CoreError(f"No {role} tool found for {name}. Core looks for: {tried}.", MISSING)
