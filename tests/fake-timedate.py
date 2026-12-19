#!/usr/bin/python3
"""A small timedated for tests. It owns org.freedesktop.timedate1 on the *session*
bus (run under dbus-run-session; Settings uses it with PRIME_TIMEDATE_BUS=session).
It keeps a clock the way systemd-timedated does — an offset from the real clock,
so this machine's time never changes — logs every call to $FAKE_TIMEDATE_LOG,
and answers the way polkit would through it, with timedated's own error names.

Test controls on /test (org.prime.FakeTimedate):
  Mode(s)      allow | deny | cancel — what the next changes get
  CanNTP(b)    whether an internet time service is installed
  Synced(b)    whether it has the exact time yet
  External(s)  change the zone from outside Settings, with the change signal
  Dump()       the state as JSON"""
import json
import os
import time
import zoneinfo
from gi.repository import Gio, GLib

LOG = os.environ.get("FAKE_TIMEDATE_LOG", "/dev/null")
NAME, PATH = "org.freedesktop.timedate1", "/org/freedesktop/timedate1"
XML = """<node>
<interface name="org.freedesktop.timedate1">
 <method name="SetTimezone"><arg type="s" direction="in"/><arg type="b" direction="in"/></method>
 <method name="SetNTP"><arg type="b" direction="in"/><arg type="b" direction="in"/></method>
 <method name="SetTime"><arg type="x" direction="in"/><arg type="b" direction="in"/><arg type="b" direction="in"/></method>
 <method name="ListTimezones"><arg type="as" direction="out"/></method>
 <property name="Timezone" type="s" access="read"/><property name="LocalRTC" type="b" access="read"/>
 <property name="CanNTP" type="b" access="read"/><property name="NTP" type="b" access="read"/>
 <property name="NTPSynchronized" type="b" access="read"/><property name="TimeUSec" type="t" access="read"/>
</interface>
<interface name="org.prime.FakeTimedate">
 <method name="Mode"><arg type="s" direction="in"/></method>
 <method name="CanNTP"><arg type="b" direction="in"/></method>
 <method name="Synced"><arg type="b" direction="in"/></method>
 <method name="External"><arg type="s" direction="in"/></method>
 <method name="Dump"><arg type="s" direction="out"/></method>
</interface>
</node>"""
IF = {i.name: i for i in Gio.DBusNodeInfo.new_for_xml(XML).interfaces}
st = {"Timezone": "America/Detroit", "LocalRTC": False, "CanNTP": True, "NTP": True, "NTPSynchronized": True}
offset = 0          # microseconds this fake clock runs ahead of the real one
mode = "allow"
bus = None


def log(*a):
    with open(LOG, "a") as f:
        f.write(" ".join(str(x) for x in a) + "\n")


def now_usec():
    return int(time.time() * 1_000_000) + offset


def changed(*names):
    bus.emit_signal(None, PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", (NAME, {n: GLib.Variant("b" if isinstance(st[n], bool) else "s", st[n])
                                                       for n in names}, [])))


def gate(inv, interactive, what):
    if not interactive:
        inv.return_dbus_error("org.freedesktop.DBus.Error.InteractiveAuthorizationRequired",
                              "Interactive authentication required.")
        log("needs-interactive", what)
        return False
    if mode == "deny":
        inv.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied", "Access denied")
        log("refused", what)
        return False
    if mode == "cancel":
        inv.return_dbus_error("org.freedesktop.DBus.Error.AccessDenied",
                              "Authentication request was dismissed")
        log("cancelled", what)
        return False
    return True


def on_get(_c, _s, _p, _i, prop):
    if prop == "TimeUSec":
        return GLib.Variant("t", now_usec())
    return GLib.Variant("b" if isinstance(st[prop], bool) else "s", st[prop])


def on_call(_c, _sender, _p, iface, method, params, inv):
    global mode, offset
    args = params.unpack()
    if iface == "org.prime.FakeTimedate":
        if method == "Mode":
            mode = args[0]
        elif method == "CanNTP":
            st["CanNTP"] = args[0]
            if not args[0]:
                st["NTP"] = False
            changed("CanNTP", "NTP")
        elif method == "Synced":
            st["NTPSynchronized"] = args[0]
            changed("NTPSynchronized")
        elif method == "External":
            st["Timezone"] = args[0]
            changed("Timezone")
        elif method == "Dump":
            inv.return_value(GLib.Variant("(s)", (json.dumps(dict(st, offset_usec=offset, now_usec=now_usec())),)))
            return
        inv.return_value(None)
        return
    log("call", method, *args)
    if method == "ListTimezones":
        inv.return_value(GLib.Variant("(as)", (sorted(zoneinfo.available_timezones()),)))
    elif method == "SetTimezone":
        zone, interactive = args
        if zone not in zoneinfo.available_timezones():
            inv.return_dbus_error("org.freedesktop.DBus.Error.InvalidArgs", f"Invalid or not installed time zone '{zone}'")
            return
        if not gate(inv, interactive, method):
            return
        st["Timezone"] = zone
        inv.return_value(None)
        changed("Timezone")
    elif method == "SetNTP":
        on, interactive = args
        if not st["CanNTP"]:
            inv.return_dbus_error("org.freedesktop.timedate1.NoNTPSupport", "NTP not supported")
            return
        if not gate(inv, interactive, method):
            return
        st["NTP"] = on
        inv.return_value(None)
        changed("NTP")
    elif method == "SetTime":
        usec, relative, interactive = args
        if st["NTP"]:
            inv.return_dbus_error("org.freedesktop.timedate1.AutomaticTimeSyncEnabled",
                                  "Automatic time synchronization is enabled")
            return
        if not gate(inv, interactive, method):
            return
        target = now_usec() + usec if relative else usec
        offset = target - int(time.time() * 1_000_000)
        inv.return_value(None)


def acquired(conn, _name):
    global bus
    bus = conn
    conn.register_object(PATH, IF[NAME], on_call, on_get, None)
    conn.register_object("/test", IF["org.prime.FakeTimedate"], on_call, None, None)
    print("ready", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, NAME, Gio.BusNameOwnerFlags.NONE, None, acquired, None)
GLib.MainLoop().run()
