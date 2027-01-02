# How Prime is put together

Prime Linux is a modular desktop and translation layer for Linux. The
distribution provides the kernel, file system, drivers and packages. Prime
provides a consistent desktop, integrated controls, automation and apps on top.
It reuses existing Linux software (Hyprland, Waybar, SwayNC, Kitty, Fish,
Nemo, Snapper, pacman, Flatpak) and adds its own interfaces only where new
behaviour is needed.

This page describes the code as it is in v2026.12.3-rc.7. The earlier design
for an image-based Fedora edition is parked; its notes are in
[BUILD-STATE-2026-09-27.md](BUILD-STATE-2026-09-27.md) and
[PRIME-LAYER.md](PRIME-LAYER.md) describes how the CachyOS layer replaced it.

## The layers

```mermaid
flowchart TB
    distro["Distribution<br/>kernel, file system, drivers, packages<br/>(any Linux; CachyOS or Arch for the complete desktop)"]
    adapters["Adapters<br/>package managers, desktop roles, app names<br/>layer/lib/prime_distro.py, prime_roles.py, prime_catalogue.json"]
    core["Prime Core<br/>prime-core: status, open, plan, install, add-on toolkit<br/>layer/bin/prime-core, layer/lib/prime_*.py"]
    addons["Add-ons<br/>official collection (layer/addons/) and your own (~/.config/prime/addons.d/)"]
    desktop["Complete Prime desktop<br/>Hyprland session, bar, dock, Settings, Welcome, updates, recovery<br/>install.sh, layer/ (CachyOS and Arch)"]
    distro --> adapters --> core --> addons
    core --> desktop
    addons --> desktop
```

The same picture as text:

```text
  Complete Prime desktop   Hyprland session, Settings, Welcome, updates, recovery   CachyOS / Arch
        ▲          ▲
        │          │
     Add-ons       │       Gaming, Coding, Creator, Student, Ask Prime, your own
        ▲          │
        │          │
   Prime Core ─────┘       prime-core: one command on every desktop
        ▲
        │
    Adapters               pacman, apt-get, dnf, zypper, Flatpak; GNOME, KDE, Xfce, Hyprland roles
        ▲
        │
  Distribution             kernel, file system, drivers, packages
```

Each layer only depends on the ones below it. Core runs without the complete
desktop. Add-ons run through Core on any desktop, and use more of themselves
on the complete desktop. The complete desktop uses Core for add-ons and app
requests.

## Where distribution-specific code lives

Portable code doesn't name a distribution. The parts that do are kept in a few
places, so another distribution means new adapters, not changes everywhere.

| Area | Distribution-specific? | Where |
| --- | --- | --- |
| Which system this is, and the native install command | Yes, one adapter per package family | `layer/lib/prime_distro.py` (pacman, apt-get, dnf, zypper, Flatpak on image-based systems) |
| App names per distribution | Yes, as data | `layer/lib/prime_catalogue.json` |
| Opening the files, terminal or display tool | Per desktop, not per distribution | `layer/lib/prime_roles.py` (GNOME, KDE Plasma, Xfce, Hyprland, then generic tools) |
| Which app a shortcut opens (music, notes, mail…) | No | `layer/lib/prime_apps.py` |
| Add-on manifests, trust summaries, packing | No | `layer/lib/prime_addon_kit.py`, `prime_addon_cli.py`, `prime_modules.py` |
| What a Core folder holds and how to remove it | No | `layer/lib/prime_core_files.py` |
| The desktop installer and package list | Yes: pacman, CachyOS and Arch | `install.sh`, `os/arch/packages.txt` |
| System pieces that run as root | Yes: pacman hooks, Snapper, systemd | `layer/system/` (installed to `/usr/local/lib/prime-linux`, `/etc`) |
| Desktop commands, configuration and session | Mostly Hyprland-specific, not distribution-specific | `layer/bin/`, `layer/default/`, `layer/systemd/` |
| One-time upgrade steps for existing accounts | No | `layer/migrations/` |

Core reads `ID` and `ID_LIKE` from `/etc/os-release`. Each adapter only builds
the argument list for the distribution's own tool and runs it without a shell.
A distribution with no adapter still gets desktop actions; package requests
explain what to do instead. [Compatibility](COMPATIBILITY.md) lists what was
tested on each one.

## Add-ons and trust

An add-on is a folder with a manifest, `portable.json`. On the complete
desktop it can also carry `addon.conf` (packages, setup hooks), shortcuts
(`hypr.conf`), bar items, menu rows, `.desktop` entries, programs in `bin/`
and user services in `systemd/`.

Core decides an add-on's kind from what the folder contains, never from what
the manifest says about itself:

| Kind | What it contains | Installing it from an archive needs |
| --- | --- | --- |
| portable | Only `open` (a desktop tool) and `launch` (a named app, optionally a Flatpak) actions, with no files or options passed, and only the manifest, text, icons and a menu that runs its own actions | the ordinary confirmation |
| runs commands | Any `exec` action, or any program that receives your files | `--allow-commands` |
| runs its own code | Programs, desktop settings, bar items, services, packages, setup hooks, or any file Core doesn't recognise | `--allow-code` |

Before installing, Core shows the kind, every file, every action and command
in full, and every system change. It refuses archives with links, hidden
files, paths outside the add-on, commands that point at start-up or shell
files, and more; [Making Prime add-ons](ADDON-DEVELOPMENT.md#trust-what-you-see-before-installing)
has the full list. Archives are checked against a checksum. They are not
signed.

The trust model, plainly:

- **Official add-ons** ship with Prime and are covered by the release
  signature on the complete desktop, or by the release checksums for the
  collection archive.
- **Add-ons you make** are yours. Core labels them by the same rules but
  doesn't ask for a flag.
- **Add-ons from someone else** are trusted only as far as you trust their
  author. The flags make you read the summary first. They are a safety net, not
  a sandbox: an add-on that runs commands or its own code can do anything your
  account can.

Installing an add-on never switches it on. On other desktops, enabling adds
only app-menu entries and file-manager actions, and never runs setup hooks,
shortcuts, bar items or services. On the complete desktop, enabling goes
through `prime-addon`, which runs the pack's setup and asks for your password
for packages. Disabling removes what enabling added and keeps the apps.

## Updates and recovery

The complete desktop has two kinds of update with separate recovery paths:

| What changes | How it updates | How to go back |
| --- | --- | --- |
| Prime itself (`~/.local/share/prime-linux`) | `prime-update` fetches the channel and checks it with `prime-release-verify`: on `stable` the new commit must carry a `v*` tag signed by a key in the `release-keys.asc` already on this computer, checked in a throwaway keyring. Then a fast-forward and the pending migrations | Forward only: a newer signed release. Desktop settings have their own backups |
| System packages | `prime-system-update` (root-owned, in `/usr/local/lib/prime-linux`): snapshot first, check, download everything, then install under an inhibitor so shutdown and sleep wait, then health checks | Only on Btrfs with Snapper: the pre-update snapshot, from the boot menu (Limine, GRUB) or from the desktop when the kernels and boot files still match. Never automatic; see [Recovery](RECOVERY.md#undo-a-system-update) |
| Desktop settings | A pacman hook saves a copy before each package update (newest 20 kept) | Settings → About & Help → Restore desktop settings |
| Your files | Not changed by updates | File History snapshots of your home folder on Btrfs, and backups to a drive |

Trust starts at install time: the key file a computer is installed with
decides every later update, and a new key can only arrive inside an update the
old key signed. Nothing that runs as root lives in a home folder.

The details are in [Updates and safety](UPDATES-AND-SAFETY.md), the release
process in [Releasing Prime Linux](RELEASE.md), and what to do when something
breaks in [Recovery](RECOVERY.md).

## What runs in the background

**Prime Core** runs only when you call it. It starts nothing, installs no
service and leaves no process behind.

**The complete desktop**, while you are signed in to the Prime session:

| What | When it runs |
| --- | --- |
| The bar (Waybar), dock, notifications (SwayNC), volume and brightness pop-ups, clipboard history, low-battery warning | For the whole session; they mostly update when something changes rather than by polling |
| Check and fix (`prime-doctor --login`, `prime-checkup.timer`) | At login, then once a day |
| Title-bar plugin check (`prime-hyprpm-watch.timer`) | Every 10 minutes; does nothing unless Hyprland's version changed or the title bars aren't loaded. Never asks for a password |
| Text-size sync (`prime-text-sync.path`) | Only when the text size setting file changes |
| Timetable reminders, automatic backups, night light, quiet hours | Only once you use the feature; their timers are off otherwise |

**System-wide** on the complete desktop:

| What | When it runs |
| --- | --- |
| The update check (`prime-system-update.timer`) | Hourly, and cheap: no network unless the policy, update hours, idle time, power and other checks all allow an update, at most one real check about every 20 hours. Does nothing when updates are set to Off |
| Desktop-settings backup (pacman hook) | Only during a package transaction |
| Snapper snapshots | Before each Prime update, and with `snap-pac` around package installs |
| Boot-menu snapshot service | Only for the boot menu in use: `limine-snapper-sync` on Limine, `grub-btrfsd` on GRUB, nothing on systemd-boot |

**Add-ons**: none of the official add-ons has a background service. The
Gaming pack's LACT service stays off until you open **Graphics card fans and
power**. Ask Prime talks to a model server only when you ask it something, and
only on localhost.

Prime adds no always-on service of its own beyond the session parts above.
Optional features stay off until you choose them.
