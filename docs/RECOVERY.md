# When something goes wrong

Start at the top. Each section says what to do, what it changes and what it
leaves alone. Prime never restarts the computer by itself.

| Problem | Go to |
| --- | --- |
| Part of the desktop looks wrong or stopped | [Check and fix](#check-and-fix) |
| The computer misbehaves after a system update | [Undo a system update](#undo-a-system-update) |
| The desktop, or the whole computer, doesn't start | [The desktop won't start](#the-desktop-wont-start) |
| You lost or overwrote one of your files | [Get a file back](#get-a-file-back) |
| The bar, dock, theme or shortcuts changed after an update | [Restore desktop settings](#restore-desktop-settings) |
| Prime's own code broke after an update | [Recover forward with a signed release](#recover-forward-with-a-signed-release) |
| The install stopped half-way | [A failed or interrupted install](#a-failed-or-interrupted-install) |
| An add-on causes trouble | [An add-on misbehaves](#an-add-on-misbehaves) |
| You want Prime off the computer | [Remove Prime Core](#remove-prime-core) or [Remove the complete desktop](#remove-the-complete-desktop) |

Keep a separate backup of your personal files. System snapshots and desktop
backups don't replace one. Settings → Storage & Backup can back up your home
folder to a drive.

## Check and fix

Press **Super+H**, or open **Settings → About & Help** and choose the health
check. Prime checks the desktop, repairs what it safely can, and gives a
button for anything it can't fix. It never edits your own config files and
never needs your password for the check itself.

Prime also checks quietly at every login and once a day while you stay signed
in, and tells you only about problems that are new. If a part of the desktop
crashes again and again, systemd stops it and Prime says which part stopped and
where the fix is. **Super+W** restarts the bar.

The repairs behind the buttons are fixed, named actions, such as switching
the firewall back on or setting up system snapshots. Those that need
administrator rights ask for your password in a Prime window.

## Undo a system update

**This isn't possible on every computer, and Prime never goes back by itself.**
What you can do depends on the disk, the boot menu and what the update changed.

Prime takes a system snapshot before it updates system packages when the disk is
Btrfs and Snapper is set up, which the CachyOS installer does by default. A
snapshot covers the system (`/`), not your home folder and not a separate boot
partition. Without snapshots, automatic updates stop, and **Update everything**
still updates after saying that no snapshot is possible. An update of Prime
itself takes none. A problem there is fixed by
[a newer signed release](#recover-forward-with-a-signed-release).

Open **Settings → Updates → Undo the last update**, or run
`prime-update --undo` in a terminal. Both show the steps for this computer.

| This computer | Start an older snapshot from the boot menu | Go back from the running desktop | If it can't start at all |
| --- | --- | --- | --- |
| **Limine**, Btrfs + Snapper | Yes, if the package `limine-snapper-sync` is installed. CachyOS's installer adds it; Prime doesn't, unless you press the health check's button | Seldom: see Prime's check below | Boot menu, then [USB stick](#3-repair-from-a-usb-stick) |
| **GRUB**, Btrfs + Snapper | Yes, through `grub-btrfs` and `grub-btrfsd`. If `/boot` is its own partition, a snapshot from before a kernel update may not start | Seldom: see Prime's check below | Boot menu, then USB stick |
| **systemd-boot**, Btrfs + Snapper | No | Yes, if Prime's check passes. On a plain layout Prime offers **Try once** instead | USB stick |
| **rEFInd** or a boot menu Prime can't recognise | No, not through Prime | Yes, if Prime's check passes | USB stick |
| **Old-style BIOS** start (not UEFI), any boot menu | As above for Limine and GRUB | No: Prime's check needs UEFI start-up files, so it declines. Automatic updates stop too | Boot menu if it lists snapshots, then USB stick |
| **Not Btrfs**, or Snapper isn't set up | No | No | USB stick, repair only: there is nothing to go back to |

**Prime's check** compares the installed kernels, start-up images and boot files
with what it recorded before the update. If anything differs, for example because
the update brought a new kernel, it doesn't offer the normal restore: an older
system with a newer kernel may not start. On Limine and GRUB the list of
snapshots is itself one of those files and changes with each new snapshot, so
expect the check to decline there and use the boot menu.

How far this has been tested: **Try once**, returning, and keeping were tested in
virtual machines and on two real computers, with systemd-boot. Starting a
snapshot from Limine's or GRUB's menu, BIOS computers, and the USB steps below
have **not** been tested by Prime.

**From the boot menu (Limine, GRUB).** Restart. Open **Snapshots** in the boot
menu and pick **Prime: before update** with the recorded number. If it starts,
check that it works. Then:

- Limine: ask for help before making that version permanent. In a terminal,
  `prime-update --undo` offers to do it with `sudo limine-snapper-restore`.
- GRUB: open Btrfs Assistant → Snapper → select that snapshot → **Restore**, then
  restart. If starting the snapshot stops with a read-only error, it needs a
  one-time setting that the health check names.

**From the desktop.** Open **Settings → Updates → Undo the last update** and
follow the steps. If the check fails, stop there. **Try once** appears only on
systemd-boot with UEFI, a separate `@home`, and one fixed default entry (stock
CachyOS remembers the last entry instead, so it isn't offered there). It starts
the older system one time; the next restart returns you to the current one. After
a kernel update it also needs the updated system to have started once.

Before you restore anything:

- Save your work. Check **Settings → Updates → System snapshots** for
  **Prime: before update** with the recorded number. If it is missing, stop
  and ask for help.
- Check both the number and the full date and time before choosing
  **Restore** in Btrfs Assistant. Select the system target (`@` on a standard
  CachyOS layout). If you are unsure which target is right, stop.

If you are already running from a snapshot, `prime-update --undo` says so. To
change your mind, restart and pick the normal entry at the top of the boot
menu.

### When the update needs repair

If an update stops part-way, Prime records that the system needs repair and
pauses automatic updates. `prime-update --undo` then says **Do not restart
yet**. Keep the computer running and:

1. Look for **Prime: before update** with the recorded number in Settings →
   Updates → System snapshots.
2. Try **Settings → Updates → Update everything** once. A run that passes the
   health checks clears the pause.
3. If the warning stays, keep that screen open and get help before restarting.

### Snapshots in the boot menu

Prime switches on the service that adds snapshots to the boot menu only for
the boot menu this computer actually starts with: `limine-snapper-sync` on
Limine, `grub-btrfsd` on GRUB (with `inotify-tools`, which it needs), and
neither on systemd-boot. If a check says the boot menu doesn't list snapshots,
the health check offers **Snapshots in the boot menu**, which installs and
switches on the right one. On systemd-boot there is no such button.

Other repairs the health check can offer: set up system snapshots, take a
snapshot before every package install (`snap-pac`), and install Btrfs
Assistant to restore a snapshot from the desktop.

## The desktop won't start

Try these in order. The first two change little. You don't need the desktop, or
Prime's servers. Read this page on a phone or another computer.

### 1. The computer starts, but the desktop doesn't

On the login screen, choose your previous desktop. If that works, use
[Undo a system update](#undo-a-system-update) from there.

If there is no login screen, or only a black one, press **Ctrl+Alt+F3** (on some
laptops Ctrl+Alt+Fn+F3). Sign in with your user name and password; nothing shows
while you type the password. Ask what this computer can do, and change nothing yet:

```sh
~/.local/share/prime-linux/layer/bin/prime-update --undo
```

- It says **Do not restart yet**: run the same command without `--undo` to finish
  the update, and restart only when that ends without errors.
- It shows steps for the boot menu: follow them. `sudo systemctl reboot` restarts.
- Don't run an ordinary update first. It would replace the recorded snapshot
  with one of the system as it is now.

On **systemd-boot**, where Prime offers **Try once**, the same thing works without
the desktop. Use the number `prime-update --undo` shows instead of `123`. The
first line must print a date followed by `trial`; if it prints anything else, stop:

```sh
sudo /usr/local/lib/prime-linux/prime-system-update review-recovery 123
sudo env PRIME_ALLOW_REAL_SYSTEM_CHANGES=yes /usr/local/lib/prime-linux/prime-system-update stage-recovery 123
sudo systemctl reboot
```

That starts the older system once. Restart again to return, then run the second
line with `cancel-recovery` in place of `stage-recovery 123`, so updates can
continue.

### 2. The computer doesn't start: use the boot menu

Restart and watch for the boot menu (hold **Space**, or press **Esc**, if it goes
by too fast).

- **Another kernel is listed** (for example one marked LTS): try it first. It
  changes nothing.
- **Limine or GRUB with snapshots listed**: pick **Prime: before update**, as in
  [Undo a system update](#undo-a-system-update).
- **systemd-boot, rEFInd, or no snapshots listed**: go on to the USB stick.

### 3. Repair from a USB stick

**These steps have not been rehearsed on a failed computer.** They follow the
standard CachyOS disk layout. If anything looks different from what is described,
stop and ask someone who knows Linux. Copy important files to another drive first;
from the USB system you can open your disk in the file manager.

Start the computer from the CachyOS USB stick you installed from, connect to the
internet, open a terminal, and don't start the installer. Type the lines one at a
time and read what each prints. Find your system disk:

```bash
sudo -i
bash
lsblk -f                           # the large "btrfs" (or ext4) partition is the system
ROOT=/dev/nvme0n1p2                # ← change this to yours
# Encrypted (it says crypto_LUKS)? Unlock it, then use the unlocked name:
# cryptsetup open "$ROOT" system && ROOT=/dev/mapper/system
```

**First try to finish the update.** This is the smaller change, and the only
choice without snapshots.

```bash
mount -o subvol=@ "$ROOT" /mnt     # not Btrfs: mount "$ROOT" /mnt
arch-chroot /mnt                   # now you are "inside" your own system
mount -a                           # its boot partition and home folder
rm -f /var/lib/pacman/db.lck
pacman -Syu
if command -v limine-mkinitcpio; then limine-mkinitcpio; else mkinitcpio -P; fi
exit
umount -R /mnt
```

Restart without the stick. If it still doesn't start and you have snapshots, start
from the stick again, set `ROOT` again, and **go back to a snapshot**:

```bash
mount -o subvolid=5 "$ROOT" /mnt
ls /mnt                            # must list @ and @home; if not, stop
grep -H '<description>' /mnt/@/.snapshots/*/info.xml    # find "Prime: before update"; the number is in the path
N=123                              # ← change this to that number
ls /mnt/@/.snapshots/$N/snapshot   # must list bin, etc, usr…; if not, stop

mv /mnt/@ /mnt/@broken             # the broken system is kept, not deleted
btrfs subvolume snapshot /mnt/@broken/.snapshots/$N/snapshot /mnt/@
rmdir /mnt/@/.snapshots && mv /mnt/@broken/.snapshots /mnt/@/.snapshots
umount /mnt
```

The boot partition still holds the newer kernel. Put the older one back, or the
older system may not start:

```bash
mount -o subvol=@ "$ROOT" /mnt
arch-chroot /mnt
mount -a
if command -v limine-mkinitcpio; then
    limine-mkinitcpio
else
    for m in /usr/lib/modules/*/; do
        [ -f "$m/pkgbase" ] && install -Dm644 "$m/vmlinuz" "/boot/vmlinuz-$(cat "$m/pkgbase")"
    done
    mkinitcpio -P
fi
exit
umount -R /mnt
```

Restart without the stick. If Secure Boot is on, the copied kernel may need signing
again, so ask for help before this step. To change your mind before restarting,
mount with `subvolid=5` again and swap the names back: `mv /mnt/@/.snapshots
/mnt/@broken/`, `mv /mnt/@ /mnt/@older`, `mv /mnt/@broken /mnt/@`. Data that Docker
or virtual machines keep in their own subvolumes stays in `@broken`. Keep
`@broken` until everything has worked for a while.

Your home folder isn't touched by any of this.

## Get a file back

On CachyOS's standard layout, with your home folder on its own Btrfs
subvolume, Prime keeps File History: automatic, read-only snapshots of your
home folder, hourly, daily, weekly and monthly. Open **Settings → Storage →
Get a file back**, or run `prime-file-history`, pick a moment, and your home
folder opens in Files as it was then. Copy the file back. On any other disk
layout it says so and changes nothing.

## Restore desktop settings

System snapshots don't cover your home folder, so Prime saves your desktop
settings separately. A copy is saved before every package update, and the
newest 20 are kept.

Open **Settings → About & Help → Restore desktop settings** and pick a copy.
The copy labelled **before-desktop-upgrade** holds the preferences from before
a desktop upgrade. **Undo the last change made here** brings back the settings
saved just before you restored.

In a terminal:

```sh
prime-desktop-backup list              # the saved copies
prime-desktop-backup save "before my changes"
prime-desktop-backup restore           # pick a copy and put it back
```

Package snapshots and desktop settings have separate recovery paths. Restoring
one doesn't touch the other.

## Recover forward with a signed release

If an update to Prime's own code breaks the desktop, don't go back to an older
Prime version. On Hyprland 0.57, an older version leaves the migrated
configuration pointing at a file that no longer exists. The installer also
refuses to put an older Prime over a newer one.

The fix comes as a newer signed release. Prime's maintainers revert the faulty
change on top of the current release, test it against upgraded accounts, sign
it and publish it on the channel. Your computer then installs it the normal
way, through **Settings → Updates → Update everything** or `prime-update`, and
checks its signature with the key already on the computer. The procedure for
maintainers is in [Releasing Prime Linux](RELEASE.md#recovering-desktop-code-after-an-upgrade).

While you wait:

- Use [Restore desktop settings](#restore-desktop-settings) for a settings
  problem.
- Use [Undo a system update](#undo-a-system-update) if the problem came with
  system packages.
- Sign out and choose your previous desktop on the login screen. Prime leaves
  it in place.

If `prime-update` says Prime's own files were changed on this computer, it can
put those changes aside and then update: `prime-update --set-aside`. Nothing
is thrown away; `git stash pop` in `~/.local/share/prime-linux` brings the
changes back. If it says this computer has commits that weren't sent, Prime
won't move them for you.

If `prime-update` says it couldn't verify a release, nothing was installed.
Try again later. A release that isn't signed by the key on your computer is
always refused. Prime's release key changed with v2026.12.3-rc.7: a computer with an
earlier version has to be [moved to the new key by hand, once](INSTALL.md#moving-a-computer-to-the-new-release-key).

## A failed or interrupted install

The installer records each step. Run it again from the same folder:

```sh
bash install.sh             # picks up where it stopped
bash install.sh --fresh     # redoes every step
bash install.sh --dry-run   # says what it would do, changes nothing
```

The full log of each run is in `~/.local/state/prime/logs/`. Anything the
installer replaced was copied to `~/.config-backups/prime-install-TIME/`
first.

With the graphical setup window: if you cancelled the password prompt, choose
**Try again**. After an interruption, open the same setup folder again.
**Open logs** shows the record. If setup can't verify a release, wait for a
trusted replacement; it never installs an unsigned fallback.

If the Prime session doesn't start, choose your previous desktop on the login
screen and run the installer again from a terminal there. On a finished
install it redoes every step, which repairs it.

## An add-on misbehaves

Switch it off first. That removes its menu, shortcuts, bar items and services,
and keeps your files and the apps it installed.

On the complete desktop, open **Settings → Apps → Packs and add-ons**, or:

```sh
prime-addon disable NAME
prime-addon check NAME        # what is wrong, in plain words
```

With Prime Core on another desktop:

```sh
prime-core addon disable NAME
prime-core addon remove NAME          # one you installed from an archive
prime-core addon remove NAME --purge  # also delete its settings and data
```

`remove` deletes an add-on you installed from an archive. One you made
yourself is moved to `~/.local/share/prime/addon-backups/` instead. The
official add-ons can't be removed, only switched off. An add-on that runs
commands or its own code can change anything your account can; switching it
off doesn't undo what it already did. See [Add-ons](ADDONS.md).

## Remove Prime Core

From the Core folder:

```sh
./layer/bin/prime-core remove-core --preview    # what would be removed
./layer/bin/prime-core remove-core              # lists everything, then asks
```

It deletes the extracted folder, with the official add-ons in it, and the
app-menu entries and file actions this Core added. Your personal add-ons in
`~/.config/prime/addons.d` stay; add `--personal-addons` to move them to a
backup. Apps you installed stay; remove them with your package manager or
Flatpak. It refuses a folder that holds files Core didn't ship, a source
checkout, or the complete desktop's own copy.

## Remove the complete desktop

Save your work, sign out, choose your previous desktop on the login screen and
sign in. Then:

```sh
~/.local/share/prime-linux/layer/bin/prime-uninstall --dry-run   # what it would do
~/.local/share/prime-linux/layer/bin/prime-uninstall
```

It uses the installer's record to put back the config files it replaced, the
theme, icons and fonts, switches off the system services Prime switched on,
and removes Prime's services, commands, app-list entries and update hook. Your
Prime settings are moved to `~/.config-backups`. Installed packages stay unless
you add `--packages`, which removes only those nothing else needs.

## Getting help

**Settings → About & Help** shows the details to share when you ask for help.
The install logs are in `~/.local/state/prime/logs/`. The last system update is
recorded in `/var/lib/prime-linux/updates/last-run.json`, which holds no
secrets. To report a security problem, see [SECURITY.md](../SECURITY.md).
