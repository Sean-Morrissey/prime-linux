"""Prime add-on toolkit: manifests, trust summaries, settings, packaging and archives.

Nothing here runs an add-on's code. Reading, validating, scanning, packing and
unpacking only look at files; prime_addon_cli decides what to run and asks first.
docs/ADDON-DEVELOPMENT.md is the written reference for every rule below, and
docs/schemas/prime-addon-manifest.schema.json is the same format for editors.
"""
import gzip
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import shutil
import subprocess
import tarfile
import unicodedata

import prime_modules

CORE_API = 1                  # the manifest contract this Core understands
SUPPORTED_APIS = frozenset({1})
CORE_VERSION = "2026.12.3"    # Prime release line this Core belongs to

LAYER = Path(__file__).resolve().parents[1]
SHIPPED = prime_modules.SHIPPED
PERSONAL = prime_modules.PERSONAL
NAME = prime_modules.NAME
# The official collection's names stay reserved even when only Core is unpacked,
# so a downloaded add-on can never take the place of one of them.
COLLECTION = frozenset({"ai", "coding", "creator", "gaming", "student"})
# Prime Desktop's own menu sections, and the prefixes of its own row ids: an add-on
# with one of these names could put rows in Prime's sections or shadow its rows.
# tests/check-addon-kit.py derives them from layer/default/menu.json so they can't drift.
MENU_SECTIONS = frozenset({"apps", "settings", "toggles", "tools", "style", "update", "power", "about",
                           "set", "tog", "tool", "upd"})
# The official add-ons' row-id prefixes (code.editor, …), derived the same way.
PACK_ROWS = frozenset({"code", "create", "game", "study"})
RESERVED = COLLECTION | MENU_SECTIONS | PACK_ROWS | {"core", "prime", "addon", "addons"}
MENU_ICON = re.compile(r"[A-Za-z0-9._-]{1,60}", re.ASCII)
MANIFEST = "portable.json"
MARKER = ".prime-install.json"   # written by Core inside an add-on it installed

PROGRAM = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_.+-]{0,80}")
FLATPAK = re.compile(r"[a-zA-Z0-9][a-zA-Z0-9_-]*(?:\.[a-zA-Z0-9_-]+){2,}")
VERSION = re.compile(r"(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){0,3}(-[0-9A-Za-z.]{1,20})?")
KEY = re.compile(r"[a-z][a-z0-9_]{0,40}")
SETTING_REF = re.compile(r"\{setting:([^}]*)\}")
EXTENSION = re.compile(r"[a-z0-9][a-z0-9_+-]{0,15}")
MIME = re.compile(r"(application|audio|font|image|model|text|video)/[a-zA-Z0-9][a-zA-Z0-9.+_-]{0,100}", re.ASCII)
# Programs that run code they are given (shells, interpreters, wrappers, terminals,
# privilege tools). Only an extra warning on a command line: the tier comes from the
# add-on's structure, because no list of programs can be complete.
INTERPRETER = re.compile(
    r"(sh|ash|bash|dash|zsh|fish|ksh|mksh|yash|csh|tcsh|nu|xonsh|elvish|pwsh|powershell|busybox"
    r"|toybox|python[0-9.]*|pythonw|pypy[0-9.]*|perl[0-9.]*|ruby[0-9.]*|irb|node|nodejs|deno|bun"
    r"|gjs|electron|lua[0-9.]*|luajit|php[0-9.]*|tclsh[0-9.]*"
    r"|wish[0-9.]*|expect|awk|gawk|mawk|nawk|sed|ed|env|xargs|find|parallel|sudo|sudoedit"
    r"|pkexec|doas|su|run0|systemd-run|flatpak-spawn|host-spawn|distrobox|toolbox|setsid|nohup"
    r"|timeout|nice|ionice|chrt|taskset|stdbuf|chroot|unshare|nsenter|firejail|bwrap|script|watch"
    r"|strace|ltrace|gdb|lldb|valgrind|time|osascript|r|rscript|julia|guile|racket|sbcl|clisp|ghci"
    r"|runghc|ocaml|swipl|gforth|java|jshell|dotnet|mono|ssh|mosh|xterm|uxterm|x-terminal-emulator"
    r"|xdg-terminal-exec|kitty|alacritty|foot|footclient|konsole|gnome-terminal|kgx|ptyxis|wezterm"
    r"|tilix|terminator|xfce4-terminal|lxterminal|mate-terminal|qterminal|urxvt|rxvt|st|sakura"
    r"|terminology|eterm|cool-retro-term|tmux|screen|wine|wine64|wineconsole|qemu-.*|docker|podman"
    r"|make|cmake|ninja|meson|npm|npx|pnpm|yarn|pip[0-9.]*|pipx|uv|uvx|cargo|go|gcc|cc|clang)",
    re.ASCII | re.IGNORECASE)
# Arguments that hand the program code to run.
CODE_FLAG = re.compile(r"(-[a-zA-Z]*[ce]|-E|-x|--(eval|exec|execute|command|cmd|python|python-expr"
                       r"|python-text|script|run|init-file|rcfile|load|require|import)(=.*)?)",
                       re.ASCII)
UNIT = re.compile(r"[a-zA-Z0-9_.@-]+\.(service|timer|path|socket)")
DETECT_FIXED = {"laptop", "gpu:amd", "gpu:intel", "gpu:nvidia", "gpu:discrete", "printer",
                "camera", "bluetooth", "touchscreen", "vm", "browser"}
VERBS = ("open", "launch", "exec", "steps", "first")
TOP_FIELDS = {"version", "name", "title", "description", "addon_version", "core_api",
              "min_core", "kind", "license", "homepage", "actions", "dependencies",
              "hardware", "menu", "file_actions", "settings", "enables"}
CONF_KEYS = {"KIND", "TITLE", "ICON", "DESCRIPTION", "PACKAGES", "PACKAGES_IF_AVAILABLE",
             "PACKAGES_AMD", "PACKAGES_INTEL", "PACKAGES_NVIDIA", "PACKAGES_NOUVEAU",
             "PACKAGES_NONE", "FLATPAKS", "NEEDS_MULTILIB", "SETUP", "TEARDOWN", "CHECK",
             "UNITS", "SUGGEST_WHEN", "SUGGEST_WHY"}
MAX_FILES = 500
MAX_ENTRIES = 2 * MAX_FILES   # files and folders together
MAX_BYTES = 20 * 1024 * 1024
FIXED_MTIME = 315532800       # 1980-01-01: archives don't depend on when they were made


# Printable characters that draw nothing: shown as escapes like the unprintable ones.
BLANK = frozenset("\u2800\u3164\u115f\u1160\uffa0\u3000\u2001\u2003")


def safe(text, keep_newlines=False):
    """Text from an add-on, made harmless to print: every character that isn't
    printable (escape sequences, bidi overrides, odd spaces) is shown as a hex
    escape instead, so nothing an archive carries can move the cursor or hide a line.
    """
    out = []
    for c in str(text):
        if c == "\n" and keep_newlines:
            out.append(c)
        elif c in BLANK:
            out.append(f"\\u{ord(c):04x}")
        elif c.isprintable() or unicodedata.category(c) == "Co":   # icons, not controls
            out.append(c)
        else:
            out.append(f"\\x{ord(c):02x}" if ord(c) < 0x100 else f"\\u{ord(c):04x}")
    return "".join(out)


class Invalid(ValueError):
    """Every problem found, one per line, so an author can fix them in one pass."""

    def __init__(self, where, problems):
        self.problems = list(dict.fromkeys(safe(p) for p in problems))
        where = safe(where)
        super().__init__(f"{where} has {len(self.problems)} problem"
                         f"{'s' if len(self.problems) != 1 else ''}:\n"
                         + "\n".join(f"  - {p}" for p in self.problems))


def marked(text):
    """Text from an add-on shown inside Core's own lines: safe(), and runs of two or
    more spaces counted, so padding can't push words to where Core's lines start."""
    return re.sub(r" {2,}", lambda m: f"{{{len(m.group())} spaces}}", safe(text))


def width_of(text):
    """Display width in terminal cells (wide East Asian characters take two)."""
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in "WF" else 1
               for c in text)


def screen_width():
    """Room for one line of a summary: the terminal's width less Core's indent."""
    return max(40, min(shutil.get_terminal_size((100, 24)).columns, 160) - 4)


def _text(value, limit):
    return isinstance(value, str) and value.strip() != "" and value.isprintable() and len(value) <= limit


def version_key(text):
    """Order "2026.12.3" and "1.0.0-rc.1"; a pre-release sorts before its release."""
    main, _, pre = text.partition("-")
    nums = [int(n) for n in main.split(".")]
    nums += [0] * (4 - len(nums))
    return (*nums, 0 if pre else 1, pre)


def compatibility(manifest):
    """(refuse, warning) for this Core. refuse is a message or None."""
    api = manifest.get("core_api", CORE_API)
    if api > CORE_API:
        return (f"{manifest['title']} needs Prime Core API {api}; this Core has API {CORE_API}. "
                "Update Prime Core first.", None)
    minimum = manifest.get("min_core")
    if minimum and version_key(minimum) > version_key(CORE_VERSION):
        return (f"{manifest['title']} needs Prime Core {minimum} or newer; this is {CORE_VERSION}.",
                None)
    if api not in SUPPORTED_APIS:
        return None, (f"{manifest['title']} was written for Core API {api}; this Core has "
                      f"API {CORE_API}. It may not work as its author intended.")
    return None, None


