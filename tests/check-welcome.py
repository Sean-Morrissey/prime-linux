"""Exercise real Welcome navigation under Xvfb without applying desktop changes."""
import os
import runpy
import shutil
import sys
import tempfile
from pathlib import Path
from unittest.mock import Mock, patch

# No display (the release gate's sandbox): run again inside a throwaway Xvfb.
if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
    if shutil.which("xvfb-run"):
        os.execvp("xvfb-run", ["xvfb-run", "-a", sys.executable, *sys.argv])
    sys.exit("needs a display or xvfb-run")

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
    assert "Saves your preference" in uses and "email" in uses and "Prime adds the right apps" not in uses, uses
    assert "can add a browser" not in uses, uses
    assert "Each pack adds" not in uses and "Most of these add" in uses, uses
    real_apply = g["apply_answers"]
    with patch.dict(real_apply.__globals__, subprocess=Mock(), settings=lambda *a, **k: (True, "")):
        got = real_apply({"name": "Sam", "uses": ["everyday"]}, interactive=False)
    every = [r for r in got if r[0] == "Everyday use"]
    assert every and every[0][2] is True and "Saved" in every[0][1] and "email" in " ".join(every[0][1:2] + every[0][3:]), got
    print("  PASS  V2: Everyday use says it saves a preference, where to add an email app, "
          "and the summary shows it was saved")
    # D1: the computer, as prime-addon detects it (PRIME_DETECT below): one line, suggestions ticked
    assert "This computer: Desktop · AMD graphics card (16 GB) · Bluetooth" in uses, uses
    rows = {r.get_title(): r for r in walk(win.stack.get_child_by_name("uses")) if isinstance(r, Adw.ActionRow)}
    assert win.use_checks["gaming"].get_active() and "graphics card" in rows["Gaming"].get_subtitle(), rows["Gaming"].get_subtitle()
    assert not any(win.use_checks[u].get_active() for u in ("coding", "creating", "studying", "everyday"))
    assert "A code editor" in rows["Coding"].get_subtitle()
    print("  PASS  D1: the uses page names the detected computer; the suggested pack is ticked with its reason")
    # D2: no browser here: a ticked Firefox row; unticking a suggestion is respected
    assert win.browser_check is not None and win.browser_check.get_active() and "Web browser — Firefox" in rows, rows
    win.stack.set_visible_child_name("uses")
    win.use_checks["gaming"].set_active(False)
    win.go(1)
    assert win.a["uses"] == [] and win.a["browser"] is True, win.a
    win.use_checks["gaming"].set_active(True)
    win.browser_check.set_active(False)
    win.go(-1)
    win.go(1)
    assert win.a["uses"] == ["gaming"] and win.a["browser"] is False, win.a
    win.go(-1)
    win.go(1, skip=True)
    assert win.a["uses"] == [] and win.a["browser"] is False, win.a
    settings.assert_not_called()
    apply.assert_not_called()
    print("  PASS  D2: no browser: a ticked Firefox row; unticking and skipping are kept; nothing applied before Finish")
    # D3: Firefox is installed the way packs are: the same window, one password prompt
    with patch.dict(real_apply.__globals__, subprocess=Mock(), settings=lambda *a, **k: (True, "")):
        got = real_apply({"name": "Sam", "uses": ["gaming"], "browser": True}, interactive=True)
        popen = real_apply.__globals__["subprocess"].Popen
        script = popen.call_args.args[0][-1]
        assert popen.call_count == 1 and "enable gaming" in script and "PRIME_NONINTERACTIVE=1" in script \
            and script.index("enable gaming") < script.index("get firefox") and "ok browser" in script, script
    assert ("Web browser", "Installing…", "installing", "Firefox, in the same window") in got, got
    with patch.dict(real_apply.__globals__, subprocess=Mock(), settings=lambda *a, **k: (True, "")):
        got = real_apply({"name": "Sam", "uses": [], "browser": True}, interactive=False)
        none = real_apply({"name": "Sam", "uses": []}, interactive=False)
    assert ("Web browser", "run: prime-addon get firefox", False) in got and not [r for r in none if r[0] == "Web browser"]
    print("  PASS  D3: Firefox goes in the packs' install window after them")
    # D4: a browser is here, or detection fails: no Firefox row; failing: Welcome as before
    Welcome = type(win)
    for hw, line, row in (({"summary": "Laptop · Intel graphics", "tests": {"laptop", "gpu:intel", "browser"},
                            "suggest": {}}, "This computer: Laptop · Intel graphics", False),
                          (None, None, False)):
        with patch.dict(g["detected"].__globals__, detected=lambda hw=hw: hw):
            w2 = Welcome(app)
        page = w2.stack.get_child_by_name("uses")
        assert w2.browser_check is None and not any(c.get_active() for c in w2.use_checks.values())
        assert (line in labels(page)) if line else "This computer" not in labels(page), labels(page)
        assert "Game launchers" in labels(page)
        w2.destroy()
    real_detect = g["detected"]
    for broken in (Mock(side_effect=OSError), Mock(return_value=Mock(returncode=1, stdout="")),
                   Mock(return_value=Mock(returncode=0, stdout="not json"))):
        with patch.object(real_detect.__globals__["subprocess"], "run", broken):
            assert real_detect() is None
    print("  PASS  D4: a browser here, or detection failing: no Firefox row and nothing ticked; failure looks as before")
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
    win.fill_done([("Web browser", "Installing…", "installing", "")])
    win.land_installs({"browser": True})
    assert win.done_rows[0][:3] == ("Web browser", "Installed", True) and \
        title() == "You're all set", win.done_rows
    print("  PASS  D3: …and its summary row lands like a pack's")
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


with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, HOME=home, PRIME_NO_LIVE="1", PRIME_FAKE_ENCRYPTED="no",
                                                     PRIME_DETECT="gpu:amd gpu:discrete bluetooth vram:16"):
    g = runpy.run_path(str(Path(__file__).resolve().parents[1] / "layer/bin/prime-welcome"), run_name="welcome")
    gui = g["gui"]
    settings, apply = Mock(), Mock(return_value=[])
    level = ["auto-user"]
    with patch.dict(gui.__globals__, settings=settings, apply_answers=apply, current_autonomy=lambda: level[0]), \
            patch.object(Adw.Application, "run", exercise), \
            patch("threading.Thread.start", lambda thread: thread.run()):
        gui()
