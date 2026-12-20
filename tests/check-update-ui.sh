#!/usr/bin/env bash
# Click the real Settings widget tree in Xvfb. The updater reads and writes
# only the fixture. No host package transactions or authentication dialogs.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp"/{bin,run,state,.local/share/applications,.config/prime/theme}
cp layer/system/updates/updates.conf "$tmp/updates.conf"
touch "$tmp/.config/prime/theme/dock.css"
sed "s|@LAYER@|$PWD/layer|g" layer/applications/prime-settings.desktop > "$tmp/.local/share/applications/prime-settings.desktop"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$tmp/bin/$1"; chmod +x "$tmp/bin/$1"; }
for f in systemctl systemd-run pacman snapper git; do stub "$f" 'exit 98'; done
stub nwg-dock-hyprland 'printf "%s\n" "$@" > "$HOME/dock"'
stub pkexec '[[ ! -e "$HOME/deny" && "$1" = "$PRIME_UPDATES_ENGINE" ]] || exit 1
case "$2" in set|pause|resume) exec "$@" ;; *) exit 98 ;; esac'
stub checkupdates 'exit 2'
stub findmnt 'if [[ "$*" != *FSROOT* ]]; then echo "btrfs rw,subvol=/@"
elif [[ -e "$HOME/returned" ]]; then echo /@
else echo /@trial; fi'
stub sudo 'case "$*" in
    "-A /usr/local/lib/prime-linux/prime-system-update review-recovery 42")
        if [[ -e "$HOME/kernel-changed" ]]; then echo kernel-mismatch; exit 3; fi
        echo "2026-12-18 09:00 trial" ;;
    "-A snapper -c root --jsonout list") echo "{\"snapshots\":[{\"number\":42,\"date\":\"2026-12-18 09:00\",\"type\":\"pre\"}]}" ;;
    *) exit 98 ;;
esac'
# Redirect hard-coded system state paths in the fixture copies only.
sed "s|/var/lib/prime-linux/updates|$tmp/state|g; s|/sys/firmware/efi/efivars|$tmp/firmware|g" \
    layer/bin/prime-snapshots > "$tmp/bin/prime-snapshots"
sed "s|/var/lib/pacman/db.lck|$tmp/lock|g" layer/bin/prime-updates-count > "$tmp/bin/prime-updates-count"
mkdir -p "$tmp/system/updates"
cp layer/system/updates/prime-aur-query "$tmp/system/updates/"
chmod +x "$tmp/bin/prime-snapshots" "$tmp/bin/prime-updates-count"
stub flatpak 'exit 0'
stub paru 'case "$1" in -Qum|-Qua) echo "sample-viewer 1.0 -> 1.1";; *) exit 98 ;; esac'

env -i PATH="$tmp/bin:$PWD/layer/bin:/usr/bin:/bin" HOME="$tmp" XDG_RUNTIME_DIR="$tmp/run" \
    PRIME_UPDATES_STATE="$tmp/state" PRIME_UPDATES_CONF="$tmp/updates.conf" \
    PRIME_UPDATES_ENGINE="$PWD/layer/system/updates/prime-system-update" PRIME_TEST_ALLOW_NONROOT=1 \
    GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GTK_A11Y=none LANG=C.UTF-8 \
    timeout 60 xvfb-run -a -s "-screen 0 1440x1200x24" /usr/bin/python3 -B - "${1:-}" <<'PY'
import html, json, os, runpy, subprocess, sys, time, traceback
from pathlib import Path
from unittest.mock import patch
import gi
gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gtk, GLib

home = Path.home()
state = home / "state"
engine = os.environ["PRIME_UPDATES_ENGINE"]
save = Path(sys.argv[1]) if sys.argv[1] else None
if save:
    save.mkdir(parents=True, exist_ok=True)

def passed(label):
    print('  PASS ', label, flush=True)

def walk(widget):
    yield widget
    child = widget.get_first_child()
    while child:
        yield from walk(child)
        child = child.get_next_sibling()

