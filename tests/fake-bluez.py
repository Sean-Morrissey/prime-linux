#!/usr/bin/python3
"""A small BlueZ for tests: owns org.bluez on the *session* bus (run under
dbus-run-session; Settings uses it with PRIME_BLUEZ_BUS=session). It keeps state
like bluetoothd does, calls the registered pairing agent the way bluetoothd does,
and logs every call to $FAKE_BLUEZ_LOG. Device names are made up.

Nearby devices appear when discovery starts. Their pairing behaviour:
  confirm  asks the agent to confirm 123456       display  shows passkey 654321, then pairs
  pin      asks the agent for a PIN (0000)        refuse   AuthenticationRejected
  timeout  AuthenticationTimeout                  slow     waits until CancelPairing
Test controls on /test (org.prime.FakeBluez): Mode(s) with on, off-blocked, no-adapter, quit."""
import os
import sys
import gi
from gi.repository import Gio, GLib

LOG = os.environ.get("FAKE_BLUEZ_LOG", "/dev/null")
A = "/org/bluez/hci0"
XML = """<node>
<interface name="org.freedesktop.DBus.ObjectManager"><method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method>
 <signal name="InterfacesAdded"><arg type="o"/><arg type="a{sa{sv}}"/></signal><signal name="InterfacesRemoved"><arg type="o"/><arg type="as"/></signal></interface>
<interface name="org.bluez.AgentManager1"><method name="RegisterAgent"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
 <method name="UnregisterAgent"><arg type="o" direction="in"/></method><method name="RequestDefaultAgent"><arg type="o" direction="in"/></method></interface>
<interface name="org.bluez.Adapter1"><method name="StartDiscovery"/><method name="StopDiscovery"/><method name="RemoveDevice"><arg type="o" direction="in"/></method>
 <property name="Address" type="s" access="read"/><property name="Powered" type="b" access="readwrite"/>
 <property name="PowerState" type="s" access="read"/><property name="Discovering" type="b" access="read"/></interface>
<interface name="org.bluez.Device1"><method name="Pair"/><method name="CancelPairing"/><method name="Connect"/><method name="Disconnect"/>
 <property name="Address" type="s" access="read"/><property name="Name" type="s" access="read"/><property name="Alias" type="s" access="read"/>
 <property name="Icon" type="s" access="read"/><property name="Paired" type="b" access="read"/><property name="Connected" type="b" access="read"/>
 <property name="Trusted" type="b" access="readwrite"/><property name="RSSI" type="n" access="read"/><property name="Adapter" type="o" access="read"/></interface>
<interface name="org.prime.FakeBluez"><method name="Mode"><arg type="s" direction="in"/></method></interface>
</node>"""
NODE = Gio.DBusNodeInfo.new_for_xml(XML)
IF = {i.name: i for i in NODE.interfaces}
TYPES = {"Address": "s", "Name": "s", "Alias": "s", "Icon": "s", "Paired": "b", "Connected": "b", "Trusted": "b",
         "RSSI": "n", "Adapter": "o", "Powered": "b", "PowerState": "s", "Discovering": "b"}

bus = None
adapter = {"Address": "00:00:5E:00:53:00", "Powered": True, "PowerState": "on", "Discovering": False}
devices = {}          # path -> props (+ "_how")
regs = {}             # path -> registration ids
agent = None          # (sender, path)
pending = {}          # device path -> {"inv": Pair invocation, "agent": bool}
mode = "on"

PAIRED = [("Example Mouse", "input-mouse", "00:00:5E:00:53:01", True)]
NEARBY = [("Example Headphones", "audio-headphones", "00:00:5E:00:53:11", "confirm", -50),
          ("Example Keyboard", "input-keyboard", "00:00:5E:00:53:12", "display", -58),
          ("Example Speaker", "audio-card", "00:00:5E:00:53:13", "pin", -62),
          ("Example Phone", "phone", "00:00:5E:00:53:14", "refuse", -70),
          ("Example Watch", "", "00:00:5E:00:53:15", "timeout", -80),
          ("Example Slow", "audio-headset", "00:00:5E:00:53:16", "slow", -66),
          ("Example Mismatch", "audio-headset", "00:00:5E:00:53:17", "confirm", -72),
          ("", "", "00:00:5E:00:53:18", "confirm", -40)]          # no name: Settings doesn't list it


