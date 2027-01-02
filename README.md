# Prime Linux

Prime Linux is a modular desktop and translation layer for Linux, from New Age
Organization LLC. It comes in two sizes: **Prime Core**, one command that works
beside the desktop you already have (tested in containers on Arch, CachyOS,
Debian, Ubuntu, Fedora and openSUSE), and the **complete Prime desktop**, which
runs on CachyOS and Arch Linux only. Your distribution keeps providing the
kernel, file system, drivers and packages. The complete desktop adds a
consistent look, integrated controls, automation and apps on top. It reuses
existing Linux software (Hyprland, Waybar, SwayNC, Kitty, Fish, Nemo) and adds
its own interfaces only where new behaviour is needed.

**Current release: v2026.12.2** (signed, public beta, MIT). **Release
candidate: v2026.12.3-rc.8**. This candidate adds keyboard focus, workspace,
dock and File History fixes to rc.7. Back up first and keep your previous
desktop available on the login screen.

## Three ways to use Prime

| | What you get | Runs on |
| --- | --- | --- |
| **Prime Core** | One command, `prime-core`, that opens your desktop's own tools, turns app requests into the right command for your package manager, and runs add-on actions. It starts nothing in the background | Any Linux desktop with Python 3.10 or newer |
| **Official add-ons** | Gaming, Coding, Creator, Student and Ask Prime: menus and actions for one kind of use, off until you choose them | Beside Core, or built into the complete desktop |
| **The complete Prime desktop** | A Hyprland session with Prime's bar, dock, Settings, Welcome, signed updates, snapshots and recovery | CachyOS and Arch Linux |

## What works where

From the [compatibility matrix](docs/COMPATIBILITY.md): the packaged Core and
add-on archives, in a fresh container per distribution. Containers have no
graphical session, so desktop integration was checked as the command Core
would run.

| Distribution | Detection | Command planning | Package installation | Portable actions | Desktop integration | Complete desktop |
| --- | --- | --- | --- | --- | --- | --- |
| CachyOS, Arch Linux | pass | pass | pass | pass | planned command only | yes |
| Debian stable, Ubuntu LTS | pass | pass | pass | pass | planned command only | no |
| Fedora | pass | pass | pass | pass | planned command only | no |
| openSUSE Leap, Tumbleweed | pass | pass | pass | pass | planned command only | no |
| Other (no adapter, e.g. Alpine) | pass | pass | refused with guidance | pass | planned command only | no |

What isn't covered yet is in [Known limitations](docs/KNOWN-LIMITATIONS.md).

## Quick start

