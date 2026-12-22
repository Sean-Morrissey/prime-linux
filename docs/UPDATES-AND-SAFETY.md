# Updates and safety

How Prime Linux keeps a CachyOS machine current, what it does to lower the risk of
a bad update, how a beginner undoes one where the computer supports it, and which safety defaults it sets. Status 2026-10-01.

## What the person sees

- **Nothing, most nights.** Updates install during *update hours* (03:00–06:00 by
  default), a safety snapshot first, a health check after. In the morning one
  notification: *"Updated while you were away — 212 update(s), all good."*
- **Prime menu → Update → Update settings** (`prime-updates-settings`): four choices
  in plain words — **Automatic (recommended)**, **Ask me first**, **Only security
  fixes**, **Off** — plus update hours, pause for a week, update now, undo.
- **Update everything** (`prime-update`): five numbered steps, every failure says
  what happened, whether anything changed, and what to do next.
- **Undo the last update** in Settings checks the saved number against the
  system snapshot list. If an update needs repair, follow the warning before
  restarting. Prime compares installed kernel versions and image hashes with
  the snapshot. If they differ or cannot be read, it withholds the shortcut.
  Prime also checks the startup file fingerprint recorded before installation.
  Older snapshots without this record do not offer graphical restore.
  Back up recent files first. **Open Btrfs Assistant** opens the app without
  restoring anything. The app asks separately for permission to manage snapshots. Under **Snapper → Browse/Restore**,
  select the system target (`@` on a standard CachyOS layout). If you are
  unsure which target is correct, stop. Select the saved row and click
  **Unlock** if necessary. Check both the number and the complete
  “Prime: before update” date and time before choosing **Restore**.
  If either differs, stop. The terminal command `prime-update --undo` also
  provides boot menu instructions and a Limine option when already running
  from a snapshot.

## Pieces

| File (in `layer/`) | Installed to | Runs as |
|---|---|---|
| `system/updates/prime-system-update` | `/usr/local/lib/prime-linux/` | root (timer, or `sudo` from prime-update) |
| `system/updates/prime-system-update.{service,timer}` | `/etc/systemd/system/` | — |
| `system/updates/updates.conf` | `/etc/prime/updates.conf` (created once, kept) | read by the updater |
| `system/libalpm/prime-desktop-backup-all` + `system/zz-prime-desktop-backup.hook` | `/usr/share/libalpm/scripts/`, `/etc/pacman.d/hooks/` | root → each user via `runuser` |
| `system/security/90-prime-security.conf` | `/etc/sysctl.d/` | — |
| `bin/prime-security` | also copied to `/usr/local/lib/prime-linux/` | user (report), root (`apply`) |
| `system/install-system.sh` | — | root: `install / uninstall / status / needs-update` |
| `bin/prime-update`, `bin/prime-update-policy`, `bin/prime-updates-settings`, `bin/prime-doctor` | `~/.local/share/prime-linux` | user |

**Rule: nothing that runs as root lives in a home folder.** The timer and the pacman
hook run root-owned copies; `prime-update` re-copies them (with the person's
password) when the layer changes (`install-system.sh needs-update`).

## The update, step by step (`prime-system-update apply`)

1. **Ready?** pacman lock free (waits for another installer; removes a lock left by
   a crash only when no package tool is running), ≥ `MIN_FREE_GB` on `/`, ≥ 120 MB
   on the boot partition (a kernel that doesn't fit = a computer that doesn't start).
2. **Snapshot** before refreshing package databases or changing signing keys.
   Nightly system updates stop before package refresh unless Snapper returns a positive snapshot number
   and Prime can fingerprint startup files. The check covers EFI executables, kernel
   and initial RAM disk images, microcode and configuration files in `/boot` and
   `/efi` when present. It requires an EFI executable and a kernel with an initial
   RAM disk, or a unified kernel image under `EFI/Linux`. Legacy BIOS and
   unrecognized layouts need manual updates. A matching fingerprint detects
   changes to the covered files but cannot guarantee that a machine will start.
   Prime only replaces the recorded recovery point when an install is pending.
   Manual runs honor `SNAPSHOTS=auto|require|off`. A failed snapshot attempt stops either mode.
   Even a failed download or an empty manual check can leave a snapshot.
3. **Check** with `pacman -Sy` and retry mirror failures.
4. **Update signing keys** separately when needed (`archlinux-keyring` or `cachyos-keyring`).
5. **Download packages** with `pacman -Suw`. A failed download stops the full upgrade.
   Signing keys may already have changed.
6. **Install** from the cache (`pacman -Su`) under `systemd-inhibit` (no shutdown,
   sleep or lid-close). Runs in its own session with HUP/INT/PIPE ignored, so closing
   the window or Ctrl+C can't interrupt it. The service never SIGKILLs (`SendSIGKILL=no`).
   Stopped part-way → retried once; still stuck → *broken*, the person is told.
