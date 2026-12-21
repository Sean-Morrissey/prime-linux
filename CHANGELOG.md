# Changelog

What changed in each release, in the words a person using Prime would use.
Versions are calendar-based (`YEAR.MONTH.N`); see [docs/RELEASE.md](docs/RELEASE.md).

## v2026.12.3-rc.1 — 2026-12-21

Release candidate. A quieter, sturdier desktop: the top bar stops waking the processor every second, and Prime's own tests can no longer change the account they run in.

### Fixed

- **The top bar uses far less power.** The music controls, volume, recording dot and keyboard layout now update when something changes instead of re-checking every second or two. Measured on two computers, the bar's helpers use about 92–93% less processor time. A media control also disappears within a few seconds of its player closing.
- **The drag-and-drop bar can't fall behind.** If the optional drag-and-drop bar was built for an older Waybar than the one installed, Prime uses the standard bar and says so once, instead of running an outdated copy.
- **Workspace clicks on Hyprland 0.57.** Prime read Waybar's version wrongly (it took the time stamp of Waybar's first message), so the fix for workspace clicks on Hyprland 0.57 could never switch on. Fixed.
- **Updates tidy up after themselves.** A background service that Prime no longer ships is removed from your account on the next update, instead of leaving a broken link behind.
- **Tests never touch the real account.** The pack tests refuse to run outside a throwaway account, and git settings always go to a temporary file. They once replaced the owner's git name and email.

## v2026.12.1 — 2026-12-17

Fixes graphical updates launched from the top bar so the update window survives desktop reloads, community apps install cleanly without a terminal, and the bar counter refreshes immediately after an update.

### Fixed

- **Top-bar update window & counter refresh.** Launching *Update everything* from the top bar now runs in its own user scope so restarting the desktop session no longer closes the update window before it finishes and shows restart advice; the bar's cached update count is invalidated immediately when an update run completes, and its tooltip breaks down System, Community, and Flatpak counts.
- **Community (AUR) updates from the Prime window.** Approving community app updates in the graphical updater now passes confirmation and Prime's graphical password prompt (`sudo -A`) to `paru`, preventing silent EOF aborts when no terminal is attached (while preserving interactive prompts in a terminal), and dismissing the picker declines optional community updates cleanly.

## v2026.12.0 — 2026-12-16

First signed public release under the MIT License (`Copyright (c) 2026 Sean Morrissey`), verified end-to-end on stock CachyOS hardware.

### New & Fixed

- **Graphical setup and safer updates.** Install from a graphical launcher, verify signed releases before switching versions, back up desktop preferences before package updates, and review Snapper recovery snapshots before restoring.
- **Clean distribution.** Excluded personal helper payloads from distribution, added offline search/settings suggestions with optional local-only AI connection, and preserved user customizations across desktop upgrades.
- **Hardware & lock screen polish.** Verified cold boot, SDDM → Prime login, Wi-Fi, PipeWire audio, Intel iHD/Vulkan GPU acceleration, S3 sleep/wake, title bars (`hyprbars`), and PAM lock/unlock; removed the deprecated `general:grace` option for `hyprlock` 0.9.8 compatibility.

## v2026.10.0 — 2026-10-03

The first release. Everything below is new because there is nothing before it.

### New

- **The desktop.** Hyprland with a top bar, a dock that appears when the pointer
  touches the bottom edge, a side bar that hides until the pointer reaches the left
  edge, five workspaces that keep their apps, and title bars with minimise, maximise
  and close. Super+Space searches, Super+I opens Settings, Super+/ lists every
  shortcut, Super+arrows snap a window to half the screen.
- **Settings, in plain words.** Display, Sound, Wi-Fi & Network, Printers, Graphics,
  Processor, Dock, Top Bar, Windows & Workspaces, Lock & Sleep, Startup Apps,
  Accessibility, Privacy & Security, Updates, Troubleshooting, About & Help.
- **Updates that can be undone.** Nightly updates in a window you choose, a snapshot
  before every update on a btrfs disk, the snapshots listed in the boot menu, and
  Undo an update when something goes wrong.
- **A health check** (Super+H) that reports in sentences and offers a button for each
  repair rather than a command to type.
- **File History** — snapshots of your home disk, and Get a file back.
- **Packs** you turn on and off: gaming, coding, creator, student, AI.
- **The assistant**, with a permission level you set, a toolbox it is allowed to use,
  and a tutor mode that teaches rather than does.
- **Remove Prime** from Settings → Troubleshooting: puts the computer back as it was,
  restores the files it replaced, and keeps your Prime settings in `~/.config-backups`.

### Upgrading

Nothing to do — this is the first release. Installing is one line in the
[README](README.md).
