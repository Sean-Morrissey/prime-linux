#!/usr/bin/python3
"""A small systemd-logind for tests: org.freedesktop.login1 on the *session* bus
(Settings uses it with PRIME_LOGIN1_BUS=session). It answers HandleLidSwitch and
HandleLidSwitchExternalPower the way logind does after rereading its config: from
the drop-in prime-lid writes under $FAKE_LOGIN1_ROOT, read at every request, with
logind's defaults (suspend; plugged in follows on battery unless set)."""
import os
from gi.repository import Gio, GLib

ROOT = os.environ["FAKE_LOGIN1_ROOT"]
NAME, PATH, MANAGER = "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager"
XML = f"""<node><interface name="{MANAGER}">
 <property name="HandleLidSwitch" type="s" access="read"/>
 <property name="HandleLidSwitchExternalPower" type="s" access="read"/>
 <property name="HandleLidSwitchDocked" type="s" access="read"/>
</interface></node>"""


def config():
    got = {}
    folder = os.path.join(ROOT, "etc/systemd/logind.conf.d")
    for name in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
        for line in open(os.path.join(folder, name)):
            k, _, v = line.strip().partition("=")
            if v:
                got[k] = v
    bat = got.get("HandleLidSwitch", "suspend")
    return {"HandleLidSwitch": bat, "HandleLidSwitchExternalPower": got.get("HandleLidSwitchExternalPower", bat),
            "HandleLidSwitchDocked": got.get("HandleLidSwitchDocked", "ignore")}


def on_bus(conn, _name):
    info = Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0]
    conn.register_object(PATH, info, None, lambda _c, _s, _p, _i, prop: GLib.Variant("s", config()[prop]), None)


def on_name(_c, _n):
    print("ready", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, NAME, Gio.BusNameOwnerFlags.NONE, on_bus, on_name, lambda *_: os._exit(1))
GLib.MainLoop().run()
