"""prime-core's add-on commands: authoring (create, validate, test, pack), running,
and the lifecycle (install, update, remove, enable, disable, info, status, config).

One interface on every desktop. On Prime Desktop, enable and disable go through
prime-addon (menus, shortcuts, bar items, services); elsewhere Core itself adds
app-menu entries and file-manager actions and runs nothing else. Nothing is
installed, enabled or started unless the user asks, and every install shows what
the add-on can do first.
"""
import argparse
import datetime
import json
import os
from pathlib import Path, PurePosixPath
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile

import prime_addon_kit as kit

LAYER = kit.LAYER
CORE = LAYER / "bin" / "prime-core"
AUTHORING = ("list", "run", "create", "validate", "pack", "test")
LIFECYCLE = ("install", "update", "remove", "enable", "disable", "info", "status", "config",
             "install-collection", "integrate")
VERBS = (*AUTHORING, "addon")
TEMPLATES = ("launcher", "file-action", "workflow")


def _home(*parts):
    return Path.home().joinpath(*parts)


def data_home():
    return Path(os.environ.get("XDG_DATA_HOME") or _home(".local/share"))


def state_home():
    return Path(os.environ.get("XDG_STATE_HOME") or _home(".local/state"))


def enabled_list():
    return _home(".config/prime/addons")


def backups():
    return data_home() / "prime" / "addon-backups"


def have_nemo():
    """Nemo is the file manager with custom actions. PRIME_NO_NEMO=1 pretends it's absent (tests)."""
    return os.environ.get("PRIME_NO_NEMO") != "1" and bool(shutil.which("nemo"))


def prime_desktop():
    """True when this Core sits in a Prime Desktop layer (prime-addon and prime-menu)."""
    if os.environ.get("PRIME_CORE_STANDALONE") == "1":
        return False
    return (LAYER / "bin/prime-addon").is_file() and (LAYER / "bin/prime-menu").is_file()


# ── small helpers ────────────────────────────────────────────────────────────
def say(text=""):
    """Print one or more lines; anything from an add-on is made harmless first."""
    print(kit.safe(text, keep_newlines=True), flush=True)


def warn(text):
    print(kit.safe(text, keep_newlines=True), file=sys.stderr, flush=True)


def confirm(question, yes):
    """Ask once. --yes answers for scripts; without a person there, the answer is no."""
    if yes:
        return True
    if os.environ.get("PRIME_NONINTERACTIVE") == "1" or not sys.stdin.isatty():
        raise ValueError("Nothing was changed. Read the summary above, then run again with --yes to agree.")
    try:
        answer = input(f"{question} [y/N] ")
    except EOFError:
        answer = ""
    if answer.strip().lower() not in ("y", "yes"):
        raise ValueError("Nothing was changed.")
    return True


def enabled_names():
    try:
        lines = enabled_list().read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        return []
    return [n for n in (line.strip() for line in lines) if kit.NAME.fullmatch(n)]


def set_enabled(name, on):
    path = enabled_list()
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        lines = ["# enabled add-ons, one per line — manage with: prime-addon"]
    lines = [line for line in lines if line.strip() != name]
    if on:
        lines.append(name)
    temporary = path.with_name(".addons.core.tmp")
    temporary.write_text("\n".join(lines) + "\n", encoding="utf-8")
    temporary.replace(path)


def target(spec, allow_path=False):
    """(name, folder) for an add-on name, or (authoring only) a path to an add-on folder."""
    path = Path(spec)
    if allow_path and ("/" in spec or spec in (".", "..")):
        path = path.resolve()
        if not (path / kit.MANIFEST).is_file():
            raise ValueError(f"{spec} has no {kit.MANIFEST}. Make one with prime-core create.")
        if not kit.NAME.fullmatch(path.name):
            raise ValueError(f"The folder name {path.name!r} isn't a valid add-on name: use "
                             "lower-case letters, digits, - and _.")
        return path.name, path
    folder = kit.folder_of(spec)
    if not (folder / kit.MANIFEST).is_file() and not (folder / "addon.conf").is_file():
        known = ", ".join(kit.names()) or "none yet"
        raise ValueError(f"No add-on called {spec}. Add-ons here: {known}.")
    return spec, folder


def load(spec, roles, allow_path=False):
    name, folder = target(spec, allow_path)
    manifest = kit.read(name, roles, folder)
    return name, folder, manifest


def refuse_incompatible(manifest):
    refusal, warning = kit.compatibility(manifest)
    if refusal:
        raise ValueError(refusal)
    if warning:
        warn(f"Warning: {warning}")


# ── desktop integration: app-menu entries and file-manager actions ───────────
def _desktop_arg(arg):
    escaped = re.sub(r'(["`$\\])', r"\\\1", arg)
    return ('"' + escaped + '"').replace("\\", "\\\\").replace("%", "%%")


def _key_value(text):
    """A desktop-entry string value: backslashes escaped, one line."""
    return kit.safe(text).replace("\\", "\\\\")


def _desktop_exec(args, field_code=""):
    return " ".join(_desktop_arg(a) for a in args) + (f" {field_code}" if field_code else "")


