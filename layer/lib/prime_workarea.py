"""Keep desktop icons below exclusive panels when the PCManFM-Qt desktop starts."""
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import time


def margins(monitors):
    # One PCManFM profile serves every output. Ignore origin, rotation and
    # scale here, since Hyprland already reports each strip in logical pixels.
    strips = [m["reserved"] for m in monitors if not m.get("disabled") and len(m.get("reserved", ())) == 4]
    if not strips or not any(s[1] for s in strips):
        strips.append([0, 34, 0, 0])  # Prime's bar may still be starting
    return [min(200, max(0, max(edge)) + 12) for edge in zip(*strips)]


def configure(path, minimum):
    # Change only the four work-area margins. Keep Qt's serialized values,
    # wallpaper, icon positions and any larger personal margins intact.
    try:
        meta = path.lstat()
        if not stat.S_ISREG(meta.st_mode) or meta.st_size > 1024 * 1024:
            return False
        old = path.read_text(encoding="utf-8")
    except FileNotFoundError:
        old = ""
    lines = old.splitlines(keepends=True)
    desktop = False
    insert = None
    for i, line in enumerate(lines):
        if line.strip().startswith("["):
            desktop = line.strip() == "[Desktop]"
            if desktop:
                insert = i + 1
        elif desktop and line.partition("=")[0].strip() == "WorkAreaMargins":
            values = line.partition("=")[2].split(",")
            if len(values) != 4 or not all(v.strip().isdigit() for v in values):
                return False
            chosen = [max(int(v), limit) for v, limit in zip(values, minimum)]
            if list(map(int, values)) == chosen:
                return False
            minimum = chosen
            insert = i
            del lines[i]
            break
    if insert is None:
        lines.append(("\n" if old else "") + "[Desktop]\n")
        insert = len(lines)
    if insert and not lines[insert - 1].endswith("\n"):
        lines[insert - 1] += "\n"
    lines.insert(insert, "WorkAreaMargins=" + ", ".join(map(str, minimum)) + "\n")
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.writelines(lines)
        os.replace(tmp, path)
    finally:
        Path(tmp).unlink(missing_ok=True)
    return True


def main():
    monitors = []
    for attempt in range(5):
        try:
            monitors = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors"], timeout=1))
        except (OSError, subprocess.SubprocessError, ValueError):
            break
        if any(m.get("reserved", [0, 0])[1] for m in monitors):
            break
        if attempt < 4:
            time.sleep(.18)
    config = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config")
    configure(config / "pcmanfm-qt/default/settings.conf", margins(monitors))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, IndexError, KeyError) as exc:
        print(f"Prime could not update desktop margins: {exc}", file=sys.stderr)