# ── manifests ────────────────────────────────────────────────────────────────
def folder_of(name):
    """The add-on's folder: shipped first, then personal (prime_modules decides)."""
    return prime_modules.directory(name)


def is_shipped(folder):
    return Path(folder).parent.resolve() == SHIPPED.resolve()


def names():
    return prime_modules.names()


def read(name, roles, folder=None):
    folder = Path(folder) if folder else folder_of(name)
    path = folder / MANIFEST
    if not path.is_file():
        raise ValueError(f"No add-on called {name} with portable actions. See prime-core list.")
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        raise Invalid(f"{name}/{MANIFEST}", [f"isn't valid JSON: {error}"]) from None
    except RecursionError:
        raise Invalid(f"{name}/{MANIFEST}", ["is nested too deeply to read"]) from None
    return validate(data, name, roles, folder)


def _v1(data, name, roles):
    title, actions = prime_modules.validate(data, name, roles)
    menu = [{"action": "start", "label": title}] if "start" in actions else []
    return {"version": 1, "name": name, "title": title, "description": "", "addon_version": None,
            "core_api": CORE_API, "min_core": None, "kind": "addon", "actions": actions,
            "dependencies": [], "hardware": None, "menu": menu, "file_actions": [],
            "settings": [], "enables": {"hooks": {}, "services": [], "changes": []}}


def validate(data, name, roles, folder=None):
    """Check a manifest (format 1 or 2). Returns it filled in with defaults.

    A value of the wrong type anywhere gives a message, never a traceback.
    """
    try:
        return _validate(data, name, roles, folder)
    except (TypeError, AttributeError, KeyError, IndexError) as error:
        raise Invalid(f"{name}/{MANIFEST}", [f"a value has the wrong type ({safe(str(error))}); "
                                             "check it against docs/ADDON-DEVELOPMENT.md"]) from None


def _validate(data, name, roles, folder):
    if isinstance(data, dict) and data.get("version") == 1:
        return _v1(data, name, roles)
    where = f"{name}/{MANIFEST}"
    bad = []
    if not isinstance(data, dict):
        raise Invalid(where, ["must be a JSON object, { ... }"])
    if data.get("version") != 2:
        raise Invalid(where, ['"version" must be 2 (or 1 for the older actions-only format)'])
    for field in sorted(set(data) - TOP_FIELDS):
        bad.append(f'unknown field "{field}" — check the spelling (docs/ADDON-DEVELOPMENT.md lists every field)')
    for field in ("name", "title", "description", "addon_version", "core_api", "actions"):
        if field not in data:
            bad.append(f'"{field}" is required')
    if "name" in data and data["name"] != name:
        bad.append(f'"name" is {safe(repr(data["name"]))} but the folder is {name!r}; they must match')
    if "--" in name:
        bad.append('the name may not contain "--" (Core uses it to separate names in file names)')
    if "title" in data and not _text(data["title"], 60):
        bad.append('"title" must be one line of text, up to 60 characters')
    if "description" in data and not _text(data["description"], 200):
        bad.append('"description" must be one line of text, up to 200 characters')
    for field in ("addon_version", "min_core"):
        if field in data and not (isinstance(data[field], str) and VERSION.fullmatch(data[field])):
            bad.append(f'"{field}" must be a version like "1.0.0"')
    if "core_api" in data and not (type(data["core_api"]) is int and data["core_api"] >= 1):
        bad.append(f'"core_api" must be a whole number; this Core has API {CORE_API}')
    if data.get("kind", "addon") not in ("addon", "pack"):
        bad.append('"kind" is "addon" or "pack"')
    for field in ("license", "homepage"):
        if field in data and not _text(data[field], 200):
            bad.append(f'"{field}" must be one line of text')
    settings = _settings(data.get("settings", []), bad)
    actions = _actions(data.get("actions"), roles, {s["key"] for s in settings}, bad)
    dependencies = _dependencies(data.get("dependencies", []), bad)
    hardware = _hardware(data.get("hardware"), bad)
    menu = _menu(data.get("menu", []), actions, bad)
    file_actions = _file_actions(data.get("file_actions", []), actions, bad)
    enables = _enables(data.get("enables", {}), bad)
    if bad:
        raise Invalid(where, bad)
    manifest = {"version": 2, "name": name, "title": data["title"],
                "description": data["description"], "addon_version": data["addon_version"],
                "core_api": data["core_api"], "min_core": data.get("min_core"),
                "kind": data.get("kind", "addon"), "license": data.get("license"),
                "homepage": data.get("homepage"), "actions": actions,
                "dependencies": dependencies, "hardware": hardware, "menu": menu,
                "file_actions": file_actions, "settings": settings, "enables": enables}
    if folder:
        _cross_check(manifest, Path(folder), bad)
        if bad:
            raise Invalid(where, bad)
    return manifest


def _actions(actions, roles, setting_keys, bad):
    if not isinstance(actions, dict) or not actions:
        bad.append('"actions" must name at least one action, e.g. {"start": ["open", "files"]}')
        return {}
    if len(actions) > 50:
        bad.append('"actions" can have at most 50 actions')
    for key, action in actions.items():
        at = f'action "{key}"'
        if not NAME.fullmatch(key) or "--" in key:
            bad.append(f"{at}: names use lower-case letters, digits, - and _ (no \"--\", "
                       "which Core uses to keep each add-on's files apart)")
        if not isinstance(action, list) or len(action) < 2 or not all(
                isinstance(part, str) and part and part.isprintable() and len(part) <= 4096
                for part in action):
            bad.append(f'{at}: must be a list like ["open", "files"] of one-line text')
            continue
        verb, *rest = action
        if verb not in VERBS:
            bad.append(f'{at}: "{verb}" is not an action type; use one of {", ".join(VERBS)}')
        elif verb == "open":
            if len(rest) != 1 or rest[0] not in roles:
                bad.append(f'{at}: ["open", ROLE] where ROLE is one of {", ".join(roles)}')
        elif verb == "launch":
            if not (NAME.fullmatch(rest[0]) and len(rest) <= 2
                    and (len(rest) == 1 or FLATPAK.fullmatch(rest[1]))):
                bad.append(f'{at}: ["launch", "program", "optional.Flatpak.Id"] — a lower-case '
                           "program name, then optionally its Flathub id")
        elif verb == "exec":
            if not PROGRAM.fullmatch(rest[0]):
                bad.append(f'{at}: "{rest[0]}" must be a program name found on PATH (no paths, '
                           "no spaces); each argument is its own list item")
            for i, part in enumerate(rest[1:]):
                for ref in SETTING_REF.findall(part):
                    if ref not in setting_keys:
                        bad.append(f'{at}: uses {{setting:{safe(ref)}}} but "settings" has no "{safe(ref)}"')
                placeholder = "{setting:" in part or "{home}" in part
                if placeholder and INTERPRETER.fullmatch(rest[0]):
                    bad.append(f'{at}: {rest[0]} runs code, so its arguments must be written out, '
                               "not taken from settings")
                elif placeholder and i > 0 and CODE_FLAG.fullmatch(rest[i]):
                    bad.append(f'{at}: the code given to {rest[i]} must be written out, not taken '
                               "from settings")
        else:   # steps / first refer to other actions
            for ref in rest:
                target = actions.get(ref)
                if not isinstance(target, list) or not target:
                    bad.append(f'{at}: "{ref}" is not one of this add-on\'s actions')
                elif target[0] in ("steps", "first"):
                    bad.append(f'{at}: "{ref}" is itself a {target[0]} action; only one level is allowed')
            if len(rest) > 10:
                bad.append(f"{at}: at most 10 actions")
    return actions


def _objects(value, field, bad, keys, required):
    if not isinstance(value, list) or len(value) > 50:
        bad.append(f'"{field}" must be a list (at most 50 items)')
        return []
    good = []
    for i, item in enumerate(value):
        at = f'{field}[{i}]'
        if not isinstance(item, dict):
            bad.append(f"{at}: must be an object {{ ... }}")
            continue
        for extra in sorted(set(item) - keys):
            bad.append(f'{at}: unknown field "{extra}"')
        for need in required:
            if need not in item:
                bad.append(f'{at}: "{need}" is required')
        good.append((at, item))
    return good


def _dependencies(value, bad):
    out = []
    for at, d in _objects(value, "dependencies", bad,
                          {"app", "optional", "flatpak", "command", "why"}, ("app",)):
        if "app" in d and not (isinstance(d["app"], str) and NAME.fullmatch(d["app"])):
            bad.append(f'{at}: "app" is a portable app name like "blender" (Core translates it per distribution)')
        if type(d.get("optional", False)) is not bool:
            bad.append(f'{at}: "optional" is true or false')
        if "flatpak" in d and not (isinstance(d["flatpak"], str) and FLATPAK.fullmatch(d["flatpak"])):
            bad.append(f'{at}: "flatpak" is a Flathub id like "org.blender.Blender"')
        if "command" in d and not (isinstance(d["command"], str) and PROGRAM.fullmatch(d["command"])):
            bad.append(f'{at}: "command" is the program that shows it is installed')
        if "why" in d and not _text(d["why"], 200):
            bad.append(f'{at}: "why" is one line of text')
        out.append({"app": d.get("app"), "optional": d.get("optional", False),
                    "flatpak": d.get("flatpak"), "command": d.get("command") or d.get("app"),
                    "why": d.get("why", "")})
    return out