7. **System App Store apps** (`flatpak update --system`).
8. **Health:** `pacman -Dk`; every installed kernel has its `vmlinuz` + initramfs and
   mkinitcpio reported no error — otherwise rebuild (`mkinitcpio -P` /
   `limine-mkinitcpio` / dracut); services that failed *since the update* (not
   before) are restarted, then reported; new `.pacnew` files counted with advice;
   restart advice when the kernel (or systemd/glibc/mesa/Hyprland/firmware) changed.
9. **Report:** `/var/lib/prime-linux/updates/last-run.json` (readable by everyone, no
   secrets), `history.log`, the full pacman log of the run (newest 7 kept).

### What the result says

**Update everything** and `prime-system-update status` report each part on its own
line. `last-run.json` holds the same parts:

| Line | Field | Values |
|---|---|---|
| Installed | `install` | `completed`, `nothing_to_install`, `unfinished`, `not_installed` |
| Health checks | `health` | `passed`, `problems`, `failed`, `not_run` |
| Safety snapshot | `snapshot_result` | `created`, `failed`, `unavailable`, `off`, `not_attempted` |
| Startup recovery | `startup_recovery` | `available`, `unavailable`, `not_checked` |
| Restart | `restart` | `yes`, `soon`, `no` |
| Your own files | `personal_backup` | always `not_included`: updates never back up your files. The window adds the date of your last backup, if there is one |

**Startup recovery** means the system from before the update can still be started
if a new kernel doesn't work. It is available when Prime made a verified copy of
the startup files (simple systemd-boot computers), or when snapshots appear in the
boot menu with their own kernel: Limine with `limine-snapper-sync`, or GRUB with
`grub-btrfs` running and `/boot` not on a partition of its own. Prime checks that
these are set up. It does not test-start the snapshot.

An update that installed without a snapshot or without startup recovery ends as
*needs attention*, never as a plain success, even when every health check passed.

**Kernel updates wait for you when startup recovery is unavailable.** The
automatic run then installs nothing, because Arch doesn't support leaving one
package out. It says so once a day and keeps the last install's recovery point.
A copy can't be made while a restart for an earlier kernel is still due, so
restart first in that case. Otherwise back up your files and run
**Update everything**, which warns and then installs.

## When the system needs repair

Prime never reboots automatically. A failed package repair or startup-image rebuild
requires attention. On the standard kernel layout Prime checks for nonempty kernel
and startup files after rebuilding. This check does not establish bootability.
Systems with the Limine hook use their own image layout and rely on the rebuild result.

A broken run records `recovery-required` in the updater state directory, keeps the
original snapshot number if available, and suppresses restart advice. The hourly
cycle exits with code 5 so the service reports a failure. Unattended installs stay
paused even if someone changes the schedule or clears the ordinary failure count.

Keep the machine running. Open **Settings → Updates → Undo the last update**.
Check the recorded number against **System snapshots**. A recorded number alone
cannot confirm that a snapshot still exists. Try **Update everything** once.
A manual run that passes the health checks clears the pause. If the warning
remains, get help before restarting. Keep a separate backup of personal files.

For release testing, use a disposable CachyOS guest. Record the starting system
version and a test document in a separate home subvolume. Run an update, match
the saved number to the actual snapshot, then follow the bootloader instructions
below. Verify the earlier version and test document after restoring and again
after a normal boot. Repeat for each supported bootloader.

### Rehearsing a computer that won't start

