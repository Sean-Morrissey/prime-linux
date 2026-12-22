"""Run the installer against disposable signed releases from check-release-signing.sh.

A helper, not a suite: tests/check-release-signing.sh (in the release gate) builds
the signed releases and calls it as  check-graphical-install.py DIR trusted|refused.
"""
from pathlib import Path
import os
import runpy
import shutil
import sys
import tempfile

if len(sys.argv) != 3 or sys.argv[2] not in ("trusted", "refused"):
    sys.exit("a helper for tests/check-release-signing.sh, which runs it as: check-graphical-install.py DIR trusted|refused")
root = Path(sys.argv[1])
source = Path(__file__).resolve().parents[1]
kit = root / "Prime Setup"
kit.mkdir(exist_ok=True)
for name in ("Install Prime Linux", "layer/bin/prime-release-verify"):
    (kit / name).parent.mkdir(exist_ok=True, parents=True)
    shutil.copy2(source / name, kit / name)
key = "layer/system/release/release-keys.asc"
(kit / key).parent.mkdir(exist_ok=True, parents=True)
shutil.copy2(root / "inst" / key, kit / key)
setup = runpy.run_path(str(kit / "Install Prime Linux"))
install = setup["install"]
install.__globals__["URL"] = str(root / "up")
state = root / "state"
state.mkdir(exist_ok=True)
os.environ.update(HOME=str(root), XDG_STATE_HOME=str(state))
progress = state / "install.progress"
dest = root / "desktop"


def attempt(expect=""):
    seen = []
    with tempfile.TemporaryDirectory() as tmp:
        try:
            install(Path(tmp), state, dest, lambda text, value: seen.append(value))
        except setup["Stop"] as exc:
            assert expect and expect in str(exc), str(exc)
        else:
            assert not expect, expect
            assert len(seen) == 11 and seen == sorted(seen), seen


if sys.argv[2] == "trusted":
    attempt("Setup stopped")
    assert "complete" not in progress.read_text()
    attempt()
    assert "complete" in progress.read_text()
    attempt("already present")
    progress.write_text("graphical different-release\n")
    attempt("earlier setup")
    progress.unlink()
    dest.mkdir()
    attempt("already present")
    dest.rmdir()
else:
    attempt("could not verify")
    assert not progress.exists()
