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
    # the permissions step starts at what is set now (Everyday changes here), not at the lowest
    assert int(win.scale.get_value()) == 1 and win.a["autonomy"] == "auto-user", win.scale.get_value()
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
        assert "autonomy" not in answers and answers["autonomy_kept"] == "auto-user", answers
        if skip:
            assert not {"accent", "accent_name", "wallpaper", "updates"}.intersection(answers)
        else:
            assert answers["accent"] == "abcdef" and answers["wallpaper"]
            assert answers["updates"] == "ask"
        apply.reset_mock()
    # the summary: what to do is shown in full under a line that needs a look
    from gi.repository import Gtk
    def walk(w):
        yield w
        c = w.get_first_child()
        while c:
            yield from walk(c)
            c = c.get_next_sibling()
    fix = "Couldn’t confirm the change. Check Settings → Updates."
    win.fill_done([("Updates", fix, False), ("Assistant permissions", "Everyday changes (as before)", True)])
    rows = {r.get_title(): r for r in walk(win.done_box) if isinstance(r, Adw.ActionRow)}
    assert rows["Updates"].get_subtitle() == fix and rows["Updates"].get_subtitle_lines() == 0
    assert not any(isinstance(w, Gtk.Label) and w.get_ellipsize() != 0 and w.get_label() == fix for w in walk(rows["Updates"]))
    assert win.stack.get_child_by_name("done").prime_title.get_text() == "A few things need a look"
    win.fill_done([("Setup stopped partway", "Some of your choices may not be in place.", False)])
    assert win.stack.get_child_by_name("done").prime_title.get_text() == "Setup didn't finish"
    print("ALL PASSED")
    win.destroy()


with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home, PRIME_NO_LIVE="1"):
    gui = runpy.run_path(str(Path(__file__).resolve().parents[1] / "layer/bin/prime-welcome"), run_name="welcome")["gui"]
    settings, apply = Mock(), Mock(return_value=[])
    with patch.dict(gui.__globals__, settings=settings, apply_answers=apply, current_autonomy=lambda: "auto-user"), \
            patch.object(Adw.Application, "run", exercise), \
            patch("threading.Thread.start", lambda thread: thread.run()):
        gui()