Not done yet for any boot menu. Until it is, [Recovery](RECOVERY.md#the-desktop-wont-start)
says so. Use a virtual machine with nothing you need in it, **never your own
computer**: a CachyOS install from the normal installer, on Btrfs, with the boot
menu being tested. Do it once each for Limine, GRUB and systemd-boot, then once
with Limine set up for BIOS instead of UEFI.

1. Install Prime, save a test document in the home folder, and run **Update
   everything** when updates are waiting. Note the snapshot number. Shut down and
   copy the virtual disk, so each test can start from here.
2. **The desktop fails.** In a terminal: `sudo mv /usr/bin/Hyprland /usr/bin/Hyprland.off`,
   then restart. Follow part 1 of the recovery page. Pass: you reach a text login,
   and `prime-update --undo` shows steps that match this boot menu.
3. **The start fails.** From the copied disk: `sudo rm -r /usr/lib/modules/"$(uname -r)"`,
   then restart. Follow part 2 (Limine, GRUB), then on a fresh copy part 3. Pass:
   the computer starts, `uname -r` matches a folder in `/usr/lib/modules`, and the
   test document is there. Restart once more and check again.
4. Write down the date, boot menu, UEFI or BIOS, whether `/boot` is its own
   partition, and which step failed or needed other words. Then correct the
   recovery page and [Known limitations](KNOWN-LIMITATIONS.md).

## The nightly decision (`cycle`, hourly timer)

Hourly and cheap: no network until all of these hold.
- policy not *off*, not paused, fewer than `FAIL_LIMIT` (2) failed runs in a row
  (then it waits for a person — `prime-update` or `clear-failure`);
- at most one real check per ~20 h;
- **inside update hours** and the person is away (`IDLE_MINUTES`, or screen locked);
  or **overdue** (`CATCH_UP_DAYS`, the computer is off at night) and the person is
  away; or overdue twice over (someone at it every night) — nothing restarts anyway;
- **no game or fullscreen window** (gamescope, wineserver, Steam games, a fullscreen
  Hyprland window); **power**: on AC, or battery ≥ `MIN_BATTERY`; not **metered**;
  no other package tool running; enough disk.

Policies: **auto** installs; **ask** sends one notification with *Install now* (opens
`prime-update`, the person consents with their password); **security** does a full
update only when `arch-audit` reports a fix waiting, at least every
`SECURITY_MAX_DAYS` (weekly without arch-audit) — Arch does not support partial
upgrades, so "security only" means *when*, not *which*; **off** does nothing.

**AUR packages are never installed unattended** — built from volunteer scripts no one
reviews (malware has been found there). The nightly run mentions waiting AUR updates
once; `prime-update` asks before running `paru -Sua`.

Notifications reach the desktop through the person's own session manager
(`systemd-run --user -M user@`). During quiet hours (22–08) only critical ones show;
the rest arrive as one summary at the next login (`prime-updates-settings
--login-summary`, called by `prime-doctor --login`).

## Undo

Undo isn't possible on every computer, and nothing goes back by itself. Prime
doesn't write snapshot boot entries for Limine or GRUB: it switches on the tools
that do. A desktop restore is offered only when the kernels and boot files match
the recorded ones. A BIOS start has no EFI file, which `boot_digest` needs, and on
Limine and GRUB each new snapshot changes the boot menu's own file, so expect it
to be withheld there. `prime-recovery` can start a snapshot once on a plain systemd-boot layout.
[Recovery](RECOVERY.md#undo-a-system-update) has the table for people, and what to
do when the computer won't start.

| Boot menu | Snapshots in the menu via | Prime checks | Making it permanent |
|---|---|---|---|
| Limine (CachyOS default) | `limine-snapper-sync` (snapper plugin) | package installed, service enabled | `sudo limine-snapper-restore` (offered by `prime-update --undo`) |
| GRUB | `grub-btrfs` + `grub-btrfsd` | service enabled, `grub-btrfs-overlayfs` hook | Btrfs Assistant → Snapper → Restore |
| systemd-boot / rEFInd | — (can't list snapshots) | Btrfs Assistant installed | Btrfs Assistant from the running desktop, when the check passes |
| not btrfs | — | says updates can't be undone | desktop settings only (Restore desktop settings) |

The boot loader is read from the `LoaderInfo` EFI variable (works without root).
`prime-doctor` reports all of this and flags a computer started from a snapshot.

## Safety defaults (`prime-security`)

- **Firewall: ufw** — CachyOS ships it switched on, it has app profiles, one tool
  avoids two firewalls fighting. Incoming denied; allowed only from private ranges
  (10/8, 172.16/12, 192.168/16, fe80::/10, fd00::/8): mDNS (printers, casting), and
  when installed Steam Remote Play / local transfers, KDE Connect, LocalSend. Routed
  traffic is left as CachyOS set it (Docker/libvirt keep working). firewalld in charge
  → left alone.
- **sysctl** (`90-prime-security.conf`): no ICMP redirects in/out, no source routing,
  RFC 1337. Deliberately *not* disabling user namespaces (Flatpak, Steam, Chrome),
  not ptrace_scope ≥ 2 (debuggers), not ip_forward (Docker). CachyOS already sets the rest.
- **SSH** stays off; if it is on, the report says how exposed it is (every network?
  passwords?) and `prime-security ssh off|on` (on = home network only).
- **Report** (`prime-security`): firewall + open ports, SSH, automatic updates and
  last update, signature checking, AUR count, kernel protections, screen lock,
  private-file permissions, disk encryption. `prime-security fix-permissions` (run
  quietly at each login) keeps `~/.config/prime`, `ai.key`, `~/.config-backups` private.

## Tests

- `bash backends/arch/test-system-update.sh` — 103 sandbox checks, no root, fake
  pacman/snapper/systemctl (the updater refuses test mode if any resolves to the real one).
- `bash backends/arch/test-system-in-container.sh` — 26 checks in a clean Arch
  container as user *alex*; `FULL=1` adds a real update through the updater (29).
- The older bootc-style supervisor in `backends/arch/` keeps its P0 fixes (idle units,
  rollback loop bounded): `test-autoupdate.sh` 40, `test-idle.sh` 9, `test-boot-health.sh` 7.
