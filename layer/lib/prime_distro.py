"""Distribution translation for Prime Core: which system this is, and the native
commands that carry out a portable request such as "install blender".

A request goes through three steps:
  detect()                 os-release -> Release (family, immutable, ...)
  plan_install(release, …) portable app names -> Steps, using prime_catalogue.json
  run_install(release, …)  checks privileges and repositories, then runs the Steps

Each adapter only builds argument lists for the distribution's own tool. Nothing
runs in the background. The catalogue is read once per process.

Test hooks: PRIME_OS_ROOT=/dir reads /dir/etc/os-release, /dir/run/ostree-booted,
/dir/var/lib/... instead of the real files. Without it, platform.freedesktop_os_release()
answers.
"""
from __future__ import annotations

from dataclasses import dataclass, field
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import sys
from functools import lru_cache
import zipimport

CATALOGUE = Path(__file__).resolve().with_name("prime_catalogue.json")

# Exit codes. Package managers use 1-8 and 100-107, so Core's own codes sit apart.
UNKNOWN_APP = 20      # the name is not in the catalogue
NO_ADAPTER = 22       # unknown distribution: package requests have no adapter
UNAVAILABLE = 23      # not in the enabled repositories (and no Flatpak route)
MISSING = 24          # a program Core needs is not installed (role tool, manager, flatpak)
PRIVILEGES = 25       # no root, sudo or pkexec, or sudo needs a password without a terminal
IMMUTABLE = 26        # image-based system without a Flatpak for the request
OFFLINE = 27          # repository metadata could not be read (offline or never downloaded)
CONFIRM = 28          # no terminal to confirm and --yes was not given


class CoreError(ValueError):
    def __init__(self, message, code=1):
        super().__init__(message)
        self.code = code


@dataclass
class Release:
    id: str = "unknown"
    like: list = field(default_factory=list)
    name: str = "Unknown Linux"
    version: str = ""
    variant: str = ""
    family: str | None = None
    immutable: str | None = None    # rpm-ostree, transactional-update or image
    rhel_like: bool = False


def _root():
    return Path(os.environ.get("PRIME_OS_ROOT") or "/")


def _parse(text):
    data = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        try:
            parts = shlex.split(value)
        except ValueError:
            parts = [value]
        data[key] = parts[0] if parts else ""
    return data


def os_release():
    if not os.environ.get("PRIME_OS_ROOT"):
        try:
            return platform.freedesktop_os_release()
        except OSError:
            return {}
    for name in ("etc/os-release", "usr/lib/os-release"):
        try:
            return _parse((_root() / name).read_text(encoding="utf-8"))
        except OSError:
            continue
    return {}


FAMILY_OF = {
    "arch": "arch", "cachyos": "arch", "endeavouros": "arch", "manjaro": "arch", "garuda": "arch",
    "debian": "debian", "ubuntu": "debian", "linuxmint": "debian", "pop": "debian",
    "fedora": "fedora", "rhel": "fedora", "centos": "fedora", "rocky": "fedora", "almalinux": "fedora",
    "opensuse": "suse", "suse": "suse", "sles": "suse", "opensuse-leap": "suse",
    "opensuse-tumbleweed": "suse", "opensuse-slowroll": "suse", "opensuse-microos": "suse",
}
RHEL = {"rhel", "centos", "rocky", "almalinux"}
OSTREE_VARIANTS = {"silverblue", "kinoite", "sericea", "onyx", "cosmic-atomic", "sway-atomic",
                   "budgie-atomic", "lxqt-atomic", "xfce-atomic", "coreos", "iot"}
TRANSACTIONAL_IDS = {"opensuse-microos", "opensuse-aeon", "opensuse-kalpa", "sl-micro"}
IMAGE_IDS = {"steamos", "bazzite", "bluefin", "aurora", "secureblue", "blendos", "vanilla", "vanillaos"}


