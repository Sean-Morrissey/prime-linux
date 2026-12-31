"""Resolve a completed window move against Waybar, outside Hyprland's input loop."""

import json
from pathlib import Path
import re
import subprocess


def contains(box, x, y):
    return (box["x"] <= x < box["x"] + box["w"] and
            box["y"] <= y < box["y"] + box["h"])


def accessible_target(pid, width, height, x, y):
    """Stock Waybar. Use window-relative coordinates (Wayland has no global GTK origin)."""
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, Gio, GLib

    # libatspi can abort on initialization without an accessibility bus.
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        bus.call_sync("org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus", "GetAddress",
                      None, None, Gio.DBusCallFlags.NONE, 500, None)
    except GLib.Error:
        return None

    def hit(node, depth):
        if depth > 10:
            return None
        r = node.get_extents(Atspi.CoordType.WINDOW)
        if not (r.x <= x < r.x + r.width and r.y <= y < r.y + r.height):
            return None
        if node.get_role() == Atspi.Role.PUSH_BUTTON:
            name = node.get_name()
            # A numbered button in a row of workspace buttons, never a tray count.
            siblings = {c.get_name() for c in node.get_parent()
                        if c.get_role() == Atspi.Role.PUSH_BUTTON}
            if {"1", "2", "3", "4", "5"} <= siblings:
                return name
        for child in node:
            found = hit(child, depth + 1)
            if found:
                return found
        return None

    Atspi.set_timeout(350, 500)
    for app in Atspi.get_desktop(0):
        if app.get_process_id() != pid:
            continue
        # Same-size outputs are safe only when their buttons agree.
        matches = set()
        for frame in app:
            r = frame.get_extents(Atspi.CoordType.WINDOW)
            if (r.width, r.height) == (width, height):
                matches.add(hit(frame, 0))
        if len(matches) == 1:
            return matches.pop()
    return None


def target(run, output, bar, x, y):
    x, y = x - bar["x"], y - bar["y"]
    safe = re.sub(r"[^a-zA-Z0-9_-]", "_", output)
    path = Path(run) / f"workspaces-geom-{safe}.json"
    # The patched Waybar publishes exact per-output allocations. Ignore files
    # left behind by a previous bar after a restart or a switch to stock Waybar.
    try:
        if path.stat().st_mtime_ns >= Path(f"/proc/{bar['pid']}").stat().st_ctime_ns:
            geom = json.loads(path.read_text())
            if geom["output"] == output and geom["bar_h"] == bar["h"]:
                for b in geom["buttons"]:
                    if contains(b, x, y):
                        return b.get("ws") or b.get("addr")
                return None
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return accessible_target(bar["pid"], bar["w"], bar["h"], x, y)


def drop(run, x, y, address, stable_id):
    if not re.fullmatch(r"0x[0-9a-f]+", address) or not re.fullmatch(r"[0-9a-f]+", stable_id):
        return 2
    try:
        layers = json.loads(subprocess.check_output(["hyprctl", "-j", "layers"], timeout=1))
        for output, monitor in layers.items():
            for level in monitor["levels"].values():
                for bar in level:
                    if (bar["namespace"] != "waybar" or bar["w"] <= bar["h"]
                            or bar.get("alpha", 1) <= 0 or not contains(bar, int(x), int(y))):
                        continue
                    ws = target(run, output, bar, int(x), int(y))
                    if not isinstance(ws, str) or not re.fullmatch(r"[1-9][0-9]{0,8}", ws):
                        return 0
                    # The window can close or lose focus while GTK responds.
                    # Check both IDs and dispatch in the same compositor turn.
                    code = (f'local w=hl.get_window("address:{address}"); '
                            f'if w and w.mapped and not w.pinned and w.stable_id=="{stable_id}" '
                            f'and w.workspace and w.workspace.id~={ws} then '
                            f'hl.dispatch(hl.dsp.window.move({{window="address:{address}",'
                            f'workspace="{ws}",follow=true}})) end')
                    return subprocess.run(["hyprctl", "eval", code], timeout=1).returncode
    except (ImportError, OSError, ValueError, TypeError, KeyError, subprocess.SubprocessError):
        return 1
    return 0
