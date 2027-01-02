"""One MPRIS subscription per desktop, with one output pipe per Waybar control.

The first item listens. Other items receive snapshots only and take over if
the listener exits. No service, files, session-bus changes or saved song history.
"""
import errno
import hashlib
import json
import os
import selectors
import socket
import struct
import sys
import time

PARTS = ("prev", "transport", "next", "title")
LIMIT = 32768
EMPTY = {part: {"text": "", "class": "stopped", "tooltip": ""} for part in PARTS}


def same_user(sock):
    # Linux abstract sockets have no filesystem permissions. Check BOTH ends.
    cred = sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, struct.calcsize("iII"))
    return struct.unpack("iII", cred)[1] == os.geteuid()


class MediaStream:
    def __init__(self, part):
        self.part = part
        self.last = None
        self.packet = None
        self.listener = None
        self.clients = set()

    def display(self, data):
        item = data[self.part]
        if item != self.last:
            print(json.dumps(item, ensure_ascii=False), flush=True)
            self.last = item

    def join(self, selector):
        """Follow until elected, or run independently if sharing is unavailable."""
        identity = [str(os.geteuid()), *(os.getenv(k, "") for k in (
            "XDG_RUNTIME_DIR", "WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "DBUS_SESSION_BUS_ADDRESS"))]
        name = b"\0prime-media-1-" + hashlib.sha256(os.fsencode("\0".join(identity))).digest()
        failures = 0
        while failures < 4:
            try:
                sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            except OSError:
                return
            try:
                try:
                    sock.bind(name)
                except OSError as exc:
                    if exc.errno != errno.EADDRINUSE:
                        return
                else:
                    sock.listen(16)
                    sock.setblocking(False)
                    selector.register(sock, selectors.EVENT_READ, self)
                    self.listener = sock
                    return
                sock.settimeout(2)
                sock.connect(name)
                if not same_user(sock):
                    return
                sock.settimeout(85)
                with sock.makefile("rb") as reader:
                    while packet := reader.readline(LIMIT + 1):
                        if len(packet) > LIMIT or not packet.endswith(b"\n"):
                            return
                        self.display(json.loads(packet))
                        failures = 0
            except (OSError, ValueError, KeyError, TypeError, RecursionError):
                pass
            finally:
                if self.listener is not sock:
                    sock.close()
            failures += 1
            time.sleep(.05 * failures)

    def drop(self, selector, client):
        selector.unregister(client)
        self.clients.remove(client)
        client.close()

    def send(self, selector, client):
        try:
            client.sendall(self.packet, socket.MSG_NOSIGNAL)
        except OSError:  # backpressure on one paused bar must not delay another
            self.drop(selector, client)

    def ready(self, selector, sock):
        if sock is not self.listener:
            # Subscribers never send. Readability means disconnect or unwanted input.
            self.drop(selector, sock)
            return
        try:
            client, _ = sock.accept()
        except OSError:
            return
        if len(self.clients) >= 32 or not same_user(client):
            client.close()
            return
        client.setblocking(False)
        selector.register(client, selectors.EVENT_READ, self)
        self.clients.add(client)
        if self.packet:
            self.send(selector, client)

    def publish(self, selector, line):
        try:
            data = json.loads(line) if len(line) < LIMIT else EMPTY
            if not isinstance(data, dict) or any(not isinstance(data.get(k), dict) for k in PARTS):
                data = EMPTY
        except (ValueError, RecursionError):
            data = EMPTY
        self.display(data)
        # Repeat even unchanged snapshots to distinguish a quiet player from a stuck helper.
        self.packet = (json.dumps(data, ensure_ascii=False) + "\n").encode()
        for client in self.clients.copy():
            self.send(selector, client)
        return data["title"].get("class") == "playing"

    def close(self):
        if self.listener:
            self.listener.close()
        for client in self.clients:
            client.close()
