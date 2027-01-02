#!/usr/bin/env python3
"""Exercise desktop file actions with real GIO associations and throwaway handlers."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

LAYER = Path(__file__).resolve().parents[1] / "layer"
sys.path.insert(0, str(LAYER / "lib"))
import prime_apps as apps
import prime_roles as roles
import prime_workarea as area


class Files(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = self.root = Path(tmp.name)
        self.user = root / "data/applications"
        self.system = root / "sys/applications"
        self.config = root / "cfg"
        self.desktop = root / "My desktop"
        self.logs = root / "opened"
        for path in [self.user, self.system, self.config, self.desktop, root / "bin"]:
            path.mkdir(parents=True)
        (root / "sys/mime").symlink_to("/usr/share/mime")
        (root / "bin/notify-send").symlink_to("/usr/bin/true")
        (self.config / "user-dirs.dirs").write_text('XDG_DESKTOP_DIR="$HOME/My desktop"\n')
        self.defaults = self.config / "mimeapps.list"
        self.defaults.write_text("[Default Applications]\ntext/plain=editor.desktop;\ninode/directory=files.desktop;\n")
        for name, mime in [("editor", "text/plain"), ("files", "inode/directory")]:
            tool = root / "bin" / name
            tool.write_text('#!/usr/bin/python3\nimport json,sys,os\nwith open(os.environ["HOME"]+"/opened","a") as out:\n'
                            '    print(json.dumps([os.path.basename(sys.argv[0]),*sys.argv[1:]]),file=out)\n')
            tool.chmod(0o700)
            self.entry(name, f"Exec={tool} %f\nMimeType={mime};")
        subprocess.run(["update-desktop-database", self.system], check=True)
        env = patch.dict(os.environ, clear=True, HOME=str(root), XDG_CONFIG_HOME=str(self.config),
                         XDG_DATA_HOME=str(root / "data"), XDG_DATA_DIRS=str(root / "sys"),
                         XDG_CONFIG_DIRS=str(root / "xdg"), XDG_CURRENT_DESKTOP="Hyprland",
                         GIO_USE_VFS="local", GSETTINGS_BACKEND="memory", LANG="C.UTF-8",
                         DBUS_SESSION_BUS_ADDRESS="unix:path=" + str(root / "no-bus"),
                         PATH=f"{root}/bin:/usr/bin:/bin")
        env.start()
        self.addCleanup(env.stop)

    def entry(self, name, fields, user=False):
        p = (self.user if user else self.system) / (name + ".desktop")
        p.write_text(f"[Desktop Entry]\nType=Application\nName={name}\n{fields}\n")

    def open(self, *args, status=0):
        r = subprocess.run([LAYER / "bin/prime-open", *args], capture_output=True, text=True, timeout=6)
        self.assertEqual(r.returncode, status, r.stderr)
        return r.stdout

    def launched(self, app, path):
        for _ in range(80):
            if self.logs.exists() and self.logs.stat().st_size:
                break
            time.sleep(.02)
        self.assertEqual([json.loads(line) for line in self.logs.read_text().splitlines()], [[app, str(path)]])

    def test_literal_name_and_preview(self):
        doc = self.desktop / "-a 'quoted' $(touch bad) & %.txt"
        doc.write_text("text")
        self.assertEqual(json.loads(self.open("--preview", "--", doc))["app"], "editor.desktop")
        self.assertFalse(self.logs.exists())
        self.open("--", doc)
        self.launched("editor", doc)

    def test_desktop_uses_host_manager(self):
        self.open("--desktop")
        self.launched("files", self.desktop)

    def test_show_in_files_without_bus(self):
        p = self.desktop / "file"
        p.touch()
        self.open("--reveal", "--", p)
        self.launched("files", self.desktop)

    def test_new_does_not_replace(self):
        old = self.desktop / "Untitled.txt"
        old.write_text("keep")
        (self.desktop / "Untitled 2.txt").symlink_to(self.root / "absent")
        for flag in ("--new-text", "--new-folder", "--new-folder"):
            self.open(flag)
        self.assertEqual(old.read_text(), "keep")
        self.assertFalse((self.root / "absent").exists())
        self.assertTrue((self.desktop / "Untitled 3.txt").is_file())
        self.assertTrue((self.desktop / "New folder 2").is_dir())

    def test_unsafe_files(self):
        fifo = self.root / "pipe"
        os.mkfifo(fifo)
        for bad in (self.root / "no-such-file", fifo):
            self.open("--preview", bad, status=1)
            with self.assertRaises(roles.CoreError):
                roles.command("files", bad)
        launcher = self.root / "launcher.desktop"
        launcher.write_text("[Desktop Entry]\nType=Application\nName=Example\nExec=false\n")
        link = self.root / "link.txt"
        link.symlink_to(launcher)
        executable = self.root / "script.txt"
        executable.write_text("#!/bin/sh\nexit 1\n")
        executable.chmod(0o700)
        for p in (link, launcher, executable):
            self.assertEqual(json.loads(self.open("--preview", p))["action"], "reveal")
            with self.assertRaises(roles.CoreError):
                roles.command("files", p)
        self.open(launcher)
        self.launched("files", self.root)

    def test_automatic_priority(self):
        self.entry("obsidian", "Exec=true")
        self.entry("alternate", "Exec=true")
        self.assertEqual(apps.resolve("notes"), "editor.desktop")
        (self.config / "hyprland-mimeapps.list").write_text(
            "[Default Applications]\ntext/plain=gone.desktop;alternate.desktop;\n")
        self.assertEqual(apps.resolve("notes"), "alternate.desktop")
        apps.choose("notes", "obsidian.desktop")
        self.assertEqual(apps.resolve("notes"), "obsidian.desktop")
        self.assertEqual(apps.resolve("notes", apps.installed(), use_choice=False), "alternate.desktop")

    def test_hidden_and_missing_apps(self):
        for fields in ("TryExec=/missing/not-here", "OnlyShowIn=KDE;", "NotShowIn=Hyprland;", "Hidden=true"):
            self.entry("editor", fields, user=True)
            self.assertNotIn("editor.desktop", apps.installed())
            self.assertNotEqual(apps.resolve("notes"), "editor.desktop")

    def test_workarea(self):
        edges = area.margins([{"x": -1500, "scale": 1.5, "reserved": [0, 34, 0, 0]},
                              {"x": 0, "reserved": [52, 39, 0, 20]},
                              {"disabled": True, "reserved": [90, 90, 90, 90]}])
        self.assertEqual(edges, [64, 51, 12, 32])
        settings = self.root / "settings.conf"
        settings.write_text("[Desktop]\nWorkAreaMargins=12, 12, 36, 12\n[Other]\nWorkAreaMargins=test\n")
        self.assertTrue(area.configure(settings, edges))
        self.assertEqual(settings.read_text(), "[Desktop]\nWorkAreaMargins=64, 51, 36, 32\n[Other]\nWorkAreaMargins=test\n")
        self.assertFalse(area.configure(settings, edges))
        link = self.root / "linked.conf"
        link.symlink_to(settings)
        self.assertFalse(area.configure(link, [90] * 4))
        self.assertEqual(area.margins([]), [12, 46, 12, 12])


if __name__ == "__main__":
    unittest.main()
