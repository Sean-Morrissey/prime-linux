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
RESERVED = COLLECTION | {"core", "prime", "addon", "addons"}
MANIFEST = "portable.json"
MARKER = ".prime-install.json"   # written by Core inside an add-on it installed

PROGRAM = re.compile(r"[a-zA-Z0-9_][a-zA-Z0-9_.+-]{0,80}")
FLATPAK = re.compile(r"[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+){2,}")
VERSION = re.compile(r"(0|[1-9][0-9]{0,5})(\.(0|[1-9][0-9]{0,5})){0,3}(-[0-9A-Za-z.]{1,20})?")
KEY = re.compile(r"[a-z][a-z0-9_]{0,40}")
SETTING_REF = re.compile(r"\{setting:([^}]*)\}")
EXTENSION = re.compile(r"[a-z0-9][a-z0-9_+-]{0,15}")
MIME = re.compile(r"[a-z0-9][a-z0-9.+-]*/[a-zA-Z0-9][a-zA-Z0-9.+-]*")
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
MAX_BYTES = 20 * 1024 * 1024
FIXED_MTIME = 315532800       # 1980-01-01: archives don't depend on when they were made


class Invalid(ValueError):
    """Every problem found, one per line, so a author can fix them in one pass."""

    def __init__(self, where, problems):
        self.problems = list(problems)
        super().__init__(f"{where} has {len(self.problems)} problem"
                         f"{'s' if len(self.problems) != 1 else ''}:\n"
                         + "\n".join(f"  - {p}" for p in self.problems))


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
    return validate(data, name, roles, folder)


def _v1(data, name, roles):
    title, actions = prime_modules.validate(data, name, roles)
    menu = [{"action": "start", "label": title}] if "start" in actions else []
    return {"version": 1, "name": name, "title": title, "description": "", "addon_version": None,
            "core_api": CORE_API, "min_core": None, "kind": "addon", "actions": actions,
            "dependencies": [], "hardware": None, "menu": menu, "file_actions": [],
            "settings": [], "enables": {"hooks": {}, "services": [], "changes": []}}


def validate(data, name, roles, folder=None):
    """Check a manifest (format 1 or 2). Returns it filled in with defaults."""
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
        bad.append(f'"name" is {data["name"]!r} but the folder is {name!r}; they must match')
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
        if not NAME.fullmatch(key):
            bad.append(f"{at}: names use lower-case letters, digits, - and _")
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
            for part in rest[1:]:
                for ref in SETTING_REF.findall(part):
                    if ref not in setting_keys:
                        bad.append(f'{at}: uses {{setting:{ref}}} but "settings" has no "{ref}"')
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
        if m.get("action") not in actions:
            bad.append(f'{at}: "action" must name one of this add-on\'s actions')
        if not _text(m.get("label"), 60):
            bad.append(f'{at}: "label" is one line of text, up to 60 characters')
        if "hint" in m and not _text(m["hint"], 120):
            bad.append(f'{at}: "hint" is one line of text')
        out.append({"action": m.get("action"), "label": m.get("label"), "hint": m.get("hint", "")})
    return out