def wait(until, seconds=5):
    ctx = GLib.MainContext.default()
    deadline = time.monotonic() + seconds
    while not until():
        assert time.monotonic() < deadline, "No GUI response"
        ctx.iteration(False)
        time.sleep(.005)

def capture(win, name):
    if not save:
        return
    deadline = time.monotonic() + .4
    wait(lambda: time.monotonic() > deadline)
    snap = Gtk.Snapshot()
    Gtk.WidgetPaintable.new(win).snapshot(snap, win.get_width(), win.get_height())
    node = snap.to_node()
    assert node
    win.get_renderer().render_texture(node, None).save_to_png(str(save / (name + ".png")))

subprocess.run(["prime-dock"], check=True)
assert "prime-settings" in (home / ".cache/nwg-dock-pinned").read_text().splitlines()
assert str(Path("layer/bin/prime-start").resolve()) in (home / "dock").read_text().splitlines()
desktop = (home / ".local/share/applications/prime-settings.desktop").read_text()
command = next(line[5:] for line in desktop.splitlines() if line.startswith("Exec="))
assert command == str(Path("layer/bin/prime-system-settings").resolve())
settings = runpy.run_path(command, run_name="PrimeUpdateUI")
scope = settings["gui"].__globals__
scope.update(UPDATE_STATE=state, UPDATE_ENGINE=engine)
passed("dock pins the Settings launcher and supplies Start")

