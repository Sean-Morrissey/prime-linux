"""Exercise hit testing and the final dispatch without a real desktop."""
import json
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "layer/lib"))
import workspace_drop as wd

with tempfile.TemporaryDirectory() as tmp:
    pid = os.getpid()
    Path(f"/proc/{pid}").stat()
    bar = dict(x=-1280, y=45, w=1280, h=34, pid=pid, namespace="waybar")
    layers = {"test": {"levels": {"2": [bar]}}}
    boxes = [dict(ws=str(i), x=50 + 34 * (i-1), y=0, w=34, h=34) for i in range(1, 6)]
    path = Path(tmp) / "workspaces-geom-test.json"
    path.write_text(json.dumps(dict(output="test", bar_h=34, buttons=boxes)))
    with patch.object(wd.subprocess, "check_output", return_value=json.dumps(layers)), \
         patch.object(wd.subprocess, "run") as run, patch.object(wd, "accessible_target") as stock:
        run.return_value.returncode = 0
        for i, b in enumerate(boxes, 1):
            assert wd.drop(tmp, bar["x"] + b["x"], 47, "0xaaa", "ab1") == 0
            lua = run.call_args.args[0][-1]
            assert f'workspace="{i}"' in lua
            assert 'stable_id=="ab1"' in lua and 'window="address:0xaaa"' in lua
        assert run.call_count == 5 and not stock.called
        wd.drop(tmp, -1279, 60, "0xaaa", "ab1")  # logo
        wd.drop(tmp, -1200, 79, "0xaaa", "ab1")  # below the bar
        assert wd.drop(tmp, -1200, 60, "0xa;", "ab1") != 0
        assert run.call_count == 5
        path.unlink()
        stock.return_value = "2"
        wd.drop(tmp, -1170, 58, "0xaaa", "ab1")
        stock.assert_called_once_with(pid, 1280, 34, 110, 13)
        assert run.call_count == 6
        stock.return_value = '2";error("bad")'
        wd.drop(tmp, -1170, 58, "0xaaa", "ab1")
        assert run.call_count == 6
