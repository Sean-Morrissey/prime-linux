#!/usr/bin/env python3
"""Exercise desktop sync only in a disposable repository and home."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

TOOLS = Path(__file__).resolve().parents[1] / "tools"
BAR = "layer/default/waybar/sidebar.jsonc"
CMD = "layer/bin/prime-demo"
CONF = "layer/seed/hypr/hyprland.conf"


def put(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    path.chmod(0o644)


class DesktopSync(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name) / "repo"
        self.home = Path(tmp.name) / "desktop-user"
        self.deployed = self.home / ".local/share/prime-linux"
        self.env = dict(HOME=str(self.home), PATH=os.defpath, GIT_CONFIG_NOSYSTEM="1",
                        GIT_CONFIG_GLOBAL=os.devnull, LANG="C.UTF-8")
        (self.repo / "tools").mkdir(parents=True)
        for name in ("sync-desktop.py", "capture-workspace.py"):
            shutil.copyfile(TOOLS / name, self.repo / "tools" / name)
        for name in (BAR, CMD, CONF):
            put(self.repo / name, "old\n")
        (self.repo / CMD).chmod(0o755)
        put(self.deployed / CMD, "new command\n")
        put(self.deployed / BAR, "new bar\n")
        put(self.home / ".config/hypr/hyprland.conf", "new shortcut\n")
        put(self.repo / "assets/optimus/image.png", "private asset")
        put(self.repo / "os/cachyos/payload/skel/.hermes/data", "private payload")
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Test", "-c", "user.email=t@example.invalid", "commit", "-qm", "baseline")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, env=self.env)

    def cli(self, *args, fail=False, legacy=False):
        tool = "capture-workspace.py" if legacy else "sync-desktop.py"
        result = subprocess.run([sys.executable, self.repo / "tools" / tool, *args],
                                cwd=self.repo, env=self.env, text=True, capture_output=True)
        self.assertEqual(result.returncode != 0, fail, result.stderr)
        return result.stdout + result.stderr

    def review(self, name=BAR):
        return re.search(r"Review ID  ([a-f0-9]{64})", self.cli("--only", name))[1]

    def test_default_only_previews(self):
        result = self.cli()
        for marker in ("DRY RUN", "+new bar", "+new shortcut", "+new command"):
            self.assertIn(marker, result)
        self.assertNotIn("Review ID", self.cli("--list"))
        self.assertFalse(self.git("status", "--porcelain"))

    def test_legacy_bulk_writer_retired(self):
        self.assertIn("DRY RUN", self.cli(legacy=True))
        self.cli("--out", "os/cachyos/payload", "--review", legacy=True, fail=True)
        self.assertFalse(self.git("status", "--porcelain"))

    def test_existing_payload_and_assets_never_imported(self):
        result = self.cli()
        self.assertNotIn("private asset", result)
        self.assertNotIn("private payload", result)
        self.assertIn("Hermes payload: 1 tracked", result)
        self.assertIn("Optimus assets: 1 tracked", result)
        for name in ("assets/optimus/image.png", "os/cachyos/payload/skel/.hermes/data",
                     "../escape", "/etc/hosts", "layer/bin/prime-untracked"):
            self.cli("--apply", name, "--approve", self.review(), fail=True)
        self.assertFalse(self.git("status", "--porcelain"))

    def test_one_exact_approval_never_stages(self):
        head = self.git("rev-parse", "HEAD")
        self.cli("--apply", CMD, "--approve", self.review(CMD))
        self.assertEqual(self.git("diff", "--name-only").decode().strip(), CMD)
        self.assertEqual((self.repo / CMD).read_text(), "new command\n")
        self.assertEqual((self.repo / CMD).stat().st_mode & 0o777, 0o755)
        self.assertFalse(self.git("diff", "--cached"))
        self.assertEqual(self.git("rev-parse", "HEAD"), head)

    def test_explicit_approval_required(self):
        self.cli("--apply", BAR, fail=True)
        self.cli("--apply", BAR, "--approve", self.review(CMD), fail=True)
        self.cli("--approve", self.review(), fail=True)
        self.assertFalse(self.git("status", "--porcelain"))

    def test_source_change_invalidates_review(self):
        token = self.review()
        put(self.deployed / BAR, "later edit\n")
        self.cli("--apply", BAR, "--approve", token, fail=True)
        self.assertFalse(self.git("status", "--porcelain"))

    def test_repo_edits_are_protected(self):
        token = self.review()
        put(self.repo / BAR, "unfinished work\n")
        for staged in (False, True):
            if staged:
                self.git("add", BAR)
            self.cli("--apply", BAR, "--approve", token, fail=True)
            self.assertEqual((self.repo / BAR).read_text(), "unfinished work\n")

    def test_overrides_win_and_revoke_prior_approval(self):
        token = self.review()
        put(self.home / ".config/waybar/sidebar.jsonc", "override\n")
        self.assertIn("+override", self.cli("--only", BAR))
        self.cli("--apply", BAR, "--approve", token, fail=True)
        put(self.home / ".local/bin/prime-demo", "local command\n")
        self.assertIn("+local command", self.cli("--only", CMD))

    def test_protected_text_never_appears_in_preview(self):
        for sample in ("MY_TOKEN=hidden", 'password: hidden', '"api_key": "hidden"',
                       "Authorization: Bearer hidden", "ghp_hidden12345678", "-----BEGIN " + "PRIVATE KEY-----",
                       "/home/tester/private", "someone@example.org", "10.2.3.4", ".hermes/scripts",
                       "Optimus Prime", "monitor=HDMI-A-1,preferred,auto,1", "abc\x00def"):
            with self.subTest(sample=sample):
                put(self.deployed / BAR, "marker\n" + sample + "\n")
                out = self.cli("--only", BAR)
                self.assertNotIn("marker", out)
                self.assertNotIn("Review ID", out)
                self.cli("--apply", BAR, "--approve", "0"*64, fail=True)

    def test_private_destination_is_withheld(self):
        put(self.repo / BAR, "token=hidden\n")
        self.assertNotIn("hidden", self.cli("--only", BAR))

    def test_author_rules_and_invalid_rules_fail_closed(self):
        path = self.home / ".config/prime/author-patterns.json"
        put(path, '{"leaks":[["sample","new bar"]]}')
        self.assertNotIn("new bar", self.cli("--only", BAR))
        put(path, "{broken")
        self.cli(fail=True)

    def test_canonical_command_link_only(self):
        link = self.home / ".local/bin/prime-demo"
        link.parent.mkdir(parents=True)
        link.symlink_to(self.deployed / CMD)
        self.assertIn("+new command", self.cli("--only", CMD))
        link.unlink()
        link.symlink_to(self.repo / BAR)
        self.assertNotIn("Review ID", self.cli("--only", CMD))

    def test_unmapped_command_name_and_content_withheld(self):
        put(self.home / ".local/bin/prime-personal", "private text")
        output = self.cli()
        self.assertIn("Unmapped command entries", output)
        self.assertNotIn("prime-personal", output)
        self.assertNotIn("private text", output)

    def test_source_directory_link_blocked(self):
        parent = (self.deployed / BAR).parent
        parent.rename(self.home / "other")
        parent.symlink_to(self.home / "other")
        self.assertNotIn("Review ID", self.cli("--only", BAR))

    def test_destination_link_blocked(self):
        token = self.review()
        victim = self.home / "other"
        put(victim, "untouched")
        (self.repo / BAR).unlink()
        (self.repo / BAR).symlink_to(victim)
        self.cli("--apply", BAR, "--approve", token, fail=True)
        self.assertEqual(victim.read_text(), "untouched")

    def test_missing_source_never_deletes(self):
        (self.deployed / BAR).unlink()
        self.assertIn("unavailable", self.cli("--only", BAR))
        self.assertFalse(self.git("status", "--porcelain"))


if __name__ == "__main__":
    unittest.main()
