#!/usr/bin/python3
"""A small AccountsService for tests. It owns org.freedesktop.Accounts and
org.freedesktop.login1 on the *session* bus (run under dbus-run-session;
Settings uses it with PRIME_ACCOUNTS_BUS=session). It keeps state the way
accounts-daemon does, logs every call to $FAKE_ACCOUNTS_LOG (never a password
hash), and answers the way polkit would through it.

Test controls on /test (org.prime.FakeAccounts):
  Mode(s)    allow | deny | cancel | down — what the next changes get
  SignIn(s)  mark an account as having a session open
  Dump()     the state as JSON, password hashes included, for checking
Names are made up."""
import json
import os
import gi
from gi.repository import Gio, GLib

LOG = os.environ.get("FAKE_ACCOUNTS_LOG", "/dev/null")
ME = os.environ.get("USER", "tester")
XML = """<node>
<interface name="org.freedesktop.Accounts">
 <method name="ListCachedUsers"><arg type="ao" direction="out"/></method>
 <method name="FindUserByName"><arg type="s" direction="in"/><arg type="o" direction="out"/></method>
 <method name="CreateUser"><arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="i" direction="in"/><arg type="o" direction="out"/></method>
 <method name="DeleteUser"><arg type="x" direction="in"/><arg type="b" direction="in"/></method>
</interface>
<interface name="org.freedesktop.Accounts.User">
 <method name="SetAccountType"><arg type="i" direction="in"/></method>
 <method name="SetPassword"><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
 <property name="UserName" type="s" access="read"/><property name="RealName" type="s" access="read"/>
 <property name="AccountType" type="i" access="read"/><property name="Uid" type="t" access="read"/>
 <property name="SystemAccount" type="b" access="read"/><property name="LocalAccount" type="b" access="read"/>
 <property name="Locked" type="b" access="read"/>
</interface>
<interface name="org.freedesktop.login1.Manager">
 <method name="ListUsers"><arg type="a(uso)" direction="out"/></method>
</interface>
<interface name="org.prime.FakeAccounts">
 <method name="Mode"><arg type="s" direction="in"/></method>
 <method name="SignIn"><arg type="s" direction="in"/></method>
 <method name="Dump"><arg type="s" direction="out"/></method>
</interface>
</node>"""
NODE = Gio.DBusNodeInfo.new_for_xml(XML)
IF = {i.name: i for i in NODE.interfaces}
TYPES = {"UserName": "s", "RealName": "s", "AccountType": "i", "Uid": "t",
         "SystemAccount": "b", "LocalAccount": "b", "Locked": "b"}

bus = None
mode = "allow"
users = {}            # uid -> props (+ "_hash", "_home")
homes = set()         # home folders that still exist
signed = {ME}
regs = {}


def log(*a):
    with open(LOG, "a") as f:
        f.write(" ".join(str(x) for x in a) + "\n")


def shown(a):
    """Every argument is logged, except that a crypt hash is replaced by a marker:
    a password sent in plain text would therefore show up in the log."""
    return "<sha512-crypt>" if isinstance(a, str) and a.startswith("$6$") else a


def path(uid):
    return f"/org/freedesktop/Accounts/User{uid}"


def add(name, real, admin, uid=None):
    uid = uid or (max(users) + 1 if users else 1000)
    users[uid] = {"UserName": name, "RealName": real, "AccountType": 1 if admin else 0, "Uid": uid,
                  "SystemAccount": False, "LocalAccount": True, "Locked": False, "_hash": "!"}
    homes.add(name)
    regs[uid] = [bus.register_object(path(uid), IF[i], on_call, on_get, None)
                 for i in ("org.freedesktop.Accounts.User",)]
    return uid


def gate(inv, what):
    """polkit's answer, through accounts-daemon."""
    if mode == "deny":
        inv.return_dbus_error("org.freedesktop.Accounts.Error.PermissionDenied", "Not authorized")
        log("refused", what)
        return False
    if mode == "cancel":
        inv.return_dbus_error("org.freedesktop.Accounts.Error.PermissionDenied",
                              "Not authorized: Authentication request was dismissed")
        log("cancelled", what)
        return False
    return True


