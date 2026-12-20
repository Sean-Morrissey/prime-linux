#!/usr/bin/env bash
# Exercise the real GTK buttons on an isolated display. No action is executed.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME=$T XDG_RUNTIME_DIR=$T/run XDG_STATE_HOME=$T/state XDG_CONFIG_HOME=$T/config XDG_CACHE_HOME=$T/cache XDG_DATA_HOME=$T/data
mkdir -m700 "$XDG_RUNTIME_DIR"
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS
GDK_BACKEND=x11 GSK_RENDERER=cairo GSETTINGS_BACKEND=memory timeout 30 xvfb-run -a python3 -B - <<'PY'
from contextlib import redirect_stdout
from io import StringIO
import runpy

panel = runpy.run_path('layer/bin/prime-panel')
Gtk, GLib = panel['Gtk'], panel['GLib']
assert panel['has_display']()


def walk(parent):
    yield parent
    child = parent.get_first_child()
    while child:
        yield from walk(child)
        child = child.get_next_sibling()


def pick(label, expected):
    focus = []
    def click():
        win = next(w for w in Gtk.Window.list_toplevels() if w.get_visible())
        buttons = {b.get_label(): b for b in walk(win) if isinstance(b, Gtk.Button)}
        focus.append(win.get_focus() == buttons['Cancel'])
        if label == 'Close':
            win.close()
        else:
            buttons[label].emit('clicked')
        return False

    output = StringIO()
    GLib.timeout_add(130, click)
    with redirect_stdout(output):
        code = panel['choose']('Power', 'Choose what happens to this session.', choices)
    assert focus == [True], focus
    assert (code, output.getvalue().strip()) == expected
    print('  PASS  chooser default focus and result for', label)


choices = ['Lock', 'Sleep', 'Restart', 'Shut down', 'Log out']
for i, name in enumerate(choices):
    pick(name, (0, str(i)))
pick('Cancel', (1, ''))
pick('Close', (1, ''))
choices = ['Update community apps']
pick('Cancel', (1, ''))
pick(choices[0], (0, '0'))
for cmd, protected in [(['prime-snapshots', '--stage', '6'], True), (['prime-snapshots', '--keep'], True), (['prime-update'], True), (['install.sh'], True),
                       (['prime-update', '--check'], False), (['prime-update', '--undo'], False)]:
    task = panel['Panel']('Test', '', cmd)
    assert task.protected is protected
    task.win.destroy()
    print('  PASS  stop policy for', *cmd)
PY
