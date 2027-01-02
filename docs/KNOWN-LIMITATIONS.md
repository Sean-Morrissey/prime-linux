# Known limitations

What Prime v2026.12.3-rc.9 does not do yet, and what has not been checked the
way it will be before a final release. Each item says what the evidence is.

## Where Prime runs

- **Portable previews.** The browser planner gives commands for a system you select. The Python preview requires Python 3.10 or newer. Neither confirms that repositories have the selected packages. The new Cinnamon, MATE, LXQt, Sway, Niri and COSMIC tool choices and the extra image-based system identifiers have fixture coverage only. Native package installation on Alpine remains unsupported. An explicit Flatpak plan is available even without a native adapter.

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
- **Automatic updates wait on some computers whenever a new kernel is ready.**
  The kernel is the core of the system. If a new one doesn't start, you need a
  way to start the old one. Prime can't offer that on a computer that starts with
  GRUB and keeps `/boot` on its own partition, or on one that starts with Limine
  without snapshots in its menu. On those computers:
  - While a new kernel is waiting, automatic updates install nothing at all,
    security fixes included, and Prime tells you about once a day. Leaving out
    only the kernel isn't safe on Arch or CachyOS.
  - **Update everything** still installs, but each time it installs system updates
    it ends as "needs attention" and says that startup recovery is unavailable.

  What to do: back up your files, then run **Update everything** yourself. The
  same can happen with other boot menus when Prime can't make or find a way back.
  The hold message doesn't name your boot menu yet (backlog D116).
- **"Startup recovery: available" is a check of the set-up, not a test.** Prime
  doesn't try to start the older system. On Limine it only looks whether the
  snapshot tool is installed, not whether it is switched on (backlog D117).
- **The USB steps have a known gap.** Going back to a snapshot from the USB stick
  can fail if `/etc/fstab` names the system by a number (`subvolid=`). The page
  doesn't check for that yet (backlog D122).
- **Limine and BIOS boot are covered by stubbed tests, not virtual machines.**
  For rc.6, GRUB and systemd-boot were tested in virtual machines (which snapshot
  service is switched on, not starting a snapshot). For rc.7, only systemd-boot
  was used. Limine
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
- **The desktop end-to-end suite did not fully pass in rc.6's virtual-machine
  runs, and has no recorded run for rc.7.** Two checks failed for test-harness
  reasons that also occur on rc.5: the bar-strip visual check expects an opaque
  bar (Prime's bar is translucent), and one Whiteboard journey was flaky once
  (backlog D106, D107).
- **Building the window title bars takes one to two minutes on a slow computer.**
  The plugin collection they come from is compiled on your computer. On a
  two-core laptop it took 1 minute 52 seconds after Welcome closed. You can use
  the desktop meanwhile (backlog D138).
- **After a Hyprland update, title bars can be missing until you press a button.**
  This is for computers where `sudo` asks for a password. Open **Check and fix**
  and choose **Set up title bars** (backlog D139).
- **Cancelling a Prime password box counts as one failed attempt.** On Arch, three
  quick cancels can still lock your account for ten minutes. Every password box
  then refuses the right password. Wait ten minutes and try again (backlog D140).
- **Accounts without administrator rights are offered the title-bar build but
  can't complete it** (backlog D141).
- **Keyboard variants, such as Dvorak, are not carried over when Prime is
  installed.** Only the layout is, such as US or German (backlog D142).
- **Nemo's right-click actions and Open with were not verified in a live
  session.** The add-on toolkit's file-manager actions are checked as the files
  Core writes, not by right-clicking in a running Nemo.

## Updates, help and Ask Prime

- **Computers on v2026.12.2, v2026.12.3-rc.6 or earlier refuse rc.7 and later until
  you move them by hand, once.** They trust only Prime's previous release key. Its
  passphrase was lost on December 22, 2026. Nobody can sign with it while that stays
  lost, so no update can bring them the new key. They keep the Prime they have, and nothing
  can tell them about newer versions except the message "Prime couldn't verify this
  release". The steps are in
  [Install](INSTALL.md#moving-a-computer-to-the-new-release-key). They were tested
  in virtual machines that start with systemd-boot, with a throwaway key standing in
  for the new one, but not on a physical computer.
- **The install commands in the guides stop until `stable` has a release signed
  with the new key.** They check for the new key, and v2026.12.2, the current stable
  release, is signed with the previous one. Nothing is installed when they stop.
- **While you run a release candidate, Prime is "ahead of its update channel".**
  The candidate is newer than the version on the `stable` channel. rc.6 called
  that "already up to date", so you see those words until rc.7 is installed and
  the new ones afterwards. Nothing is wrong: system and app updates carry on, and
  Prime waits for the next release on its channel.
- **"Release … verified" on a first install checks less than it sounds.** With no
  Prime on the computer yet, the installer checks the release against the key in
  the same download. Compare the key's fingerprint with the published one first;
  the [install commands](INSTALL.md#install-the-release) do that for you (backlog
  D118).
- **The three permission levels for Ask Prime currently behave the same.** Welcome
  and Settings → AI Assistant offer Always ask, Everyday changes and Everything I
  ask. Whichever you pick, Prime asks before every change the assistant wants to
  make. Everyday requests that Prime knows without the assistant, such as "wifi
  off", are done at once.
- **With your yes, the assistant can switch off the automatic screen lock.** Read
  the question before you allow it (backlog D121).
- **Get help can miss something private.** It hides names, addresses, passwords
  and keys by recognising patterns, and can miss one or hide too much. Read the
  report before you share it.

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

The following physical checks for rc.9 are pending. The first-login fixes were tried before
release, from an unsigned test copy, on one laptop with plain Arch: the keyboard
layout was repaired, two logins made no failed password attempt, and the title
bars appeared after one password.

| Check | rc.9 status | Recorded for earlier versions |
| --- | --- | --- |
| Login to the Prime session | Pending owner | rc.5 was upgraded on the maintainer's laptop and desktop; the session, bar, dock and title bars passed afterwards. A fresh physical login was outside that pilot. |
| Bluetooth pairing | Pending owner | Pairing a Bluetooth device was outside the rc.5 pilot. rc.5 showed one Bluetooth control with the pairing applet running. |
| Displays | Pending owner | On 2026-12-12 an earlier version kept the desktop's display layout across a second display connecting and disconnecting. |
| Audio | Pending owner | On 2026-12-12 an earlier version played an audible test chime, confirmed by the owner. |
| Sleep and wake | Pending owner | On 2026-12-12 an earlier version recovered from a locked 38-second sleep, with the lock still in place after wake. |

Until those checks are recorded, keep a recent snapshot and your previous
desktop available on the login screen when testing rc.9.
