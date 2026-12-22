"""Drive the real GTK setup and password windows without starting an install."""
import contextlib
import io
import os
from pathlib import Path
import runpy
import shutil
import sys
import tempfile
from unittest.mock import patch

# No display (the release gate's sandbox): run again inside a throwaway Xvfb.
if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
    if shutil.which("xvfb-run"):
        os.execvp("xvfb-run", ["xvfb-run", "-a", sys.executable, *sys.argv])
    sys.exit("needs a display or xvfb-run")

import gi
gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk

launcher = Path(__file__).resolve().parents[1] / "Install Prime Linux"
app = runpy.run_path(str(launcher))


def buttons(widget):
    if isinstance(widget, Gtk.Button):
        yield widget
    elif isinstance(widget, Gtk.Container):
        for child in widget.get_children():
            yield from buttons(child)


def click():
    for win in Gtk.Window.list_toplevels():
        if win.get_visible():
            if isinstance(win, Gtk.Dialog):
                win.response(Gtk.ResponseType.CANCEL)
            else:
                next(b for b in buttons(win) if b.get_label() == "Cancel").clicked()
            return False
    return True


with patch("platform.freedesktop_os_release", return_value={"ID": "arch"}), \
        patch("platform.release", return_value="7.3.7-arch1-1"), patch("subprocess.run") as query:
    assert not app["cachyos_host"]()
    query.assert_not_called()
    with patch("platform.release", return_value="7.3.7-2-cachyos"):
        query.return_value.returncode = 1
        assert not app["cachyos_host"]()
        query.return_value.returncode = 0
        assert app["cachyos_host"]()

with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home, XDG_STATE_HOME=home):
    GLib.timeout_add(100, click)
    assert app["main"]() == 0
    assert not (Path(home) / "prime").exists()
    with patch.dict(os.environ, SUDO_ASKPASS=str(launcher)), patch.object(sys, "argv", [str(launcher), "Password:"]):
        output = io.StringIO()
        GLib.timeout_add(100, click)
        with contextlib.redirect_stdout(output):
            assert app["main"]() == 1
        assert output.getvalue() == ""
print("Setup and password cancellation passed")