def log(*a):
    with open(LOG, "a") as f:
        f.write(" ".join(str(x) for x in a) + "\n")


def var(k, v):
    return GLib.Variant(TYPES[k], v)


def props_of(path):
    if path == A:
        return {k: var(k, v) for k, v in adapter.items()}
    return {k: var(k, v) for k, v in devices[path].items() if not k.startswith("_")}


def changed(path, iface, **kv):
    target = adapter if path == A else devices[path]
    target.update(kv)
    bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                    GLib.Variant("(sa{sv}as)", (iface, {k: var(k, v) for k, v in kv.items()}, [])))


def add_device(name, icon, addr, how, rssi, paired=False):
    path = f"{A}/dev_{addr.replace(':', '_')}"
    if path in devices:
        return
    devices[path] = {"Address": addr, "Name": name or addr.replace(":", "-"), "Alias": name or addr.replace(":", "-"),
                     "Icon": icon, "Paired": paired, "Connected": paired, "Trusted": paired, "RSSI": rssi,
                     "Adapter": A, "_how": how}
    regs[path] = bus.register_object(path, IF["org.bluez.Device1"], method, get_prop, set_prop)
    bus.emit_signal(None, "/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded",
                    GLib.Variant("(oa{sa{sv}})", (path, {"org.bluez.Device1": props_of(path)})))


def remove_device(path):
    bus.unregister_object(regs.pop(path))
    del devices[path]
    bus.emit_signal(None, "/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved",
                    GLib.Variant("(oas)", (path, ["org.bluez.Device1"])))


def err(inv, name, text=""):
    inv.return_dbus_error("org.bluez.Error." + name, text or name)


def ask_agent(dev, method, args, reply_type, done):
    """Call the registered agent like bluetoothd: done(ok, value)."""
    if agent is None:
        done(False, None)
        return

    def back(c, res):
        try:
            r = c.call_finish(res)
            done(True, r.unpack() if r is not None else None)
        except GLib.Error as e:
            log("agent said no:", Gio.DBusError.get_remote_error(e))
            done(False, None)
    log("agent", method, dev)
    bus.call(agent[0], agent[1], "org.bluez.Agent1", method, args,
             GLib.VariantType(reply_type) if reply_type else None, Gio.DBusCallFlags.NONE, 120000, None, back)


def finish_pair(path, ok, failure="AuthenticationFailed"):
    p = pending.pop(path, None)
    if p is None:
        return
    if ok:
        changed(path, "org.bluez.Device1", Paired=True)
        p["inv"].return_value(None)
    else:
        err(p["inv"], failure)