def integration_files(manifest, desktop_entries):
    """{relative path under XDG_DATA_HOME: content} for an enabled add-on."""
    name, out = manifest["name"], {}
    core = str(CORE)
    marker = f"# Written by Prime Core for the add-on {name}; removed when it is disabled.\n"
    for fa in manifest["file_actions"]:
        key = fa["action"]
        many = fa["selection"] == "multiple"
        if have_nemo():
            lines = ["[Nemo Action]", "Active=true", f"Name={_key_value(fa['label'])}",
                     f"Comment={_key_value(manifest['description'] or manifest['title'])}",
                     f"Exec={shlex.join([core, 'run', name, key])} {'%F' if many else '%f'}",
                     "Icon-Name=application-x-executable",
                     f"Selection={'notnone' if many else 's'}",
                     f"Extensions={';'.join(fa['extensions']) or 'nodirs'};"]
            if fa["mime_types"]:
                lines.append(f"Mimetypes={';'.join(fa['mime_types'])};")
            lines.append("Quote=double")
            out[f"nemo/actions/prime-addon-{name}--{key}.nemo_action"] = marker + "\n".join(lines) + "\n"
        if fa["mime_types"]:
            out[f"applications/prime-addon-{name}--open-{key}.desktop"] = marker + "\n".join([
                "[Desktop Entry]", "Type=Application", f"Name={_key_value(fa['label'])}",
                f"Comment={_key_value(manifest['description'] or manifest['title'])}",
                f"Exec={_desktop_exec([core, 'run', name, key], '%F' if many else '%f')}",
                f"MimeType={';'.join(fa['mime_types'])};", "NoDisplay=true", "Terminal=false",
                f"X-Prime-Addon={name}"]) + "\n"
    if desktop_entries:
        # only for actions whose program is here: no dead entries in the app menu
        for item in (m for m in manifest["menu"] if kit.runnable(manifest, m["action"])):
            out[f"applications/prime-addon-{name}--menu-{item['action']}.desktop"] = marker + "\n".join([
                "[Desktop Entry]", "Type=Application", f"Name={_key_value(item['label'])}",
                f"Comment={_key_value(item['hint'] or manifest['description'] or manifest['title'])}",
                f"Exec={_desktop_exec([core, 'run', name, item['action']])}",
                "Icon=application-x-executable", "Terminal=false", "Categories=Utility;",
                f"X-Prime-Addon={name}"]) + "\n"
    return out


def _integration_state(name):
    return state_home() / "prime" / "addon-integrations" / f"{name}.json"


def integrate_off(name):
    """Remove every file Core wrote for name (the record says which); returns them."""
    record = _integration_state(name)
    try:
        paths = json.loads(record.read_text(encoding="utf-8"))
    except (FileNotFoundError, UnicodeDecodeError, json.JSONDecodeError):
        paths = []
    removed = []
    for rel in paths if isinstance(paths, list) else []:
        if not isinstance(rel, str) or ".." in PurePosixPath(rel).parts or PurePosixPath(rel).is_absolute():
            continue
        path = data_home() / rel
        try:
            if f"for the add-on {name};" in path.read_text(encoding="utf-8").splitlines()[0]:
                path.unlink()
                removed.append(rel)
        except (OSError, IndexError, UnicodeDecodeError):
            pass
    record.unlink(missing_ok=True)
    if any(r.startswith("applications/") for r in removed):
        _refresh_desktop_database()
    return removed


def integrate_on(manifest, desktop_entries):
    name = manifest["name"]
    integrate_off(name)
    files = integration_files(manifest, desktop_entries)
    marker = f"# Written by Prime Core for the add-on {name}; removed when it is disabled."
    written = []
    try:
        for rel, content in files.items():
            path = data_home() / rel
            if path.exists() or path.is_symlink():
                try:
                    ours = path.read_text(encoding="utf-8").split("\n", 1)[0] == marker
                except (OSError, UnicodeDecodeError):
                    ours = False
                if not ours or path.is_symlink():
                    raise ValueError(f"{path} already exists and wasn't written by Core for {name}; "
                                     "it was left alone and the add-on stays off.")
            path.parent.mkdir(parents=True, exist_ok=True)
            temporary = path.with_name(f".{path.name}.tmp")
            temporary.write_text(content, encoding="utf-8")
            temporary.replace(path)
            written.append(rel)
        record = _integration_state(name)
        record.parent.mkdir(parents=True, exist_ok=True)
        record.write_text(json.dumps(written) + "\n", encoding="utf-8")
    except (OSError, ValueError):
        for rel in written:
            (data_home() / rel).unlink(missing_ok=True)
        raise
    if any(r.startswith("applications/") for r in written):
        _refresh_desktop_database()
    return written


