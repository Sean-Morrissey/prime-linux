#!/usr/bin/env python3
"""Preview portable desktop changes. One exact file and review ID per apply."""
import argparse
import collections
import difflib
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
LAYER = Path(".local/share/prime-linux")
# Existing tracked text only. No recursive home-directory capture.
ALLOWED = re.compile(
    r"layer/(?:bin/prime-[a-z0-9-]+|systemd/prime-[a-z0-9@.-]+\.(?:service|timer|path|target)"
    r"|default/(?:hypr|waybar|rofi|kitty|swaync)/[a-z0-9_-]+\.(?:conf|lua|jsonc?|css|rasi)"
    r"|default/(?:menu|elements)\.json|seed/(?:hypr/hyprland\.(?:conf|lua)|kitty/kitty\.conf))")
PRIVATE = re.compile(
    r"(?ix)optimus|\.hermes\b|\.ssh/|\.gnupg/|\.aws/|\.env\b|author-patterns|"
    r"\b(?:ai\.key|id_rsa|id_ed25519)\b|\.(?:pem|p12|pfx|key)\b|"
    r"-----BEGIN[^\n]*(?:KEY|CERTIFICATE)|\bssh-(?:rsa|ed25519)\s|"
    r"(?:api[_.-]?key|access[_.-]?key|auth(?:orization)?|token|password|passwd|secret|credential|cookie|private[_.-]?key)"
    r"""[\w.-]*["']?\s*[:=]|\bbearer\s+\S+|(?:https?|ssh)://[^/\s]+@|"""
    r"(?:[a-z0-9]+[_-])(?:key|pass|pwd)\b[\s\"']*[:=]|"
    r"(?:--(?:token|password|secret|api-key)\s+)|"
    r"(?<![\w-])(?=[a-z0-9+/=_-]{36,})(?=[a-z0-9+/=_-]*[0-9])[a-z0-9+/=_-]{36,}|"
    r"\b(?:sk-|gh[pousr]_|github_pat_|xox[baprs]-|AKIA|ASIA|AIza|eyJ)[\w.-]{6,}|"
    r"\b[\w.+-]+@[\w.-]+\.[a-z]{2,}\b|/(?:home|Users|run/user)/|/root/|"
    r"\b(?:\d{1,3}\.){3}\d{1,3}\b|\b(?:[0-9a-f]{2}:){5}[0-9a-f]{2}\b|"
    r"(?:HDMI|DP|eDP|DVI|VGA)-[A-Z0-9]+-?\d+|alsa_(?:output|input)\.pci|"
    r"HSA_OVERRIDE_GFX_VERSION|/College\b|/(?:Documents|Pictures|Downloads|Projects)/|"
    r">>> Prime settings|[\x00-\x08\x0b-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]")
LIMIT = 1024 * 1024


class Blocked(Exception):
    pass


def git(*args):
    return subprocess.check_output(["git", "-C", ROOT, *args], stderr=subprocess.DEVNULL,
                                   env=dict(os.environ, GIT_OPTIONAL_LOCKS="0"))


def regular(root, rel):
    """Walk without following symlinks, including directory components."""
    p = root
    for component in rel.parts:
        p = p / component
        mode = p.lstat().st_mode
        if stat.S_ISLNK(mode):
            raise Blocked("link")
    info = p.stat()
    if not stat.S_ISREG(mode) or info.st_nlink != 1 or info.st_size > LIMIT:
        raise Blocked("non-regular, shared or oversized")
    return p


def rules():
    personal = HOME / ".config/prime/author-patterns.json"
    patterns = [PRIVATE, re.compile(r"\b" + re.escape(HOME.name) + r"\b", re.I)]
    if os.path.lexists(personal):
        data = json.loads(regular(HOME, personal.relative_to(HOME)).read_text(encoding="utf-8"))
        for name in ("first", "last", "leaks"):
            rows = data.get(name, [])
            if not isinstance(rows, list):
                raise Blocked("invalid privacy rules")
            for row in rows:
                if not isinstance(row, list) or len(row) < 2 or not isinstance(row[1], str):
                    raise Blocked("invalid privacy rules")
                patterns.append(re.compile(row[1]))
    return patterns


def source(path):
    # The installed files are the running defaults. An active override wins.
    if path.parts[1] == "seed":
        return Path(".config", *path.parts[2:])
    deployed = LAYER / path
    if path.parts[1] == "bin":
        override = Path(".local/bin") / path.name
    elif path.parts[1] == "systemd":
        override = Path(".config/systemd/user") / path.name
    elif path == Path("layer/default/hypr/hyprlock.conf"):
        override = Path(".config/hypr/hyprlock.conf")
    elif path.parent == Path("layer/default/waybar") and path.suffix == ".jsonc":
        override = Path(".config/waybar") / path.name
    else:
        return deployed
    local = HOME / override
    if local.is_symlink() and Path(os.path.abspath(local.parent / os.readlink(local))) == HOME / deployed:
        return deployed  # Read the known regular path, never the link.
    return override if os.path.lexists(local) else deployed