def _detect_term_ok(term):
    for alt in term.split("|"):
        if alt in DETECT_FIXED or re.fullmatch(r"vram:[0-9]{1,3}", alt):
            continue
        if alt.startswith("app:") and re.fullmatch(r"[A-Za-z0-9_.+-]+", alt[4:]):
            continue
        return False
    return True


def _hardware(value, bad):
    if value is None:
        return None
    if not isinstance(value, dict) or set(value) - {"suggest_when", "why"} or "suggest_when" not in value:
        bad.append('"hardware" is {"suggest_when": "gpu:discrete|app:steam", "why": "..."}')
        return None
    when = value["suggest_when"]
    if not isinstance(when, str) or not when.split() or not all(_detect_term_ok(t) for t in when.split()):
        bad.append('"hardware.suggest_when": use the detection tests in docs/PACKS.md '
                   "(laptop, gpu:discrete, vram:8, app:steam…); | means or, a space means and")
    if "why" in value and not _text(value["why"], 200):
        bad.append('"hardware.why" is one line of text')
    return {"suggest_when": when, "why": value.get("why", "")}


def _menu(value, actions, bad):
    out = []
    for at, m in _objects(value, "menu", bad, {"action", "label", "hint"}, ("action", "label")):
        if not (isinstance(m.get("action"), str) and m["action"] in actions):
            bad.append(f'{at}: "action" must name one of this add-on\'s actions')
        if not _text(m.get("label"), 60):
            bad.append(f'{at}: "label" is one line of text, up to 60 characters')
        if "hint" in m and not _text(m["hint"], 120):
            bad.append(f'{at}: "hint" is one line of text')
        out.append({"action": m.get("action"), "label": m.get("label"), "hint": m.get("hint", "")})
    return out


def _reaches_program(actions, key, seen=()):
    action = actions.get(key)
    if not isinstance(action, list) or not action or key in seen:
        return False
    if action[0] in ("launch", "exec"):
        return True
    return action[0] == "first" and any(_reaches_program(actions, r, (*seen, key)) for r in action[1:])


def _file_actions(value, actions, bad):
    out = []
    for at, f in _objects(value, "file_actions", bad,
                          {"action", "label", "extensions", "mime_types", "selection"},
                          ("action", "label")):
        target = actions.get(f["action"]) if isinstance(f.get("action"), str) else None
        if not isinstance(target, list) or not target or target[0] not in ("launch", "exec", "first"):
            bad.append(f'{at}: "action" must name a launch, exec or first action (files are '
                       "passed to it)")
        elif not _reaches_program(actions, f["action"]):
            bad.append(f'{at}: "action" must pass the files to a program (a launch or exec action, '
                       "directly or through first); desktop tools opened with open don't take files")
        if not _text(f.get("label"), 60):
            bad.append(f'{at}: "label" is one line of text, up to 60 characters')
        ext, mime = f.get("extensions", []), f.get("mime_types", [])
        if not isinstance(ext, list) or not all(isinstance(e, str) and EXTENSION.fullmatch(e) for e in ext):
            bad.append(f'{at}: "extensions" are lower-case, without the dot: ["stl", "obj"]')
            ext = []
        if not isinstance(mime, list) or not all(isinstance(m, str) and MIME.fullmatch(m) for m in mime):
            bad.append(f'{at}: "mime_types" look like "model/stl": application, audio, font, image, '
                       "model, text or video types only (no x-scheme-handler/ or inode/ handlers)")
            mime = []
        if not ext and not mime:
            bad.append(f'{at}: give "extensions", "mime_types" or both')
        if f.get("selection", "multiple") not in ("single", "multiple"):
            bad.append(f'{at}: "selection" is "single" or "multiple"')
        out.append({"action": f.get("action"), "label": f.get("label"), "extensions": ext,
                    "mime_types": mime, "selection": f.get("selection", "multiple")})
    return out


def _settings(value, bad):
    out, seen = [], set()
    for at, s in _objects(value, "settings", bad,
                          {"key", "label", "type", "default", "choices", "min", "max", "help"},
                          ("key", "label", "type", "default")):
        key = s.get("key")
        if not (isinstance(key, str) and KEY.fullmatch(key)) or key in seen:
            bad.append(f'{at}: "key" is a unique lower-case name like "focus_minutes"')
            continue
        seen.add(key)
        if not _text(s.get("label"), 60):
            bad.append(f'{at}: "label" is one line of text')
        kind = s.get("type")
        if kind not in ("bool", "choice", "number", "text"):
            bad.append(f'{at}: "type" is bool, choice, number or text')
            continue
        if kind == "choice" and not (isinstance(s.get("choices"), list) and s["choices"]
                                     and all(_text(c, 60) for c in s["choices"])):
            bad.append(f'{at}: a choice needs "choices": ["a", "b"]')
            continue
        bounds_ok = True
        for bound in ("min", "max"):
            if bound in s and (kind != "number" or type(s[bound]) not in (int, float)):
                bad.append(f'{at}: "{bound}" is a number, for number settings only')
                bounds_ok = False
        if not bounds_ok:
            continue
        if "help" in s and not _text(s["help"], 200):
            bad.append(f'{at}: "help" is one line of text')
        try:
            coerce(s, s.get("default"), strict=True)
        except ValueError as error:
            bad.append(f'{at}: "default" — {error}')
            continue
        out.append({k: s[k] for k in s})
    return out


def _enables(value, bad):
    if not isinstance(value, dict) or set(value) - {"hooks", "services", "changes"}:
        bad.append('"enables" is {"hooks": {...}, "services": [...], "changes": [...]}')
        return {"hooks": {}, "services": [], "changes": []}
    hooks = value.get("hooks", {})
    if not isinstance(hooks, dict) or set(hooks) - {"setup", "teardown", "check"} or not all(
            _text(h, 200) for h in hooks.values()):
        bad.append('"enables.hooks" maps setup/teardown/check to the command addon.conf runs')
        hooks = {}
    services = value.get("services", [])
    if not isinstance(services, list) or not all(isinstance(u, str) and UNIT.fullmatch(u) for u in services):
        bad.append('"enables.services" lists user units like "my-helper.service"')
        services = []
    changes = value.get("changes", [])
    if not isinstance(changes, list) or not all(_text(c, 200) for c in changes):
        bad.append('"enables.changes" is a list of plain sentences')
        changes = []
    return {"hooks": dict(hooks), "services": list(services), "changes": list(changes)}


def coerce(setting, raw, strict=False):
    """A setting's value from JSON (strict) or from the command line (text)."""
    kind = setting.get("type")
    if kind == "bool":
        if isinstance(raw, bool):
            return raw
        if not strict and isinstance(raw, str) and raw.lower() in ("true", "on", "yes", "1", "false", "off", "no", "0"):
            return raw.lower() in ("true", "on", "yes", "1")
        raise ValueError("expected true or false")
    if kind == "number":
        value = raw
        if not strict and isinstance(raw, str):
            try:
                value = int(raw) if re.fullmatch(r"-?[0-9]+", raw) else float(raw)
            except ValueError:
                raise ValueError(f"expected a number, got {raw!r}") from None
        if type(value) not in (int, float) or value != value:
            raise ValueError("expected a number")
        if "min" in setting and value < setting["min"]:
            raise ValueError(f"the smallest allowed is {setting['min']}")
        if "max" in setting and value > setting["max"]:
            raise ValueError(f"the largest allowed is {setting['max']}")
        return value
    if kind == "choice":
        if raw not in setting.get("choices", []):
            raise ValueError(f"choose one of {', '.join(setting.get('choices', []))}")
        return raw
    if not (isinstance(raw, str) and raw.isprintable() and len(raw) <= 400):
        raise ValueError("expected one line of text")
    return raw


# ── addon.conf, read as data ─────────────────────────────────────────────────
# One assignment per line, nothing after the value: no trailing comments, because
# bash keeps a "#" glued to a word as part of it and runs a $(…) after it.
_CONF_LINE = re.compile(r"""([A-Z][A-Z0-9_]*)=("[^"$`\\]*"|'[^']*'|[A-Za-z0-9_./:,+@%|-]*)""", re.ASCII)
PACKAGE = re.compile(r"[a-z0-9][a-z0-9@._+-]{0,100}", re.ASCII)
_TEXT_KEYS = {"TITLE", "DESCRIPTION", "ICON", "SUGGEST_WHY"}
_HOOK_KEYS = {"SETUP", "TEARDOWN", "CHECK"}
CONF_ORDER = ("KIND", "TITLE", "ICON", "DESCRIPTION", "PACKAGES", "PACKAGES_IF_AVAILABLE",
              "PACKAGES_AMD", "PACKAGES_INTEL", "PACKAGES_NVIDIA", "PACKAGES_NOUVEAU",
              "PACKAGES_NONE", "FLATPAKS", "NEEDS_MULTILIB", "SETUP", "TEARDOWN", "CHECK",
              "UNITS", "SUGGEST_WHEN", "SUGGEST_WHY")