def _file_actions(value, actions, bad):
    out = []
    for at, f in _objects(value, "file_actions", bad,
                          {"action", "label", "extensions", "mime_types", "selection"},
                          ("action", "label")):
        target = actions.get(f.get("action"))
        if not isinstance(target, list) or not target or target[0] not in ("launch", "exec", "first"):
            bad.append(f'{at}: "action" must name a launch, exec or first action (files are '
                       "passed to it)")
        if not _text(f.get("label"), 60):
            bad.append(f'{at}: "label" is one line of text, up to 60 characters')
        ext, mime = f.get("extensions", []), f.get("mime_types", [])
        if not isinstance(ext, list) or not all(isinstance(e, str) and EXTENSION.fullmatch(e) for e in ext):
            bad.append(f'{at}: "extensions" are lower-case, without the dot: ["stl", "obj"]')
            ext = []
        if not isinstance(mime, list) or not all(isinstance(m, str) and MIME.fullmatch(m) for m in mime):
            bad.append(f'{at}: "mime_types" look like "model/stl"')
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
        for bound in ("min", "max"):
            if bound in s and (kind != "number" or type(s[bound]) not in (int, float)):
                bad.append(f'{at}: "{bound}" is a number, for number settings only')
        if "help" in s and not _text(s["help"], 200):
            bad.append(f'{at}: "help" is one line of text')
        try:
            coerce(s, s.get("default"), strict=True)
        except ValueError as error:
            bad.append(f'{at}: "default" — {error}')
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
_CONF_LINE = re.compile(r"""([A-Z][A-Z0-9_]*)=("[^"$`\\]*"|'[^']*'|[A-Za-z0-9_./:,+@%-]*)\s*(#.*)?""")


def parse_conf(path):
    """addon.conf as a dict, or Invalid if any line is more than a plain assignment.

    prime-addon sources addon.conf as shell, so a downloaded one must not contain
    anything that would run while it is read: no $(…), backticks, $VARS or ;.
    """
    values, bad = {}, []
    for number, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        match = _CONF_LINE.fullmatch(stripped)
        if not match:
            bad.append(f"line {number}: only KEY=\"value\" lines are allowed (no $, `, \\ or commands)")
            continue
        key, value = match.group(1), match.group(2)
        if key not in CONF_KEYS:
            bad.append(f"line {number}: {key} is not an addon.conf field (docs/PACKS.md lists them)")
        values[key] = value[1:-1] if value[:1] in "\"'" and len(value) >= 2 else value
    if bad:
        raise Invalid(f"{Path(path).parent.name}/addon.conf", bad)
    return values


def conf_text(manifest):
    """The declarative addon.conf Core writes beside a manifest (single-quoted, so inert)."""
    def q(text):
        if not re.search(r'["$`\\]', text):
            return f'"{text}"'
        return "'" + text.replace("'", "\u2019") + "'"
    lines = [f"TITLE={q(manifest['title'])}", f"DESCRIPTION={q(manifest['description'] or 'Prime add-on')}"]
    if manifest.get("kind") == "pack":
        lines.insert(0, "KIND=pack")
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
def show(args):
    """Arguments as a person reads them: bare when plain, else in the gentlest quotes."""
    def one(a):
        if re.fullmatch(r"[A-Za-z0-9_@%+=:,./~-]+", a):
            return a
        return f'"{a}"' if not re.search(r'["$`\\]', a) else shlex.quote(a)
    return " ".join(one(a) for a in args)


def describe(manifest, key):
    action = manifest["actions"][key]
    verb, *rest = action
    takes = " + the selected files" if any(f["action"] == key for f in manifest["file_actions"]) else ""
    if verb == "open":
        return f"opens this desktop's {rest[0]} tool"
    if verb == "launch":
        alt = f", or the Flatpak {rest[1]}" if len(rest) > 1 else ""
        return f"starts {rest[0]}{alt}{takes}"
    if verb == "exec":
        return f"runs: {show(rest)}{takes}"
    joined = ", ".join(rest)
    return (f"runs {joined} in order" if verb == "steps"
            else f"runs the first one available of: {joined}{takes}")


def _walk(value, keys):
    if isinstance(value, dict):
        for k, v in value.items():
            if isinstance(v, str) and (k in keys or k.startswith("on-")):
                yield v
            else:
                yield from _walk(v, keys)
    elif isinstance(value, list):
        for v in value:
            yield from _walk(v, keys)


def _portable_row(cmd, name, actions):
    m = re.fullmatch(r"exec prime-core run ([a-z0-9][a-z0-9_-]*) ([a-z0-9][a-z0-9_-]*)", cmd.strip())
    return bool(m and m.group(1) == name and m.group(2) in actions)


