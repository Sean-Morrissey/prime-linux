"""Publication tests run against an isolated local Git repository only."""
from pathlib import Path
import json
import os
import re
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

TOOLS = Path(__file__).resolve().parents[1] / "tools"
BAR = "layer/default/waybar/sidebar.jsonc"


class Review(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.home = Path(d.name) / "test-account"
        self.repo = Path(d.name) / "work"
        self.remote = Path(d.name) / "remote"
        self.env = dict(PATH=os.defpath, HOME=str(self.home), LANG="C.UTF-8",
                        GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
        self.tool = self.repo / "tools/desktop-review.py"
        self.tool.parent.mkdir(parents=True)
        for name in ("sync-desktop.py", "check-distribution.py", "desktop-review.py"):
            shutil.copyfile(TOOLS/name, self.tool.parent/name)
        self.local = self.home / ".local/share/prime-linux" / BAR
        self.local.parent.mkdir(parents=True)
        self.local.write_text("new\n")
        self.dest = self.repo / BAR
        self.dest.parent.mkdir(parents=True)
        self.dest.write_text("base\n")
        self.git("init", "-q", "-b", "main")
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "-qm", "base")
        self.git("clone", "--bare", "-q", ".", self.remote)
        with patch.dict(os.environ, self.env, clear=True):
            mod = runpy.run_path(str(self.tool))
        self.review = mod["review"]
        self.review.__globals__["REMOTE"] = str(self.remote)
        self.block = mod["Blocked"]
        self.runner = patch.dict(os.environ, self.env, clear=True)
        self.runner.start()
        self.addCleanup(self.runner.stop)

    def git(self,*args):
        return subprocess.check_output(["git", *args], cwd=self.repo, env=self.env, text=True).strip()

    def ticket(self):
        from contextlib import redirect_stdout
        import io
        out = io.StringIO()
        with redirect_stdout(out):
            self.review(BAR, None)
        return re.search(r"Publication ID  (\w+)",out.getvalue())[1]

    def test_queue_is_local(self):
        subprocess.check_call([sys.executable, self.tool, "--queue"], env=self.env)
        p = self.home / ".local/state/prime/desktop-review/queue.json"
        self.assertEqual(list(json.loads(p.read_text())),[BAR])
        self.assertNotIn("new",p.read_text())
        self.assertFalse(self.git("status", "--porcelain"))
        self.assertEqual(self.git("-C",self.remote,"branch","--format=%(refname:short)"),"main")

    def test_changed_content(self):
        t = self.ticket()
        self.local.write_text("changed\n")
        with self.assertRaises(self.block):
            self.review(BAR, t)

    def test_changed_target(self):
        t = self.ticket()
        self.dest.write_text("edited\n")
        with self.assertRaises(self.block):
            self.review(BAR, t)

    def test_secret(self):
        self.local.write_text("TOKEN=synthetic\n")
        with self.assertRaises(self.block):
            self.ticket()

    def test_review_branch_only(self):
        t = self.ticket()
        self.review(BAR, t)
        ref = "refs/heads/review/desktop-"+t[:20]
        self.assertEqual(self.git("-C",self.remote,"show",ref+":"+BAR),"new")
        self.assertEqual(self.git("-C",self.remote,"rev-parse","main"),self.git("rev-parse","HEAD"))
        self.assertFalse(self.git("status","--porcelain"))
        self.assertEqual(self.dest.read_text(),"base\n")

    def test_baseline_mismatch(self):
        t = self.ticket()
        self.git("-C",self.remote,"update-ref","-d","refs/heads/main")
        with self.assertRaises((self.block,subprocess.CalledProcessError)):
            self.review(BAR,t)


if __name__ == "__main__":
    unittest.main()