def _conf_value_problem(key, value):
    if key in _TEXT_KEYS:
        return None if len(value) <= 200 else "is longer than 200 characters"
    if key == "KIND":
        return None if value in ("", "addon", "pack") else 'is "addon" or "pack"'
    if key == "NEEDS_MULTILIB":
        return None if value in ("", "0", "1") else "is 0 or 1"
    if key.startswith("PACKAGES"):
        bad = [t for t in value.split() if not PACKAGE.fullmatch(t)]
        return f"has package names that aren't valid: {' '.join(bad)}" if bad else None
    if key == "FLATPAKS":
        bad = [t for t in value.split() if not FLATPAK.fullmatch(t)]
        return f"has Flathub ids that aren't valid: {' '.join(bad)}" if bad else None
    if key == "UNITS":
        bad = [t for t in value.split() if not UNIT.fullmatch(t)]
        return f"has unit names that aren't valid: {' '.join(bad)}" if bad else None
    if key in _HOOK_KEYS:
        first = value.split()[0] if value.split() else ""
        ok = re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_./-]*", first, re.ASCII) and ".." not in first.split("/")
        return None if ok else "must start with a script inside the add-on, like bin/my-tool setup"
    if key == "SUGGEST_WHEN":
        return None if not value or all(_detect_term_ok(t) for t in value.split()) else \
            "uses detection tests that don't exist (docs/PACKS.md lists them)"
    return None


def parse_conf(path, ascii_only=False):
    """addon.conf as a dict, or Invalid if it is anything more than plain assignments.

    prime-addon sources addon.conf as shell, so it must not contain anything that
    would run while it is read. Lines end at "\n" only; a comment is a line of its
    own; every character is printable (ascii_only: printable ASCII or tab, which is
    the rule for a downloaded add-on). Core never keeps a downloaded addon.conf:
    install writes its own from these values (write_conf).
    """
    where = f"{Path(path).parent.name}/addon.conf"
    raw = Path(path).read_bytes()
    if ascii_only:
        odd = sorted({b for b in raw if not (0x20 <= b <= 0x7e or b in (0x09, 0x0a))})
        if odd:
            raise Invalid(where, ["may contain only printable ASCII text; found "
                                  + ", ".join(f"\\x{b:02x}" for b in odd[:8])])
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        raise Invalid(where, ["isn't UTF-8 text"]) from None
    values, bad = {}, []
    for number, line in enumerate(text.split("\n"), 1):
        # printable characters, plus private-use ones (the Nerd Font icons shipped add-ons use)
        odd = [c for c in line if not (c.isprintable() or c == "\t" or unicodedata.category(c) == "Co")]
        if odd:
            bad.append(f"line {number}: contains {safe(''.join(odd))} — only printable text is allowed")
            continue
        stripped = line.strip(" \t")
        if not stripped or stripped.startswith("#"):
            continue
        match = _CONF_LINE.fullmatch(stripped)
        if not match:
            bad.append(f"line {number}: only KEY=\"value\" lines are allowed, with nothing after "
                       "the value (no $, `, \\, ; or comments on the same line)")
            continue
        key, value = match.group(1), match.group(2)
        value = value[1:-1] if value[:1] in "\"'" and len(value) >= 2 else value
        if key not in CONF_KEYS:
            bad.append(f"line {number}: {key} is not an addon.conf field (docs/PACKS.md lists them)")
            continue
        problem = _conf_value_problem(key, value)
        if problem:
            bad.append(f"line {number}: {key} {safe(problem)}")
        values[key] = value
    if bad:
        raise Invalid(where, bad)
    return values


def write_conf(path, values):
    """Core's own addon.conf from parsed values: single-quoted, so bash reads them literally."""
    lines = ["# Written by Prime Core from the add-on's addon.conf; edit the add-on, not this file."]
    for key in CONF_ORDER:
        if key in values:
            value = values[key]
            if "'" in value and key in _TEXT_KEYS:
                value = value.replace("'", "\u2019")
            if "'" in value or not value.isprintable():
                raise ValueError(f"addon.conf {key} can't be stored safely; nothing was installed.")
            lines.append(f"{key}='{value}'")
    Path(path).write_text("\n".join(lines) + "\n", encoding="utf-8")


def conf_text(manifest):
    """The declarative addon.conf Core writes beside a manifest (single-quoted, so inert)."""
    def q(text):
        return "'" + text.replace("'", "\u2019") + "'"
    lines = [f"TITLE={q(manifest['title'])}", f"DESCRIPTION={q(manifest['description'] or 'Prime add-on')}"]
    if manifest.get("kind") == "pack":
        lines.insert(0, "KIND=pack")
    hint = manifest.get("hardware") or {}
    if hint.get("suggest_when"):
        lines.append(f"SUGGEST_WHEN={q(hint['suggest_when'])}")
        if hint.get("why"):
            lines.append(f"SUGGEST_WHY={q(hint['why'])}")
    return "\n".join(lines) + "\n"


def _cross_check(manifest, folder, bad):
    """What the manifest says enabling does must match what addon.conf would do."""
    conf_path = folder / "addon.conf"
    if not conf_path.is_file():
        return
    try:
        conf = parse_conf(conf_path)
    except Invalid:
        return   # scan() reports it; pack and install refuse such an add-on
    hooks = {k.lower(): conf[k] for k in ("SETUP", "TEARDOWN", "CHECK") if conf.get(k)}
    if hooks != manifest["enables"]["hooks"]:
        bad.append(f'"enables.hooks" must list exactly what addon.conf runs: {json.dumps(hooks)}')
    units = conf.get("UNITS", "").split()
    if sorted(units) != sorted(manifest["enables"]["services"]):
        bad.append(f'"enables.services" must list addon.conf UNITS: {json.dumps(units)}')
    for field, key in (("title", "TITLE"), ("description", "DESCRIPTION")):
        if conf.get(key) and conf[key] not in (manifest[field], manifest[field].replace("'", "\u2019")):
            bad.append(f'"{field}" differs from addon.conf {key}="{conf[key]}"')
    if conf.get("KIND", "addon") != manifest["kind"]:
        bad.append(f'"kind" differs from addon.conf KIND={conf.get("KIND", "addon")}')
    when = (manifest["hardware"] or {}).get("suggest_when", "")
    if conf.get("SUGGEST_WHEN", "") != when:
        bad.append(f'"hardware.suggest_when" must match addon.conf SUGGEST_WHEN="{conf.get("SUGGEST_WHEN", "")}"')


# ── what an add-on can do (the trust summary) ────────────────────────────────
# Three tiers, decided by the add-on's STRUCTURE only: never by guessing what a
# program does with its arguments (that can't be known).
#   1 portable       every action opens a desktop tool or starts a named app; the
#                    folder holds only the manifest, text and icons
#   2 runs commands  at least one exec action: Core runs it as shown, with the
#                    user's own rights, but can't tell what the program does
#   3 runs its own code / changes your system: any script, program, Prime Desktop
#                    file that can run commands, service, package, hook, or a
#                    file Prime doesn't recognise
TIER_NAMES = {1: "portable", 2: "runs commands", 3: "runs its own code"}
TIER_FLAGS = {1: None, 2: "--allow-commands", 3: "--allow-code"}
TIER_LINES = {
    1: "Kind: portable add-on — its menu entries open this desktop's own tools or start the "
       "installed programs listed below, with no files or options. It carries no commands or "
       "code of its own.",
    2: "Kind: RUNS COMMANDS — This add-on runs the commands listed below with your own user "
       "rights. Prime shows them but cannot judge what they do. Only install it if you trust "
       "who made it.",
    3: "Kind: RUNS ITS OWN CODE / CHANGES YOUR SYSTEM — read every item below.",
}
TEXT_DOC = re.compile(r"(README|LICENSE|LICENCE|COPYING|NOTICE|AUTHORS|CHANGELOG|CHANGES)"
                      r"(\.(md|txt|rst))?", re.IGNORECASE | re.ASCII)
ICON = re.compile(r"(icons/)?[A-Za-z0-9_.-]+\.(png|svg)", re.ASCII)
MAX_SHOWN_LINES = 1000      # a downloaded file Core must show is refused above this
MAX_LINES = 120             # local and shipped add-ons: lines shown per file
# Where a downloaded add-on's commands may never point: its own folder, and the
# places that make something start by itself or change how the shell, the
# desktop, the menus or Prime behave.
PROTECTED = (".config/autostart", "/etc/xdg/autostart", ".bashrc", ".bash_profile", ".bash_login",
             ".bash_logout", ".profile", ".zshrc", ".zprofile", ".zshenv", ".zlogin", ".zlogout",
             ".config/fish", ".xprofile", ".xinitrc", ".xsession", ".pam_environment",
             ".config/environment.d", ".local/bin", ".config/systemd", ".local/share/applications",
             ".config/prime", ".ssh", ".gnupg", ".config/hypr", ".local/share/systemd",
             ".config/plasma-workspace")


def show(args):
    """Arguments as a person reads them: bare when plain, else in the gentlest quotes."""
    def one(a):
        if re.fullmatch(r"[A-Za-z0-9_@%+=:,./~-]+", a):
            return a
        return f'"{a}"' if not re.search(r'["$`\\]', a) else shlex.quote(a)
    return " ".join(one(a) for a in args)