def scan(folder, manifest):
    """Everything the add-on in folder can run or change, read from its files.

    The summary is computed, never taken from the manifest's own claims.
    """
    folder = Path(folder)
    name = manifest["name"]
    report = {"files": 0, "bytes": 0, "problems": [], "executables": [], "actions": [],
              "shell": [], "hooks": {}, "services": [], "unit_files": [], "shortcuts": 0,
              "file_actions": manifest["file_actions"], "dependencies": manifest["dependencies"]}
    for key in manifest["actions"]:
        report["actions"].append((key, describe(manifest, key)))
    for path in sorted(folder.rglob("*")):
        rel = path.relative_to(folder).as_posix()
        if path.is_symlink():
            report["problems"].append(f"{rel} is a symbolic link — add-ons may not contain links")
            continue
        if path.is_dir():
            continue
        if not path.is_file():
            report["problems"].append(f"{rel} is not a regular file")
            continue
        report["files"] += 1
        report["bytes"] += path.stat().st_size
        if path.stat().st_mode & 0o111:
            report["executables"].append(rel)
    if report["files"] > MAX_FILES or report["bytes"] > MAX_BYTES:
        report["problems"].append(f"too big: at most {MAX_FILES} files and {MAX_BYTES // 2**20} MB")
    conf = folder / "addon.conf"
    if conf.is_file():
        try:
            values = parse_conf(conf)
            report["hooks"] = {k.lower(): values[k] for k in ("SETUP", "TEARDOWN", "CHECK") if values.get(k)}
            report["services"] = values.get("UNITS", "").split()
            for k, v in report["hooks"].items():
                report["shell"].append(("addon.conf", f"{k} hook: {v}"))
            pkgs = " ".join(values.get(k, "") for k in sorted(CONF_KEYS) if k.startswith("PACKAGES"))
            report["packages"] = pkgs.split() + values.get("FLATPAKS", "").split()
        except Invalid as error:
            report["problems"].extend(f"addon.conf {p}" for p in error.problems)
    for path in sorted(folder.glob("systemd/*")):
        if path.is_file() and not path.is_symlink():
            report["unit_files"].append(path.name)
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                if re.match(r"\s*Exec[A-Za-z]*\s*=", line):
                    report["shell"].append((f"systemd/{path.name}", line.strip()))
    hypr = folder / "hypr.conf"
    if hypr.is_file() and not hypr.is_symlink():
        for line in hypr.read_text(encoding="utf-8", errors="replace").splitlines():
            s = line.strip()
            if re.match(r"bind[a-z]*\s*=", s):
                report["shortcuts"] += 1
            if re.match(r"(bind[a-z]*\s*=.*,\s*exec\s*,|exec(-once|-shutdown)?\s*=|source\s*=)", s):
                report["shell"].append(("hypr.conf", s))
    menu = folder / "menu.json"
    for path, keys in ((menu, {"cmd"}), (folder / "elements.json", {"cmd", "state"}),
                       (folder / "waybar-top.json", {"exec", "exec-if"}),
                       (folder / "waybar-side.json", {"exec", "exec-if"})):
        if path.is_file() and not path.is_symlink():
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except (UnicodeDecodeError, json.JSONDecodeError):
                report["problems"].append(f"{path.name} isn't valid JSON")
                continue
            for cmd in _walk(data, keys):
                if path == menu and _portable_row(cmd, name, manifest["actions"]):
                    continue
                report["shell"].append((path.name, cmd))
    for path in sorted(folder.glob("*.desktop")):
        if path.is_file() and not path.is_symlink():
            for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
                if line.startswith(("Exec=", "TryExec=")):
                    report["shell"].append((path.name, line))
    report["portable"] = not (report["executables"] or report["shell"] or report["unit_files"]
                              or report["services"])
    return report