def _refresh_desktop_database():
    if shutil.which("update-desktop-database"):
        subprocess.run(["update-desktop-database", str(data_home() / "applications")],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ── dependencies ─────────────────────────────────────────────────────────────
def dependency_plan(manifest, core):
    """[(dependency, installed, how_to_install_text, app_or_None)] — app is set when
    Core's distribution adapter can install it here."""
    distro = core["prime_distro"]
    release = distro.detect()
    rows = []
    for d in manifest["dependencies"]:
        here = bool(shutil.which(d["command"])) or bool(d["flatpak"] and kit._flatpak_installed(d["flatpak"]))
        app, how = None, ""
        if not here:
            if d["app"] in core["PACKAGES"]:
                try:
                    steps = distro.plan_install(release, [d["app"]], True)
                    how = "; ".join(shlex.join([*(["sudo"] if step.root and os.geteuid() != 0 else []),
                                                *step.argv]) for step in steps)
                    app = d["app"]
                except ValueError as error:
                    how = str(error)
            else:
                how = f"Core has no package name for {d['app']} yet; use your software manager"
            if d["flatpak"] and not app:
                how += f" — or: flatpak install flathub {d['flatpak']}"
        rows.append((d, here, how, app))
    return rows


def show_plan(rows):
    missing = [r for r in rows if not r[1]]
    if not rows:
        return
    say("Dependencies:")
    for d, here, how, _ in rows:
        state = "installed" if here else ("missing (optional)" if d["optional"] else "MISSING (required)")
        for line in kit._wrapped("  ", f"{d['app']}: {state}" + (f" — {kit.marked(d['why'])}" if d["why"] else ""),
                                 kit.screen_width()):
            say(line)
        if not here:
            say(f"      {how}")
    if not missing:
        say("  Everything it needs is installed.")


def install_dependencies(rows, yes, core):
    needed = [r for r in rows if not r[1] and not r[0]["optional"]]
    if not needed:
        return
    blocked = [r[0]["app"] for r in needed if r[3] is None]
    if blocked:
        raise ValueError(f"Core can't install {', '.join(blocked)} on this system. Install "
                         "it with your software manager, then enable again.")
    distro = core["prime_distro"]
    release = distro.detect()
    apps = list(dict.fromkeys(r[3] for r in needed))
    for step in distro.plan_install(release, apps, True):
        say("Core will run: " + shlex.join([*(["sudo"] if step.root and os.geteuid() != 0 else []),
                                            *step.argv]))
    confirm("Install these now?", yes)
    if distro.run_install(release, apps, True, interactive=sys.stdin.isatty()) != 0:
        raise ValueError("The packages didn't install, so the add-on stays off. Nothing else changed.")


# ── authoring ────────────────────────────────────────────────────────────────
def cmd_list(args, core):
    names = kit.names()
    if not names:
        say("No portable add-ons yet. Unpack the main add-ons beside Core.")
    failed = False
    for name in names:
        try:
            manifest = kit.read(name, core["ROLES"])
            say(f"{name} ({manifest['title']})  {'  '.join(manifest['actions'])}")
        except (OSError, ValueError) as error:
            warn(f"{name} — {error}")
            failed = True
    return int(failed)


def _downloaded(folder):
    return (Path(folder) / kit.MARKER).is_file()


def tier_of(folder, manifest):
    return kit.scan(folder, manifest, downloaded=_downloaded(folder), strict_conf=False)["tier"]


def tier_line(tier):
    return {1: "portable", 2: "runs commands", 3: "runs its own code"}[tier]


def cmd_run(args, core):
    name, folder, manifest = load(args.name, core["ROLES"])
    refuse_incompatible(manifest)
    if args.action not in manifest["actions"]:
        raise ValueError(f"Choose an action from {', '.join(manifest['actions'])}.")
    if _downloaded(folder):
        # settings may have changed since install: the same refusals as at install
        problems = kit.command_problems(manifest, folder)
        if problems:
            raise kit.Invalid(name, problems)
    if not kit.is_shipped(folder) and kit.command_rows(manifest) and (
            kit._exec_keys(manifest, args.action) or args.files):
        warn(f"({manifest['title']}: {tier_line(tier_of(folder, manifest))} — "
             f"see prime-core addon info {name})")
    status = 0
    for command in kit.commands(manifest, args.action, args.files, core["desktop_command"],
                                strict=_downloaded(folder)):
        status = core["execute"](command, args.preview)
        if status:
            break
    return status


def _template(kind, name, title, args):
    if kind == "launcher":
        start = ["exec", *args.command] if args.command is not None else ["open", args.role or "files"]
        return {"actions": {"start": start}, "menu": [{"action": "start", "label": title}]}
    if args.role:
        raise ValueError(f"The {kind} template doesn't use --role.")
    if kind == "file-action":
        program = ["exec", *args.command] if args.command is not None else ["exec", "xdg-open"]
        return {"actions": {"open": program},
                "file_actions": [{"action": "open", "label": f"Open with {title}",
                                  "extensions": ["txt", "md"], "mime_types": ["text/plain"],
                                  "selection": "single"}]}
    if args.command is not None:
        raise ValueError("The workflow template doesn't use --command; edit its steps afterwards.")
    return {"settings": [{"key": "folder", "label": "Folder to work in", "type": "text",
                          "default": "Projects", "help": "inside your home folder"}],
            "actions": {"folder": ["exec", "xdg-open", "{home}/{setting:folder}"],
                        "terminal": ["open", "terminal"],
                        "start": ["steps", "folder", "terminal"]},
            "menu": [{"action": "start", "label": title}]}


def cmd_create(args, core):
    name = args.name
    if not kit.NAME.fullmatch(name):
        raise ValueError("Use a lower-case name with letters, digits, hyphens or underscores.")
    if name in kit.RESERVED or (kit.SHIPPED / name).exists():
        raise ValueError(f"{name} is a shipped add-on. Choose another name.")
    if args.command is not None and (not args.command or not args.command[0]):
        raise ValueError("--command needs a program, e.g. --command blender")
    title = name.replace("-", " ").replace("_", " ").title()
    manifest = {"version": 2, "name": name, "title": title, "description": "Personal Prime action",
                "addon_version": "0.1.0", "core_api": kit.CORE_API, "min_core": kit.CORE_VERSION,
                **_template(args.template, name, title, args)}
    checked = kit.validate(manifest, name, core["ROLES"])
    folder = kit.PERSONAL / name
    files = [(kit.MANIFEST, json.dumps(manifest, indent=2) + "\n")]
    if checked["menu"]:
        files.insert(0, ("menu.json", menu_json(checked)))
    files.append(("README.md", f"# {title}\n\nMade with `prime-core create {name} --template "
                  f"{args.template}`. Edit `{kit.MANIFEST}`, then:\n\n"
                  f"    prime-core validate {name}\n    prime-core test {name}\n"
                  f"    prime-core pack {name}\n"))
    # addon.conf last: the desktop only discovers the add-on once the rest is in place.
    files.append(("addon.conf", kit.conf_text(checked)))
    folder.parent.mkdir(parents=True, exist_ok=True)
    try:
        folder.mkdir(mode=0o700)
    except FileExistsError:
        raise ValueError(f"{folder} already exists. Choose another name.") from None
    created = []
    try:
        for filename, content in files:
            path = folder / filename
            with path.open("x", encoding="utf-8") as stream:
                created.append(path)
                stream.write(content)
    except OSError:
        for path in created:
            path.unlink(missing_ok=True)
        folder.rmdir()
        raise
    say(f"Edit the new action in {folder / kit.MANIFEST}")
    first = next(iter(checked["actions"]))
    say(f"Preview with prime-core run {name} {'start' if 'start' in checked['actions'] else first} --preview")
    return 0


def menu_json(manifest):
    """Prime Desktop's menu section for a portable add-on: one row per "menu" entry."""
    name = manifest["name"]
    return json.dumps({"sections": [{"id": name, "label": manifest["title"], "items": [
        {"id": f"{name}.{m['action']}", "label": m["label"], "kind": "run",
         **({"hint": m["hint"]} if m["hint"] else {}),
         "cmd": f"exec prime-core run {name} {m['action']}"} for m in manifest["menu"]]}]},
        indent=2) + "\n"


def _untranslated(manifest, core):
    return [d["app"] for d in manifest["dependencies"] if d["app"] not in core["PACKAGES"]]


def cmd_validate(args, core):
    name, folder, manifest = load(args.target, core["ROLES"], allow_path=True)
    say(f"{manifest['title']} · valid portable actions · {', '.join(manifest['actions'])}")
    refusal, warning = kit.compatibility(manifest)
    problems = kit.scan(folder, manifest)["problems"]
    for p in problems:
        warn(f"  error: {p}")
    if refusal:
        warn(f"  error: {refusal}")
    if warning:
        warn(f"  warning: {warning}")
    if manifest["version"] == 1:
        say("  note: manifest format 1. Add name, description, addon_version and core_api "
            "(format 2) to pack and share it.")
    for app in _untranslated(manifest, core):
        say(f"  note: Core has no package translation for {app}; it is shown as a manual step.")
    return 1 if problems or refusal else 0


def cmd_test(args, core):
    name, folder, manifest = load(args.target, core["ROLES"], allow_path=True)
    report = kit.scan(folder, manifest)
    for line in kit.kind_lines(report["tier"]):
        say(line)
    say("Dry run, nothing is run or changed:")
    for line in kit.header_lines(manifest):
        say(f"  {line}")
    for line in kit.summary_lines(manifest, report, kind=False):
        say(f"  {line}")
    failed = bool(report["problems"])
    for p in report["problems"]:
        say(f"  error: {p}")
    refusal, warning = kit.compatibility(manifest)
    if refusal:
        say(f"  error: {refusal}")
        failed = True
    if warning:
        say(f"  warning: {warning}")
    say("Each action, as it would run here:")
    sample = [str(Path.home() / "example.file")]
    for key in manifest["actions"]:
        takes = key in kit.file_keys(manifest)
        try:
            for command in kit.commands(manifest, key, sample if takes else [], core["desktop_command"]):
                say(f"  {key}: {kit.show(command)}")
        except ValueError as error:
            say(f"  {key}: would not run here — {error}")
    files = integration_files(manifest, not prime_desktop())
    say("Enabling it would write:" if files else "Enabling it writes no desktop files here.")
    for rel in files:
        say(f"  {data_home() / rel}")
    if manifest["file_actions"] and not have_nemo():
        say("  (Nemo isn't installed: no right-click action; \"Open with\" entries still work.)")
    show_plan(dependency_plan(manifest, core))
    return int(failed)


def cmd_pack(args, core):
    name, folder, manifest = load(args.target, core["ROLES"], allow_path=True)
    refuse_incompatible(manifest)
    archive, checksum, digest = kit.pack(folder, manifest, Path(args.output or "."))
    tier = kit.scan(folder, manifest)["tier"]
    say(f"{archive}")
    say(f"Kind: {tier_line(tier)}. People who install it see the full summary"
        + (f" and need {kit.TIER_FLAGS[tier]}." if kit.TIER_FLAGS[tier] else "; it needs no extra flag."))
    say(f"sha256 {digest}  (also in {checksum.name})")
    say(f"Share both files. Install with: prime-core addon install {archive.name}")
    return 0


# ── lifecycle ────────────────────────────────────────────────────────────────
def _source(folder):
    if kit.is_shipped(folder):
        return "shipped"
    return "installed" if (Path(folder) / kit.MARKER).is_file() else "personal"


def _suggested(manifest):
    hint = manifest.get("hardware")
    detect = LAYER / "addons/_lib/detect.sh"
    if not hint or not detect.is_file() or not shutil.which("bash"):
        return None
    try:
        result = subprocess.run(["bash", "-c", '. "$1"; detect_when "$2"', "_", str(detect),
                                 hint["suggest_when"]], capture_output=True, timeout=15)
    except subprocess.TimeoutExpired:
        return None
    return result.returncode == 0


def _info_data(name, folder, manifest, core):
    report = kit.scan(folder, manifest, downloaded=_downloaded(folder), strict_conf=False)
    return {"name": name, "title": manifest["title"], "description": manifest["description"],
            "version": manifest["addon_version"], "kind": manifest["kind"],
            "source": _source(folder), "folder": str(folder), "enabled": name in enabled_names(),
            "portable": report["portable"], "tier": report["tier"], "kind_label": tier_line(report["tier"]),
            "core_api": manifest["core_api"],
            "min_core": manifest["min_core"], "actions": dict(report["actions"]),
            "file_actions": manifest["file_actions"], "menu": manifest["menu"],
            "dependencies": [{**d, "installed": here} for d, here, _, _ in dependency_plan(manifest, core)],
            "hardware": manifest["hardware"], "suggested_here": _suggested(manifest),
            "settings": manifest["settings"], "values": kit.settings(manifest),
            "enables": manifest["enables"], "summary": kit.kind_lines(report["tier"]) + kit.summary_lines(manifest, report, kind=False)}


def cmd_info(args, core):
    name, folder, manifest = load(args.name, core["ROLES"])
    info = _info_data(name, folder, manifest, core)
    if args.json:
        say(json.dumps(info, indent=2))
        return 0
    say(info["summary"][0])
    say(info["summary"][1])
    for line in kit.header_lines(manifest):
        say(line)
    say(f"  Status: {'on' if info['enabled'] else 'off'} · {info['source']} · {folder}")
    if info["hardware"]:
        fits = {True: "yes", False: "no", None: "can't tell here"}[info["suggested_here"]]
        for line in kit._wrapped("  ", f"Suggested for this computer: {fits} "
                                 f"({kit.marked(info['hardware']['why'] or info['hardware']['suggest_when'])})",
                                 kit.screen_width()):
            say(line)
    for line in info["summary"][2:]:
        say(f"  {line}")
    if manifest["settings"]:
        say("  Settings (prime-core addon config " + name + " KEY VALUE):")
        for s in manifest["settings"]:
            say(f"    {s['key']} = {kit.marked(kit._render(info['values'][s['key']]))}  — {kit.quoted(s['label'])}")
    if not prime_desktop() and (manifest["enables"]["hooks"] or manifest["enables"]["services"]):
        say("  On this desktop Core adds only its actions; its setup hooks and services need Prime Desktop.")
    show_plan(dependency_plan(manifest, core))
    return 0


def cmd_status(args, core):
    rows, on = [], set(enabled_names())
    for name in kit.names():
        try:
            folder = kit.folder_of(name)
            manifest = kit.read(name, core["ROLES"], folder)
            tier = tier_of(folder, manifest)
            rows.append({"name": name, "title": manifest["title"], "version": manifest["addon_version"],
                         "enabled": name in on, "source": _source(folder), "portable": tier == 1,
                         "tier": tier})
        except (OSError, ValueError) as error:
            rows.append({"name": name, "error": str(error).splitlines()[0]})
    if args.json:
        say(json.dumps(rows, indent=2))
        return 0
    for r in rows:
        if "error" in r:
            say(f"  [??]  {r['name']:<16} {r['error']}")
            continue
        say(f"  {'[on] ' if r['enabled'] else '[off]'} {r['name']:<16} {r['version'] or '-':<12} "
            f"{r['source']:<9} {tier_line(r['tier']):<17} {kit.marked(r['title'])}")
    return 0


def cmd_config(args, core):
    name, _, manifest = load(args.name, core["ROLES"])
    specs = {s["key"]: s for s in manifest["settings"]}
    if not specs:
        say(f"{manifest['title']} ({tier_line(tier_of(kit.folder_of(name), manifest))}) has no settings.")
        return 0 if args.key is None else 1
    path = kit.settings_path(name)
    saved = {}
    if path.is_file():
        try:
            saved = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            saved = None
        if not isinstance(saved, dict):         # damaged: only a full reset may replace it, and it is kept
            if not args.reset or args.key:
                raise ValueError(f"The saved settings in {path} are damaged, so nothing was changed. Fix the file, or "
                                 f"start fresh (the damaged file is kept): prime-core addon config {name} --reset")
            kept = path.with_name(f"{path.name}.damaged-{datetime.datetime.now():%Y%m%d-%H%M%S-%f}")
            path.rename(kept)
            say(f"The damaged file is kept as {kept}")
            saved = {}
    if args.reset:
        if args.key:
            saved.pop(args.key, None)
        else:
            saved = {}
        kit.save_settings(name, {k: v for k, v in saved.items() if k in specs})
        say("Back to the default." if args.key else "All settings are back to their defaults.")
        return 0
    if args.key is None:
        say(f"{manifest['title']} ({tier_line(tier_of(kit.folder_of(name), manifest))}): its settings")
        values = kit.settings(manifest)
        for key, s in specs.items():
            mark = "" if key in saved else "  (default)"
            say(f"{key} = {kit.marked(kit._render(values[key]))}{mark}  — {kit.quoted(s['label'])}"
                + (f"; one of {', '.join(kit.quoted(c) for c in s['choices'])}" if s["type"] == "choice" else ""))
        say(f"Saved in {path}")
        return 0
    if args.key not in specs:
        raise ValueError(f"{manifest['title']} has no setting {args.key}. Settings: {', '.join(specs)}.")
    if args.value is None:
        say(kit._render(kit.settings(manifest)[args.key]))
        return 0
    try:
        saved[args.key] = kit.coerce(specs[args.key], args.value)
    except ValueError as error:
        raise ValueError(f"{args.key}: {error}") from None
    kit.save_settings(name, {k: v for k, v in saved.items() if k in specs})
    say(f"{args.key} = {kit._render(saved[args.key])}")
    return 0


def _prime_addon(*argv):
    return subprocess.run([str(LAYER / "bin/prime-addon"), *argv]).returncode


def cmd_enable(args, core):
    name, folder = target(args.name)
    if prime_desktop() and not (folder / kit.MANIFEST).is_file():
        return _prime_addon("enable", name)    # a desktop-only add-on: prime-addon's business
    manifest = kit.read(name, core["ROLES"], folder)
    refuse_incompatible(manifest)
    report = kit.scan(folder, manifest, downloaded=(folder / kit.MARKER).is_file(), strict_conf=False)
    if report["problems"] and not kit.is_shipped(folder):
        raise kit.Invalid(name, report["problems"])
    rows = dependency_plan(manifest, core)
    say(kit.TIER_LINES[report["tier"]])
    say(f"Enabling {kit.marked(manifest['title'])} ({name})")
    show_plan(rows)
    missing = [r[0]["app"] for r in rows if not r[1] and not r[0]["optional"]]
    if missing:
        if not args.install_deps:
            raise ValueError(f"{manifest['title']} needs {', '.join(missing)}. Install it as shown "
                             f"above, or let Core do it: prime-core addon enable {name} --install-deps")
        install_dependencies(rows, args.yes, core)
    if prime_desktop():
        plan = subprocess.run([str(LAYER / "bin/prime-addon"), "info", name],
                              capture_output=True, text=True)
        say(plan.stdout.rstrip())
        runs_code = report["tier"] == 3
        if runs_code:
            say("Enabling runs its setup and installs the packages listed above.")
            confirm("Enable it?", args.yes)
        return _prime_addon("enable", name)
    if manifest["enables"]["hooks"] or manifest["enables"]["services"] or report["shortcuts"]:
        say("  On this desktop Core adds its actions only. Its setup hooks, shortcuts, bar items "
            "and services are for Prime Desktop and are not run here.")
    written = integrate_on(manifest, desktop_entries=True)
    set_enabled(name, True)
    say(f"{manifest['title']} is on.")
    for rel in written:
        say(f"  added {data_home() / rel}")
    absent = [m["label"] for m in manifest["menu"] if not kit.runnable(manifest, m["action"])]
    if absent:
        say(f"  Not in the app menu until its app is installed: {', '.join(absent)} "
            f"(then run: prime-core addon enable {name})")
    if manifest["file_actions"] and not have_nemo():
        say("  Nemo isn't installed, so there is no right-click action; files open with: "
            f"prime-core run {name} {manifest['file_actions'][0]['action']} FILE")
    return 0


def cmd_disable(args, core):
    try:
        name, folder = target(args.name)
    except ValueError:
        # The folder is gone: still take away anything left switched on for it.
        name = args.name
        if not (kit.NAME.fullmatch(name) and (name in enabled_names() or _integration_state(name).exists())):
            raise
        removed = integrate_off(name)
        set_enabled(name, False)
        if prime_desktop():
            _prime_addon("--relink")
        say(f"{name} is gone; switched it off and removed {len(removed)} desktop file(s) it left.")
        return 0
    if prime_desktop():
        return _prime_addon("disable", name)   # it calls integrate off itself
    removed = integrate_off(name)
    set_enabled(name, False)
    say(f"{name} is off." + (f" Removed {len(removed)} desktop file(s)." if removed else ""))
    say("Its actions still run on request: prime-core run " + name + " ACTION")
    return 0


def cmd_integrate(args, core):
    """prime-addon calls this on enable/disable for add-ons with a manifest."""
    if args.state == "off":
        for rel in integrate_off(args.name):
            say(f"removed {rel}")
        return 0
    name, folder, manifest = load(args.name, core["ROLES"])
    for rel in integrate_on(manifest, desktop_entries=not prime_desktop()):
        say(f"added {rel}")
    return 0


def _addon_archive_rule(parts):
    if not kit.NAME.fullmatch(parts[0]):
        return "the top folder must be the add-on's name"
    if any(p.startswith(".") for p in parts):
        return "hidden files and folders are not allowed"
    if len(parts) > 8:
        return "folders nest too deeply"
    return None


def _backups_of(name):
    """Exactly this add-on's backups: NAME--LABEL-YYYYmmdd-HHMMSS, LABEL without "--"."""
    pattern = re.compile(re.escape(name) + r"--(?:(?!--)[^/])+-[0-9]{8}-[0-9]{6}")
    root = backups()
    return [p for p in root.iterdir() if pattern.fullmatch(p.name)] if root.is_dir() else []


def _backup(name, folder, label):
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    root = backups()
    root.mkdir(parents=True, exist_ok=True)
    for old in _backups_of(name):
        if old.is_dir() and not old.is_symlink():
            shutil.rmtree(old)
    destination = root / f"{name}--{label}-{stamp}"
    shutil.move(str(folder), destination)
    return destination


def _switch(name, on):
    """Turn an installed add-on's integrations on/off the way enable/disable do."""
    if prime_desktop():
        return _prime_addon("enable" if on else "disable", name)
    if on:
        integrate_on(kit.read(name, ROLES_CACHE[0]), desktop_entries=True)
    else:
        integrate_off(name)
    return 0


ROLES_CACHE = [[]]


def _cleanup_on_signals():
    """SIGTERM/SIGHUP/SIGQUIT end the command through the normal clean-up (finally blocks)."""
    def stop(signum, _frame):
        raise SystemExit(128 + signum)
    for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGQUIT):
        signal.signal(sig, stop)