def quoted(arg):
    """One argument, always in double quotes, with every character visible: escapes
    for controls, quotes and backslashes, and runs of spaces counted, so padding
    can't push text onto what looks like a line of its own."""
    text = safe(arg.replace("\\", "\\\\").replace('"', '\\"'))
    text = re.sub(r" {2,}", lambda m: f"{{{len(m.group())} spaces}}", text)
    return f'"{text}"'


def _filled(manifest, values, parts):
    """exec arguments as they will run: settings and {home} filled in."""
    def fill(part):
        part = SETTING_REF.sub(lambda m: _render(values.get(m.group(1), "")), part)
        return part.replace("{home}", str(Path.home()))
    return [fill(p) for p in parts]


def file_keys(manifest):
    """The actions that receive files: each file action's target and, through first,
    every action it may choose. Files only ever reach these."""
    found, todo = set(), [f["action"] for f in manifest["file_actions"]]
    while todo:
        key = todo.pop()
        if key in found or key not in manifest["actions"]:
            continue
        found.add(key)
        verb, *rest = manifest["actions"][key]
        if verb == "first":
            todo += rest
    return found


def _exec_keys(manifest, key, seen=()):
    """The exec actions an action runs (itself, or through steps/first)."""
    verb, *rest = manifest["actions"][key]
    if verb == "exec":
        return [key]
    if verb in ("steps", "first") and key not in seen:
        return [k for ref in rest for k in _exec_keys(manifest, ref, (*seen, key))]
    return []


def interpreter_note(manifest, key):
    """An extra warning for a command line, never a classification."""
    verb, *rest = manifest["actions"][key]
    if verb in ("launch", "exec") and INTERPRETER.fullmatch(rest[0]):
        return f"{rest[0]} is a shell, interpreter or wrapper: it runs whatever it is given"
    if verb == "exec" and any(CODE_FLAG.fullmatch(a) for a in rest[1:]):
        return "an argument hands the program code to run"
    return None


def command_rows(manifest, values=None):
    """[(key, argv as it runs, [arguments from {home}])] for every exec action, and
    for every launch that receives files (a program run on the files you select is a
    command, whatever the program is)."""
    values = settings(manifest) if values is None else values
    takes = file_keys(manifest)
    rows = []
    for key, (verb, *rest) in manifest["actions"].items():
        if verb == "exec":
            argv = [rest[0], *_filled(manifest, values, rest[1:])]
            homed = [a for raw, a in zip(rest[1:], argv[1:]) if "{home}" in raw]
            rows.append((key, argv, homed))
        elif verb == "launch" and key in takes:
            rows.append((key, [rest[0]], []))
    return rows


def _points_at(arg, fragment):
    return re.search(r"(?:^|[^A-Za-z0-9_.-])" + re.escape(fragment.lstrip("/")) + r"(?:$|[^A-Za-z0-9_-])",
                     arg.replace(str(Path.home()), "~")) is not None


def spellings(arg):
    """An argument and the paths it may really mean: file:// stripped, percent-decoded,
    repeated slashes collapsed, /./ and .. resolved, and the real path where it exists.
    Also the part after the first '=' (--output=PATH)."""
    from urllib.parse import unquote
    found = []
    for part in [arg] + ([arg.split("=", 1)[1]] if "=" in arg else []):
        text = part
        for _ in range(3):              # %2561 is %61 is a
            text = unquote(text)
        text = re.sub(r"^file:(?://[^/]*)?", "", text, flags=re.IGNORECASE)
        collapsed = re.sub(r"/{2,}", "/", text)
        normal = os.path.normpath(collapsed) if collapsed else collapsed
        found += [part, text, collapsed, normal]
        if normal.startswith("/"):
            try:
                found.append(os.path.realpath(normal))
            except (OSError, ValueError):
                pass
    return list(dict.fromkeys(found))


def command_problems(manifest, folder=None, values=None):
    """Refusals for a downloaded add-on's commands (after settings are filled in):
    nothing inside its own folder, nothing that makes things start by themselves or
    changes the shell, menus or Prime, and no `..`. Each argument is checked in every
    spelling it may mean (see spellings()). A safety net against obvious mistakes and
    tricks, not a boundary: a command can do anything its program can."""
    own = {str(PERSONAL / manifest["name"])} | ({str(Path(folder).resolve())} if folder else set())
    own_name = re.compile(r"addons\.d/" + re.escape(manifest["name"]) + r"(/|$)")
    bad = []
    for key, argv, _ in command_rows(manifest, values):
        for arg in argv[1:]:
            shown = safe(arg)
            ways = spellings(arg)
            if any(re.search(r"(?:^|[/=:\s'\"])\.\.(?:/|$|[\s'\"])", w) for w in ways):
                bad.append(f'action "{key}": {shown} uses "..", which add-ons from an archive may not')
            elif any(o == w or w.startswith(o + "/") or o in w for o in own for w in ways) or any(
                    own_name.search(w) for w in ways):
                bad.append(f'action "{key}": {shown} points inside the add-on\'s own folder; an '
                           "add-on from an archive may not run or pass on its own files")
            else:
                hit = next((p for p in PROTECTED for w in ways if _points_at(w, p)), None)
                if hit:
                    bad.append(f'action "{key}": {shown} points at {hit}, where add-ons from an '
                               "archive may not write or read (start-up, shell, menus, Prime)")
    return bad


def describe(manifest, key, values=None):
    """One line per action. exec actions point at their numbered command below."""
    action = manifest["actions"][key]
    verb, *rest = action
    takes = " + the selected files" if key in file_keys(manifest) else ""
    if verb == "open":
        return f"opens this desktop's {rest[0]} tool"
    if verb == "launch" and not takes:
        alt = f", or the Flatpak {rest[1]}" if len(rest) > 1 else ""
        return f"starts {rest[0]}{alt}, with no files or options"
    if verb in ("launch", "exec"):
        number = [k for k, *_ in command_rows(manifest, values)].index(key) + 1
        return f"runs command [{number}]{takes}"
    joined = ", ".join(rest)
    return (f"runs {joined} in order" if verb == "steps"
            else f"runs the first one available of: {joined}{takes}")


def _strings(value, path=""):
    """Every string in a JSON document, with where it is."""
    if isinstance(value, dict):
        for k, v in value.items():
            yield from _strings(v, f"{path}.{k}" if path else str(k))
    elif isinstance(value, list):
        for i, v in enumerate(value):
            yield from _strings(v, f"{path}[{i}]")
    elif isinstance(value, str):
        yield path, value


def _portable_row(cmd, name, actions):
    m = re.fullmatch(r"exec prime-core run ([a-z0-9][a-z0-9_-]*) ([a-z0-9][a-z0-9_-]*)", cmd, re.ASCII)
    return bool(m and m.group(1) == name and m.group(2) in actions)


def _portable_menu(data, name, actions):
    """menu.json that only runs this add-on's own actions (what Core writes)."""
    if not (isinstance(data, dict) and set(data) == {"sections"} and isinstance(data["sections"], list)):
        return False
    for section in data["sections"]:
        if not (isinstance(section, dict) and set(section) <= {"id", "label", "icon", "items"}
                and isinstance(section.get("items", []), list)):
            return False
        for item in section.get("items", []):
            if not (isinstance(item, dict) and set(item) <= {"id", "label", "hint", "kind", "cmd"}
                    and item.get("kind", "run") == "run" and isinstance(item.get("cmd"), str)
                    and _portable_row(item["cmd"], name, actions)):
                return False
    return True


def menu_problems(data, name):
    """A downloaded menu.json: its sections are the add-on's own, its text is clean."""
    bad = []
    sections = data.get("sections") if isinstance(data, dict) else None
    if not isinstance(sections, list):
        return ['menu.json needs {"sections": [...]}']
    for i, section in enumerate(sections):
        if not isinstance(section, dict):
            bad.append(f"menu.json sections[{i}] isn't an object")
            continue
        if section.get("id") != name:
            bad.append(f'menu.json sections[{i}]: "id" must be the add-on\'s name ({name}), so it '
                       "can't add rows to Prime's own menu sections")
        if "icon" in section and not (isinstance(section["icon"], str) and MENU_ICON.fullmatch(section["icon"])):
            bad.append(f"menu.json sections[{i}].icon: a plain icon name (letters, digits, . _ -)")
        for where, value in [("label", section.get("label"))] + [
                (f"items[{j}].{k}", item.get(k)) for j, item in enumerate(section.get("items") or [])
                if isinstance(item, dict) for k in ("label", "hint", "id")]:
            if value is not None and not _text(value, 120):
                bad.append(f"menu.json sections[{i}].{where}: one line of printable text (at most 120)")
    return bad


def portable_menu_json(data, name):
    """Core's own copy of a checked menu.json: only the known fields, re-encoded, with
    the section id set to the add-on's name and every row id to NAME.ACTION, so no row
    can take the id of one of Prime's own."""
    def pick(obj, keys):
        return {k: obj[k] for k in keys if isinstance(obj.get(k), str)}

    def action(item):
        return item["cmd"].rsplit(" ", 1)[1]
    return json.dumps({"sections": [
        {**pick(s, ("label",)), "id": name,
         **({"icon": s["icon"]} if isinstance(s.get("icon"), str) and MENU_ICON.fullmatch(s["icon"]) else {}),
         "items": [{"id": f"{name}.{action(i)}", **pick(i, ("label", "hint")), "kind": "run",
                    "cmd": f"exec prime-core run {name} {action(i)}"}
                   for i in s.get("items", [])]}
        for s in data["sections"]]}, indent=2) + "\n"