def summary_lines(manifest, report):
    """The plain summary shown before anything is installed or switched on."""
    out = []
    if report["portable"]:
        out.append("Kind: portable add-on — declarative actions only, no shell code of its own.")
    else:
        out.append("Kind: RUNS ITS OWN CODE — it carries scripts or shell commands. Read them below.")
    out.append(f"Files: {report['files']} ({max(1, report['bytes'] // 1024)} KB)")
    out.append("Actions (Core runs these with the arguments shown, never through a shell):")
    out += [f"  {key}: {text}" for key, text in report["actions"]]
    if report["shell"]:
        out.append("Shell commands it carries:")
        out += [f"  [{where}] {text}" for where, text in report["shell"]]
    if report["executables"]:
        out.append("Program files: " + ", ".join(report["executables"]))
    out.append("Setup hooks: " + (", ".join(f"{k}: {v}" for k, v in report["hooks"].items()) or "none"))
    units = sorted(set(report["services"]) | set(report["unit_files"]))
    out.append("Background services: " + (", ".join(units) or "none"))
    if report["shortcuts"]:
        out.append(f"Keyboard shortcuts: {report['shortcuts']} (Prime Desktop)")
    if report["file_actions"]:
        for f in report["file_actions"]:
            types = " ".join("." + e for e in f["extensions"]) or " ".join(f["mime_types"])
            out.append(f'File-manager action: "{f["label"]}" for {types}')
    else:
        out.append("File-manager actions: none")
    if report["dependencies"]:
        out.append("Dependencies: " + ", ".join(
            d["app"] + (" (optional)" if d["optional"] else " (required)") for d in report["dependencies"]))
    else:
        out.append("Dependencies: none declared")
    if report.get("packages"):
        out.append("Packages its Prime Desktop setup installs: " + " ".join(report["packages"]))
    for change in manifest["enables"]["changes"]:
        out.append(f"When enabled: {change}")
    return out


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


def commands(manifest, key, files, desktop_command):
    """The argument lists the action runs, in order. No shell is involved."""
    action = manifest["actions"][key]
    verb, *rest = action
    files = [os.path.abspath(f) for f in files]
    if files and verb not in ("launch", "exec", "first"):
        raise ValueError(f"The {key} action doesn't take files.")
    if verb == "steps":
        return [c for ref in rest for c in commands(manifest, ref, [], desktop_command)]
    if verb == "first":
        for ref in rest:
            if available(manifest["actions"][ref]):
                return commands(manifest, ref, files, desktop_command)
        needs = [manifest["actions"][r][1] for r in rest]
        raise ValueError(f"Install one of {', '.join(needs)} to use {key}.")
    if verb == "open":
        return [desktop_command(rest[0])]
    if verb == "exec":
        values = settings(manifest)
        def fill(part):
            part = SETTING_REF.sub(lambda m: _render(values.get(m.group(1), "")), part)
            return part.replace("{home}", str(Path.home()))
        return [[rest[0], *(fill(p) for p in rest[1:]), *files]]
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
    """A reproducible NAME-VERSION.tar.gz (+ .sha256). Same files in, same bytes out."""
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
    try:
        tar = tarfile.open(fileobj=io.BytesIO(data), mode="r:gz")
        entries = tar.getmembers()
    except (tarfile.TarError, OSError, EOFError) as error:
        raise ValueError(f"{path.name} isn't a readable .tar.gz archive ({error}).") from None
    if len(entries) > MAX_FILES * 4:
        raise ValueError(f"{path.name} has too many files.")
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
    if total > MAX_BYTES * 4:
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
            dest.mkdir(mode=0o755, parents=True, exist_ok=True)
            continue
        dest.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
        if dest.is_symlink() or dest.exists():
            raise ValueError(f"{m.name} appears twice in the archive")
        with tar.extractfile(m) as source, open(dest, "xb") as target:
            shutil.copyfileobj(source, target)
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