def audit(win):
    def page():
        return win.content_view.get_content()
    def rows():
        return {html.unescape(w.get_title()): w for w in walk(page()) if isinstance(w, Adw.ActionRow)}
    def change(title, value):
        old = page()
        row = rows()[title]
        assert row.is_sensitive()
        if isinstance(row, Adw.SwitchRow):
            row.set_active(value)
        else:
            row.set_selected(value)
        wait(lambda: page() != old)

    win.set_default_size(1080, 930)
    card = next(w for w in walk(page()) if isinstance(w, Gtk.Button)
                and w.has_css_class("settings-home-card")
                and any(isinstance(t, Gtk.Label) and t.get_text() == "Updates" for t in walk(w)))
    card.emit("clicked")
    assert "Install updates" in rows(), rows().keys()
    passed("Settings home card opens Updates")
    win.show("home")
    win.list.emit("row-activated", win.rows["updates"])
    assert "Install updates" in rows()
    passed("sidebar opens Updates")
    for query in ("Update schedule", "Undo the last update", "Recovery", "System snapshots",
                  "Community apps", "AUR", "What's waiting", "Pause automatic updates"):
        win.show("home")
        win.search.set_text(query)
        win.search.emit("activate")
        assert win.content.get_title() == "Updates", query
        passed("search opens Updates for " + query)
    assert set(win.sections) == set(win.rows)
    assert sum(len(ids) for _,ids in settings["SIDEBAR_GROUPS"]) == len(win.rows)
    passed("each Settings page belongs to one sidebar group")
    for pid, targets in settings["ROW_TARGETS"].items():
        for title, aliases in targets.items():
            for phrase in (title, *aliases):
                q = settings["search_text"](phrase)
                assert settings["row_target"](pid, q) == title
                assert all(term in win.rows[pid].deep_words for term in q.split()), phrase
    passed("every indexed title and alias resolves in its page")
    for query, title in (("rollback", "Undo the last update"), ("AUR", "What's waiting"),
                         ("resume updates", "Pause automatic updates for 7 days"),
                         ("update window ends", "Update window ends"), ("system snapshots", "System snapshots")):
        win.search.set_text(query)
        win.search.emit("activate")
        row = rows()[title]
        assert win.search_target == row and row.has_css_class("settings-search-target"), query
        wait(lambda: win.get_focus() and (win.get_focus() == row or win.get_focus().is_ancestor(row)))
        assert not (state / "PAUSED").exists()
        passed("search focuses without activating " + title)
    capture(win, "schedule")
    win.search.set_text("")
    win.update_search()
    assert win.search_target is None and not row.has_css_class("settings-search-target")
    passed("clearing the query removes the old row highlight")
    win.show("updates")
    assert win.search_target is None
    assert sum(r.get_header() is not None for r in win.rows.values()) == 5
    capture(win, "grouped")
    passed("clearing search restores five headings and normal page navigation")
    for query, pid, title in (
        ("night shift", "display", "Night light"),
        ("focus mode", "notifications", "Focus"),
        ("mute microphone", "sound", "Mute microphone"),
        ("reduced motion", "accessibility", "Reduce motion"),
        ("cursor size", "accessibility", "Pointer size"),
        ("repeat delay", "keyboard", "Repeat delay"),
        ("sleep timer", "power", "Sleep after"),
        ("mouse speed", "mouse", "Pointer speed"),
        ("blur", "appearance", "Frosted blur"),
        ("default apps", "apps", "Web browser"),
    ):
        win.search.set_text(query)
        win.update_search()
        if query == "mouse speed":
            win.list.emit("row-activated", win.rows[pid])
        else:
            win.search.emit("activate")
        assert win.list.get_selected_row().pid == pid, query
        here = rows()
        # no microphone in this sandbox: search lands on the row that says so instead
        row = here[title] if title in here else here[{"Mute microphone": "No microphone found"}.get(title, title)]
        assert win.search_target == row, query
        wait(lambda: win.get_focus() and (win.get_focus() == row or win.get_focus().is_ancestor(row)))
        passed("exact control on " + pid + " for " + query)
    win.search.set_text("")
    win.update_search()
    win.show("updates")
    for i, policy in ((1, "ask"), (2, "security"), (3, "off"), (0, "automatic")):
        change("Install updates", i)
        assert subprocess.check_output(["prime-update-policy", "get"], text=True).strip() == policy
        assert rows()["Install updates"].get_selected() == i
        assert rows()["Update policy"].get_subtitle() == subprocess.check_output(
            ["prime-update-policy", "describe"], text=True).strip()
        passed("saved policy and description agree for " + policy)
    start, end = "Update window starts", "Update window ends"
    change(start, 23)
    change(end, 4)
    assert rows()[start].get_selected() == 23 and rows()[end].get_selected() == 4
    passed("overnight window saved and read back")
    change(end, 23)
    assert rows()[end].get_selected() == 4
    passed("equal hours rejected without losing prior value")
    (home / "deny").touch()
    change(start, 1)
    assert rows()[start].get_selected() == 23
    passed("declined authorization restores saved hour")
    pause = "Pause automatic updates for 7 days"
    change(pause, True)
    assert not rows()[pause].get_active()
    passed("declined pause leaves automation active")
    (home / "deny").unlink()
    change(pause, True)
    assert rows()[pause].get_active() and abs(int((state / "PAUSED").read_text()) - time.time() - 7*86400) < 10
    passed("seven-day pause persisted")
    change(pause, False)
    assert not rows()[pause].get_active() and not (state / "PAUSED").exists()
    passed("resume clears the pause")
    launches = []
    with patch.dict(scope, launch=lambda *argv: launches.append(argv)):
        for label, args in [("Update everything", ("prime-update",)), ("What's waiting", ("prime-update", "--check")),
                            ("Undo the last update", ("prime-update", "--undo")), ("System snapshots", ("prime-snapshots",))]:
            button = rows()[label].get_activatable_widget()
            assert button.is_sensitive()
            if label == "What's waiting":          # checking is safe, and says so
                assert button.get_label() == "Check for updates" and \
                    __import__("html").unescape(rows()[label].get_subtitle()) == "Checking won't install updates", rows()[label].get_subtitle()
            button.emit("clicked")
            assert launches.pop() == args
            passed("action dispatch for " + label)

    (state / "last-run.json").write_text(json.dumps(dict(mode="manual", status="ok", restart="yes", time=2147483647)))
    (state / "snapshot-last").write_text("42")
    original_sh = scope["sh"]
    def legacy(*args, **kw):
        response = original_sh(*args, **kw)
        if args[0] == engine:
            status = json.loads(response)
            status.pop("recovery")
            return json.dumps(status)
        return response
    for version, sh in [("current", original_sh), ("legacy", legacy)]:
        with patch.dict(scope, sh=sh):
            for kind, title in [("trial", "Updates paused for recovery"), ("required", "Updates paused for repair")]:
                marker = state / ("recovery-" + kind)
                marker.write_text("42")
                win.show("updates")
                assert title in rows() and pause not in rows() and "Restart recommended" not in rows()
                assert ("Update everything" in rows()) == (kind == "required")
                assert "Undo the last update" in rows()
                marker.unlink()
                with patch.object(type(win), "is_active", return_value=True):
                    win.refresh_updates()
                assert pause in rows()
                passed(version + " recovery hold overrides seven-day pause and restart advice for " + kind)
            win.show("updates")
            assert pause in rows() and "Restart recommended" in rows()
    with patch.dict(scope, UPDATE_ENGINE="/missing"):
        win.show("updates")
        assert pause not in rows() and "Update everything" in rows()
        passed("uninstalled service shows setup action without inactive scheduling controls")