def cmd_install(args, core, update=False):
    _cleanup_on_signals()
    tar, members, digest = kit.read_archive(args.archive, _addon_archive_rule)
    tops = {PurePosixPath(m.name).parts[0] for m in members}
    if len(tops) != 1:
        raise ValueError("The archive must hold exactly one add-on folder.")
    name = tops.pop()
    if name in kit.RESERVED or (kit.SHIPPED / name).exists():
        raise ValueError(f"{name} is the name of a shipped add-on; Core won't let another add-on take its place.")
    destination = kit.PERSONAL / name
    if update and not (destination / kit.MANIFEST).is_file():
        raise ValueError(f"{name} isn't installed. Use: prime-core addon install {args.archive}")
    if not update and destination.exists():
        raise ValueError(f"{name} is already here. To replace it: prime-core addon update {args.archive}")
    status, checksum = kit.checksum_status(args.archive, digest)
    if status == "mismatch":
        raise ValueError(f"{Path(args.archive).name} doesn't match its checksum in {checksum.name}. "
                         "It changed after it was made — don't install it.")
    if args.sha256 and args.sha256.lower() != digest:
        raise ValueError("The archive doesn't match the checksum you gave. Don't install it.")
    kit.PERSONAL.mkdir(mode=0o700, parents=True, exist_ok=True)
    staging = Path(tempfile.mkdtemp(prefix=f".install-{name}-", dir=kit.PERSONAL))
    try:
        kit.extract(tar, members, staging, strip=1)
        if not (staging / kit.MANIFEST).is_file():
            raise ValueError(f"The archive has no {name}/{kit.MANIFEST}.")
        manifest = kit.read(name, core["ROLES"], staging)
        if manifest["version"] != 2:
            raise ValueError("Archives need manifest version 2 (name, addon_version, core_api).")
        refuse_incompatible(manifest)
        report = kit.scan(staging, manifest, downloaded=True)
        if report["problems"]:
            raise kit.Invalid(name, report["problems"])
        for line in kit.kind_lines(report["tier"]):
            say(line)
        for line in kit.header_lines(manifest):
            say(line)
        say(f"  Archive: {Path(args.archive).name}  sha256 {digest}")
        say({"match": f"  Checksum: matches {checksum.name if checksum else ''}",
             "none": "  Checksum: no checksum file beside it — compare the sha256 above with the author's"}
            .get(status, "") if not args.sha256 else "  Checksum: matches the one you gave")
        say(f"  Needs Prime Core API {manifest['core_api']} (this Core: {kit.CORE_API})")
        for line in kit.summary_lines(manifest, report, kind=False):
            say(f"  {line}")
        old = None
        if update:
            try:
                old_manifest = kit.read(name, core["ROLES"], destination)
                old = old_manifest["addon_version"]
                old_report = kit.scan(destination, old_manifest, downloaded=_downloaded(destination),
                                      strict_conf=False)
                say("  What changes:")
                for line in kit.changes(old_manifest, old_report, manifest, report):
                    say(f"    {line}")
            except ValueError:
                old = "unknown"
                say("  What changes: the installed version can't be read, so treat everything above as new.")
            say(f"  Replaces version {old}. Your settings and data are kept.")
            if old and old != "unknown" and kit.version_key(manifest["addon_version"]) < kit.version_key(old):
                say("  This is an OLDER version than the one installed.")
        say(f"  It goes in {destination} and stays off until you enable it." if not update else
            "  If it is on, it is switched off and on again around the update.")
        if not kit.allowed(report["tier"], args.allow_commands, args.allow_code):
            raise ValueError(kit.refusal(report["tier"]))
        confirm("Update it?" if update else "Install it?", args.yes)
        # Core never keeps a downloaded addon.conf: it writes its own from the checked
        # values, single-quoted, so the file Prime Desktop sources is always Core's.
        conf = staging / "addon.conf"
        if conf.is_file():
            kit.write_conf(conf, kit.parse_conf(conf, ascii_only=True))
        else:
            conf.write_text(kit.conf_text(manifest), encoding="utf-8")
        # A menu.json that only runs the add-on's own actions is rewritten by Core from
        # its checked fields; without one, Core writes it from the manifest's menu.
        if report["menu_json"] is not None:
            (staging / "menu.json").write_text(kit.portable_menu_json(report["menu_json"], name), encoding="utf-8")
        elif manifest["menu"] and not (staging / "menu.json").is_file():
            (staging / "menu.json").write_text(menu_json(manifest), encoding="utf-8")
        (staging / kit.MARKER).write_text(json.dumps({
            "archive": Path(args.archive).name, "sha256": digest,
            "version": manifest["addon_version"],
            "installed": datetime.datetime.now().isoformat(timespec="seconds")}) + "\n", encoding="utf-8")
        was_on = name in enabled_names()
        if update:
            ROLES_CACHE[0] = core["ROLES"]
            if was_on:
                _switch(name, False)
            kept = _backup(name, destination, old or "old")
            staging.rename(destination)
            say(f"Updated. The previous version is in {kept}")
            if was_on:
                if prime_desktop():
                    set_enabled(name, False)
                    return _prime_addon("enable", name)
                _switch(name, True)
                set_enabled(name, True)
        else:
            staging.rename(destination)
            say(f"Installed. Turn it on with: prime-core addon enable {name}")
        return 0
    finally:
        if staging.exists():
            shutil.rmtree(staging)


