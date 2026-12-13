"""Use only synthetic files in a temporary home. No access to system inputs."""
import contextlib
import io
import os
from pathlib import Path
import runpy
import tempfile

script = Path(__file__).resolve().parents[1] / "tools/capture-workspace.py"
with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    home = root / "fixture"
    source = home / ".config/prime"
    source.mkdir(parents=True)
    os.environ.update(HOME=str(home), PRIME_AUTHOR_PATTERNS=str(root / "absent"))
    tool = runpy.run_path(str(script))
    main = tool["main"]
    main.__globals__["SYSTEM"] = []
    assert "~/.hermes/config.yaml" not in tool["SKEL"]
    marker = "SYNTHETIC_PRIVATE_MARKER"
    (source / "safe.conf").write_text("theme: blue\n")
    (source / "auth.json").write_text(marker)
    (source / "agent.key").write_text(marker)
    (source / "link").symlink_to(source / "agent.key")
    payload = root / "result/payload"
    def run(expected):
        log = io.StringIO()
        with contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
            status = main(["--out", str(payload)])
        assert status == expected, status
        assert marker not in log.getvalue()
        for file in payload.parent.rglob("*"):
            if file.is_file():
                assert marker not in file.read_text()
        assert (payload / "skel/.config/prime/safe.conf").is_file()

    run(0)
    for text in ["password: " + marker, 'token: "x$' + marker + '"',
                 '{"api_key":"' + marker + '"}', 'export API_KEY=' + marker,
                 "-----BEGIN PRIVATE KEY-----\n" + marker]:
        (source / "settings.conf").write_text(text)
        run(2)
        assert not (payload / "skel/.config/prime/settings.conf").exists()
    (source / "settings.conf").write_text("password: ${FROM_ENV}")
    run(0)
    assert (payload / "skel/.config/prime/settings.conf").is_file()
print("Capture privacy fixtures passed")