def read(root, rel):
    with regular(root, rel).open("rb") as stream:
        data = stream.read(LIMIT + 1)
        mode = stat.S_IMODE(os.fstat(stream.fileno()).st_mode)
    if len(data) > LIMIT:
        raise Blocked("oversized")
    try:
        return data.decode("utf-8"), mode
    except UnicodeError:
        raise Blocked("binary") from None


def proposal(name, patterns):
    path = Path(name)
    origin = source(path)
    before, mode = read(ROOT, path)
    after, _ = read(HOME, origin)
    if before == after:
        return None
    if not after.strip() or any(r.search(text) for r in patterns for text in (before, after)):
        raise Blocked("private, generated or empty")
    if git("diff", "--cached", "--no-ext-diff", "--name-only", "HEAD", "--", name) or \
            git("diff", "--no-ext-diff", "--name-only", "--", name):
        raise Blocked("repo edits")
    if mode not in (0o644, 0o755):
        raise Blocked("unexpected mode")
    digest = hashlib.sha256(json.dumps(
        [name, str(origin), mode, before, after], ensure_ascii=True).encode()).hexdigest()
    return digest, origin, before, after, mode


def show(name, item, summary):
    digest, origin, before, after, _ = item
    print(f"REVIEW {name}  from ~/{origin}")
    if not summary:
        for line in difflib.unified_diff(before.splitlines(True), after.splitlines(True),
                                         "a/" + name, "b/" + name):
            print(line, end="" if line.endswith("\n") else "\n\\ No newline at end of file\n")
        print(f"Review ID  {digest}")


def apply(name, item, approval):
    digest, _, _, after, mode = item
    if approval != digest:
        raise Blocked("approval mismatch, preview again")
    target = ROOT / name
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as stream:
        tmp = Path(stream.name)
        try:
            stream.write(after.encode())
            stream.flush()
            os.fchmod(stream.fileno(), mode)
            os.fsync(stream.fileno())
            if proposal(name, rules()) != item:
                raise Blocked("files changed, preview again")
            os.replace(tmp, target)
        finally:
            tmp.unlink(missing_ok=True)  # Only the tool's own temporary file.
    print(f"Applied {name} to the working tree. Nothing staged.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--only", metavar="REPO_FILE")
    parser.add_argument("--list", action="store_true", help="file inventory without patches or approval IDs")
    parser.add_argument("--apply", metavar="REPO_FILE")
    parser.add_argument("--approve", metavar="SHA256")
    args = parser.parse_args()
    if (args.apply is None) != (args.approve is None) or (args.apply is not None and (args.only is not None or args.list)):
        parser.error("apply requires --apply REPO_FILE --approve SHA256, with no preview options")
    selected = args.apply if args.apply is not None else args.only
    paths = git("ls-files", "-z").decode(errors="replace").split("\0")
    names = sorted({p for p in paths if ALLOWED.fullmatch(p) and not PRIVATE.search(p)})
    if selected is not None and selected not in names:
        raise Blocked("outside the tracked desktop allow-list")
    patterns = rules()
    if args.apply is not None:
        item = proposal(selected, patterns)
        if not item:
            raise Blocked("no pending change")
        apply(selected, item, args.approve)
        return

    print("DRY RUN   desktop → repository   no writes")
    print("Excluded from sync and left in place:")
    for label, prefix in (("Hermes payload", "os/cachyos/payload/skel/.hermes/"),
                          ("Optimus assets", "assets/optimus/")):
        print(f"  {label}: {sum(p.startswith(prefix) for p in paths)} tracked")
    if os.path.lexists(ROOT / "cosign.key"):
        print("  Local signing key present. Excluded without reading.")
    if os.path.lexists(HOME / ".hermes"):
        print("  Local Hermes data present. Excluded without reading.")
    print("  Keys, tokens, private data, artwork and untracked files are outside the import.")
    known = {Path(p).name for p in names if p.startswith("layer/bin/")}
    for folder in (Path(".local/bin"), LAYER / "layer/bin"):
        directory = HOME / folder
        if directory.is_dir() and directory.resolve() == directory:
            extra = sum(1 for p in directory.glob("prime-*") if p.name not in known)
            if extra:
                print(f"  Unmapped command entries in ~/{folder} ({extra}). Names and contents withheld.")
    if (HOME / ".config/waybar/user.css").exists():
        print("  Waybar user.css is a personal overlay, separate from the default theme.")
    counts = collections.Counter()
    for name in [selected] if selected else names:
        try:
            item = proposal(name, patterns)
            if item:
                show(name, item, args.list)
            counts["review" if item else "unchanged"] += 1
        except (Blocked, OSError) as exc:
            reason = str(exc) if isinstance(exc, Blocked) else "unavailable"
            print(f"SKIP {name}  ({reason})")
            counts[reason] += 1
    print("Result  " + ", ".join(f"{n} {reason}" for reason, n in sorted(counts.items())))


if __name__ == "__main__":
    try:
        main()
    except Blocked as exc:
        raise SystemExit(f"Stopped: {exc}")
    except (OSError, ValueError, TypeError, IndexError, KeyError, AttributeError,
            re.error, subprocess.CalledProcessError):
        raise SystemExit("Stopped: cannot verify the local privacy rules, file or Git state.")