def cmd_remove(args, core):
    name, folder = target(args.name)
    if kit.is_shipped(folder):
        raise ValueError(f"{name} is part of the shipped collection. Disable it instead: "
                         f"prime-core addon disable {name}")
    installed = (folder / kit.MARKER).is_file()
    say(f"Remove {name} from {folder}?")
    say("  " + ("It was installed from an archive; the folder is deleted." if installed else
                "You made it; the folder is moved to a backup, not deleted."))
    keep = [p for p in (kit.settings_path(name), data_home() / "prime/addon-data" / name) if p.exists()]
    if keep:
        say("  " + ("Deleted too (--purge): " if args.purge else "Kept: ") + ", ".join(map(str, keep)))
    confirm("Remove it?", args.yes)
    if name in enabled_names():
        if prime_desktop():
            _prime_addon("disable", name)
        else:
            integrate_off(name)
            set_enabled(name, False)
    integrate_off(name)
    if installed:
        shutil.rmtree(folder)
        say(f"Removed {name}.")
    else:
        say(f"Removed {name}. A copy is in {_backup(name, folder, 'removed')}")
    if args.purge:
        for path in keep:
            shutil.rmtree(path) if path.is_dir() else path.unlink()
    return 0


def _collection_rule(parts):
    if not re.fullmatch(r"prime-[0-9a-f]{7,40}", parts[0]):
        return "not part of a Prime add-ons collection archive"
    if any(p.startswith(".") for p in parts):
        return "hidden files and folders are not allowed"
    rest = parts[1:]
    if rest in ((), ("docs",), ("docs", "PACKS.md"), ("layer",), ("layer", "addons"),
                ("layer", "addons", "collection.json"), ("layer", "addons", "_lib")):
        return None
    if rest[:2] == ("layer", "addons") and len(rest) >= 3:
        if rest[2] == "_lib":
            return None if len(rest) == 4 and re.fullmatch(r"[a-z0-9_-]+\.sh", rest[3]) else \
                "_lib holds only its .sh helpers"
        if rest[2] in kit.COLLECTION and len(rest) <= 8:
            return None
        return f"{rest[2]} is not one of the official add-ons ({', '.join(sorted(kit.COLLECTION))})"
    return "a collection archive holds only layer/addons and docs/PACKS.md"


