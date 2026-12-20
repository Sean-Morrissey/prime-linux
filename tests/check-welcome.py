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
    from gi.repository import Gtk
    def walk(w):
        yield w
        c = w.get_first_child()
        while c:
            yield from walk(c)
            c = c.get_next_sibling()
    def labels(w):
        return " ".join(x.get_label() or "" for x in walk(w) if isinstance(x, Gtk.Label)) + " " + \
            " ".join((x.get_title() or "") + " " + (x.get_subtitle() or "") for x in walk(w) if isinstance(x, Adw.ActionRow))
    # V6: three choices to pick from, each with its scope; it starts at what is set now (Everyday changes here)
    rows_ = win.auto_rows
    assert list(rows_) == ["suggest", "auto-user", "auto-all"], list(rows_)
    assert rows_["auto-user"].get_active() and not rows_["suggest"].get_active() and win.a["autonomy"] == "auto-user"
    assert "Applies once an assistant is set up" in labels(win.stack.get_child_by_name("autonomy"))
    assert not any(isinstance(w, Gtk.Scale) for w in walk(win.stack.get_child_by_name("autonomy")))
    rows_["suggest"].set_active(True)
    assert win.a["autonomy"] == "suggest"
    rows_["auto-user"].set_active(True)
    print("  PASS  V6: assistant permission is three selectable rows with a scope each, and a note it applies later")
    # V2: Everyday use saves a preference; it doesn't claim to install anything
    uses = labels(win.stack.get_child_by_name("uses"))
    assert "Saves your preference" in uses and "browser and email" in uses and "Prime adds the right apps" not in uses, uses
    assert "Each pack adds" not in uses and "Most of these add" in uses, uses
    real_apply = g["apply_answers"]
    with patch.dict(real_apply.__globals__, subprocess=Mock(), settings=lambda *a, **k: (True, "")):
        got = real_apply({"name": "Sam", "uses": ["everyday"]}, interactive=False)
    every = [r for r in got if r[0] == "Everyday use"]
    assert every and every[0][2] is True and "Saved" in every[0][1] and "browser" in " ".join(every[0][1:2] + every[0][3:]), got
    print("  PASS  V2: Everyday use says it saves a preference, where to add a browser and email app, "
          "and the summary shows it was saved")
    # V4: encryption, said without promises, one way forward
    for laptop in ("yes", "no"):
        with patch.dict(os.environ, PRIME_FAKE_LAPTOP=laptop):
            words = " ".join(t + " " + w for t, w in g["encryption_advice"]())
        assert "gives nobody" not in words and "fine" not in words.lower() and "Back up your files first" in words, words
    sec = (Path(__file__).resolve().parents[1] / "layer/bin/prime-security").read_text()
    assert "give away your files" not in sec and "Fine for a desktop" not in sec
    assert "anyone who takes the disk out can read your files" in sec
    win.stack.set_visible_child_name("privacy")
    win.update_nav()
    assert not win.skip.get_visible() and win.next.get_label() == "_Continue"
    print("  PASS  V4: encryption advice makes no promises, keeps the backup warning, has only Continue; Security agrees")
    level[0] = "auto-all"                      # C11: changed in Settings while Welcome is open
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
        assert "autonomy" not in answers and answers["autonomy_kept"] == "auto-all", answers
        # V3: nothing is called done before the results are in
        assert win.stack.get_child_by_name("done").prime_title.get_text() == "Setting things up…"
        if skip:
            assert not {"accent", "accent_name", "wallpaper", "updates"}.intersection(answers)
        else:
            assert answers["accent"] == "abcdef" and answers["wallpaper"]
            assert answers["updates"] == "ask"
        apply.reset_mock()
    print("  PASS  C11: skipping the permission step reads it again, so the summary shows a change made meanwhile")
    level[0] = None                            # the query fails
    win.stack.set_visible_child_name("autonomy")
    win.go(1, skip=True)
    answers = apply.call_args.args[0]
    assert "autonomy" not in answers and answers.get("autonomy_kept") is None, answers
    t, v, *_ = g["kept_autonomy_row"](None)
    assert "Always ask" not in v and "check" in v.lower(), v
    real = g["current_autonomy"]
    with patch.dict(real.__globals__, settings=lambda *a, **k: (False, "")):
        assert real() is None
    apply.reset_mock()
    print("  PASS  C11: a permission level that can't be read is 'unknown' — never shown as Always ask, never changed")
    level[0] = "auto-user"
    # V3: setting things up until every result lands; separate icons; nothing cut short
    title = lambda: win.stack.get_child_by_name("done").prime_title.get_text()
    win.fill_done([("Accent colour", "Sapphire", True)])
    assert title() == "You're all set", title()
    win.fill_done([("Accent colour", "Sapphire", True),
                   ("Gaming pack", "Installing…", "installing", "In its own window — it asks for your password once"),
                   ("Student pack", "Coming soon", "later", "Prime remembers you picked it"),
                   ("Coding pack", "Couldn't switch it on. Try again in Settings › Apps", False)])
    assert title() == "Setting things up…", title()
    icons = {r.get_title(): next(w.get_icon_name() for w in walk(r) if isinstance(w, Gtk.Image))
             for r in walk(win.done_box) if isinstance(r, Adw.ActionRow) and r.get_title().endswith("pack")}
    assert len({icons["Gaming pack"], icons["Student pack"], icons["Coding pack"]}) == 3, icons
    cut = [(w.get_label(), w.get_ellipsize(), w.get_lines()) for w in walk(win.done_box) if isinstance(w, Gtk.Label) and w.get_label() and w.get_ellipsize() != 0]
    assert not cut, cut
    win.land_installs({"gaming": True})
    assert title() == "A few things need a look", title()       # the coding pack still needs one
    win.fill_done([("Gaming pack", "Installing…", "installing", "")])
    assert title() == "Setting things up…"
    win.land_installs({"gaming": False})
    assert title() == "A few things need a look", title()
    win.fill_done([("Gaming pack", "Installing…", "installing", "")])
    win.land_installs({"gaming": True})
    assert title() == "You're all set", title()
    print("  PASS  V3: 'Setting things up…' until every result lands, then all set or what needs a look; "
          "distinct icons, nothing truncated")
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


with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home, PRIME_NO_LIVE="1", PRIME_FAKE_ENCRYPTED="no"):
    g = runpy.run_path(str(Path(__file__).resolve().parents[1] / "layer/bin/prime-welcome"), run_name="welcome")
    gui = g["gui"]
    settings, apply = Mock(), Mock(return_value=[])
    level = ["auto-user"]
    with patch.dict(gui.__globals__, settings=settings, apply_answers=apply, current_autonomy=lambda: level[0]), \
            patch.object(Adw.Application, "run", exercise), \
            patch("threading.Thread.start", lambda thread: thread.run()):
        gui()