**Try Prime without changing desktops.** This development branch adds two optional files for future releases. The [offline app planner and single-file Core preview](docs/CORE.md#try-prime-without-installing) let you compare app commands and check local tools. Earlier releases use the archives below.

Downloads are on the [releases page](https://github.com/sean-morrissey/prime-linux/releases).
Check them first; [Install](docs/INSTALL.md) shows how to check the checksums
and the release signature.

**Prime Core** on your current desktop:

```sh
tar -xzf prime-core-2026.12.3-rc.8.tar.gz
cd prime-*/
./layer/bin/prime-core status
./layer/bin/prime-core open files ~/Documents
./layer/bin/prime-core plan blender libreoffice
```

**The official add-ons**, beside Core (keep `SHA256SUMS` next to the archive):

```sh
./layer/bin/prime-core addon install-collection ../prime-addons-2026.12.3-rc.8.tar.gz
./layer/bin/prime-core addon status
./layer/bin/prime-core addon enable coding
```

**The complete desktop** on CachyOS or Arch. Testers should follow the
[rc.8 install and upgrade instructions](docs/releases/v2026.12.3-rc.8.md).
The stable install below requires the new release key. While `stable` still
points to v2026.12.2, this check will stop before installation.

```sh
git clone --branch stable https://github.com/sean-morrissey/prime-linux.git ~/prime-linux
cd ~/prime-linux
export V="$(git describe --tags --exact-match)"
bash -e -o pipefail -c '
  K="$(mktemp -d)"
  cleanup() { rm -rf -- "${K:?}"; }
  trap cleanup EXIT
  export GNUPGHOME="$K"
  gpg --batch --no-autostart --quiet --import layer/system/release/release-keys.asc
  git verify-tag --raw "refs/tags/$V" 2>&1 | grep "^\[GNUPG:\] VALIDSIG 0AE7A676C46F21B872496E1C16B2F32C7FC8B7F5 "
' && git checkout --quiet "refs/tags/$V" && bash install.sh
```

If it prints no `VALIDSIG` line, the installer didn't start: don't install that
copy. If `git` isn't found, install it first with `sudo pacman -Syu --needed git`.
Don't leave out `--branch stable`: without it you get the unsigned development
code in `main`, which is for testers.

Then sign out and choose **Prime** on the login screen. To see what the
installer would change first, or to install the release candidate from its
bundle, follow [Install](docs/INSTALL.md#the-complete-prime-desktop-cachyos-and-arch).
If you have never installed Linux, start with the [user guide](docs/USER-GUIDE.md).

## Screenshots

| Desktop | Login |
|---|---|
| ![The Prime desktop with its top bar](docs/screenshots/desktop.png) | ![The Prime login screen](docs/screenshots/login.png) |

| Settings · Home | Settings · Appearance | Settings · Privacy & Security |
|---|---|---|
| ![Settings home page](docs/screenshots/settings-home.png) | ![Appearance page with modes, accents and wallpapers](docs/screenshots/settings-appearance.png) | ![Privacy & Security page with the safety check](docs/screenshots/settings-security.png) |

| Welcome · Pick a look | Welcome · What will you use this computer for? |
|---|---|
| ![Welcome's look step with accent colours and wallpapers](docs/screenshots/welcome-look.png) | ![Welcome's uses step with the Gaming pack suggested](docs/screenshots/welcome-uses.png) |

Desktop, login and Settings were taken in test virtual machines with a made-up
account for v2026.12.2. The Welcome pictures were rendered with
`prime-welcome --screenshots` in a throwaway account on a virtual display for
rc.6. More, page by page, in the [Settings audit folder](docs/audits/phase2-settings/).

## Everyday use on the complete desktop

- **Super+Space** finds apps, settings and files. Search works without an AI
  account.
- **Super+I** opens Settings. Updates has the automatic-update choices.
- **Super+H** checks the desktop and fixes what it safely can. Scheduled
  checkups tell you when something needs attention.
- **Super+/** lists every keyboard shortcut.
- You can return to your previous desktop by signing out and choosing it on the
  login screen.

## Documentation

| Page | For |
| --- | --- |
| [Install](docs/INSTALL.md) | Downloading, checking, installing, upgrading and removing each part |
| [User guide](docs/USER-GUIDE.md) | First-time Linux users: install CachyOS, then Prime, then everyday use |
| [Prime Core](docs/CORE.md) | Every `prime-core` command and exit code |
| [Add-ons](docs/ADDONS.md) | The official add-ons and the examples |
| [Making Prime add-ons](docs/ADDON-DEVELOPMENT.md) | Writing, testing and sharing your own |
| [Packs](docs/PACKS.md) | What each pack sets up on the complete desktop |
| [Recovery](docs/RECOVERY.md) | Undoing an update, snapshots, restoring settings, removing Prime |
| [Updates and safety](docs/UPDATES-AND-SAFETY.md) | How updates, snapshots and the safety defaults work |
| [Architecture](docs/ARCHITECTURE.md) | How the layers fit together, trust, and what runs in the background |
| [Compatibility](docs/COMPATIBILITY.md) | Test results per distribution |
| [Known limitations](docs/KNOWN-LIMITATIONS.md) | What isn't done or checked yet |
| [Release notes for rc.8](docs/releases/v2026.12.3-rc.8.md) | What's new, upgrade steps and release files |
| [Changelog](CHANGELOG.md) | Every release |

## Status and roadmap

Prime is in **public beta**.

- **Done in v2026.12.2:** the Settings app. Every page was built, tested and
  audited: Wi-Fi, Bluetooth, sound, displays, keyboard and shortcuts, power,
  accounts, backup to a drive, privacy and security, appearance and the rest.
- **In v2026.12.3 (release candidates):** hardware-aware pack suggestions, a
  quieter bar, fewer background timers, and the modular split into Prime Core,
  add-ons and the complete desktop.
- **Next:** the shell and daily use (Control Center, notifications, screen
  capture, window snapping and workspaces, search, quick pop-ups from the bar),
  Files and app store basics, accessibility basics, and a visual polish pass.
- **Later:** cloud sync, an add-on marketplace with signed add-ons, deeper
  accessibility, and schedules that follow sunset and sunrise.

Open items and the decisions behind them are in the [backlog](docs/audits/phase2-settings/BACKLOG.md).

## How Prime is built

Prime is built with AI coding agents, directed and released by a person. That
is the process, and it is on record in this repository.

- **Direction.** Sean, the maintainer, sets what Prime should do, decides the
  acceptance criteria for each phase, and makes every ship or no-ship decision.
- **Implementation.** AI coding agents write the code and the tests, one item
  per commit, and report what was proven and what wasn't.
- **Independent audits.** At each phase gate, a different AI model from the one
  that wrote the code audits the code and the screens. Its findings are fixed
  or logged before release. The reports are kept in [docs/audits](docs/audits/),
  including the ones that failed a candidate.
- **Test-first fixes.** A finding is fixed together with a test that fails
  without the fix.
- **The release gate.** [`tools/run-gate.sh`](tools/run-gate.sh) runs every
  test suite registered in [its list](docs/audits/phase1-close/tests.tsv), each
  in a throwaway home folder or a container, including a scan for personal
  information and a clean install. It prints how many suite runs that was;
  one suite is on the list twice, so runs are not all different suites. Release candidates
  are also installed and upgraded in real-boot virtual machines, and on
  physical computers before wider rollout. The record for v2026.12.2 is the
  [Phase 2 gate report](docs/audits/phase2-settings/gate-2026-12-20.md).
- **Signed releases.** From v2026.12.3-rc.7 on, each release tag is signed with
  Prime's new release key, fingerprint `0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5`.
  The passphrase of the key before it was lost on December 22, 2026, so releases no
  longer use or trust that one. A computer that already has Prime is
  [moved to the new key by hand, once](docs/INSTALL.md#moving-a-computer-to-the-new-release-key).
  Computers on the stable channel check that signature before they accept an
  update to Prime.
  v2026.12.3-rc.6 was signed by an AI agent, once, on the maintainer's
  instruction. From now on only the maintainer authorises and runs signing;
  agents prepare and verify ([who signs](docs/RELEASE.md#who-signs)).

What this doesn't claim: the code is not hand-written, and an audit by a model
is not a professional security review. If you find a problem, see
[SECURITY.md](SECURITY.md) or open an issue.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md), the [changelog](CHANGELOG.md) and the
[release requirements](docs/RELEASE.md). The maintainer's own desktop-to-repo
workflow is in [docs/DESKTOP-SYNC.md](docs/DESKTOP-SYNC.md).
