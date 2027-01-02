#!/usr/bin/env python3
"""Desktop hot paths. Only copies, isolated homes and simulated session services."""
import itertools
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

LAYER = Path(__file__).resolve().parents[1] / "layer"
sys.path.insert(0, str(LAYER / "lib"))
import prime_tokens as tokens  # noqa: E402


class Desktop(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.layer = self.home / "layer"
        self.bin = self.layer / "bin"
        self.bin.mkdir(parents=True)
        for folder in ("lib", "branding", "default"):
            (self.layer / folder).symlink_to(LAYER / folder)
        (self.layer / "wallpapers").mkdir()
        for path in (LAYER / "wallpapers").glob("*.jpg"):
            (self.layer / "wallpapers" / path.name).touch()
        for name in ("prime-theme", "prime-quick-settings"):
            shutil.copy2(LAYER / "bin" / name, self.bin)
        self.cfg = self.home / ".config/prime"
        self.cfg.mkdir(parents=True)
        self.state = self.cfg / "theme.conf"
        self.out = self.cfg / "theme"
        self.env = dict(HOME=str(self.home), PATH=f"{self.bin}:/usr/bin:/bin",
                        XDG_RUNTIME_DIR=str(self.home), LANG="C.UTF-8", USER="tester",
                        PRIME_NO_LIVE="1", PRIME_NO_GSETTINGS="1", PYTHONDONTWRITEBYTECODE="1")
        self.stub("prime-rofi", "cat >/dev/null; exit 1")
        self.stub("notify-send", 'echo "$*" >> "$HOME/messages"')
        self.stub("gtk-update-icon-cache", ':')
        self.stub("magick", 'echo render >> "$HOME/renders"; printf "PNG" > "${!#}"')

    def stub(self, name, body):
        file = self.bin / name
        file.write_text("#!/usr/bin/bash\n" + body + "\n")
        file.chmod(0o755)

    def theme(self, *args, ok=True):
        result = subprocess.run([self.bin / "prime-theme", *args], env=self.env, text=True,
                                capture_output=True, timeout=10)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stdout

    def test_matrix(self):
        raw = json.loads((LAYER / "default/tokens.json").read_text())
        meta = raw["meta"]
        for preset, mode, density in itertools.product(meta["presets"].values(), raw["modes"], meta["densities"]):
            with self.subTest(preset=preset["accent"], mode=mode, density=density):
                wall = LAYER / "wallpapers" / preset["wallpaper"]
                self.state.write_text(f"WALL={wall}\nACCENT={preset['accent']}\nMODE={mode}\nDENSITY={density}\n")
                t = tokens.generate_all(home=self.home)
                self.assertEqual((t["mode"], t["density"], t["wallpaper"], t["raw_accent"]),
                                 (mode, density, str(wall), preset["accent"]))
                self.assertEqual(t, json.loads((self.out / "resolved.json").read_text()))
                self.assertEqual(len(list(self.out.iterdir())), 16)
                self.assertTrue(all(p.stat().st_size for p in self.out.iterdir()))
                self.assertGreaterEqual(tokens.contrast_ratio(t["accent"], t["palette"]["surface_1"]),
                                        t["palette"]["accent_min_contrast"])
                self.assertGreaterEqual(tokens.contrast_ratio(t["accent"], t["on_accent"]), 4.5)
                if mode != "high-contrast":
                    self.assertEqual(t["palette"]["focus"], "#" + t["outline"])
                self.assertIn("rgba(" + t["outline"] + "ff)", tokens._render_hyprland_conf(t))

    def test_focus_outline(self):
        for bg in ("111111", "fafafa", "60a5fa", "9955dd", "555555"):
            edge = tokens.outline_color("60a5fa", "101014", bg)
            self.assertNotEqual(edge, bg)
            self.assertGreaterEqual(tokens.contrast_ratio(edge, bg), 2)
        edge = tokens.outline_color("5e5c64", "0c0c10", "3c3c43")
        self.assertGreaterEqual(tokens.contrast_ratio(edge, "3c3c43"), 3)
        self.assertEqual(edge, "ffffff")
        for gray in ("888888", "7b7882", "000000", "fafafa"):
            self.assertEqual(tokens.outline_color(gray, "0c0c10", "3c3c43"), "ffffff")
            self.assertEqual(tokens.outline_color(gray, "ffffff", "ededed"), "202124")
        edge = tokens.outline_color("6f1790", "000000", "ff99ee", True)
        self.assertGreaterEqual(tokens.contrast_ratio(edge, "000000"), 7)

    def test_noop_and_repair(self):
        self.theme("--apply")
        def stamps():
            return {file: file.stat().st_mtime_ns for file in self.out.iterdir()}
        before = stamps()
        original = self.state.stat().st_ino
        self.theme("--apply")
        self.assertEqual(original, self.state.stat().st_ino)
        self.assertEqual(before, stamps())
        self.assertEqual((self.home / "renders").read_text().splitlines(), ["render"])
        (self.out / "tokens.css").write_text("damaged")
        (self.out / "kitty.conf").unlink()
        self.theme("--apply")
        self.assertIn("@define-color", (self.out / "tokens.css").read_text())
        self.assertIn("foreground", (self.out / "kitty.conf").read_text())

    def test_only_changed_layout_settings_trigger_work(self):
        self.theme("--apply")
        with patch.dict(os.environ, self.env, clear=True):
            sync = runpy.run_path(str(LAYER / "bin/prime-settings"))["sync_layout"]
            calls = []
            with patch.dict(sync.__globals__, run=lambda args: calls.append(args), live=lambda: True):
                sync({"settings": {"rounding": 12, "tap_to_click": "off"}}, {"rounding": 12})
                self.assertEqual(calls, [])
                sync({"settings": {}}, {"rounding": 12})
                self.assertEqual([a[-1] for a in calls], ["--apply", "reload"])

    def test_skip_link_targets(self):
        self.out.mkdir()
        target = self.home / "preserve"
        target.write_text("personal file")
        for f in ("mark.svg", "mark.png", "tokens.css"):
            (self.out / f).symlink_to(target)
        self.theme("--apply")
        self.assertEqual(target.read_text(), "personal file")
        self.assertFalse(any(p.is_symlink() for p in self.out.iterdir()))

    def test_lock_paths(self):
        target = self.home / "preserve"
        target.write_text("personal file")
        for lock in ("theme.conf.lock", "theme.generate.lock", ".settings.lock"):
            (self.cfg / lock).symlink_to(target)
        self.theme("--apply", ok=False)
        with self.assertRaises(OSError):
            tokens.generate_all(home=self.home)
        with patch.dict(os.environ, self.env, clear=True):
            lock = runpy.run_path(str(LAYER / "bin/prime-settings"))["settings_lock"]
            with self.assertRaises(OSError), lock():
                self.fail("followed a lock symlink")
        self.assertEqual(target.read_text(), "personal file")

    def test_single_line_wallpaper(self):
        bad = self.layer / "wallpapers/one\ntwo.jpg"
        bad.touch()
        self.theme("--set-wall", bad, ok=False)
        self.assertFalse(self.state.exists())
        self.stub("prime-rofi", 'cat > "$HOME/rows"; exit 1')
        self.theme("--wallpaper")
        self.assertNotIn("two.jpg", (self.home / "rows").read_text())
        good = self.home / "an owner's, photo.jpg"
        good.touch()
        self.theme("--set-wall", good)
        self.assertEqual(json.loads(self.theme("--studio-state"))["wallpaper"], str(good))

    def test_cancel(self):
        self.theme()
        self.assertFalse(self.state.exists())
        self.assertFalse((self.home / "messages").exists())

    def test_staged_picker(self):
        self.stub("prime-rofi", """cat >/dev/null
case "$*" in
  *Wallpaper*) echo 0 ;;
  *Accent*) echo Ember ;;
  *) test -f "$HOME/finish" || exit 1; echo Large ;;
esac""")
        self.theme()
        self.assertFalse(self.state.exists())
        (self.home / "finish").touch()
        self.theme()
        st = json.loads(self.theme("--studio-state"))
        self.assertEqual((st["accent"], st["text"]), ("fb923c", "large"))
        self.assertEqual((self.home / "renders").read_text().splitlines(), ["render"])
        self.theme("--studio-restore")
        self.assertEqual(json.loads(self.theme("--studio-state"))["accent"], "60a5fa")

    def test_data_only_overrides(self):
        raw = {"modes": {"dark": {"ink_1": "#effefe", "surface_0": "#111111\nextra-setting",
                                    "icon_theme": "Icons\nanother-setting", "accent_min_contrast": 0}},
               "meta": {"densities": {"standard": {"radius_lg": "10px; ignored"}}},
               "elevation": {"shadow_card_css": "none; unexpected-rule"},
               "motion": {"fast_ms": {}}, "schema": 99}
        (self.cfg / "tokens.json").write_text(json.dumps(raw))
        resolved = tokens.generate_all(home=self.home)
        self.assertEqual(resolved["palette"]["ink_1"], "#effefe")
        self.assertEqual(resolved["palette"]["accent_min_contrast"], 4.5)
        self.assertEqual(resolved["schema"], 1)
        for file in [*self.out.iterdir(), self.home / ".config/gtk-3.0/settings.ini"]:
            self.assertNotRegex(file.read_text(), "extra-setting|another-setting|unexpected-rule|ignored")

    def test_effects_change_wakes_open_windows(self):
        self.theme("--apply")
        css = self.out / "adw.css"
        before = css.stat()
        self.theme("--set-motion", "on")
        self.assertNotEqual(before.st_mtime_ns, css.stat().st_mtime_ns)
        self.assertFalse(json.loads((self.out / "resolved.json").read_text())["anim_enabled"])

    def test_normalized_input(self):
        self.state.write_text("ACCENT=invalid\nTEXT=unknown\nMODE=light\nDENSITY=airy\nREDUCE_MOTION=bad\n")
        st = json.loads(self.theme("--studio-state"))
        self.assertEqual((st["accent"], st["text"], st["density"], st["reduce_motion"]),
                         ("60a5fa", "default", "spacious", False))
        self.theme("--apply")
        resolved = json.loads((self.out / "resolved.json").read_text())
        self.assertIn("#" + resolved["accent"], (self.out / "mark.svg").read_text())
        self.assertEqual(resolved["raw_accent"], st["accent"])

    def gaming(self):
        addons = self.layer / "addons"
        (addons / "_lib").mkdir(parents=True)
        shutil.copy2(LAYER / "addons/_lib/pack.sh", addons / "_lib")
        tool = addons / "gaming/bin/prime-gaming"
        tool.parent.mkdir(parents=True)
        script = (LAYER / "addons/gaming/bin/prime-gaming").read_text()
        path_override = 'PATH="/usr/local/bin:/usr/bin:/bin:$PATH"'
        self.assertIn(path_override, script)
        tool.write_text(script.replace(path_override, ":"))
        tool.chmod(0o755)
        self.stub("pkill", ":")
        self.stub("prime-hypr", 'echo "$*" >> "$HOME/effects"')
        self.stub("powerprofilesctl", """case "$1" in
  get) cat "$HOME/power" ;;
  set) test ! -e "$HOME/fail" || exit 1; echo "$2" > "$HOME/power" ;;
esac""")
        self.stub("swaync-client", """case "$1" in
  -D) cat "$HOME/dnd" ;;
  -dn) echo true > "$HOME/dnd" ;;
  -df) echo false > "$HOME/dnd" ;;
esac""")
        self.power = self.home / "power"
        self.dnd = self.home / "dnd"
        self.dnd.write_text("false\n")
        self.power.write_text("power-saver\n")
        self.marker = self.home / ".local/state/prime/packs/gaming.perf-previous"

        def perf(action, ok=True):
            r = subprocess.run([tool, "perf", action], env=self.env, text=True,
                               capture_output=True, timeout=5)
            self.assertEqual(r.returncode == 0, ok, r.stderr)
            return r.stdout.strip()
        return perf

    def test_gaming_restore(self):
        perf = self.gaming()
        self.state.write_text("REDUCE_MOTION=1\n")
        perf("on")
        perf("on")
        self.assertEqual(self.dnd.read_text().strip(), "true")
        self.assertEqual(self.power.read_text().strip(), "performance")
        perf("off")
        self.assertEqual(self.power.read_text().strip(), "power-saver")
        self.assertEqual(self.dnd.read_text().strip(), "false")
        self.assertNotIn("true", (self.home / "effects").read_text())
        self.assertFalse(self.marker.exists())

    def test_gaming_respects_manual_choices(self):
        perf = self.gaming()
        self.power.write_text("performance\n")
        self.dnd.write_text("true\n")
        self.assertEqual(json.loads(perf("bar"))["class"], "off")
        perf("toggle")
        self.assertEqual(perf("status"), "performance")
        self.state.write_text("MODE=high-contrast\n")
        perf("toggle")
        self.assertEqual(self.power.read_text().strip(), "performance")
        self.assertEqual(self.dnd.read_text().strip(), "true")
        self.assertEqual((self.home / "effects").read_text().splitlines()[-2:],
                         ["keyword animations:enabled true", "keyword decoration:blur:enabled false"])
        perf("on")
        self.power.write_text("balanced\n")
        perf("off")
        self.assertEqual(self.power.read_text().strip(), "balanced")

    def test_gaming_failure_recovery(self):
        perf = self.gaming()
        fail = self.home / "fail"
        fail.touch()
        perf("on", ok=False)
        self.assertFalse(self.marker.exists())
        self.assertEqual(self.dnd.read_text().strip(), "false")
        fail.unlink()
        perf("on")
        fail.touch()
        perf("off", ok=False)
        self.assertTrue(self.marker.exists())
        fail.unlink()
        perf("off")
        self.assertEqual(self.power.read_text().strip(), "power-saver")
        self.assertEqual(self.dnd.read_text().strip(), "false")

    def test_legacy_gaming_state(self):
        perf = self.gaming()
        self.marker.parent.mkdir(parents=True)
        self.marker.write_text("balanced\n")
        legacy = self.marker.with_name("gaming.perf-dnd-previous")
        legacy.write_text("false\n")
        self.power.write_text("performance\n")
        self.dnd.write_text("true\n")
        perf("off")
        self.assertEqual(self.power.read_text().strip(), "balanced")
        self.assertEqual(self.dnd.read_text().strip(), "false")
        self.assertFalse(legacy.exists())

    def test_gaming_no_state_link(self):
        perf = self.gaming()
        self.marker.parent.mkdir(parents=True)
        self.marker.symlink_to(self.home / "dnd")
        perf("on", ok=False)
        self.assertEqual(self.dnd.read_text().strip(), "false")
        self.assertEqual(self.power.read_text().strip(), "power-saver")

    def test_quick_settings(self):
        self.state.write_text("MODE=high-contrast\n")
        with patch.dict(os.environ, self.env, clear=True):
            quick = runpy.run_path(str(self.bin / "prime-quick-settings"))
            change = quick["change_command"]
            self.assertEqual(quick["read_state"](lambda *_: None)["appearance"], "high-contrast")
            for mode in ("dark", "light", "high-contrast"):
                args = change("appearance", mode)
                self.assertEqual(args[:-1], (str(self.bin / "prime-settings"), "run", "change_setting"))
                self.assertEqual(json.loads(args[-1]), {"setting": "appearance_mode", "value": mode})
            with self.assertRaises(ValueError):
                change("appearance", "invalid")
            self.assertEqual(change("power", "performance"), (str(self.bin / "prime-power-profile"), "performance"))
            with self.assertRaises(ValueError):
                change("gaming", True)
            self.gaming()
            (self.cfg / "addons").write_text("gaming\n")
            self.assertEqual(change("gaming", True)[1:], ("perf", "on"))
            run = lambda *cmd: {("powerprofilesctl", "get"): "performance",
                                (quick["GAMING"], "perf", "status"): "off"}.get(cmd)
            current = quick["read_state"](run)
            self.assertFalse(current["gaming"])
            self.assertFalse(current["reduce_motion"])
            self.assertEqual(current["power"], "performance")

    def test_quick_panel(self):
        env = dict(self.env, GDK_BACKEND="x11", GSK_RENDERER="cairo", GTK_A11Y="none",
                   GSETTINGS_BACKEND="memory")
        result = subprocess.run(["dbus-run-session", "--", "xvfb-run", "-a",
                                 self.bin / "prime-quick-settings", "--selftest"],
                                env=env, text=True, capture_output=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Quick Settings controls reflect", result.stdout)
        self.assertNotIn("Traceback", result.stderr)

    def test_motion_preserves_blur(self):
        with patch.dict(os.environ, self.env, clear=True):
            settings = runpy.run_path(str(LAYER / "bin/prime-settings"))
            change = settings["t_change_setting"]
            state = {"settings": {"blur": "off"}}
            with patch.dict(change.__globals__, _state_change=lambda _, mutate, msg: mutate(state)):
                for value in ("on", "off"):
                    change({"setting": "reduce_motion", "value": value})
            self.assertEqual(state["settings"]["blur"], "off")
        self.state.write_text("MODE=high-contrast\n")
        self.stub("prime-hypr", 'echo "$*" >> "$HOME/effects"')
        self.stub("prime-notify", ":")
        shutil.copy2(LAYER / "bin/prime-toggle-animations", self.bin)
        subprocess.run([self.bin / "prime-toggle-animations", "off"], env=self.env, check=True, timeout=5)
        self.assertIn("decoration:blur:enabled false", (self.home / "effects").read_text())

    def test_bad_settings_do_not_break_panel(self):
        (self.cfg / "settings.json").write_text(json.dumps({"settings": {
            "appearance_mode": [1], "gaps": "wrong", "border_size": 2, "cursor_size": None,
            "look": 42, "blur_size": {}, "gaps_in": -10}}))
        t = tokens.load_tokens(home=self.home)
        self.assertEqual((t["mode"], t["gaps_in"], t["border_size"], t["cursor_size"]),
                         ("dark", 4, 2, 24))


if __name__ == "__main__":
    unittest.main(verbosity=2)