def method(conn, sender, path, iface, name, params, inv):
    global agent, mode
    args = params.unpack()
    log(iface.rsplit(".", 1)[-1], name, path, *[a for a in args if not isinstance(a, dict)])
    if iface == "org.freedesktop.DBus.ObjectManager":
        objs = {}
        if mode != "no-adapter":
            objs[A] = {"org.bluez.Adapter1": props_of(A)}
            for p in devices:
                objs[p] = {"org.bluez.Device1": props_of(p)}
        return inv.return_value(GLib.Variant("(a{oa{sa{sv}}})", (objs,)))
    if iface == "org.bluez.AgentManager1":
        if name == "RegisterAgent":
            agent = (sender, args[0])
        elif name == "UnregisterAgent":
            agent = None
        return inv.return_value(None)
    if iface == "org.prime.FakeBluez":
        mode = args[0]
        inv.return_value(None)
        if mode == "quit":
            GLib.timeout_add(50, lambda: sys.exit(0))
        elif mode in ("on", "off-blocked"):
            changed(A, "org.bluez.Adapter1", PowerState=mode, Powered=(mode == "on"))
        return None
    if iface == "org.bluez.Adapter1":
        if name == "StartDiscovery":
            if not adapter["Powered"]:
                return err(inv, "NotReady")
            changed(A, iface, Discovering=True)
            for i, n in enumerate(NEARBY):
                GLib.timeout_add(150 + 50 * i, lambda n=n: (add_device(*n), False)[1])
        elif name == "StopDiscovery":
            changed(A, iface, Discovering=False)
        elif name == "RemoveDevice":
            remove_device(args[0])
        return inv.return_value(None)
    d = devices[path]
    if name == "Connect":
        if not d["Paired"]:
            return err(inv, "Failed", "br-connection-profile-unavailable")
        changed(path, iface, Connected=True)
        return inv.return_value(None)
    if name == "Disconnect":
        changed(path, iface, Connected=False)
        return inv.return_value(None)
    if name == "CancelPairing":
        p = pending.pop(path, None)
        if p is not None:
            if p.get("agent"):
                ask_agent(path, "Cancel", None, None, lambda *_a: None)
            err(p["inv"], "AuthenticationCanceled")
        return inv.return_value(None)
    if name == "Pair":
        if d["Paired"]:
            return err(inv, "AlreadyExists")
        pending[path] = {"inv": inv}
        how = d["_how"]
        if how == "refuse":
            GLib.timeout_add(300, lambda: (finish_pair(path, False, "AuthenticationRejected"), False)[1])
        elif how == "timeout":
            GLib.timeout_add(800, lambda: (finish_pair(path, False, "AuthenticationTimeout"), False)[1])
        elif how == "slow":
            pending[path]["agent"] = True
        elif how == "confirm":
            pending[path]["agent"] = True
            ask_agent(path, "RequestConfirmation", GLib.Variant("(ou)", (path, 123456)), None,
                      lambda ok, _v: finish_pair(path, ok))
        elif how == "pin":
            pending[path]["agent"] = True
            ask_agent(path, "RequestPinCode", GLib.Variant("(o)", (path,)), "(s)",
                      lambda ok, v: finish_pair(path, ok and v == ("0000",)))
        elif how == "display":
            pending[path]["agent"] = True
            ask_agent(path, "DisplayPasskey", GLib.Variant("(ouq)", (path, 654321, 0)), None,
                      lambda ok, _v: GLib.timeout_add(1200, lambda: (finish_pair(path, ok), False)[1]))
        return None


def get_prop(conn, sender, path, iface, prop):
    return props_of(path)[prop]


def set_prop(conn, sender, path, iface, prop, value):
    v = value.unpack()
    log("Set", prop, v, path)
    if path == A and prop == "Powered":
        if adapter["PowerState"] == "off-blocked":
            return False
        changed(A, iface, Powered=v, PowerState="on" if v else "off")
        if not v:
            changed(A, iface, Discovering=False)
            for p, d in devices.items():
                if d["Connected"]:
                    changed(p, "org.bluez.Device1", Connected=False)
        return True
    if prop == "Trusted":
        changed(path, iface, Trusted=v)
        return True
    return False


def acquired(conn, _name):
    global bus
    bus = conn
    bus.register_object("/", IF["org.freedesktop.DBus.ObjectManager"], method, None, None)
    bus.register_object("/org/bluez", IF["org.bluez.AgentManager1"], method, None, None)
    bus.register_object(A, IF["org.bluez.Adapter1"], method, get_prop, set_prop)
    bus.register_object("/test", IF["org.prime.FakeBluez"], method, None, None)
    for n, icon, addr, conn_ in PAIRED:
        add_device(n, icon, addr, "confirm", -55, paired=True)
    log("ready")


def ready(_conn, _name):
    print("fake bluez ready", flush=True)


Gio.bus_own_name(Gio.BusType.SESSION, "org.bluez", Gio.BusNameOwnerFlags.NONE, acquired, ready, lambda *_a: sys.exit(1))
GLib.MainLoop().run()
