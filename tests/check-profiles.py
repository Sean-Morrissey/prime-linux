#!/usr/bin/env python3
"""Exercise the public commands in private homes. No live desktop or user services."""
import base64
import itertools
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

LAYER = Path(__file__).resolve().parents[1] / "layer"
BIN = LAYER / "bin"
sys.path.insert(0, str(LAYER / "lib"))
import prime_tokens as tokens  # noqa: E402


class Profiles(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.cfg = self.home / ".config/prime"
        self.cfg.mkdir(parents=True)
        self.hypr = self.cfg.parent / "hypr/hyprland.conf"
        self.hypr.parent.mkdir()
        self.hypr.write_text("# My own lines\n")
        self.settings = self.cfg / "settings.json"
        self.env = dict(HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home), USER="tester",
                        LANG="C.UTF-8", PRIME_NO_LIVE="1", PRIME_NO_GSETTINGS="1",
                        PATH=f"{self.home}:{BIN}:/usr/bin:/bin", PYTHONDONTWRITEBYTECODE="1")
        for tool in ("notify-send", "gtk-update-icon-cache", "systemctl", "pkill", "hyprctl"):
            stub = self.home / tool
            stub.write_text("#!/bin/sh\nexit 0\n")
            stub.chmod(0o755)

    def call(self, *args, ok=True, stdin=None, env=None):
        r = subprocess.run(args, capture_output=True, text=True, timeout=40, input=stdin,
                           env=env or self.env)
        self.assertEqual(r.returncode == 0, ok, (args, r.stdout, r.stderr))
        return r.stdout

    def theme(self, *args, **kwargs):
        return self.call(BIN / "prime-theme", *args, **kwargs)

    def profile(self, *args, **kwargs):
        return self.call(BIN / "prime-settings", "profile", *args, **kwargs)

    def current(self):
        return json.loads(self.profile("current"))

    def bar(self):
        return json.loads(self.call(BIN / "prime-bar", "--print", "top"))

    def test_adaptive_round_trip(self):
        self.theme("--set-accent", "123456")
        self.theme("--set-adaptive", "on")
        t = tokens.load_tokens(self.home)
        self.assertTrue(t["adaptive"])
        self.assertNotEqual(t["raw_accent"], "123456")
        self.theme("--set-wall", LAYER / "wallpapers/prime-ember.jpg")
        self.assertNotEqual(tokens.load_tokens(self.home)["raw_accent"], t["raw_accent"])
        self.theme("--set-adaptive", "off")
        self.assertEqual(tokens.load_tokens(self.home)["raw_accent"], "123456")
        self.theme("--set-adaptive", "on")
        self.theme("--set-accent", "654321")
        self.assertFalse(tokens.load_tokens(self.home)["adaptive"])

    def test_all_adaptive_palettes(self):
        default = json.loads((LAYER / "default/tokens.json").read_text())
        for wallpaper, mode, density in itertools.product((LAYER / "wallpapers").glob("*.jpg"),
                                                         default["modes"], default["meta"]["densities"]):
            (self.cfg / "theme.conf").write_text(
                f"WALL={wallpaper}\nADAPTIVE=1\nMODE={mode}\nDENSITY={density}\n")
            t = tokens.generate_all(self.home)
            self.assertTrue(t["adaptive"])
            p = t["palette"]
            self.assertGreaterEqual(tokens.contrast_ratio(t["accent"], p["surface_1"]), p["accent_min_contrast"])
            self.assertGreaterEqual(tokens.contrast_ratio(t["accent"], t["on_accent"]), 4.5)
            if mode == "high-contrast":
                self.assertEqual(p, default["modes"][mode])
            else:
                self.assertNotEqual(p["surface_2"], default["modes"][mode]["surface_2"])

    def test_saved_profile_and_undo(self):
        self.theme("--set-motion", "on")
        self.settings.write_text(json.dumps(dict(settings=dict(blur="off", rounding=17, clock_seconds="on"))))
        before = self.current()
        self.profile("save", "Work")
        self.profile("apply", "Dusk")
        self.assertEqual(self.current()["layout"], "workspaces")
        self.assertTrue(tokens.load_tokens(self.home)["reduce_motion"])
        self.profile("undo")
        self.assertEqual(self.current(), before)
        state = json.loads(self.settings.read_text())["settings"]
        self.assertEqual((state["blur"], state["rounding"], state["clock_seconds"]), ("off", 17, "on"))
        self.assertIn("# My own lines", self.hypr.read_text())
        self.profile("apply", "Dusk")
        self.profile("apply", "Work")
        self.assertEqual(self.current(), before)
        self.profile("remove", "Work")
        self.profile("apply", "Work", ok=False)

    def test_restore_manual_style_after_preset(self):
        self.profile("apply", "Dusk")
        self.theme("--set-density", "sharp")
        self.assertEqual(self.current()["density"], "sharp")
        self.profile("preview", "Daylight", stdin="cancel\n")
        self.assertEqual(self.current()["density"], "sharp")
        compiled = self.cfg / "theme/resolved.json"
        self.assertEqual(json.loads(compiled.read_text())["density"], "sharp")
        self.profile("apply", "Prime")
        self.profile("undo")
        self.assertEqual(json.loads(compiled.read_text())["density"], "sharp")

    def test_profile_geometry(self):
        path = self.home / "layout.json"
        for name, mode, rounding in (("First", "light", 9), ("Second", "light", 3)):
            path.write_text(json.dumps(dict(self.current(), name=name, mode=mode, geometry={"rounding": rounding})))
            self.profile("import", path)
            self.profile("apply", name)
            self.assertEqual(json.loads((self.cfg / "theme/resolved.json").read_text())["rounding"], rounding)

    def test_preview(self):
        start = self.current()
        for response in ("", "cancel\n"):
            self.profile("preview", "Dusk", stdin=response)
            self.assertEqual(self.current(), start)
        self.profile("preview", "Dusk", stdin="keep\n")
        self.assertEqual(self.current()["layout"], "workspaces")
        self.profile("undo")
        self.assertEqual(self.current(), start)

    def test_bar_modules(self):
        before = self.bar()
        self.hypr.unlink()
        names = ("modules-left", "modules-center", "modules-right")
        for layout in ("workspaces", "media", "classic"):
            self.profile("layout", layout)
            cfg = self.bar()
            self.assertCountEqual(sum((before[n] for n in names), []), sum((cfg[n] for n in names), []))
            self.assertEqual(cfg["modules-center"] == before["modules-center"], layout == "classic")
        self.assertFalse((self.cfg / "theme.conf").exists())
        self.assertFalse(self.hypr.exists())
        self.theme("--set-accent", "fedcba")
        self.profile("undo")
        self.assertEqual(self.current()["accent"], "fedcba")
        self.assertEqual(self.current()["layout"], "media")
        own = self.cfg.parent / "waybar/config.jsonc"
        own.parent.mkdir()
        own.write_text(json.dumps(before))
        self.profile("layout", "workspaces", ok=False)
        self.assertEqual(self.bar()["modules-center"], before["modules-center"])

    def test_exchange(self):
        self.profile("save", "One")
        out = self.home / "theme.json"
        self.profile("export", "One", out)
        raw = out.read_text()
        self.assertNotIn(str(self.home), raw)
        self.assertNotIn(str(LAYER), raw)
        self.profile("export", "One", out, ok=False)
        self.profile("remove", "One")
        before = self.current()
        self.profile("import", out)
        self.assertEqual(self.current(), before)
        self.profile("import", out, ok=False)
        self.profile("apply", "One")
        self.assertEqual(self.current(), before)

    def test_untrusted_files(self):
        original = self.current()
        item = dict(original, name="Test")
        f = self.home / "foreign.json"
        for extra in (dict(name="../other"), dict(wallpaper="/tmp/photo.jpg"), dict(wallpaper="../photo.jpg"),
                      dict(adaptive=1), dict(version=True), dict(launch="command"), dict(mode="light\nextra"),
                      dict(accent="abcdef00"), dict(layout="other"), dict(density=[])):
            f.write_text(json.dumps(dict(item, **extra)))
            self.profile("import", f, ok=False)
        for raw in ('{"name":"A","name":"B"}', "{" + " " * 66000 + "}", "[" * 2000):
            f.write_text(raw)
            self.profile("import", f, ok=False)
        f.write_text(json.dumps(item))
        link = self.home / "link"
        link.symlink_to(f)
        self.profile("import", link, ok=False)
        self.profile("save", "../other", ok=False)
        self.assertEqual(self.current(), original)
        self.assertFalse(self.settings.exists())

    def test_damaged_settings(self):
        self.settings.write_text("{")
        self.profile("apply", "Dusk", ok=False)
        self.assertEqual(self.settings.read_text(), "{")
        self.assertFalse((self.cfg / "theme.conf").exists())
        self.profile("save", "AI", env=dict(self.env, PRIME_ACTOR="ai"), ok=False)

    def test_timeout_without_response(self):
        old = self.current()
        cmd = [BIN / "prime-settings", "profile", "preview-layout", "media"]
        with subprocess.Popen(cmd, env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, text=True) as proc:
            try:
                self.assertEqual(proc.stdout.readline().strip(), "preview")
                self.assertEqual(self.current()["layout"], "media")
                self.assertEqual(proc.wait(35), 0)
                self.assertEqual(proc.stdout.read().strip(), "reverted")
                self.assertEqual(self.current(), old)
            finally:
                if proc.poll() is None:
                    proc.stdin.close()

    def test_private_wallpaper_stays_local(self):
        photo = self.home / "summer, evening.jpg"
        photo.write_bytes((LAYER / "wallpapers/prime-aurora.jpg").read_bytes())
        self.theme("--set-wall", photo)
        self.profile("save", "Trip")
        out = self.home / "shared.json"
        self.profile("export", "Trip", out, ok=False)
        self.assertFalse(out.exists())
        self.profile("apply", "Dusk")
        self.profile("undo")
        self.assertEqual(self.current()["wallpaper"], str(photo))

    def test_community_themes(self):
        dest = self.home / "gallery.html"
        tool = LAYER.parent / "tools/build-theme-gallery.py"
        self.call(sys.executable, "-B", tool, dest)
        text = dest.read_text()
        self.assertNotIn("<script", text.lower())
        payloads = re.findall('href="data:application/json;base64,([^"]+)"', text)
        self.assertEqual(len(payloads), len(list((LAYER.parent / "examples/themes").glob("*.json"))))
        self.assertGreater(len(payloads), 0)
        for payload in payloads:
            path = self.home / "download.json"
            path.write_bytes(base64.b64decode(payload, validate=True))
            self.profile("import", path)
            item = json.loads(path.read_text())
            self.profile("apply", item["name"])
            self.assertEqual(self.current(), dict(item, name="Current", geometry=item.get("geometry", {})))
        self.call(sys.executable, "-B", tool, dest, ok=False)
        invalid = self.home / "invalid"
        invalid.mkdir()
        (invalid / "broken.json").write_text(json.dumps(dict(item, hook="run")))
        self.call(sys.executable, "-B", tool, self.home / "broken.html", "--source", invalid, ok=False)
        self.assertFalse((self.home / "broken.html").exists())

    def test_palette_cache(self):
        self.theme("--set-adaptive", "on")
        cache = self.home / ".cache/prime/palette.json"
        before = cache.stat().st_mtime_ns
        self.theme("--apply")
        self.assertEqual(cache.stat().st_mtime_ns, before)
        cache.write_text("broken")
        self.theme("--apply")
        self.assertEqual(json.loads(cache.read_text())["color"], tokens.load_tokens(self.home)["raw_accent"])
        invalid = self.home / "broken-photo.jpg"
        invalid.write_text("empty")
        self.theme("--set-wall", invalid)
        self.assertIsNone(tokens.load_tokens(self.home)["wallpaper_accent"])
        self.assertEqual(tokens.load_tokens(self.home)["raw_accent"], "60a5fa")


if __name__ == "__main__":
    unittest.main(verbosity=2)
