# Known limitations

What Prime v2026.12.3-rc.6 does not do yet, and what has not been checked the
way it will be before a final release. Each item says what the evidence is.

## Where Prime runs

- **The complete desktop runs only on CachyOS and Arch Linux.** The installer
  needs pacman and stops on other distributions. Installer, session, update
  and recovery tests exist only for CachyOS and Arch.
- **Other distributions get Prime Core only.** Debian, Ubuntu, Fedora and
  openSUSE Leap and Tumbleweed passed detection, command planning, package
  installation and portable actions in containers
  ([Compatibility](COMPATIBILITY.md)). Distributions with no adapter, such as
  Alpine, get desktop actions and a clear refusal for package requests.
- **Desktop integration outside Prime is verified only as planned commands.**
  The containers had no graphical session. Opening the file manager, terminal
  or display settings on GNOME, KDE Plasma and Xfce was checked as the command
  Core would run, not by launching windows.
- **Image-based systems and RHEL-compatible systems are covered by unit tests
  only.** Fedora Silverblue, Kinoite and openSUSE MicroOS (Flatpak only) and
  RHEL-likes (often needing EPEL) were not installed for real.

## Boot menus and snapshots

- **Going back after a bad update isn't possible on every computer, and never
  automatic.** It needs Btrfs and Snapper, and depends on the boot menu, on UEFI
  or BIOS, and on whether the kernel changed. See the table in
  [Recovery](RECOVERY.md#undo-a-system-update).
- **Recovering a computer that won't start has not been rehearsed.** Neither
  has starting a snapshot from Limine's or GRUB's menu. The
  [written steps](RECOVERY.md#the-desktop-wont-start), including the USB stick, are
  untested.
- **Limine and BIOS boot are covered by stubbed tests, not virtual machines.**
  For rc.6, GRUB and systemd-boot were tested in virtual machines (which snapshot
  service is switched on, not starting a snapshot). Limine
  detection and legacy BIOS layouts are tested with stand-in firmware data and
  files.
- **systemd-boot can't list snapshots.** Undo works only from a system that still
  starts, and not always after a kernel update. See [Recovery](RECOVERY.md#undo-a-system-update).
- **Legacy BIOS and unrecognised boot layouts need manual updates.** Nightly
  updates stop unless Prime can fingerprint the start-up files, and Prime doesn't
  offer to restore a snapshot from the desktop there.

## Desktop

- **Welcome's narrow layout was verified on a virtual display** at 1× and 2×
  scale, including half-tiled sizes. Real fractional scaling (such as 1.25× or
  1.5×) on a physical screen was not tested.
- **The desktop end-to-end suite did not fully pass in the virtual-machine
  runs.** Two checks failed for test-harness reasons that also occur on rc.5:
  the bar-strip visual check expects an opaque bar (Prime's bar is translucent),
  and one Whiteboard journey was flaky once (backlog D106, D107). Removing Prime
  left two failed timer units until this release's uninstall fix; that is
  fixed, verified once in a virtual machine.
- **Nemo's right-click actions and Open with were not verified in a live
  session.** The add-on toolkit's file-manager actions are checked as the files
  Core writes, not by right-clicking in a running Nemo.

## Add-ons

- **Add-on archives are checksum-verified, not signed.** Core checks an
  archive against its `.sha256` file, the release `SHA256SUMS`, or the
  checksum you pass. That shows the file is intact, not who made it. Compare
  the checksum with the one the author published.
- **"Runs commands" and "runs its own code" refusals are a safety net, not a
  sandbox.** Core refuses obvious mistakes and tricks, such as commands that
  point at start-up files. An add-on that runs commands or its own code can do
  anything your account can. Install one only if you trust who made it.
- **Ask Prime needs a local model server that you run yourself.** It connects
  on localhost only and downloads nothing. Outside the complete desktop its
  actions have nothing to open.

## Release history

- **Commits and tags up to v2026.12.3-rc.5 carry the maintainer's personal
  identity in their git metadata.** They are intentionally left unchanged:
  rewriting them would change published, signed history. Commits after rc.5
  use the project's neutral identity.

## Checks on physical computers

rc.6 has no recorded checks on physical computers yet. These are **pending the
owner**:

| Check | rc.6 status | Recorded for earlier versions |
| --- | --- | --- |
| Login to the Prime session | Pending owner | rc.5 was upgraded on the maintainer's laptop and desktop; the session, bar, dock and title bars passed afterwards. A fresh physical login was outside that pilot. |
| Bluetooth pairing | Pending owner | Pairing a Bluetooth device was outside the rc.5 pilot. rc.5 showed one Bluetooth control with the pairing applet running. |
| Displays | Pending owner | On 2026-12-12 an earlier version kept the desktop's display layout across a second display connecting and disconnecting. |
| Audio | Pending owner | On 2026-12-12 an earlier version played an audible test chime, confirmed by the owner. |
| Sleep and wake | Pending owner | On 2026-12-12 an earlier version recovered from a locked 38-second sleep, with the lock still in place after wake. |

Until those checks are recorded, treat rc.6 on physical hardware as a release
candidate: keep your previous desktop on the login screen and a recent
snapshot.