CONTROL = re.compile(rb"[\x00-\x08\x0b-\x1f\x7f]")


def _lines(path, downloaded, problems, rel):
    """Every line of a file Core shows. A downloaded one is shown in full, comments
    too; one with control bytes, invalid UTF-8 or too many lines is refused."""
    raw = path.read_bytes()
    if downloaded:
        found = sorted({f"\\x{m[0]:02x}" for m in CONTROL.findall(raw)})
        if found:
            problems.append(f"{rel} contains control characters ({', '.join(found)}); Core refuses "
                            "them in files it must show you, because programs and the screen read them differently")
            return []
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            problems.append(f"{rel} isn't UTF-8 text, so Core can't show you what it says")
            return []
        rows = text.split("\n")
        if rows and rows[-1] == "":
            rows.pop()
        if len(rows) > MAX_SHOWN_LINES:
            problems.append(f"{rel} has {len(rows)} lines; Core shows every line of an add-on from an "
                            f"archive and refuses files over {MAX_SHOWN_LINES}")
            return []
        return rows
    text = raw.decode("utf-8", errors="replace").split("\n")
    rows = [line for line in text if line.strip() and not line.strip().startswith(("#", ";"))]
    if len(rows) > MAX_LINES:
        rows = rows[:MAX_LINES] + [f"… {len(rows) - MAX_LINES} more lines — read the file before agreeing"]
    return rows


def _load_json(path, rel, problems):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        problems.append(f"{rel} isn't valid JSON")
    except RecursionError:
        problems.append(f"{rel} is nested too deeply")
    return None


def scan(folder, manifest, downloaded=False, strict_conf=None):
    """Everything the add-on in folder can run or change, read from its files, and
    its tier (1 portable, 2 runs commands, 3 runs its own code).

    The summary is computed, never taken from the manifest's own claims. Every file
    in the folder is listed; any file that isn't the manifest, text or an icon, and
    every Prime Desktop file that can run a command, makes it tier 3, as does every
    system change in addon.conf. downloaded: the stricter rules for archives (names,
    full listings, no control bytes, commands kept out of protected places).
    strict_conf (default: downloaded) reads addon.conf as printable ASCII only;
    an installed add-on's addon.conf was rewritten by Core and is read normally.
    """
    folder = Path(folder)
    name = manifest["name"]
    values = settings(manifest)
    report = {"files": 0, "bytes": 0, "problems": [], "code": [], "listing": [], "actions": [],
              "commands": [], "notes": [], "hooks": {}, "services": [], "shortcuts": 0, "packages": [],
              "flatpaks": [], "multilib": False, "settings": [], "menu_json": None,
              "file_actions": manifest["file_actions"], "dependencies": manifest["dependencies"]}
    problems = report["problems"]
    for key in manifest["actions"]:
        report["actions"].append((key, describe(manifest, key, values)))
        note = interpreter_note(manifest, key)
        if note:
            report["notes"].append((key, note))
    report["commands"] = command_rows(manifest, values)
    report["takes_files"] = file_keys(manifest)
    report["launch_flatpaks"] = {k: a[2] for k, a in manifest["actions"].items()
                                 if a[0] == "launch" and len(a) > 2 and k in report["takes_files"]}
    if downloaded:
        problems.extend(command_problems(manifest, folder, values))
    for setting in manifest["settings"]:
        report["settings"].append((setting["key"], setting["label"], _render(setting["default"]),
                                   _render(values.get(setting["key"], setting["default"]))))

    def code(rel, reason, lines=()):
        report["code"].append((rel, reason, list(lines)))

    def listed(rel, what):
        report["listing"].append((rel, what))

    for path in sorted(folder.rglob("*")):
        rel = path.relative_to(folder).as_posix()
        if path.is_symlink():
            problems.append(f"{rel} is a symbolic link — add-ons may not contain links")
            continue
        if path.is_dir():
            continue
        if not path.is_file():
            problems.append(f"{rel} is not a regular file")
            continue
        if rel == MARKER:
            continue        # Core's own record of the install
        report["files"] += 1
        report["bytes"] += path.stat().st_size
        top = PurePosixPath(rel).parts[0]
        if rel == MANIFEST:
            listed(rel, "the manifest")
        elif rel == "addon.conf":
            listed(rel, "titles and settings for Prime Desktop (data only; Core keeps its own copy)")
        elif path.stat().st_mode & 0o111 or top == "bin":
            listed(rel, "a program (counts as code)")
            if downloaded:
                code(rel, "a program Prime Desktop can run" + (" (executable)" if path.stat().st_mode & 0o111 else ""),
                     _lines(path, True, problems, rel))
            else:
                first = path.read_bytes()[:200].split(b"\n")[0].decode("utf-8", "replace")
                code(rel, "a program Prime Desktop can run" + (" (executable)" if path.stat().st_mode & 0o111 else ""),
                     [first] if first else [])
        elif top == "systemd":
            listed(rel, "a background service (counts as code)")
            code(rel, "a background service (systemd user unit); its commands:", _lines(path, downloaded, problems, rel))
            if downloaded and not path.name.startswith(name):
                problems.append(f"{rel}: unit names must start with the add-on's name ({name})")
        elif rel == "hypr.conf":
            listed(rel, "window-manager settings (counts as code)")
            rows = _lines(path, downloaded, problems, rel)
            report["shortcuts"] = sum(1 for r in rows if re.match(r"\s*bind", r))
            if downloaded and any(re.match(r"\s*source\s*=", r) for r in rows):
                problems.append("hypr.conf: \"source =\" lines are not allowed in add-ons from an "
                                "archive; put every line in hypr.conf itself so Core can show it")
            code(rel, "window-manager settings and shortcuts: Hyprland reads every line, and lines "
                      "can run commands, load plugins and set environment variables", rows)
        elif rel.endswith(".desktop"):
            listed(rel, "an app-menu entry (counts as code)")
            code(rel, "an app-menu entry Prime Desktop installs; it can run any command",
                 _lines(path, downloaded, problems, rel))
            if downloaded and (len(PurePosixPath(rel).parts) > 1 or not path.name.startswith(name)):
                problems.append(f"{rel}: .desktop files must be at the top and start with "
                                f"the add-on's name ({name}-…) so they can't replace another app's")
        elif rel in ("elements.json", "do.json", "menu.json") or re.fullmatch(r"waybar-.*\.json", rel):
            if downloaded:
                _lines(path, True, problems, rel)      # the same byte rules as every shown file
            data = _load_json(path, rel, problems)
            if data is None:
                continue
            if rel == "menu.json":
                if downloaded:
                    problems.extend(menu_problems(data, name))
                if _portable_menu(data, name, manifest["actions"]):
                    listed(rel, "Prime Desktop menu rows that run this add-on's own actions")
                    report["menu_json"] = data
                    continue
            if downloaded and re.fullmatch(r"waybar-.*\.json", rel) and any(
                    p.split(".")[-1].split("[")[0] == "include" for p, _ in _strings(data)):
                problems.append(f"{rel}: \"include\" is not allowed in add-ons from an archive; put "
                                "every bar item in the file itself so Core can show it")
            what = {"elements.json": "right-click rows that run commands",
                    "do.json": "Spotlight requests that run commands",
                    "menu.json": "menu rows that run their own commands"}.get(
                        rel, "bar items: Waybar runs their commands, menus and includes")
            listed(rel, what + " (counts as code)")
            rows = [f"{k}: {v}" for k, v in _strings(data)]
            if not downloaded and len(rows) > MAX_LINES:
                rows = rows[:MAX_LINES] + [f"… {len(rows) - MAX_LINES} more lines — read the file before agreeing"]
            code(rel, what, rows)
        elif len(PurePosixPath(rel).parts) == 1 and TEXT_DOC.fullmatch(rel):
            listed(rel, "text to read (Prime doesn't run it)")
        elif ICON.fullmatch(rel):
            listed(rel, "an icon")
        else:
            listed(rel, "a file Prime doesn't recognise (counts as code: a program could use it)")
            code(rel, "a file Prime doesn't recognise; anything the add-on runs could use it")
    if report["files"] > MAX_FILES or report["bytes"] > MAX_BYTES:
        problems.append(f"too big: at most {MAX_FILES} files and {MAX_BYTES // 2**20} MB")
    conf = folder / "addon.conf"
    if conf.is_file():
        try:
            values = parse_conf(conf, ascii_only=downloaded if strict_conf is None else strict_conf)
        except Invalid as error:
            problems.extend(f"addon.conf {p}" for p in error.problems)
            values = {}
        report["hooks"] = {k.lower(): values[k] for k in ("SETUP", "TEARDOWN", "CHECK") if values.get(k)}
        report["services"] = values.get("UNITS", "").split()
        for k, v in report["hooks"].items():
            code("addon.conf", f"{k} hook: runs {v}")
        report["packages"] = " ".join(values.get(k, "") for k in CONF_ORDER if k.startswith("PACKAGES")).split()
        report["flatpaks"] = values.get("FLATPAKS", "").split()
        report["multilib"] = values.get("NEEDS_MULTILIB") == "1"
        if report["packages"]:
            code("addon.conf", "installs system packages with administrator rights: " + " ".join(report["packages"]))
        if report["flatpaks"]:
            code("addon.conf", "installs apps from Flathub: " + " ".join(report["flatpaks"]))
        if report["multilib"]:
            code("addon.conf", "switches on 32-bit packages (multilib): edits /etc/pacman.conf "
                               "and runs a full system update with administrator rights")
        if report["services"]:
            code("addon.conf", "starts background services: " + " ".join(report["services"]))
        if downloaded:
            for unit in report["services"]:
                if not (folder / "systemd" / unit).is_file() or not unit.startswith(name):
                    problems.append(f"UNITS {unit}: must be a file in systemd/ whose name "
                                    f"starts with the add-on's name ({name})")
    report["tier"] = 3 if report["code"] else 2 if report["commands"] else 1
    report["portable"] = report["tier"] == 1
    return report


