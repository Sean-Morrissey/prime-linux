#!/usr/bin/env python3
"""Check one Git tree without checking out or executing candidate code."""
from pathlib import Path
import argparse
import re
import subprocess
import sys

BLOCKED = re.compile(r"(?i)(?:^|/)(?:\.hermes|optimus|\.ssh|\.gnupg|\.aws|\.env(?:\..*)?|id_rsa|id_ed25519)(?:/|$)|\.(?:key|p12|pfx|pyc)$")
SENSITIVE = re.compile(rb"(?i)\b\d{7,}@(lid|s\.whatsapp\.net|g\.us)\b|-----BEGIN (?:[A-Z]+ )*PRIVATE KEY|(?:github_pat_|gh[pousr]_)[A-Za-z0-9_]{30,}")
SERVICES = re.compile(rb"(?i)https?://(?:[^/\s]+\.)?(?:openai\.com|claude\.ai|anthropic\.com|openrouter\.ai|duckduckgo\.com|chatgpt\.com)(?:/|$)")
PACKAGES = re.compile(rb"(?m)^(?:PACKAGES\w*=|FLATPAKS=|[ \t]*)(?:.*?[\s\"'])?(?:steam|obsidian|cachyos-gaming-meta|nvidia-utils|lib32-nvidia-utils|md\.obsidian\.Obsidian)(?:[\s\"']|$)")
SEED = 'os/cachyos/payload/'
ALLOWED = {'TOKENS.json', 'skel/.config/hypr/hyprland.conf',
           'system/usr/local/bin/prime-first-login', 'system/usr/share/wayland-sessions/prime.desktop'}


def audit(repo, revision):
    def git(*args, data=None):
        return subprocess.check_output(["git", "--no-replace-objects", "-C", repo, *args],
                                       input=data, stderr=subprocess.DEVNULL)
    tree = git('rev-parse', '--verify', '--end-of-options', revision+'^{tree}').decode().strip()
    items = []
    for entry in git('ls-tree', '-rz', tree).split(b'\0')[:-1]:
        header, path = entry.split(b'\t', 1)
        mode, kind, oid = header.split()
        if kind != b'blob':
            raise ValueError('unsupported object')
        items.append((path.decode(), mode, oid))
    if not items:
        raise ValueError('empty tree')
    issues = {}
    def flag(category):
        issues[category] = issues.get(category, 0) + 1
    import io
    stream = io.BytesIO(git('cat-file', '--batch', data=b''.join(i[2]+b'\n' for i in items)))
    for path, mode, oid in items:
        obj, kind, size = stream.readline().split()
        data = stream.read(int(size))
        if obj != oid or kind != b'blob' or len(data) != int(size) or stream.read(1) != b'\n':
            raise ValueError('unreadable content')
        if BLOCKED.search(path):
            flag('protected paths')
        if path.startswith(SEED) and path[len(SEED):] not in ALLOWED:
            flag('unexpected seed files')
        if mode == b'120000' and not (path.startswith('tests/fixtures/') and
                                     re.fullmatch(rb'\.\./[a-z0-9-]+\.service', data)):
            flag('unreviewed links')
        runtime = path.startswith(('layer/', 'os/', 'backends/', 'files/')) or path in ('install.sh', 'boot.sh')
        if SENSITIVE.search(data):
            flag('sensitive content')
        if runtime and any(word in data.lower() for word in (b'.hermes/', b'hermes-gateway', b'assets/optimus')):
            flag('private runtime dependencies')
        if runtime and SERVICES.search(data):
            flag('external service defaults')
        if path.endswith(('addon.conf','packages.txt','packages_prime.x86_64')) and PACKAGES.search(data):
            flag('excluded package selections')
    return issues


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('repo', type=Path)
    parser.add_argument('revision')
    args = parser.parse_args()
    try:
        failures = audit(args.repo, args.revision)
    except (ValueError, OSError, subprocess.CalledProcessError):
        sys.exit("Blocked. Unable to inspect the entire candidate tree.")
    for category, count in sorted(failures.items()):
        print(f"Blocked — {category} ({count})")
    if failures:
        sys.exit(1)
    print('Distribution exclusions passed for this tree. History and licensing need separate review.')
