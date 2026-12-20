#!/usr/bin/python3
"""Every row in Settings must show its words exactly as written.

Row text is parsed as Pango markup, which gives two opposite ways to get it
wrong, and this checks for both on every page:

  escaped text + use_markup=False  → the row shows "the screen&apos;s speakers"
  raw text + markup on            → a bare & or < aborts the parse and the row
                                     renders completely empty

It builds every page with fixtures, then compares what each label actually
displays against what the page asked for.

    GSETTINGS_BACKEND=memory xvfb-run -a python3 tests/check-row-text.py
"""
import os
import re
import runpy
import shutil
import sys
import traceback
from pathlib import Path
from unittest.mock import patch

# A display is needed to see what a row actually renders. When this is run
# without one — as the gate block does — put it under a virtual screen itself,
# so it works the same whichever way it is started.
if not os.environ.get("DISPLAY") and not os.environ.get("WAYLAND_DISPLAY"):
    if shutil.which("xvfb-run") and not os.environ.get("PRIME_ROW_TEXT_NESTED"):
        os.environ["PRIME_ROW_TEXT_NESTED"] = "1"
        os.environ.setdefault("GDK_BACKEND", "x11")
        os.environ.setdefault("GSK_RENDERER", "cairo")
        os.environ.setdefault("GSETTINGS_BACKEND", "memory")
        os.execvp("xvfb-run", ["xvfb-run", "-a", sys.executable, os.path.abspath(__file__), *sys.argv[1:]])
    print("  SKIP  no display and no xvfb-run")
    sys.exit(0)

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, GLib, Gtk  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
os.chdir(REPO)

# Entities that must never reach the screen, and the shapes that produce them.
ENTITY = re.compile(r"&(?:amp|lt|gt|apos|quot|#\d+);")
passes = []
problems = []


def walk(widget):
    yield widget
    child = widget.get_first_child()
    while child:
        yield from walk(child)
        child = child.get_next_sibling()


def labels(widget):
    return [w for w in walk(widget) if isinstance(w, Gtk.Label)]


def check_page(pid, page):
    """Look at every label the page built."""
    seen_rows = 0
    for row in walk(page):
        if not isinstance(row, Adw.PreferencesRow):
            continue
        seen_rows += 1
        title = row.get_title() or ""
        subtitle = row.get_subtitle() if hasattr(row, "get_subtitle") else ""
        subtitle = subtitle or ""
        shown = [lab.get_text() for lab in labels(row)]
        joined = " ".join(shown)

        # 1. No escape sequence may be visible.
        if ENTITY.search(joined):
            bad = ENTITY.findall(joined)
            problems.append(f"{pid}: row {title[:50]!r} shows escapes on screen: {bad} in {joined[:90]!r}")
            continue

        # 2. Text the page asked for must not vanish. An empty label where the
        #    source string was not empty means the markup parse failed.
        for name, source in (("title", title), ("subtitle", subtitle)):
            want = source
            if not want.strip():
                continue
            # Unescape what the page asked for, the way Pango would.
            expected = (want.replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
                        .replace("&apos;", "'").replace("&quot;", '"'))
            expected = re.sub(r"<[^>]+>", "", expected)  # a deliberate <b> is allowed
            if expected.strip() and not any(expected.strip()[:40] in s for s in shown):
                if all(not s.strip() for s in shown):
                    problems.append(f"{pid}: row {name} {want[:60]!r} renders completely empty "
                                    "(markup parse failed — escape & < > or set use_markup=False)")
                    break
    return seen_rows


def main():
    settings = runpy.run_path(str(REPO / "layer/bin/prime-system-settings"), run_name="PrimeRowText")
    result = {"done": False}

    def audit(app):
        try:
            win = app.get_active_window()
            for pid, *_rest in settings["PAGES"]:
                win.show(pid)
                page = win.content_view.get_content()
                n = check_page(pid, page)
                passes.append(f"{pid} ({n} rows)")
            result["done"] = True
        except Exception:
            traceback.print_exc()
            problems.append("the audit itself failed")
        finally:
            app.quit()
        return False

    run = Adw.Application.run

    def launch(app, args):
        GLib.timeout_add(300, audit, app)
        return run(app, args)

    with patch.object(Adw.Application, "run", launch):
        settings["gui"]()
    return result["done"]


def check_row_class_assumptions():
    """Settings escapes row text, so every row class it uses must parse markup.

    libadwaita does not agree with itself here: ActionRow, SwitchRow and
    ExpanderRow parse markup by default, ComboRow does not. Settings passes
    use_markup=True explicitly where it has to. If a future libadwaita changes
    a default, this fails here instead of quietly showing &apos; to someone.
    """
    nasty = "Dad's & Mum's screen <test>"
    expect_default = {Adw.ActionRow: True, Adw.SwitchRow: True, Adw.ExpanderRow: True,
                      Adw.ComboRow: False}
    for cls, want_default in expect_default.items():
        name = cls.__name__
        got_default = cls(title="x").get_use_markup()
        if got_default != want_default:
            problems.append(f"{name}: libadwaita changed its use_markup default to {got_default}; "
                            "check every row of this class in Settings still shows its words")
            continue
        # As Settings builds it: escaped text, markup parsing on.
        row = cls(title=GLib.markup_escape_text(nasty),
                  subtitle=GLib.markup_escape_text(nasty), use_markup=True)
        shown = " ".join(lab.get_text() for lab in labels(row))
        if ENTITY.search(shown):
            problems.append(f"{name}: escaped text still shows entities: {shown[:80]!r}")
        elif nasty not in shown:
            problems.append(f"{name}: escaped text did not render as written: {shown[:80]!r}")
        else:
            passes.append(f"{name} shows an apostrophe, an ampersand and angle brackets as written")


if __name__ == "__main__":
    ok = main()
    check_row_class_assumptions()
    for p in passes:
        print("  PASS ", p)
    for p in problems:
        print("  FAIL ", p)
    if problems or not ok:
        print(f"\n{len(problems)} problem(s)")
        sys.exit(1)
    print(f"\n{len(passes)} passed\nALL PASSED")
