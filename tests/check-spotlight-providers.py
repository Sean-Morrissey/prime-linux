"""Verify private Studio metadata and a real desktop launch during provider failure."""
import json
import os
from pathlib import Path
import runpy
import tempfile
import time
from unittest.mock import Mock, patch

entry = Path(__file__).resolve().parents[1] / "layer/bin/prime-spotlight"
old_umask = os.umask(0o022)
try:
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        appdir = root / ".local/share/applications"
        appdir.mkdir(mode=0o755, parents=True)
        fakebin = root / "bin"
        fakebin.mkdir(mode=0o755, parents=True)
        path_val = os.environ.get("PATH", "")
        if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
            shim = fakebin / "gtk-launch"
            shim.write_text(
                "#!/bin/sh\n"
                "id=\"${1%.desktop}\"\n"
                "exec gio launch \"${XDG_DATA_HOME}/applications/$id.desktop\"\n"
            )
            shim.chmod(0o755)
            path_val = f"{fakebin}:{path_val}"
        with patch.dict(os.environ, HOME=temp, PATH=path_val,
                        XDG_CACHE_HOME=str(root/".cache"),
                        XDG_DATA_HOME=str(root/".local/share")):
            (appdir/"prime-fixture.desktop").write_text(
                f"[Desktop Entry]\nType=Application\nName=Prime Fixture\nExec=/usr/bin/touch {root}/launched\n")
            launcher=root/".local/bin/prime-command"
            launcher.parent.mkdir(mode=0o755, parents=True)
            launcher.touch(mode=0o700)
            module=runpy.run_path(str(entry),run_name="prime_fixture")
            m=module["remote_results"].__globals__
            catalog=m["INDEX"]
            catalog.parent.mkdir(mode=0o700, parents=True)
            catalog.parent.chmod(0o700)
            assert m["read_catalog"]()[0]=="not configured"
            sample={"ok":True,"projects":[{"id":"sample-art","assets":[
                {"source":"studio","name":"portrait.png","relative_path":"sample-art/portrait.png"},
                {"source":"studio","name":"skip.png","relative_path":"sample-art/.studio/skip.png"}]},
                {"id":"../private","assets":[]}]}
            conn=Mock()
            response=conn.getresponse.return_value
            response.status=200
            response.read.return_value=json.dumps(sample).encode()
            with patch("http.client.HTTPConnection",return_value=conn):
                assert m["rebuild_catalog"]()==0
                assert m["read_catalog"]()==("ready",{"sample-art":["portrait.png"]})
                assert catalog.stat().st_mode & 0o777 == 0o600
                assert m["remote_results"]("portrait")[0][2]=="sample-art"
                assert not m["remote_results"]("skip")
                response.status=503
                assert m["rebuild_catalog"]()==1
                assert m["read_catalog"]()[0]=="ready"
            catalog.chmod(0o644)
            assert m["read_catalog"]()==("unsafe",{})
            catalog.chmod(0o600)
            os.utime(catalog,(1,1))
            assert m["read_catalog"]()==("expired",{})
            catalog.write_text('{"../escape":[]}')
            assert m["read_catalog"]()==("invalid",{})
            catalog.write_text('{')
            assert m["read_catalog"]()==("unavailable",{})
            catalog.unlink()
            catalog.symlink_to(launcher)
            assert not m["read_catalog"]()[1]
            assert m["rank_paths"]("art",["/a/cart","/xyz/art"],{"/a/cart"})[0][2]=="/xyz/art"
            def offline(*a,**kw):
                raise PermissionError("offline")
            with patch.dict(m,find_paths=offline,studio_results=offline):
                rows=m["results_for"]("Prime Fixture",m["load_apps"](),[])
                first=m["top_hit"](rows,"Prime Fixture")
                assert first[0]=="app" and first[2]=="prime-fixture",first
                win=Mock(rows=[("Top Hit",first)])
                win.entry.get_text.return_value="Prime Fixture"
                m["Spotlight"].run_row(win,0)
                for _ in range(60):
                    if (root/"launched").is_file():break
                    time.sleep(.05)
                assert (root/"launched").is_file()
                print("Desktop application launched while file and Studio providers were offline.")
finally:
    os.umask(old_umask)
