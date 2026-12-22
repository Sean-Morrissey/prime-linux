"""Check GTK 3 page widths with large text under Xvfb.

  check-text-size.py NAME    one app (prime-control or prime-switch)
  check-text-size.py         both, as the release gate runs it
"""
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import time
from unittest.mock import patch

# No display (the release gate's sandbox): run again inside a throwaway Xvfb.
if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
    if shutil.which("xvfb-run"):
        os.execvp("xvfb-run", ["xvfb-run", "-a", sys.executable, *sys.argv])
    sys.exit("needs a display or xvfb-run")
# No name (the release gate): both GTK 3 apps, each in its own process.
if len(sys.argv) < 2:
    sys.exit(max([subprocess.call([sys.executable, __file__, name]) for name in ("prime-control", "prime-switch")]))


def check(name):
    path = Path(__file__).resolve().parents[1] / "layer/bin" / name
    app = runpy.run_path(str(path), run_name=name.replace("-", "_"))
    gtk = app["Gtk"]
    app["_init_css"]()
    if name == "prime-switch":
        drive = "/media/" + "LongDriveName" * 10
        mounts = [dict(mount=drive, device="/dev/test", fstype="exfat",
                       docs=[drive + "/Documents"], pics=[drive + "/Pictures"])]
        with patch.dict(app["PrimeSwitch"]._build_imports.__globals__,
                        detect_mounted_drives=lambda: mounts,
                        detect_bookmark_candidates=lambda: []):
            win = app["PrimeSwitch"](show=False, offscreen=True)
    else:
        win = app["PrimeControl"](show=False, offscreen=True)
        win.ov_gpu_vram.set_text("12.3 GiB / 24.0 GiB")
        win.ov_swap.set_text("10.0 GiB / 128.0 GiB")

    win.remove(win.root_box)
    off = gtk.OffscreenWindow()
    off.set_default_size(1080, 720)
    off.add(win.root_box)
    off.show_all()
    heights = []
    for size in (10, 15):
        gtk.Settings.get_default().set_property("gtk-font-name", f"Sans {size}")
        for tab, page in win.pages.items():
            win.stack.set_visible_child_name(tab)
            # Allow GTK to process the font change and allocate the new page.
            for _ in range(10):
                while gtk.events_pending():
                    gtk.main_iteration()
                time.sleep(0.01)
            adj = page.get_hadjustment()
            assert 0 < adj.get_page_size() >= adj.get_upper() - 1, (tab, size)
            assert off.get_size().width <= 1080, (tab, size)
        heights.append(win.listbox.get_row_at_index(0).get_child().get_preferred_height()[0])
    assert heights[1] > heights[0], heights
    off.destroy()
    win.destroy()
    print(f"{name} passed at both sizes ({len(win.pages)} pages)")


with tempfile.TemporaryDirectory() as home:
    os.environ.update(HOME=home, XDG_CONFIG_HOME=home + "/.config",
                      XDG_DATA_HOME=home + "/.local/share", XDG_CACHE_HOME=home + "/.cache",
                      GSETTINGS_BACKEND="memory", PRIME_NO_LIVE="1")
    check(sys.argv[1])