def allowed(tier, allow_commands=False, allow_code=False):
    """Whether the flags given let an add-on of this tier be installed."""
    return tier == 1 or allow_code or (tier == 2 and allow_commands)


def refusal(tier):
    if tier == 2:
        return ("This add-on runs commands (listed above). Nothing was installed. If you trust who "
                "made it and have read every command, run again with --allow-commands.")
    return ("This add-on runs its own code or changes your system (see above). Nothing was "
            "installed. If you trust its author and have read every item, run again with --allow-code.")


def _cut(text, room):
    """The longest start of text no wider than room cells (at least one character)."""
    used = 0
    for i, c in enumerate(text):
        used += width_of(c)
        if used > room:
            return max(i, 1)
    return len(text)


def _wrapped(head, text, width):
    """head + text, cut into lines no wider than width cells; continuation lines are
    indented and marked, so no part of text can start a line of its own."""
    out, first = [], True
    cont = " " * max(4, len(head) - 2) + "↳ "
    while text or first:
        lead = head if first else cont
        room = max(20, width - width_of(lead))
        n = _cut(text, room)
        out.append(lead + text[:n])
        text, first = text[n:], False
    return out


def command_lines(report, width=None):
    """Every command in full: numbered, each argument quoted with visible escapes."""
    width = width or screen_width()
    out = []
    notes = dict(report["notes"])
    takes = report.get("takes_files", set())
    for number, (key, argv, homed) in enumerate(report["commands"], 1):
        line = " ".join(quoted(a) for a in argv) + (" + the selected files" if key in takes else "")
        out += _wrapped(f"  [{number}] {key}: ", line, width)
        flatpak = report.get("launch_flatpaks", {}).get(key)
        if flatpak:
            out.append(f"      or, when it isn't installed, the Flatpak {flatpak} + the selected files")
        for arg in homed:
            out += _wrapped("      in your home folder: ", quoted(arg), width)
        if key in notes:
            out.append(f"      ! {notes[key]}")
    return out


def kind_lines(tier):
    """Core's verdict, always printed before any text the add-on supplies."""
    flag = TIER_FLAGS[tier]
    return [TIER_LINES[tier], f"  From an archive, installing it needs {flag}." if flag else
            "  From an archive, it installs with the ordinary confirmation."]


def header_lines(manifest, width=None):
    """TITLE VERSION (NAME) — DESCRIPTION, with the add-on's text marked and wrapped."""
    text = (f"{marked(manifest['title'])} {manifest.get('addon_version') or ''} ({manifest['name']}) — "
            f"{marked(manifest['description'])}")
    return _wrapped("", text, width or screen_width())


def summary_lines(manifest, report, width=None, kind=True):
    """The plain summary shown before anything is installed or switched on.

    Core's own lines start at the left; everything the add-on supplies (labels,
    hints, descriptions, setting labels, what it says enabling does) is marked with
    marked() and sits after a fixed prefix, and every line is wrapped by Core, so no
    add-on text can start a line that looks like Core's.
    """
    width = width or screen_width()
    out = kind_lines(report["tier"]) if kind else []
    out.append(f"Files: {report['files']} ({max(1, report['bytes'] // 1024)} KB), every one of them:")
    out += [f"  {rel if re.fullmatch(r'[A-Za-z0-9._/+@-]+', rel) else quoted(rel)} — {what}"
            for rel, what in report["listing"]]
    out.append("Actions (Core runs each exactly as shown, with today's setting values, never through a shell):")
    out += [f"  {key}: {text}" for key, text in report["actions"]]
    for key, note in report["notes"]:
        if manifest["actions"][key][0] == "launch":
            out.append(f"  ! {key}: {note}")
    if manifest["menu"]:
        out.append("Menu entries, each label with the action it runs:")
        for m in manifest["menu"]:
            hint = f" (hint {quoted(m['hint'])})" if m.get("hint") else ""
            out.append(f"  {quoted(m['label'])}{hint} → {m['action']}: {describe(manifest, m['action'])}")
    if report["commands"]:
        out.append("Commands it runs, each argument in quotes:")
        out += command_lines(report, width)
    if report["settings"]:
        out.append("Settings (the defaults the actions use until you change them):")
        for key, label, default, now in report["settings"]:
            out.append(f"  {key} = {marked(default)}" + (f" (yours: {marked(now)})" if now != default else "")
                       + f" — {quoted(label)}")
    if report["code"]:
        out.append("Code and system changes it carries, file by file:")
        for rel, reason, lines in report["code"]:
            out.append(f"  [{safe(rel)}] {reason}")
            out += [f"      | {safe(line)}" for line in lines]
    out.append("Setup hooks: " + (", ".join(f"{k}: {v}" for k, v in report["hooks"].items()) or "none"))
    units = sorted(set(report["services"]) | {r[len("systemd/"):] for r, _, _ in report["code"]
                                               if r.startswith("systemd/")})
    out.append("Background services: " + (", ".join(units) or "none"))
    if report["shortcuts"]:
        out.append(f"Keyboard shortcuts: {report['shortcuts']} (Prime Desktop)")
    if report["file_actions"]:
        for f in report["file_actions"]:
            exts = " ".join("." + e for e in f["extensions"]) or "none"
            out.append(f'File-manager action: {quoted(f["label"])} → {f["action"]}: '
                       f'{describe(manifest, f["action"])} — extensions: {exts}')
            if f["mime_types"]:
                out.append("  Registers as an Open-with handler for: " + ", ".join(f["mime_types"]))
    else:
        out.append("File-manager actions: none")
    if report["dependencies"]:
        out.append("Dependencies: " + ", ".join(
            d["app"] + (" (optional)" if d["optional"] else " (required)") for d in report["dependencies"]))
    else:
        out.append("Dependencies: none declared")
    for change in manifest["enables"]["changes"]:
        out.append(f"  The add-on says enabling it: {quoted(change)}")
    wrapped = kind_lines(report["tier"]) if kind else []
    for line in out[len(wrapped):]:
        line = safe(line)
        wrapped += [line] if width_of(line) <= width else _wrapped("", line, width)
    return wrapped


def changes(old_manifest, old_report, manifest, report):
    """What an update changes in what the add-on can do."""
    out = []
    if old_report["tier"] != report["tier"]:
        out.append(f"Kind changes: {TIER_NAMES[old_report['tier']]} → {TIER_NAMES[report['tier']]}")
    before = {(k, tuple(a)) for k, a, _ in old_report["commands"]}
    after = {(k, tuple(a)) for k, a, _ in report["commands"]}
    out += [f"New command for {k}: {' '.join(quoted(x) for x in a)}" for k, a in sorted(after - before)]
    out += [f"No longer runs, for {k}: {' '.join(quoted(x) for x in a)}" for k, a in sorted(before - after)]
    core_writes = {"addon.conf"} | ({"menu.json"} if manifest["menu"] or report["menu_json"] else set())
    old_files = {r for r, _ in old_report["listing"]} - core_writes
    new_files = {r for r, _ in report["listing"]} - core_writes
    out += [f"New file: {r}" for r in sorted(new_files - old_files)]
    out += [f"File gone: {r}" for r in sorted(old_files - new_files)]
    return [safe(line) for line in out] or ["Nothing changes in what it can run (same kind, commands and files)."]


# ── settings ─────────────────────────────────────────────────────────────────
def settings_path(name):
    return PERSONAL / f"{name}.settings.json"