def cmd_install_collection(args, core):
    _cleanup_on_signals()
    managed = (LAYER.parent / ".git").exists() or \
        LAYER.parent.resolve() == (_home(".local/share/prime-linux")).resolve()
    if managed:
        raise ValueError("This Core is part of a Prime Desktop checkout; prime-update keeps its "
                         "add-ons current. Use the collection with an unpacked Core archive.")
    tar, members, digest = kit.read_archive(args.archive, _collection_rule)
    if len({PurePosixPath(m.name).parts[0] for m in members}) != 1:
        raise ValueError("The archive must hold one prime-… folder.")
    status, checksum = kit.checksum_status(args.archive, digest)
    if status == "mismatch":
        raise ValueError(f"{Path(args.archive).name} doesn't match {checksum.name}. Don't install it.")
    if args.sha256:
        if args.sha256.lower() != digest:
            raise ValueError("The archive doesn't match the checksum you gave. Don't install it.")
    elif status != "match":
        raise ValueError(f"{Path(args.archive).name} has no SHA256SUMS file beside it. Keep the "
                         "release's SHA256SUMS-… next to it, or pass the published checksum with "
                         "--sha256. Nothing was installed.")
    staging = Path(tempfile.mkdtemp(prefix=".collection-", dir=LAYER.parent))
    try:
        kit.extract(tar, members, staging, strip=1)
        addons = staging / "layer/addons"
        try:
            meta = json.loads((addons / "collection.json").read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            raise ValueError("The archive has no readable layer/addons/collection.json.") from None
        if not (isinstance(meta, dict) and isinstance(meta.get("addons"), list)
                and isinstance(meta.get("version"), str) and type(meta.get("core_api")) is int):
            raise ValueError("collection.json needs version, core_api and addons.")
        if meta["core_api"] > kit.CORE_API:
            raise ValueError(f"This collection needs Prime Core API {meta['core_api']}; this Core has "
                             f"{kit.CORE_API}. Get the matching Core archive.")
        found = sorted(p.parent.name for p in addons.glob(f"*/{kit.MANIFEST}"))
        if sorted(meta["addons"]) != found:
            raise ValueError(f"collection.json lists {meta['addons']} but the archive has {found}.")
        rows = []
        for name in found:
            data = json.loads((addons / name / kit.MANIFEST).read_text(encoding="utf-8"))
            manifest = kit.validate(data, name, core["ROLES"], addons / name)
            rows.append(f"  {name:<10} {manifest['addon_version']:<12} {manifest['title']} — "
                        f"{manifest['description']}")
        current = None
        try:
            current = json.loads((LAYER / "addons/collection.json").read_text(encoding="utf-8"))["version"]
        except (OSError, ValueError, KeyError, TypeError):
            pass
        say(f"Prime add-on collection {meta['version']}" + (f" (installed: {current})" if current else ""))
        say(f"  Archive: {Path(args.archive).name}  sha256 {digest}")
        say("  Checksum: matches the one you gave" if args.sha256 else f"  Checksum: matches {checksum.name}")
        say("\n".join(rows))
        say("  This collection contains code: each pack's setup and helper scripts, and the shared "
            "helpers in layer/addons/_lib, which Core runs to check this computer's hardware "
            "(addon info). Install it only from a Prime release.")
        say("  Nothing is enabled. Settings, personal add-ons and their data are kept.")
        confirm("Install this collection?", args.yes)
        previous = LAYER / ".addons-previous"
        moved = False
        try:
            if previous.exists():
                shutil.rmtree(previous)
            if (LAYER / "addons").exists():
                (LAYER / "addons").rename(previous)
                moved = True
            addons.rename(LAYER / "addons")
        except OSError:
            if moved and not (LAYER / "addons").exists():
                previous.rename(LAYER / "addons")
            raise ValueError("The collection couldn't be put in place; the previous add-ons were "
                             "restored.") from None
        docs = LAYER.parent / "docs"
        docs.mkdir(exist_ok=True)
        if (staging / "docs/PACKS.md").is_file():
            (staging / "docs/PACKS.md").replace(docs / "PACKS.md")
        on = set(enabled_names())
        for name in sorted(on & set(kit.COLLECTION)):
            if name not in found:
                say(f"  Note: {name} is on but no longer in the collection.")
            elif not prime_desktop():
                integrate_on(kit.read(name, core["ROLES"]), desktop_entries=True)
        say(f"Installed. See the add-ons with: {CORE} addon status")
        return 0
    finally:
        if staging.exists():
            shutil.rmtree(staging)


# ── argument parsing ─────────────────────────────────────────────────────────
def _authoring(commands, roles):
    commands.add_parser("list", help="show portable add-ons and their actions")
    action = commands.add_parser("run", help="run an add-on action")
    action.add_argument("name")
    action.add_argument("action")
    action.add_argument("files", nargs="*", help="files for actions that take them")
    action.add_argument("--preview", action="store_true", help="print the command, run nothing")
    create = commands.add_parser("create", help="make a personal add-on, initially off")
    create.add_argument("name")
    create.add_argument("--template", choices=TEMPLATES, default="launcher")
    source = create.add_mutually_exclusive_group()
    source.add_argument("--role", choices=roles)
    source.add_argument("--command", nargs=argparse.REMAINDER, help="program followed by its arguments")
    for verb, text in (("validate", "check a manifest without running it"),
                       ("test", "dry run: what it can do and what each action would run"),
                       ("pack", "make a shareable archive with a checksum")):
        sub = commands.add_parser(verb, help=text)
        sub.add_argument("target", metavar="NAME|FOLDER")
        if verb == "pack":
            sub.add_argument("-o", "--output", help="folder for the archive (default: here)")


def register(commands, roles):
    _authoring(commands, roles)
    addon = commands.add_parser("addon", help="install, enable, configure and remove add-ons")
    verbs = addon.add_subparsers(dest="addon_verb", required=True)
    _authoring(verbs, roles)
    for verb, text in (("install", "install an add-on archive (shows what it can do first)"),
                       ("update", "replace an installed add-on with a newer archive")):
        sub = verbs.add_parser(verb, help=text)
        sub.add_argument("archive")
        sub.add_argument("--yes", action="store_true", help="agree to the summary without asking")
        sub.add_argument("--sha256", help="the checksum the author published")
        sub.add_argument("--allow-commands", action="store_true",
                         help="agree to install an add-on that runs the commands it lists")
        sub.add_argument("--allow-code", action="store_true",
                         help="agree to install an add-on that runs its own code or changes your "
                              "system (implies --allow-commands)")
    sub = verbs.add_parser("install-collection", help="install the official add-ons archive beside Core")
    sub.add_argument("archive")
    sub.add_argument("--yes", action="store_true")
    sub.add_argument("--sha256", help="the checksum published with the release")
    sub = verbs.add_parser("remove", help="remove an add-on you installed or made")
    sub.add_argument("name")
    sub.add_argument("--yes", action="store_true")
    sub.add_argument("--purge", action="store_true", help="also delete its settings and data")
    sub = verbs.add_parser("enable", help="switch an add-on on (shows the plan first)")
    sub.add_argument("name")
    sub.add_argument("--yes", action="store_true")
    sub.add_argument("--install-deps", action="store_true", help="install missing required apps")
    verbs.add_parser("disable", help="switch an add-on off").add_argument("name")
    sub = verbs.add_parser("info", help="everything about one add-on")
    sub.add_argument("name")
    sub.add_argument("--json", action="store_true")
    verbs.add_parser("status", help="every add-on, on or off").add_argument("--json", action="store_true")
    sub = verbs.add_parser("config", help="show or change an add-on's settings")
    sub.add_argument("name")
    sub.add_argument("key", nargs="?")
    sub.add_argument("value", nargs="?")
    sub.add_argument("--reset", action="store_true")
    sub = verbs.add_parser("integrate", help=argparse.SUPPRESS)
    sub.add_argument("name")
    sub.add_argument("state", choices=("on", "off"))


HANDLERS = {"list": cmd_list, "run": cmd_run, "create": cmd_create, "validate": cmd_validate,
            "test": cmd_test, "pack": cmd_pack, "install": cmd_install,
            "update": lambda a, c: cmd_install(a, c, update=True), "remove": cmd_remove,
            "enable": cmd_enable, "disable": cmd_disable, "info": cmd_info, "status": cmd_status,
            "config": cmd_config, "integrate": cmd_integrate,
            "install-collection": cmd_install_collection}


def dispatch(args, core):
    verb = args.addon_verb if args.verb == "addon" else args.verb
    ROLES_CACHE[0] = core["ROLES"]
    try:
        return HANDLERS[verb](args, core)
    except BrokenPipeError:
        raise
    except RecursionError:
        raise ValueError("A JSON file in the add-on is nested too deeply to read.") from None
    except (ValueError, OSError) as error:
        # messages can carry text from an archive: never let it reach the terminal raw
        raise ValueError(kit.safe(str(error), keep_newlines=True)) from None