def detect(data=None, *, probe=True):
    data = os_release() if data is None else data
    rel = Release(id=(data.get("ID") or "unknown").lower(), like=(data.get("ID_LIKE") or "").lower().split(),
                  name=data.get("PRETTY_NAME") or data.get("NAME") or "Unknown Linux",
                  version=data.get("VERSION_ID", ""), variant=(data.get("VARIANT_ID") or "").lower())
    for token in [rel.id, *rel.like]:
        if token in FAMILY_OF:
            rel.family = FAMILY_OF[token]
            break
    rel.rhel_like = rel.family == "fedora" and rel.id != "fedora" and bool(RHEL & {rel.id, *rel.like})
    # An inherited package family does not imply a writable host. Keep image
    # derivatives on their own software tools even when they also boot OSTree.
    if IMAGE_IDS.intersection([rel.id, *rel.like]) or (probe and (_root() / "etc/abroot").is_dir()):
        rel.immutable = "image"
    elif rel.id in TRANSACTIONAL_IDS or "microos" in rel.like:
        rel.immutable = "transactional-update"
    elif (rel.variant in OSTREE_VARIANTS or "ostree" in rel.like
          or (rel.family == "fedora" and (rel.variant == "atomic" or rel.variant.endswith("-atomic")))
          or (probe and (_root() / "run/ostree-booted").exists())):
        rel.immutable = "rpm-ostree"
    return rel


# ── catalogue ────────────────────────────────────────────────────────────────

@lru_cache(maxsize=1)
def catalogue():
    loader = getattr(__spec__, "loader", None)
    if isinstance(loader, zipimport.zipimporter):
        return json.loads(loader.get_data("prime_catalogue.json"))["apps"]
    with CATALOGUE.open(encoding="utf-8") as stream:
        return json.load(stream)["apps"]


def native_name(entry, rel):
    """The package name, or None when the family's main repositories lack it.

    The most specific answer wins: the distribution itself, then each ID_LIKE in
    order (Linux Mint and Pop!_OS take Ubuntu's names before Debian's), then the family."""
    for key in (rel.id, *rel.like, rel.family):
        if key in entry:
            return entry[key]
    return None


# ── package adapters ─────────────────────────────────────────────────────────

class Adapter:
    family = manager = ""
    label = ""
    query_needs_root = False    # the repository check runs through sudo/pkexec

    def install(self, packages, yes=False):
        raise NotImplementedError

    def query(self, package, prefix):
        """'yes', 'no' or 'unknown' (metadata unreadable: offline or never downloaded)."""
        raise NotImplementedError

    def refresh_hint(self):
        raise NotImplementedError

    def _run(self, argv):
        try:
            return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                                  errors="replace", timeout=300, env={**os.environ, "LC_ALL": "C"})
        except (OSError, subprocess.SubprocessError):
            return None


class Pacman(Adapter):
    family, manager, label = "arch", "pacman", "pacman"

    def install(self, packages, yes=False):
        return ["pacman", "-S", "--needed", *(["--noconfirm"] if yes else []), "--", *packages]

    def query(self, package, prefix):
        if not any((_root() / "var/lib/pacman/sync").glob("*.db")):
            return "unknown"
        result = self._run(["pacman", "-Si", "--", package])
        return "unknown" if result is None else "yes" if result.returncode == 0 else "no"

    def refresh_hint(self):
        return "sudo pacman -Syu"


class Apt(Adapter):
    family, manager, label = "debian", "apt-get", "APT"

    def install(self, packages, yes=False):
        return ["apt-get", "install", *(["-y"] if yes else []), "--", *packages]

    def query(self, package, prefix):
        if not any((_root() / "var/lib/apt/lists").glob("*_Packages*")):
            return "unknown"
        result = self._run(["apt-cache", "policy", "--", package])
        if result is None or result.returncode != 0:
            return "unknown"
        for line in result.stdout.splitlines():
            if line.strip().startswith("Candidate:"):
                return "no" if line.split(":", 1)[1].strip() in ("", "(none)") else "yes"
        return "no"

    def refresh_hint(self):
        return "sudo apt-get update"