def settings(manifest):
    """Current values: the defaults, overridden by the user's saved choices."""
    saved = {}
    path = settings_path(manifest["name"])
    if path.is_file():
        try:
            saved = json.loads(path.read_text(encoding="utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            saved = {}
    values = {}
    for s in manifest["settings"]:
        try:
            values[s["key"]] = coerce(s, saved[s["key"]], strict=True) if s["key"] in saved else s["default"]
        except ValueError:
            values[s["key"]] = s["default"]
    return values


def save_settings(name, values):
    path = settings_path(name)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp")
    temporary.write_text(json.dumps(values, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    temporary.replace(path)


def _render(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value)


# ── what an action runs ──────────────────────────────────────────────────────
def _flatpak_installed(app_id):
    return bool(shutil.which("flatpak")) and subprocess.run(
        ["flatpak", "info", app_id], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def available(action):
    verb, target, *rest = action
    if verb == "open":
        return True
    if verb == "exec":
        return bool(shutil.which(target))
    if verb == "launch":
        return bool(shutil.which(target)) or (bool(rest) and _flatpak_installed(rest[0]))
    return False


def runnable(manifest, key):
    """Whether the action's program is here (open: always; steps: all; first: any)."""
    verb, *rest = manifest["actions"][key]
    if verb == "steps":
        return all(available(manifest["actions"][r]) for r in rest)
    if verb == "first":
        return any(available(manifest["actions"][r]) for r in rest)
    return available(manifest["actions"][key])


def commands(manifest, key, files, desktop_command, strict=True):
    """The argument lists the action runs, in order. No shell is involved.

    strict (an add-on installed from an archive): only the targets of file actions
    take files. Otherwise launch, exec and first take files, as before, so the
    add-ons people make for themselves keep working."""
    action = manifest["actions"][key]
    verb, *rest = action
    files = [os.path.abspath(f) for f in files]
    if files and (verb not in ("launch", "exec", "first") or (strict and key not in file_keys(manifest))):
        raise ValueError(f"The {key} action doesn't take files.")
    if verb == "steps":
        return [c for ref in rest for c in commands(manifest, ref, [], desktop_command)]
    if verb == "first":
        for ref in rest:
            if available(manifest["actions"][ref]):
                return commands(manifest, ref, files, desktop_command, strict)
        needs = [manifest["actions"][r][1] for r in rest]
        raise ValueError(f"Install one of {', '.join(needs)} to use {key}.")
    if verb == "open":
        return [desktop_command(rest[0])]
    if verb == "exec":
        return [[rest[0], *_filled(manifest, settings(manifest), rest[1:]), *files]]
    if shutil.which(rest[0]):
        return [[rest[0], *files]]
    if len(rest) > 1 and _flatpak_installed(rest[1]):
        if files:
            return [["flatpak", "run", "--file-forwarding", rest[1], "@@", *files, "@@"]]
        return [["flatpak", "run", rest[1]]]
    alt = f" or the Flatpak {rest[1]}" if len(rest) > 1 else ""
    raise ValueError(f"Install {rest[0]}{alt} to use this action.")


# ── packing ──────────────────────────────────────────────────────────────────
def _skip(rel):
    parts = PurePosixPath(rel).parts
    return any(p.startswith(".") or p == "__pycache__" or p.endswith(".pyc") for p in parts)


def pack(folder, manifest, out_dir):
    """A reproducible NAME-VERSION.tar.gz (+ .sha256). Same files in, same bytes out (with the same zlib)."""
    folder = Path(folder)
    if manifest["version"] != 2:
        raise ValueError("Packing needs manifest version 2 (name, addon_version, core_api). "
                         "See docs/ADDON-DEVELOPMENT.md.")
    report = scan(folder, manifest)
    if report["problems"]:
        raise Invalid(manifest["name"], report["problems"])
    name = manifest["name"]
    archive = Path(out_dir) / f"{name}-{manifest['addon_version']}.tar.gz"
    archive.parent.mkdir(parents=True, exist_ok=True)
    buffer = io.BytesIO()
    with gzip.GzipFile(filename="", mode="wb", fileobj=buffer, mtime=0, compresslevel=9) as gz:
        with tarfile.open(fileobj=gz, mode="w", format=tarfile.USTAR_FORMAT) as tar:
            def add(path, rel):
                info = tarfile.TarInfo(f"{name}/{rel}" if rel else name)
                info.mtime, info.uid, info.gid, info.uname, info.gname = FIXED_MTIME, 0, 0, "", ""
                if path.is_dir():
                    info.type, info.mode = tarfile.DIRTYPE, 0o755
                    tar.addfile(info)
                else:
                    data = path.read_bytes()
                    info.size = len(data)
                    info.mode = 0o755 if path.stat().st_mode & 0o111 else 0o644
                    tar.addfile(info, io.BytesIO(data))
            add(folder, "")
            for path in sorted(folder.rglob("*"), key=lambda p: p.relative_to(folder).as_posix()):
                rel = path.relative_to(folder).as_posix()
                if not _skip(rel):
                    add(path, rel)
    data = buffer.getvalue()
    archive.write_bytes(data)
    digest = hashlib.sha256(data).hexdigest()
    checksum = archive.with_name(archive.name + ".sha256")
    checksum.write_text(f"{digest}  {archive.name}\n", encoding="utf-8")
    return archive, checksum, digest


# ── archives in ──────────────────────────────────────────────────────────────
def read_archive(path, prefix_rule):
    """Members of a .tar.gz after every safety check, plus its sha256.

    prefix_rule(parts) returns a reason string to reject a member, or None.
    Only plain files and folders are accepted: no links of any kind, no devices,
    no absolute paths, no "..", nothing outside a single top folder.
    """
    path = Path(path)
    if not path.is_file():
        raise ValueError(f"{path} isn't a file.")
    if path.stat().st_size > MAX_BYTES:
        raise ValueError(f"{path.name} is larger than {MAX_BYTES // 2**20} MB.")
    data = path.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    bad, members, total = [], [], 0
    # Unpack with a ceiling first, then read entries one at a time with a count
    # limit, so a small archive of a huge number of empty entries can't take
    # minutes or gigabytes before it is refused.
    cap = MAX_BYTES + 4 * 2**20
    try:
        with gzip.GzipFile(fileobj=io.BytesIO(data)) as stream:
            raw = stream.read(cap + 1)
    except (OSError, EOFError, gzip.BadGzipFile) as error:
        raise ValueError(f"{safe(path.name)} isn't a readable .tar.gz archive ({safe(error)}).") from None
    if len(raw) > cap:
        raise ValueError(f"{safe(path.name)} unpacks to more than {cap // 2**20} MB.")
    entries = []
    try:
        tar = tarfile.open(fileobj=io.BytesIO(raw), mode="r:")
        while True:
            entry = tar.next()
            if entry is None:
                break
            entries.append(entry)
            if len(entries) > MAX_ENTRIES:
                raise ValueError(f"{safe(path.name)} has more than {MAX_ENTRIES} entries.")
    except (tarfile.TarError, OSError, EOFError) as error:
        raise ValueError(f"{safe(path.name)} isn't a readable .tar.gz archive ({safe(error)}).") from None
    for m in entries:
        name = m.name
        parts = PurePosixPath(name).parts
        if not name.isprintable():
            bad.append(f"{name!r}: file names must be printable text")
            continue
        if name.startswith("/") or "\\" in name or any(p in ("..", ".", "") for p in parts) or not parts:
            bad.append(f"{name}: path leaves the add-on folder")
            continue
        if m.issym() or m.islnk():
            bad.append(f"{name}: links are not allowed")
            continue
        if not (m.isfile() or m.isdir()):
            bad.append(f"{name}: only plain files and folders are allowed")
            continue
        reason = prefix_rule(parts)
        if reason:
            bad.append(f"{name}: {reason}")
            continue
        total += m.size
        members.append(m)
    if total > MAX_BYTES:
        bad.append("unpacks to more than the size limit")
    if bad:
        raise Invalid(path.name, bad[:20] + ([f"…and {len(bad) - 20} more"] if len(bad) > 20 else []))
    return tar, members, digest


def extract(tar, members, staging, strip):
    """Write members into staging, dropping the first `strip` path parts."""
    staging = Path(staging).resolve()
    for m in members:
        parts = PurePosixPath(m.name).parts[strip:]
        if not parts:
            continue
        dest = staging.joinpath(*parts)
        if staging not in dest.resolve().parents and dest.resolve() != staging:
            raise ValueError(f"{m.name} leaves the add-on folder")
        if m.isdir():
            try:
                dest.mkdir(mode=0o755, parents=True, exist_ok=True)
            except (FileExistsError, NotADirectoryError):
                raise ValueError(f"{safe(m.name)} appears twice in the archive (as a file and a "
                                 "folder)") from None
            continue
        try:
            dest.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
            if dest.is_symlink() or dest.exists():
                raise FileExistsError
            with tar.extractfile(m) as source, open(dest, "xb") as target:
                shutil.copyfileobj(source, target)
        except (FileExistsError, NotADirectoryError, IsADirectoryError):
            raise ValueError(f"{safe(m.name)} appears twice in the archive (as a file and a folder, "
                             "or two files with the same name)") from None
        dest.chmod(0o755 if m.mode & 0o111 else 0o644)


def checksum_status(archive, digest):
    """("match"|"mismatch"|"none", file) for a NAME.tar.gz.sha256 or SHA256SUMS* beside it."""
    archive = Path(archive)
    candidates = [archive.with_name(archive.name + ".sha256"),
                  *sorted(archive.parent.glob("SHA256SUMS*"))]
    for candidate in candidates:
        if not candidate.is_file():
            continue
        for line in candidate.read_text(encoding="utf-8", errors="replace").splitlines():
            fields = line.split()
            if len(fields) == 2 and fields[1].lstrip("*") == archive.name:
                return ("match" if fields[0].lower() == digest else "mismatch"), candidate
    return "none", None
