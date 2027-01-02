"""Build an offline app planner and a small, extraction-free Core preview from one commit."""
import base64
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import sys
import zipfile

SOURCES = {
    "__main__.py": "layer/bin/prime-core",
    "prime_distro.py": "layer/lib/prime_distro.py",
    "prime_apps.py": "layer/lib/prime_apps.py",
    "prime_roles.py": "layer/lib/prime_roles.py",
    "prime_catalogue.json": "layer/lib/prime_catalogue.json",
    "LICENSE": "LICENSE",
}
TARGETS = {"other": "Any Linux with Flatpak", "arch": "Arch Linux", "cachyos": "CachyOS",
           "debian": "Debian", "ubuntu": "Ubuntu", "linuxmint": "Linux Mint", "pop": "Pop!_OS",
           "fedora": "Fedora", "opensuse-leap": "openSUSE Leap", "opensuse-tumbleweed": "openSUSE Tumbleweed",
           "image": "Image-based Linux · Flatpak"}


def committed(rev, path):
    return subprocess.check_output(["git", "show", f"{rev}:{path}"])


def routes(distro):
    """Precompute the exact Core commands. No executable input from the browser."""
    routes = {}
    for key, label in TARGETS.items():
        data = {"ID": key, "PRETTY_NAME": label}
        if key in ("linuxmint", "pop"):
            data["ID_LIKE"] = "ubuntu debian"
        rel = distro.detect(data, probe=False)
        apps = {}
        for app in sorted(distro.catalogue()):
            try:
                plan = distro.plan_install(rel, [app], flatpak_only=key in ("other", "image"))
            except distro.CoreError as error:
                if error.code != distro.UNAVAILABLE:
                    raise
                apps[app] = None
                continue
            install = plan[-1]
            apps[app] = dict(source="Flatpak" if not install.root else install.argv[0],
                             setup=[shlex.join(step.argv) for step in plan[:-1]],
                             prefix=shlex.join((["sudo"] if install.root else []) + install.argv[:-1]),
                             package=shlex.quote(install.argv[-1]))
        routes[key] = {"label": label, "apps": apps}
    return routes


def build(revision, dest, suffix):
    archive = dest / f"prime-core-{suffix}.pyz"
    with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_STORED) as z:
        for name, source in SOURCES.items():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            z.writestr(info, committed(revision, source))
    sys.path.insert(0, str(archive))
    import prime_distro
    template = committed(revision, "tools/portable-planner.html").decode()
    # Only the exact program embedded in this build can run. No external assets.
    table = json.dumps(routes(prime_distro), ensure_ascii=True, separators=(",", ":")).replace("<", "\\u003c")
    html = template.replace("@ROUTES@", table).replace("@REV@", revision[:12])
    script = html.split("<script>", 1)[1].split("</script>", 1)[0].encode()
    digest = base64.b64encode(hashlib.sha256(script).digest()).decode()
    with (dest / f"prime-planner-{suffix}.html").open("x", encoding="utf-8") as out:
        out.write(html.replace("@HASH@", digest))


if __name__ == "__main__":
    build(sys.argv[1], Path(sys.argv[2]).resolve(), sys.argv[3])