class Dnf(Adapter):
    family, manager, label = "fedora", "dnf", "DNF"
    query_needs_root = True

    def install(self, packages, yes=False):
        return ["dnf", "install", *(["-y"] if yes else []), "--", *packages]

    def query(self, package, prefix):
        # As root (through the same prefix as the install) so metadata lands in the
        # system cache, never in the user's home.
        result = self._run([*prefix, "dnf", "-q", "repoquery", "--available", "--qf", "%{name}\n", "--", package])
        if result is None or result.returncode != 0:
            return "unknown"
        return "yes" if package in result.stdout.split() else "no"

    def refresh_hint(self):
        return "sudo dnf makecache"


class Zypper(Adapter):
    family, manager, label = "suse", "zypper", "zypper"
    query_needs_root = True

    def install(self, packages, yes=False):
        # zypper asks for confirmation on the terminal; --non-interactive answers
        # its default, which only --yes allows.
        return ["zypper", *(["--non-interactive"] if yes else []), "install", "--", *packages]

    def query(self, package, prefix):
        result = self._run([*prefix, "zypper", "--non-interactive", "--quiet", "search",
                            "--match-exact", "--type", "package", "--", package])
        if result is None:
            return "unknown"
        return {0: "yes", 104: "no"}.get(result.returncode, "unknown")

    def refresh_hint(self):
        return "sudo zypper refresh"


ADAPTERS = {a.family: a for a in (Pacman(), Apt(), Dnf(), Zypper())}


def adapter(rel):
    return ADAPTERS.get(rel.family)


# ── plans ────────────────────────────────────────────────────────────────────

@dataclass
class Step:
    argv: list
    root: bool          # needs administrator rights
    packages: list      # native packages to check before running
    why: str = ""


def flatpak_steps(ids, yes=False):
    flag = ["--noninteractive"] if yes else []
    return [Step(["flatpak", "remote-add", "--user", "--if-not-exists", "flathub",
                  "https://dl.flathub.org/repo/flathub.flatpakrepo"], False, []),
            Step(["flatpak", "install", "--user", *flag, "flathub", *ids], False, [])]


def plan_install(rel, apps, yes=False, *, flatpak_only=False):
    entries = catalogue()
    unknown = [app for app in apps if app not in entries]
    if unknown:
        raise CoreError(f"{', '.join(unknown)} is not in Core's app list. Known apps: "
                        f"{', '.join(sorted(entries))}.", UNKNOWN_APP)
    if flatpak_only:
        missing = [app for app in apps if not entries[app].get("flatpak")]
        if missing:
            raise CoreError(f"No Flatpak in the catalogue for {', '.join(missing)}.", UNAVAILABLE)
        return flatpak_steps(list(dict.fromkeys(entries[app]["flatpak"] for app in apps)), yes)
    if rel.family is None and not rel.immutable:
        raise CoreError(f"No package adapter for {rel.name} ({rel.id}). Install apps with this "
                        "system's own software tool. Desktop actions (prime-core open) still work.",
                        NO_ADAPTER)
    tool = adapter(rel)
    native, flatpaks, notes = [], [], []
    for app in dict.fromkeys(apps):
        entry = entries[app]
        name = None if rel.immutable else native_name(entry, rel)
        if name:
            native.append(name)
        elif entry.get("flatpak"):
            flatpaks.append(entry["flatpak"])
            reason = (f"{rel.name} is image-based" if rel.immutable
                      else entry.get("note") or f"{rel.name}'s main repositories have no {app} package")
            notes.append(f"{app}: {reason}, so Core uses the Flatpak {entry['flatpak']}.")
        elif rel.immutable:
            if rel.immutable == "image":
                raise CoreError(f"{rel.name} is image-based and {app} has no Flatpak in Core. "
                                "Use your distribution's software tools.", IMMUTABLE)
            how = ("rpm-ostree install" if rel.immutable == "rpm-ostree"
                   else "sudo transactional-update pkg install")
            raise CoreError(f"{rel.name} is an image-based system and {app} has no Flatpak. Core does "
                            f"not change the system image. Use a toolbox or distrobox container, or "
                            f"`{how} {native_name(entry, rel) or app}` and restart.", IMMUTABLE)
        else:
            raise CoreError(f"{app} has no package in {rel.name}'s main repositories and no Flatpak.",
                            UNAVAILABLE)
    steps = []
    if native:
        steps.append(Step(tool.install(list(dict.fromkeys(native)), yes), True, list(dict.fromkeys(native))))
    if flatpaks:
        steps.extend(flatpak_steps(flatpaks, yes))
        steps[-1].why = " ".join(notes)
    return steps


