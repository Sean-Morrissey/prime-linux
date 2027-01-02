"""Prime Core's distribution and desktop adapters, without Docker or a real package manager.

Every case gets a throwaway HOME, a fake system root (PRIME_OS_ROOT) holding the
os-release file and repository metadata, and a PATH of stub tools that record how
they were called. Nothing on this computer is read for detection or changed.
  python3 tests/check-core-adapters.py     (in an isolated HOME, as tools/run-gate.sh does)
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
import contextlib
import io

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "layer/bin/prime-core"
sys.path.insert(0, str(ROOT / "layer/lib"))
import prime_core_files  # noqa: E402
import prime_distro  # noqa: E402

RELEASES = {
    "arch": ("ID=arch\nPRETTY_NAME='Arch Linux'\n", "arch", "pacman", None),
    "cachyos": ('ID=cachyos\nID_LIKE=arch\nNAME="CachyOS Linux"\n', "arch", "pacman", None),
    "endeavouros": ("ID=endeavouros\nID_LIKE=arch\n", "arch", "pacman", None),
    "manjaro": ("ID=manjaro\nID_LIKE=arch\n", "arch", "pacman", None),
    "debian": ('ID=debian\nVERSION_ID="13"\n', "debian", "apt-get", None),
    "ubuntu": ('ID=ubuntu\nID_LIKE=debian\nVERSION_ID="26.04"\n', "debian", "apt-get", None),
    "linuxmint": ('ID=linuxmint\nID_LIKE="ubuntu debian"\n', "debian", "apt-get", None),
    "pop": ('ID=pop\nID_LIKE="ubuntu debian"\nNAME="Pop!_OS"\n', "debian", "apt-get", None),
    "fedora": ("ID=fedora\nVERSION_ID=45\n", "fedora", "dnf", None),
    "rocky": ('ID="rocky"\nID_LIKE="rhel centos fedora"\n', "fedora", "dnf", None),
    "opensuse-leap": ('ID="opensuse-leap"\nID_LIKE="suse opensuse"\n', "suse", "zypper", None),
    "opensuse-tumbleweed": ('ID="opensuse-tumbleweed"\nID_LIKE="opensuse suse"\n', "suse", "zypper", None),
    "silverblue": ("ID=fedora\nVARIANT_ID=silverblue\nNAME='Fedora Linux'\n", "fedora", "dnf", "rpm-ostree"),
    "kinoite": ("ID=fedora\nVARIANT_ID=kinoite\n", "fedora", "dnf", "rpm-ostree"),
    "microos": ('ID="opensuse-microos"\nID_LIKE="suse opensuse opensuse-tumbleweed microos"\n',
                "suse", "zypper", "transactional-update"),
    "alpine": ("ID=alpine\nVERSION_ID=3.25.1\n", None, None, None),
    "void": ('ID="void"\n', None, None, None),
}
FAMILY_SAMPLE = {"arch": "arch", "debian": "debian", "fedora": "fedora", "suse": "opensuse-tumbleweed"}

# One script stands in for every tool: it logs its name and arguments, then acts
# on STUB_MISSING (packages the repositories lack), STUB_OFFLINE and STUB_FAIL.
STUB = r'''#!/bin/sh
name=$(basename "$0")
printf '%s %s\n' "$name" "$*" >> "$STUB_LOG"
last=""; for a in "$@"; do last=$a; done
missing() { case " $STUB_MISSING " in *" $last "*) return 0 ;; esac; return 1; }
case "$name" in
  sudo) if [ "$1" = -n ]; then [ "${STUB_SUDO_PASSWORD:-0}" = 1 ] && exit 1; shift; fi; exec "$@" ;;
  pacman) case "$1" in -Si) missing && exit 1; exit 0 ;; esac ;;
  apt-cache) if missing; then printf '%s:\n  Candidate: (none)\n' "$last"; else printf '%s:\n  Candidate: 1.0\n' "$last"; fi; exit 0 ;;
  dnf) case " $* " in *" repoquery "*) [ "${STUB_OFFLINE:-0}" = 1 ] && exit 1; missing || echo "$last"; exit 0 ;; esac ;;
  zypper) case " $* " in *" search "*) [ "${STUB_OFFLINE:-0}" = 1 ] && exit 106; missing && exit 104; exit 0 ;; esac ;;
esac
exit "${STUB_FAIL:-0}"
'''
TOOLS = ["sudo", "pacman", "apt-get", "apt-cache", "dnf", "zypper", "flatpak", "xdg-open", "gio",
         "xdg-terminal-exec", "kitty", "konsole", "ptyxis", "xfce4-terminal", "gnome-control-center",
         "systemsettings", "xfce4-display-settings", "nwg-displays", "prime-system-settings",
         "gtk-launch", "nautilus", "dolphin", "thunar", "wdisplays", "cinnamon-settings",
         "mate-display-properties", "lxqt-config-monitor", "qterminal", "mate-terminal", "cosmic-term"]


class Base(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.tmp = Path(directory.name)
        self.home, self.root, self.bin = self.tmp / "home", self.tmp / "root", self.tmp / "bin"
        for path in (self.home, self.root / "etc", self.bin):
            path.mkdir(parents=True)
        self.log = self.tmp / "calls.log"
        self.log.touch()
        (self.bin / "python3").symlink_to(sys.executable)
        for name in ("sh", "basename", "true"):
            (self.bin / name).symlink_to(shutil.which(name))
        self.env = dict(HOME=str(self.home), PATH=str(self.bin), PYTHONDONTWRITEBYTECODE="1",
                        PRIME_OS_ROOT=str(self.root), STUB_LOG=str(self.log),
                        XDG_DATA_HOME=str(self.home / ".local/share"), XDG_DATA_DIRS=str(self.tmp / "share"),
                        XDG_CONFIG_HOME=str(self.home / ".config"))

    def tools(self, *names):
        for name in names:
            path = self.bin / name
            path.write_text(STUB)
            path.chmod(0o755)

    def drop(self, *names):
        for name in names:
            (self.bin / name).unlink(missing_ok=True)

    def release(self, key, metadata=True):
        text, family, _, _ = RELEASES[key]
        (self.root / "etc/os-release").write_text(text)
        if metadata and family == "arch":
            (self.root / "var/lib/pacman/sync").mkdir(parents=True, exist_ok=True)
            (self.root / "var/lib/pacman/sync/core.db").touch()
        if metadata and family == "debian":
            (self.root / "var/lib/apt/lists").mkdir(parents=True, exist_ok=True)
            (self.root / "var/lib/apt/lists/deb_dists_stable_main_binary-amd64_Packages").touch()

    def cli(self, *args, code=0, **env):
        result = subprocess.run([str(CORE), *args], env={**self.env, **env}, capture_output=True,
                                text=True, stdin=subprocess.DEVNULL, timeout=60)
        self.assertEqual(result.returncode, code, f"{args}: {result.stdout}{result.stderr}")
        self.assertNotIn("Traceback", result.stderr)
        return result.stdout.strip(), result.stderr.strip()

    def calls(self):
        return [line for line in self.log.read_text().splitlines() if line]


class Coverage(unittest.TestCase):
    def test_incomplete_matrix_cannot_pass(self):
        import runpy
        tools = runpy.run_path(str(ROOT / "tools/core-compatibility.py"))
        verify = tools["verify"]
        checks = ["container", *(c for group in tools["COLUMNS"].values() for c in group)]
        lines = [f"arch\timage\t{c}\tpass\tok\n" for c in checks]
        header = "distro\timage\tcheck\tresult\tdetail\n"
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "result.tsv"
            path.write_text(header + "".join(lines))
            verify(path, ["arch"])
            with self.assertRaises(ValueError):
                verify(path, ["arch", "fedora"])
            for changed in ([], lines[:-1], lines + [lines[-1]], lines + ["broken\n"],
                            [line.replace("pass", "not tested") for line in lines]):
                path.write_text(header + "".join(changed))
                with self.assertRaises(ValueError):
                    verify(path, ["arch"])


class Detection(Base):
    def test_families(self):
        for key, (_, family, manager, immutable) in RELEASES.items():
            with self.subTest(release=key):
                self.release(key)
                info = json.loads(self.cli("status", "--json")[0])
                self.assertEqual((info["family"], info["manager"], info["immutable"]),
                                 (family, manager, immutable))
                text = self.cli("status")[0]
                self.assertIn(manager or "no adapter", text)
        self.release("rocky")
        self.assertIn("EPEL", self.cli("status")[0])

    def test_fallbacks(self):
        self.assertEqual(json.loads(self.cli("status", "--json")[0])["distribution"], "unknown")
        (self.root / "usr/lib").mkdir(parents=True)
        (self.root / "usr/lib/os-release").write_text("ID=fedora\n")
        self.assertEqual(json.loads(self.cli("status", "--json")[0])["family"], "fedora")
        (self.root / "run").mkdir()
        (self.root / "run/ostree-booted").touch()
        self.assertEqual(json.loads(self.cli("status", "--json")[0])["immutable"], "rpm-ostree")
        (self.root / "run/ostree-booted").unlink()
        self.tools("pacman")
        self.release("arch")
        self.drop("pacman")
        self.assertIn("pacman is missing", self.cli("status")[0])


class Planning(Base):
    def plan(self, key, *apps, code=0):
        self.release(key)
        return self.cli("plan", *apps, code=code)

    def test_native_names(self):
        expected = {
            "arch": "pacman -S --needed -- blender libreoffice-fresh github-cli",
            "cachyos": "pacman -S --needed -- blender libreoffice-fresh github-cli",
            "debian": "apt-get install -- blender libreoffice gh",
            "ubuntu": "apt-get install -- blender libreoffice gh",
            "linuxmint": "apt-get install -- blender libreoffice gh",
            "pop": "apt-get install -- blender libreoffice gh",
            "fedora": "dnf install -- blender libreoffice gh",
            "rocky": "dnf install -- blender libreoffice gh",
            "opensuse-leap": "zypper install -- blender libreoffice gh",
            "opensuse-tumbleweed": "zypper install -- blender libreoffice gh",
        }
        for key, line in expected.items():
            with self.subTest(release=key):
                out = self.plan(key, "blender", "libreoffice", "github-cli", "blender")[0]
                self.assertEqual(re.sub(r"^(sudo|pkexec) ", "", out), line)

    def test_yes_flags(self):
        for key, line in {"arch": "pacman -S --needed --noconfirm -- ripgrep",
                          "debian": "apt-get install -y -- ripgrep", "fedora": "dnf install -y -- ripgrep",
                          "opensuse-leap": "zypper --non-interactive install -- ripgrep"}.items():
            with self.subTest(release=key):
                self.release(key)
                out = self.cli("plan", "--yes", "ripgrep")[0]
                self.assertEqual(re.sub(r"^(sudo|pkexec) ", "", out), line)

    def test_distribution_overrides_and_flatpak(self):
        self.assertIn("firefox-esr", self.plan("debian", "firefox")[0])
        self.assertIn("MozillaFirefox", self.plan("opensuse-tumbleweed", "firefox")[0])
        out = self.plan("ubuntu", "firefox", "git")[0]
        self.assertIn("apt-get install -- git", out)
        self.assertIn("flatpak install --user flathub org.mozilla.firefox", out)
        self.assertIn("Snap", out)
        out = self.plan("opensuse-leap", "obs")[0]
        self.assertNotIn("zypper", out)
        self.assertIn("flatpak remote-add --user --if-not-exists flathub", out)
        self.assertIn("com.obsproject.Studio", out)
        self.assertIn("obs-studio", self.plan("fedora", "obs")[0])

    def test_ubuntu_derivatives_take_ubuntu_names(self):
        # ID, then each ID_LIKE in order, then the family: Mint and Pop!_OS are
        # "ubuntu debian", so Ubuntu's answer comes before Debian's
        for key in ("linuxmint", "pop"):
            with self.subTest(release=key):
                out = self.plan(key, "firefox", "steam", "lutris")[0]
                self.assertNotIn("firefox-esr", out)
                self.assertIn("apt-get install -- steam-installer lutris", out)
                self.assertIn("flatpak install --user flathub org.mozilla.firefox", out)
        self.assertIn("firefox-esr", self.plan("debian", "firefox")[0])

    def test_unknown_app(self):
        _, err = self.plan("arch", "blender", "photoshop", code=prime_distro.UNKNOWN_APP)
        self.assertIn("photoshop is not in Core's app list", err)
        self.assertIn("blender", err)

    def test_unknown_distribution(self):
        self.tools("xdg-open")
        for key in ("alpine", "void"):
            with self.subTest(release=key):
                self.release(key)
                _, err = self.cli("plan", "blender", code=prime_distro.NO_ADAPTER)
                self.assertIn("No package adapter", err)
                self.assertIn("Desktop actions", err)
                self.cli("install", "--yes", "ripgrep", code=prime_distro.NO_ADAPTER)
                self.assertEqual(self.cli("open", "files", str(self.tmp), "--preview")[0], f"xdg-open {self.tmp}")
                self.cli("open", "files", str(self.tmp))
                self.assertIn(f"xdg-open {self.tmp}", self.calls())

    def test_immutable(self):
        out = self.plan("silverblue", "blender")[0]
        self.assertNotIn("dnf", out)
        self.assertIn("image-based", out)
        self.assertIn("org.blender.Blender", out)
        _, err = self.plan("silverblue", "ripgrep", code=prime_distro.IMMUTABLE)
        self.assertIn("rpm-ostree install ripgrep", err)
        _, err = self.plan("microos", "git", code=prime_distro.IMMUTABLE)
        self.assertIn("transactional-update pkg install git", err)
        self.release("microos")
        self.tools("zypper", "sudo")
        _, err = self.cli("install", "--yes", "blender", code=prime_distro.MISSING)
        self.assertIn("software tools supplied with this image", err)
        self.assertNotIn("prime-core install flatpak", err)
        self.tools("flatpak")
        self.cli("install", "--yes", "blender")
        self.assertTrue(any(c.startswith("flatpak install --user --noninteractive flathub org.blender.Blender")
                            for c in self.calls()), self.calls())
        self.assertFalse(any(c.startswith(("zypper", "sudo")) for c in self.calls()))

    def test_image_derivatives_do_not_use_host_packages(self):
        self.tools("pacman", "dnf", "apt-get", "sudo", "flatpak")
        for distro, base in (("steamos", "arch"), ("bazzite", "fedora"), ("bluefin", "fedora"),
                             ("aurora", "fedora"), ("blendos", "arch"), ("secureblue", "fedora"),
                             ("vanilla", "debian"), ("child", '"arch steamos"')):
            (self.root / "etc/os-release").write_text(f"ID={distro}\nID_LIKE={base}\n")
            info = json.loads(self.cli("check", "--json")[0])
            self.assertFalse(info["desktop_base"])
            self.assertEqual(info["native_apps"], [])
            self.assertIn("flatpak install --user", self.cli("plan", "blender")[0])
            self.cli("install", "git", "--yes", code=prime_distro.IMMUTABLE)
        self.assertFalse(self.calls())

    def test_image_markers_take_priority_over_native_managers(self):
        self.tools("dnf", "apt-get", "sudo", "flatpak")
        release = self.root / "etc/os-release"
        for text in ("ID=fedora\nVARIANT_ID=example-atomic", 'ID=child\nID_LIKE="fedora ostree"'):
            release.write_text(text + "\n")
            self.cli("install", "git", "--yes", code=prime_distro.IMMUTABLE)
        (self.root / "run").mkdir()
        (self.root / "run/ostree-booted").touch()
        release.write_text("ID=bluefin\nID_LIKE=fedora\n")
        _, err = self.cli("plan", "git", code=prime_distro.IMMUTABLE)
        self.assertNotIn("rpm-ostree install", err)
        (self.root / "run/ostree-booted").unlink()
        (self.root / "etc/abroot").mkdir()
        self.release("debian")
        self.assertEqual(json.loads(self.cli("check", "--json")[0])["native_apps"], [])
        self.assertIn("flatpak install --user", self.cli("plan", "blender")[0])
        self.cli("install", "git", "--yes", code=prime_distro.IMMUTABLE)
        self.assertFalse(self.calls())

    def test_explicit_flatpak_plan(self):
        self.tools("flatpak", "sudo")
        for key in ("void", "alpine", "fedora", "arch"):
            output = self.plan(key, "--flatpak", "blender", "blender")[0]
            self.assertIn("flatpak install --user flathub org.blender.Blender", output)
            self.assertEqual(output.count("org.blender.Blender"), 1)
            self.assertNotIn("sudo", output)
            self.plan(key, "--flatpak", "blender", "git", code=prime_distro.UNAVAILABLE)
        self.assertFalse(self.calls())


class Installing(Base):
    MANAGERS = {"arch": "pacman", "debian": "apt-get", "fedora": "dnf", "suse": "zypper"}
    INSTALL = {"arch": "pacman -S --needed --noconfirm -- ripgrep", "debian": "apt-get install -y -- ripgrep",
               "fedora": "dnf install -y -- ripgrep", "suse": "zypper --non-interactive install -- ripgrep"}

    def each(self):
        for family, key in FAMILY_SAMPLE.items():
            with self.subTest(family=family):
                self.log.write_text("")
                for path in (self.root / "var").glob("*"):
                    shutil.rmtree(path)
                self.tools("sudo", "pacman", "apt-get", "apt-cache", "dnf", "zypper")
                self.release(key)
                yield family

    def test_installs_after_checking_repositories(self):
        for family in self.each():
            out, _ = self.cli("install", "--yes", "ripgrep")
            self.assertIn(self.INSTALL[family], out)
            calls = self.calls()
            install = [c for c in calls if c.startswith(self.INSTALL[family])]
            self.assertEqual(len(install), 1, calls)
            queried = [c for c in calls if "ripgrep" in c and c not in install and not c.startswith("sudo")]
            self.assertTrue(queried and calls.index(queried[0]) < calls.index(install[0]), calls)
            if os.geteuid() != 0:
                self.assertIn(f"sudo {self.INSTALL[family]}", calls)

    def test_password_notice_before_a_privileged_repository_check(self):
        # dnf and zypper check the repositories through sudo/pkexec: Core says so
        # first, so the password prompt is never the first thing on screen
        for family, key in FAMILY_SAMPLE.items():
            for prefix in (["sudo"], ["pkexec"], []):
                with self.subTest(family=family, prefix=prefix):
                    tool = prime_distro.ADAPTERS[family]
                    rel = prime_distro.detect({"ID": key})
                    out, seen = io.StringIO(), []

                    def query(package, prefix, out=out, seen=seen):
                        seen.append(out.getvalue())
                        return "yes"
                    with mock.patch.object(prime_distro, "privilege_prefix", return_value=prefix), \
                            mock.patch.object(prime_distro.shutil, "which", side_effect=lambda n: "/usr/bin/" + n), \
                            mock.patch.object(tool, "query", side_effect=query), \
                            mock.patch.object(prime_distro.subprocess, "run", return_value=mock.Mock(returncode=0)), \
                            contextlib.redirect_stdout(out):
                        self.assertEqual(prime_distro.run_install(rel, ["ripgrep"], yes=True, interactive=True), 0)
                    lines = out.getvalue().splitlines()
                    notice = [line for line in lines if "needs your password" in line]
                    self.assertTrue(seen, "the repositories were checked")
                    if family in ("fedora", "suse") and prefix:
                        self.assertEqual(len(notice), 1, lines)
                        self.assertIn("about to check the enabled", notice[0])
                        self.assertIn(f"({prefix[0]} {tool.manager})", notice[0])
                        self.assertTrue(all("needs your password" in before for before in seen), seen)
                        install = [i for i, line in enumerate(lines) if self.INSTALL[family] in line]
                        self.assertLess(lines.index(notice[0]), install[0])
                    else:
                        self.assertEqual(notice, [], lines)

    def test_password_notice_from_the_command(self):
        if os.geteuid() == 0:
            self.skipTest("running as root: sudo is not used")
        for family in self.each():
            out, _ = self.cli("install", "--yes", "ripgrep")
            has = "needs your password" in out
            self.assertEqual(has, family in ("fedora", "suse"), out)

    def test_unavailable(self):
        for family in self.each():
            _, err = self.cli("install", "--yes", "ripgrep", code=prime_distro.UNAVAILABLE, STUB_MISSING="ripgrep")
            self.assertIn("not in the enabled", err)
            self.assertFalse([c for c in self.calls() if self.INSTALL[family] in c])

    def test_offline(self):
        hints = {"arch": "pacman -Syu", "debian": "apt-get update", "fedora": "dnf makecache",
                 "suse": "zypper refresh"}
        for family in self.each():
            for path in (self.root / "var").glob("*"):
                shutil.rmtree(path)
            _, err = self.cli("install", "--yes", "ripgrep", code=prime_distro.OFFLINE, STUB_OFFLINE="1")
            self.assertIn("offline", err)
            self.assertIn(hints[family], err)

    def test_missing_manager(self):
        for family in self.each():
            self.drop(self.MANAGERS[family])
            _, err = self.cli("install", "--yes", "ripgrep", code=prime_distro.MISSING)
            self.assertIn(f"{self.MANAGERS[family]} is not installed", err)

    def test_needs_confirmation_without_terminal(self):
        for _ in self.each():
            _, err = self.cli("install", "ripgrep", code=prime_distro.CONFIRM)
            self.assertIn("--yes", err)
            self.assertEqual(self.calls(), [])

    def test_sudo_password_without_terminal(self):
        if os.geteuid() == 0:
            self.skipTest("running as root: sudo is not used")
        for _ in self.each():
            _, err = self.cli("install", "--yes", "ripgrep", code=prime_distro.PRIVILEGES, STUB_SUDO_PASSWORD="1")
            self.assertIn("sudo needs a password", err)

    def test_no_sudo(self):
        if os.geteuid() == 0:
            self.skipTest("running as root: no administrator tool needed")
        for _ in self.each():
            self.drop("sudo")
            _, err = self.cli("install", "--yes", "ripgrep", code=prime_distro.PRIVILEGES)
            self.assertIn("administrator rights", err)

    def test_manager_failure_passes_through(self):
        for _ in self.each():
            _, err = self.cli("install", "--yes", "ripgrep", code=100, STUB_FAIL="100")
            self.assertIn("exit code 100", err)


class Roles(Base):
    def desktop(self, name, *tools):
        self.drop(*TOOLS)
        self.tools(*tools)
        return {"XDG_CURRENT_DESKTOP": name} if name else {}

    def preview(self, env, *args, code=0):
        return self.cli("open", *args, "--preview", code=code, **env)

    def test_terminal_per_desktop(self):
        for name, tool in [("Hyprland", "kitty"), ("GNOME", "ptyxis"), ("KDE", "konsole"),
                           ("XFCE", "xfce4-terminal"), ("ubuntu:GNOME", "ptyxis"),
                           ("mate", "mate-terminal"), ("lxqt", "qterminal"), ("cosmic", "cosmic-term")]:
            with self.subTest(desktop=name):
                env = self.desktop(name, tool, "konsole")
                self.assertEqual(self.preview(env, "terminal")[0], tool)
                self.tools("xdg-terminal-exec")
                self.assertEqual(self.preview(env, "terminal")[0], "xdg-terminal-exec")
        env = self.desktop("sway")
        _, err = self.preview(env, "terminal", code=prime_distro.MISSING)
        self.assertIn("xdg-terminal-exec", err)

    def test_display_per_desktop(self):
        for name, tool, line in [("GNOME", "gnome-control-center", "gnome-control-center display"),
                                 ("KDE", "systemsettings", "systemsettings kcm_kscreen"),
                                 ("XFCE", "xfce4-display-settings", "xfce4-display-settings"),
                                 ("X-Cinnamon:GNOME", "cinnamon-settings", "cinnamon-settings display"),
                                 ("MATE", "mate-display-properties", "mate-display-properties"),
                                 ("LXQt", "lxqt-config-monitor", "lxqt-config-monitor"),
                                 ("sway", "wdisplays", "wdisplays"),
                                 ("Hyprland", "nwg-displays", "nwg-displays"),
                                 ("Hyprland", "prime-system-settings", "prime-system-settings --page display")]:
            with self.subTest(desktop=name, tool=tool):
                self.assertEqual(self.preview(self.desktop(name, tool), "display")[0], line)
        env = self.desktop("GNOME")
        _, err = self.preview(env, "display", code=prime_distro.MISSING)
        self.assertIn("gnome-control-center", err)
        _, err = self.preview(self.desktop("sway", "gnome-control-center"), "display", code=prime_distro.MISSING)
        self.assertIn("wdisplays", err)
        _, err = self.preview(self.desktop("other", "gnome-control-center"), "display", code=prime_distro.MISSING)
        self.assertIn("no display settings tool", err)

    def test_files_open_a_path(self):
        folder = self.tmp / "two words"
        folder.mkdir()
        env = self.desktop("KDE", "xdg-open", "dolphin")
        self.assertEqual(self.preview(env, "files", str(folder))[0], f"xdg-open '{folder}'")
        self.assertEqual(self.preview(env, "files")[0], f"xdg-open {self.home}")
        self.cli("open", "files", str(folder), **env)
        self.assertIn(f"xdg-open {folder}", self.calls())
        self.assertEqual(self.preview(self.desktop("KDE", "dolphin"), "files", str(folder))[0],
                         f"dolphin '{folder}'")
        self.assertEqual(self.preview(self.desktop("", "gio"), "files", str(folder))[0],
                         f"gio open '{folder}'")
        _, err = self.preview(env, "files", str(self.tmp / "nowhere"), code=prime_distro.MISSING)
        self.assertIn("does not exist", err)
        self.preview(env, "terminal", str(folder), code=1)
        _, err = self.preview(self.desktop("sway"), "files", code=prime_distro.MISSING)
        self.assertIn("xdg-open", err)

    def test_app_kinds(self):
        apps = self.tmp / "share/applications"
        apps.mkdir(parents=True)
        (apps / "org.gnome.Calculator.desktop").write_text(
            "[Desktop Entry]\nType=Application\nName=Calculator\nExec=calc\nCategories=Utility;Calculator;\n")
        env = self.desktop("GNOME", "gtk-launch")
        self.assertEqual(self.preview(env, "calculator")[0], "gtk-launch org.gnome.Calculator.desktop")
        env = self.desktop("KDE", "gio")
        self.assertEqual(self.preview(env, "calculator")[0],
                         f"gio launch {apps / 'org.gnome.Calculator.desktop'}")
        _, err = self.preview(env, "music", code=prime_distro.MISSING)
        self.assertIn("No music app", err)

    def test_fast_lookup_and_user_overrides(self):
        import prime_apps as apps
        folders = [self.home / ".local/share", self.tmp / "share"]
        for folder in folders:
            (folder / "applications").mkdir(parents=True)
        entry = "[Desktop Entry]\nType=Application\nName=Notes\nCategories=TextEditor;\n"
        for name in ("obsidian.desktop", "other.desktop"):
            (folders[1] / "applications" / name).write_text(entry)
        override = folders[0] / "applications/obsidian.desktop"
        with mock.patch.dict(os.environ, self.env), mock.patch.object(apps, "_data_dirs", return_value=folders):
            with mock.patch.object(apps, "installed", side_effect=AssertionError("unnecessary full scan")):
                self.assertEqual(apps.resolve("notes"), "obsidian.desktop")
            for contents in (entry + "Hidden=true\n", entry + "NoDisplay=true\n", "broken", "x" * 1048577):
                override.write_text(contents)
                self.assertEqual(apps.resolve("notes"), "other.desktop")
                self.assertNotIn("obsidian.desktop", apps.installed())
            override.unlink()
            os.mkfifo(override)
            self.assertEqual(apps.resolve("notes"), "other.desktop")
            tmp = self.home / ".config/prime/shortcut-apps.json.tmp"
            tmp.parent.mkdir(parents=True)
            sentinel = self.home / "keep"
            sentinel.write_text("unchanged")
            tmp.symlink_to(sentinel)
            apps.choose("notes", "other.desktop")
            self.assertEqual(sentinel.read_text(), "unchanged")

    def test_check_only_inspects_the_host(self):
        self.release("arch")
        self.tools(*TOOLS)
        info = json.loads(self.cli("check", "--json", XDG_CURRENT_DESKTOP="KDE")[0])
        self.assertTrue(info["desktop_base"])
        self.assertEqual(info["tools"]["display"], "systemsettings")
        self.assertFalse(info["display_environment"])
        self.assertIn("git", info["native_apps"])
        self.assertNotIn("git", info["flatpak_apps"])
        self.assertFalse(self.calls())
        self.assertEqual(list(self.home.iterdir()), [])


class Removal(Base):
    def extracted(self):
        """The Core and add-on archive contents, laid out as tools/package-core.sh extracts them."""
        listed = [p.rstrip("/") for p in (*prime_core_files.CORE_ARCHIVE, *prime_core_files.ADDONS_ARCHIVE)]
        self.assertIn("layer/lib/prime_distro.py", listed)
        folder = self.tmp / "unpacked/prime-123456789abc"
        for item in listed:
            source = ROOT / item
            target = folder / item
            target.parent.mkdir(parents=True, exist_ok=True)
            (shutil.copytree if source.is_dir() else shutil.copy2)(source, target)
        return folder

    def test_archive_lists_every_module_core_imports(self):
        script = (ROOT / "tools/package-core.sh").read_text()
        self.assertIn("paths CORE_ARCHIVE", script)
        self.assertIn("paths ADDONS_ARCHIVE", script)
        listed = prime_core_files.CORE_ARCHIVE
        imported = set(re.findall(r"^import (prime_\w+)", CORE.read_text(), re.M))
        for library in (ROOT / "layer/lib").glob("prime_addon_*.py"):
            imported |= set(re.findall(r"^import (prime_\w+)", library.read_text(), re.M))
        for module in imported | {"prime_distro", "prime_roles", "prime_core_files"}:
            self.assertIn(f"layer/lib/{module}.py", listed)
        self.assertIn("layer/lib/prime_catalogue.json", listed)

    def test_remove_core_keeps_personal_data(self):
        folder = self.extracted()
        core = folder / "layer/bin/prime-core"
        self.tools("xdg-open")
        run = lambda *a, code=0: subprocess.run([str(core), *a], env=self.env, capture_output=True,
                                                text=True, stdin=subprocess.DEVNULL)
        self.assertEqual(run("create", "studio", "--role", "files").returncode, 0)
        personal = self.home / ".config/prime/addons.d/studio"
        before = sorted(p.relative_to(self.home) for p in self.home.rglob("*"))
        preview = run("remove-core", "--preview")
        self.assertEqual(preview.returncode, 0, preview.stderr)
        self.assertIn(f"Would remove {folder}", preview.stdout)
        self.assertTrue(folder.is_dir())
        (folder / "notes.txt").write_text("mine")
        refused = run("remove-core")
        self.assertNotEqual(refused.returncode, 0)
        self.assertIn("notes.txt", refused.stderr)
        (folder / "notes.txt").unlink()
        (folder / "layer/lib/__pycache__").mkdir()
        (folder / "layer/lib/__pycache__/prime_distro.cpython-313.pyc").touch()
        unasked = run("remove-core")
        self.assertEqual(unasked.returncode, prime_distro.CONFIRM, unasked.stderr)
        self.assertIn("run again with --yes", unasked.stderr)
        self.assertTrue(folder.is_dir(), "nothing is removed without agreement")
        done = run("remove-core", "--yes")
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertFalse(folder.exists())
        self.assertEqual(list(folder.parent.iterdir()), [])
        self.assertTrue((personal / "portable.json").is_file())
        self.assertIn("Personal add-ons stay", done.stdout)
        self.assertEqual(sorted(p.relative_to(self.home) for p in self.home.rglob("*")), before)

    def test_remove_core_with_personal_addons(self):
        folder = self.extracted()
        core = str(folder / "layer/bin/prime-core")
        subprocess.run([core, "create", "studio", "--role", "files"], env=self.env, check=True,
                       capture_output=True)
        keep = self.home / ".config/prime/settings.json"
        keep.write_text("{}")
        subprocess.run([core, "remove-core", "--personal-addons", "--yes"], env=self.env, check=True,
                       capture_output=True)
        self.assertFalse(folder.exists())
        self.assertFalse((self.home / ".config/prime/addons.d").exists())
        self.assertTrue(keep.is_file())
        backups = list((self.home / ".local/share/prime/addon-backups").glob("studio--removed-*"))
        self.assertEqual(len(backups), 1, "a personal add-on is moved to a backup, never deleted")
        self.assertTrue((backups[0] / "portable.json").is_file())

    def test_remove_core_only_acts_on_core_integration_files(self):
        """Audit 2: a record naming a file outside Core's integration folders is ignored,
        even if the file carries Core's marker and mentions this Core."""
        folder = self.extracted()
        core = folder / "layer/bin/prime-core"
        marker = f"# Written by Prime Core for the add-on zz; x\nnotes mentioning {core}\n"
        mine = self.home / "Documents/mine.txt"
        mine.parent.mkdir(parents=True)
        mine.write_text(marker)
        data = self.home / ".local/share"
        escape = data / "applications/../mine2.txt"
        escape.parent.mkdir(parents=True, exist_ok=True)
        (data / "mine2.txt").write_text(marker)
        ours = data / "applications/prime-addon-zz--a.desktop"
        ours.write_text(marker)
        records = self.home / ".local/state/prime/addon-integrations"
        records.mkdir(parents=True)
        (records / "zz.json").write_text(json.dumps([str(mine), "../../Documents/mine.txt",
                                                     "applications/../mine2.txt",
                                                     "applications/prime-addon-zz--a.desktop"]))
        result = subprocess.run([str(core), "remove-core", "--preview"], env=self.env, capture_output=True,
                                text=True, stdin=subprocess.DEVNULL)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("mine.txt", result.stdout)
        self.assertNotIn("mine2.txt", result.stdout)
        self.assertIn(f"Would remove {ours}", result.stdout)
        subprocess.run([str(core), "remove-core", "--yes"], env=self.env, check=True, capture_output=True)
        self.assertTrue(mine.is_file())
        self.assertTrue((data / "mine2.txt").is_file())
        self.assertFalse(ours.exists())

    def test_refuses_checkouts_and_the_desktop(self):
        _, err = self.cli("remove-core", "--preview", code=1)
        self.assertIn("source checkout", err)
        folder = self.extracted()
        managed = self.home / ".local/share/prime-linux"
        managed.parent.mkdir(parents=True)
        folder.rename(managed)
        (managed / ".git").mkdir()   # the desktop's copy is a git checkout too
        result = subprocess.run([str(managed / "layer/bin/prime-core"), "remove-core"], env=self.env,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("prime-uninstall", result.stderr)
        self.assertTrue(managed.is_dir())


class Catalogue(unittest.TestCase):
    def test_every_family_is_answered(self):
        apps = prime_distro.catalogue()
        self.assertIn("blender", apps)
        for app, entry in apps.items():
            with self.subTest(app=app):
                for family in ("arch", "debian", "fedora", "suse"):
                    self.assertIn(family, entry)
                for key, value in entry.items():
                    if key in ("note",):
                        continue
                    if value is None:
                        self.assertTrue(entry.get("flatpak"), f"{app}/{key} needs a Flatpak")
                    elif key == "flatpak":
                        self.assertRegex(value, r"^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}$")
                    else:
                        self.assertRegex(value, r"^[a-zA-Z0-9][a-zA-Z0-9.+_-]*$")


class CompatibilityPage(unittest.TestCase):
    def test_cells_come_only_from_results(self):
        with tempfile.TemporaryDirectory() as folder:
            tsv = Path(folder) / "results.tsv"
            rows = ["distro\timage\tcheck\tresult\tdetail",
                    "fedora\tfedora:latest\tdetection\tpass\tok", "fedora\tfedora:latest\tstatus_text\tpass\tok",
                    "fedora\tfedora:latest\tinstall_native\tfail\tboom",
                    "fedora\tfedora:latest\tplan_folder\tpass\tok"]
            tsv.write_text("\n".join(rows) + "\n")
            page = subprocess.run([sys.executable, str(ROOT / "tools/core-compatibility.py"), str(tsv), "abc"],
                                  capture_output=True, text=True, check=True).stdout
        line = next(l for l in page.splitlines() if l.startswith("| Fedora |"))
        cells = [c.strip() for c in line.strip("|").split("|")]
        self.assertEqual(cells[2], "pass")
        self.assertTrue(cells[4].startswith("fail (install_native"))
        self.assertEqual(cells[5], "not tested")
        self.assertEqual(cells[6], "not tested")
        self.assertNotIn("verified", cells[7])
        self.assertEqual(cells[8], "no")


if __name__ == "__main__":
    unittest.main(verbosity=2)