errors = []
def exercise(app):
    try:
        audit(app.get_active_window())
    except Exception:
        traceback.print_exc()
        errors.append(True)
    finally:
        app.quit()
    return False

run = Adw.Application.run
def launch(app, args):
    GLib.timeout_add(300, exercise, app)
    return run(app, args)
with patch.object(Adw.Application, "run", launch):
    assert settings["gui"]() == 0
assert not errors

# Run the real panel, consume the task protocol and intercept action dispatch.
# Nothing launched by a result button can leave this process.
panel = runpy.run_path("layer/bin/prime-panel")
def check_panel(name, cmd, expected, button=None, action=None, *, blocked=False, trial_only=False):
    task = panel["Panel"](name, "", cmd)
    task.win.present()
    task.start()
    wait(lambda: not task.running)
    seen = " ".join(row.prime_name for row in task.row_list)
    assert expected in seen and task.counts["bad"] == int(blocked), seen
    if blocked:
        assert "Keep your current system" in seen and task.actions.get_first_child() is None, seen
    if trial_only:
        assert "Finish recovery" in seen and task.actions.get_first_child() is None, seen
    if button == "Try once":
        assert "Restart again to return" in seen and "kernel changed" in seen, seen
        passed("review explains changed-kernel trials before staging")
    if button:
        clicked = []
        with patch.dict(task.add_action.__globals__, detached=clicked.append):
            btn = next(w for w in walk(task.actions) if isinstance(w, Gtk.Button) and w.get_label() == button)
            btn.emit("clicked")
            assert len(clicked) == 1 and action in clicked[0][-1], clicked
    capture(task.win, name.lower().replace(" ", "-").replace("'", ""))
    task.win.destroy()
    passed(name + (" and action " + button if button else ""))

check_panel("What's waiting", ["prime-updates-count", "--list"], "sample-viewer", "Update everything", "prime-update")
check_panel("System snapshots", ["prime-snapshots"], "#42")
check_panel("Undo an update", ["prime-update", "--undo"], "snapshot #42", "Try once", "--stage 42")
(Path.home() / "kernel-changed").touch()
check_panel("Kernel mismatch", ["prime-update", "--undo"], "Snapshot #42 has different Linux kernels", blocked=True)
(Path.home() / "kernel-changed").unlink()
receipt = state / "recovery-trial"
record = ["@trial", "linux.conf", "menu", "a" * 64]
receipt.write_text(json.dumps(record + [True]))
check_panel("Trial system", ["prime-snapshots", "--pending"], "Check your files", "Keep this system", "--keep")
receipt.write_text(json.dumps(record + [False]))
check_panel("One-time trial", ["prime-snapshots", "--pending"], "one-time trial", trial_only=True)
check_panel("Unavailable Keep", ["prime-snapshots", "--keep"], "one-time trial", trial_only=True)
receipt.write_text(json.dumps(record))
check_panel("Earlier trial", ["prime-snapshots", "--pending"], "one-time trial", trial_only=True)
(home / "returned").touch()
check_panel("Returned system", ["prime-snapshots", "--pending"], "returned", "Finish recovery", "--cancel")
PY
