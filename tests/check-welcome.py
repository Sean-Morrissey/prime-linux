"""Exercise real Welcome navigation under Xvfb without applying desktop changes."""
import os
import runpy
import tempfile
from pathlib import Path
from unittest.mock import Mock, patch

import gi
gi.require_version("Adw", "1")
from gi.repository import Adw, Gio


def exercise(app, argv):
    app.set_flags(Gio.ApplicationFlags.NON_UNIQUE)
    app.register(None)
    app.activate()
    win = app.get_active_window()
    assert win
    assert win.name_row.get_activates_default() and win.get_default_widget() == win.next
    for skip in (True, False):
        win.stack.set_visible_child_name("look")
        win.pick_accent("Test", "abcdef")
        win.pick_wall(win.a["wallpaper"])
        win.go(1, skip=not skip)
        win.go(-1)
        win.go(1, skip=skip)
        win.go(1, skip=True)  # uses
        assert win.stack.get_visible_child_name() == "updates"
        win.upd["ask"].set_active(True)
        win.go(1, skip=not skip)
        win.go(-1)
        win.go(1, skip=skip)
        while win.stack.get_visible_child_name() != "done":
            win.go(1, skip=True)
        settings.assert_not_called()
        apply.assert_called_once()
        answers = apply.call_args.args[0]
        if skip:
            assert not {"accent", "accent_name", "wallpaper", "updates"}.intersection(answers)
        else:
            assert answers["accent"] == "abcdef" and answers["wallpaper"]
            assert answers["updates"] == "ask"
        apply.reset_mock()
    win.destroy()


with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home, PRIME_NO_LIVE="1"):
    gui = runpy.run_path(str(Path(__file__).resolve().parents[1] / "layer/bin/prime-welcome"), run_name="welcome")["gui"]
    settings, apply = Mock(), Mock(return_value=[])
    with patch.dict(gui.__globals__, settings=settings, apply_answers=apply), \
            patch.object(Adw.Application, "run", exercise), \
            patch("threading.Thread.start", lambda thread: thread.run()):
        gui()