def privilege_prefix():
    if os.geteuid() == 0:
        return []
    for tool in ("sudo", "pkexec"):
        if shutil.which(tool):
            return [tool]
    raise CoreError("Installing needs administrator rights. Run as root or set up sudo.", PRIVILEGES)


def run_install(rel, apps, yes=False, interactive=None):
    steps = plan_install(rel, apps, yes)
    for step in steps:
        if not shutil.which(step.argv[0]):
            hint = (" Use the software tools supplied with this image to set up Flatpak." if rel.immutable else
                    " Install it first with prime-core install flatpak." if step.argv[0] == "flatpak"
                    else " Check the detected distribution with prime-core status.")
            raise CoreError(f"{step.argv[0]} is not installed.{hint}", MISSING)
    interactive = sys.stdin.isatty() if interactive is None else interactive
    if not interactive and not yes:
        raise CoreError("There is no terminal to confirm the install. Run it in a terminal, or add "
                        "--yes to let the package manager proceed without asking.", CONFIRM)
    prefix = privilege_prefix() if any(step.root for step in steps) else []
    if prefix == ["sudo"] and not interactive:
        probe = subprocess.run(["sudo", "-n", "true"], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if probe.returncode != 0:
            raise CoreError("sudo needs a password and there is no terminal to ask in. Run the "
                            "install in a terminal.", PRIVILEGES)
    tool = adapter(rel)
    if prefix and tool.query_needs_root and any(step.packages for step in steps):
        # otherwise the first thing on screen is a bare password prompt
        print(f"Core is about to check the enabled {tool.label} repositories ({prefix[0]} "
              f"{tool.manager}); this needs your password.", flush=True)
    for step in steps:
        for package in step.packages:
            state = tool.query(package, prefix)
            if state == "unknown":
                raise CoreError(f"Couldn't read the {tool.label} package lists. You may be offline, or "
                                f"they were never downloaded. Connect, run `{tool.refresh_hint()}`, "
                                "then try again.", OFFLINE)
            if state == "no":
                raise CoreError(f"{package} is not in the enabled {tool.label} repositories on "
                                f"{rel.name}. Enable the repository that provides it, or use a "
                                "Flatpak.", UNAVAILABLE)
    for step in steps:
        argv = [*prefix, *step.argv] if step.root else step.argv
        if step.why:
            print(step.why, flush=True)
        print(shlex.join(argv), flush=True)
        code = subprocess.run(argv).returncode
        if code != 0:
            print(f"{argv[len(prefix) if step.root else 0]} stopped with exit code {code}. If you are "
                  "offline, connect and try again.", file=sys.stderr)
            return code
    return 0


def describe(rel):
    tool = adapter(rel)
    info = {"distribution": rel.id, "name": rel.name, "version": rel.version, "like": rel.like,
            "family": rel.family, "manager": tool.manager if tool else None,
            "available": bool(tool and shutil.which(tool.manager)),
            "immutable": rel.immutable, "flatpak": bool(shutil.which("flatpak"))}
    notes = []
    if rel.immutable:
        notes.append("Image-based system. Core plans user Flatpaks only and preserves the system image.")
    elif not tool:
        notes.append("No package adapter. Try plan --flatpak for applications listed on Flathub.")
    elif not info["available"]:
        notes.append(f"{tool.manager} is missing.")
    if rel.rhel_like:
        notes.append("RHEL-compatible: many desktop apps need EPEL or a Flatpak.")
    info["notes"] = notes
    return info
