"""Exercise the real Waybar command lines and simulate player events in a private runtime."""
import json
import os
from pathlib import Path
import re
import select
import shlex
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

LAYER = Path(__file__).resolve().parents[1] / "layer"
sys.path.insert(0, str(LAYER / "lib"))
import prime_media_stream as stream


class Media(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.env = dict(HOME=str(self.root), XDG_RUNTIME_DIR=str(self.root), LANG="C.UTF-8",
                        PATH=f"{self.root}:/usr/bin:/bin", PYTHONDONTWRITEBYTECODE="1")
        tool = self.root / "playerctl"
        tool.write_text(r"""#!/bin/sh
cd "$HOME" || exit 1
case "$1" in
    --all-players)
        echo "$PPID" >> followers
        exec 3<>events
        while read -r line <&3; do echo "$line"; done ;;
    -l) echo list >> calls; cat players ;;
    -p)
        echo "$2 $3" >> calls
        case "$3" in
            status) cat "$2" ;;
            metadata) printf '%s\037%s\037%s\037\037100\037200\037%s' "$(cat "$2")" 'Track <1>' 'A & B' "$2" ;;
        esac ;;
esac
""")
        tool.chmod(0o755)
        os.mkfifo(self.root / "events")
        self.events = os.open(self.root / "events", os.O_RDWR | os.O_NONBLOCK)
        self.addCleanup(os.close, self.events)
        self.write("players", "spotify\n")
        self.write("spotify", "Playing")
        self.procs = {}
        self.addCleanup(self.cleanup)

    def cleanup(self):
        for proc in self.procs.values():
            proc.terminate()
        for proc in self.procs.values():
            proc.wait(4)
            proc.stdout.close()
            proc.stderr.close()

    def write(self, name, value):
        (self.root / name).write_text(value)

    def spawn(self, module, *, restricted=False):
        raw = (LAYER / "default/waybar/config.jsonc").read_text()
        cfg = json.loads(re.sub(r"^\s*//.*$", "", raw, flags=re.M))
        command = cfg["custom/media" + module]["exec"]
        argv = [s.replace("~/.local/share/prime-linux/layer", str(LAYER)) for s in shlex.split(command)]
        if restricted:
            argv = [sys.executable, "-c", "import runpy,socket,sys; from unittest.mock import patch; "
                    "patch.object(socket.socket,'bind',side_effect=PermissionError()).start(); "
                    "sys.argv.pop(0); runpy.run_path(sys.argv[0],run_name='__main__')", *argv]
        p = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env)
        self.procs[module] = p
        return p

    def read(self, proc):
        self.assertTrue(select.select([proc.stdout], [], [], 6)[0], "No bar update")
        line = proc.stdout.readline()
        self.assertTrue(line, proc.stderr.read() if not line else "")
        return json.loads(line)

    def test_shared(self):
        first = self.spawn("")
        self.assertIn("Track &lt;1&gt;", self.read(first)["text"])
        for control in ("Play", "Next", "Prev"):
            self.spawn(control)
        for control in ("Play", "Next", "Prev"):
            self.assertTrue(self.read(self.procs[control])["text"])
        self.assertEqual((self.root / "followers").read_text().splitlines(), [str(first.pid)])
        self.assertEqual((self.root / "calls").read_text().splitlines(),
                         ["list", "spotify status", "spotify metadata"])
        self.write("spotify", "Paused")
        os.write(self.events, b"change\n" * 5)
        self.assertEqual(self.read(first)["class"], "paused")
        self.assertEqual(self.read(self.procs["Play"])["class"], "paused")
        self.assertEqual((self.root / "calls").read_text().count("list"), 2)
        first.terminate()
        first.wait(3)
        for _ in range(50):
            if len((self.root / "followers").read_text().splitlines()) >= 2:
                break
            time.sleep(.05)
        self.assertEqual(len((self.root / "followers").read_text().splitlines()), 2)
        self.write("players", "")
        os.write(self.events, b"exit\n")
        for control in ("Play", "Next", "Prev"):
            self.assertEqual(self.read(self.procs[control])["text"], "")
        self.assertFalse([f for f in self.root.iterdir() if f.is_socket()])

    def test_player_selection(self):
        self.write("players", "playerctld\nspotify\nfirefox\n")
        self.write("spotify", "Paused")
        self.write("firefox", "Playing")
        def media(*args):
            return json.loads(subprocess.check_output([LAYER / "bin/prime-media", *args], env=self.env))
        self.assertIn("firefox", media("snapshot")["title"]["tooltip"])
        self.write("spotify", "Playing")
        self.assertIn("spotify", media()["tooltip"])
        self.assertEqual(media("transport")["class"], "playing")
        self.assertNotIn("playerctld", (self.root / "calls").read_text())
        self.write("players", "playerctld\n")
        self.write("playerctld", "Paused")
        self.assertEqual(media()["class"], "paused")

    def test_restricted_session(self):
        for control in ("Play", "Prev", "Next", ""):
            self.assertTrue(self.read(self.spawn(control, restricted=True))["text"])
        self.assertEqual(len((self.root / "calls").read_text().splitlines()), 10)
        self.assertEqual((self.root / "calls").read_text().count("metadata"), 2)

    def test_peer_credentials(self):
        with mock.patch.object(stream.os, "geteuid", return_value=42):
            import struct
            sock = mock.Mock()
            for uid in (42, 43):
                sock.getsockopt.return_value = struct.pack("iII", 1, uid, 42)
                self.assertEqual(stream.same_user(sock), uid == 42)


if __name__ == "__main__":
    unittest.main(verbosity=2)