def by_path(p):
    return next((u for u in users if path(u) == p), None)


def on_get(_c, _s, p, _i, prop):
    uid = by_path(p)
    return GLib.Variant(TYPES[prop], users[uid][prop]) if uid is not None else None


def on_call(_c, sender, p, iface, method, params, inv):
    global mode
    args = params.unpack()
    if iface == "org.prime.FakeAccounts":
        if method == "Mode":
            mode = args[0]
            log("mode", mode)
        elif method == "SignIn":
            signed.add(args[0])
        elif method == "Dump":
            inv.return_value(GLib.Variant("(s)", (json.dumps({
                "users": {u["UserName"]: {k: v for k, v in u.items()} for u in users.values()},
                "homes": sorted(homes), "signed_in": sorted(signed)}),)))
            return
        inv.return_value(None)
        return
    if mode == "down" and iface != "org.prime.FakeAccounts":
        inv.return_dbus_error("org.freedesktop.DBus.Error.ServiceUnknown", "The name is not activatable")
        return
    if iface == "org.freedesktop.login1.Manager":
        inv.return_value(GLib.Variant("(a(uso))", ([(u["Uid"], u["UserName"], "/org/freedesktop/login1/user/_" + str(u["Uid"]))
                                                    for u in users.values() if u["UserName"] in signed],)))
        return
    if iface == "org.freedesktop.Accounts":
        log("call", method, *map(shown, args))
        if method == "ListCachedUsers":
            inv.return_value(GLib.Variant("(ao)", ([path(u) for u in sorted(users)],)))
        elif method == "FindUserByName":
            uid = next((u for u, d in users.items() if d["UserName"] == args[0]), None)
            if uid is None:
                inv.return_dbus_error("org.freedesktop.Accounts.Error.Failed", "Failed to look up user")
            else:
                inv.return_value(GLib.Variant("(o)", (path(uid),)))
        elif method == "CreateUser":
            name, real, kind = args
            if not gate(inv, "create"):
                return
            if any(d["UserName"] == name for d in users.values()):
                inv.return_dbus_error("org.freedesktop.Accounts.Error.UserExists", f"A user with name '{name}' already exists")
                return
            uid = add(name, real, kind == 1)
            inv.return_value(GLib.Variant("(o)", (path(uid),)))
        elif method == "DeleteUser":
            uid, remove_files = args
            if not gate(inv, "delete"):
                return
            if uid not in users:
                inv.return_dbus_error("org.freedesktop.Accounts.Error.UserDoesNotExist", "No user with uid")
                return
            name = users[uid]["UserName"]
            for r in regs.pop(uid, []):
                bus.unregister_object(r)
            del users[uid]
            if remove_files:
                homes.discard(name)
            inv.return_value(None)
        return
    uid = by_path(p)
    if iface == "org.freedesktop.Accounts.User" and uid is not None:
        log("call", method, users[uid]["UserName"], *map(shown, args))
        if not gate(inv, method):
            return
        if method == "SetAccountType":
            users[uid]["AccountType"] = int(args[0])
        elif method == "SetPassword":
            users[uid]["_hash"] = args[0]
        bus.emit_signal(None, p, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        GLib.Variant("(sa{sv}as)", ("org.freedesktop.Accounts.User", {}, [])))
        inv.return_value(None)


def acquired(conn, name):
    global bus
    bus = conn
    if name == "org.freedesktop.Accounts":
        conn.register_object("/org/freedesktop/Accounts", IF["org.freedesktop.Accounts"], on_call, None, None)
        conn.register_object("/test", IF["org.prime.FakeAccounts"], on_call, None, None)
        add(ME, "Example Owner", True, 1000)
        add("robin", "Robin Example", False, 1001)
        print("ready", flush=True)
    else:
        conn.register_object("/org/freedesktop/login1", IF["org.freedesktop.login1.Manager"], on_call, None, None)


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.login1", Gio.BusNameOwnerFlags.NONE, None, acquired, None)
Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.Accounts", Gio.BusNameOwnerFlags.NONE, None, acquired, None)
GLib.MainLoop().run()
