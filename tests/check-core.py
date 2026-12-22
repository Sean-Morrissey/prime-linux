"""Run the portable CLI in a disposable home with fake desktop and package tools."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "layer/bin/prime-core"


class CoreTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        self.env = dict(HOME=directory.name, PATH=f"{directory.name}:/usr/bin:/bin",
                        PYTHONDONTWRITEBYTECODE="1", PRIME_NO_LIVE="1",
                        PRIME_NONINTERACTIVE="1", PRIME_GPU="none",
                        XDG_CURRENT_DESKTOP="GNOME")
        for name in ("gnome-control-center", "xdg-open", "xdg-terminal-exec", "notify-send"):
            tool = self.home / name
            tool.write_text('#!/bin/sh\nprintf "%s\\n" "$@"\n')
            tool.chmod(0o755)

    def cli(self, *args, ok=True, program=CORE):
        result = subprocess.run([program, *args], env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, ok, result.stderr + result.stdout)
        return result.stdout.strip()

    def test_roles(self):
        self.assertEqual(self.cli("open", "files"), str(self.home))
        self.assertEqual(self.cli("open", "display"), "display")
        self.assertEqual(self.cli("open", "terminal", "--preview"), "xdg-terminal-exec")
        self.assertIn("manager", json.loads(self.cli("status", "--json")))
        self.cli("plan", "--bad-flag", ok=False)

    def test_create_and_toggle(self):
        addon = CORE.with_name("prime-addon")
        menu = CORE.with_name("prime-menu")
        self.env["PATH"] = f"{CORE.parent}:" + self.env["PATH"]
        self.env["XDG_RUNTIME_DIR"] = str(self.home)
        self.cli("create", "design", "--command", "xdg-open", "two words; $HOME", program=addon)
        config = self.home / ".config/prime"
        self.assertFalse((config / "addons").exists())
        manifest = config / "addons.d/design/portable.json"
        original = manifest.read_bytes()
        self.cli("validate", "design", program=addon)
        self.cli("create", "design", ok=False)
        self.cli("create", "creator", ok=False)
        self.cli("create", "../oops", ok=False)
        self.cli("create", "empty", "--command", ok=False)
        self.assertEqual(original, manifest.read_bytes())
        self.assertEqual(self.cli("run", "design", "start"), "two words; $HOME")
        self.cli("enable", "design", program=addon)
        self.assertIn("design.start", self.cli("--list", "--section", "design", program=menu))
        self.env["PRIME_MENU_DRY"] = "1"
        self.assertEqual(self.cli("--run", "design.start", program=menu),
                         "RUN: exec prime-core run design start")
        self.cli("disable", "design", program=addon)
        self.assertNotIn("design.start", self.cli("--json", program=menu))
        self.assertEqual(original, manifest.read_bytes())
        manifest.write_text('{"version":1,"title":"Broken","actions":{"start":["open","wrong"]}}')
        self.cli("validate", "design", ok=False)
        self.cli("run", "design", "start", ok=False)

    def test_main_addons(self):
        output = self.cli("list")
        for name in ("ai", "coding", "creator", "gaming", "student"):
            self.assertIn(name + " (", output)
        self.assertEqual(self.cli("run", "coding", "files"), str(self.home))
        self.assertEqual(self.cli("run", "ai", "ask", "--preview"), "gtk-launch prime-ask.desktop")
        self.cli("run", "student", "missing", ok=False)
        self.cli("run", "../gaming", "steam", ok=False)
        # Force a deterministic fallback even on a workstation with Blender.
        with patch("shutil.which", side_effect=[None, "/fake/flatpak"]), \
             patch("subprocess.run") as run:
            run.return_value.returncode = 0
            modules = runpy.run_path(str(CORE))["prime_modules"]
            _, actions = modules.read("creator", ["files"])
            self.assertEqual(modules.command(actions["blender"], None),
                             ["flatpak", "run", "org.blender.Blender"])

    def test_package_routes(self):
        core = runpy.run_path(str(CORE))
        for system, expected in [
            ("arch", "pacman -S --needed -- libreoffice-fresh github-cli"),
            ("cachyos", "pacman -S --needed -- libreoffice-fresh github-cli"),
            ("ubuntu", "apt-get install -- libreoffice gh"),
            ("debian", "apt-get install -- libreoffice gh"),
            ("fedora", "dnf install -- libreoffice gh"),
            ("opensuse-leap", "zypper install -- libreoffice gh"),
            ("opensuse-tumbleweed", "zypper install -- libreoffice gh"),
        ]:
            with self.subTest(system=system):
                command = core["package_command"](system, ["libreoffice", "github-cli", "libreoffice"])
                self.assertEqual(command, expected.split())
        with self.assertRaises(ValueError):
            core["package_command"]("unknown", ["blender"])
        # A fake Ubuntu root with downloaded package lists; apt-cache finds gh.
        (self.home / "etc").mkdir()
        (self.home / "etc/os-release").write_text("ID=ubuntu\nID_LIKE=debian\n")
        (self.home / "var/lib/apt/lists").mkdir(parents=True)
        (self.home / "var/lib/apt/lists/archive_dists_noble_main_binary-amd64_Packages").touch()
        policy = subprocess.CompletedProcess([], 0, "gh:\n  Installed: (none)\n  Candidate: 2.4\n", "")
        installed = subprocess.CompletedProcess([], 7)
        with patch.dict(os.environ, {"PRIME_OS_ROOT": str(self.home)}), \
             patch("sys.argv", ["prime-core", "install", "github-cli"]), \
             patch("sys.stdin.isatty", return_value=True), \
             patch("os.geteuid", return_value=1000), patch("shutil.which", return_value="/fake"), \
             patch("subprocess.run", side_effect=[policy, installed]) as run:
            self.assertEqual(core["main"](), 7)
            self.assertEqual(run.call_args_list[0].args[0], ["apt-cache", "policy", "--", "gh"])
            run.assert_called_with(["sudo", "apt-get", "install", "--", "gh"])
            self.assertEqual(run.call_count, 2)


if __name__ == "__main__":
    unittest.main()
