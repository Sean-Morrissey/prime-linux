# When something goes wrong

Start at the top. Each section says what to do, what it changes and what it
leaves alone. Prime never restarts the computer by itself.

| Problem | Go to |
| --- | --- |
| Part of the desktop looks wrong or stopped | [Check and fix](#check-and-fix) |
| The computer misbehaves after a system update | [Undo a system update](#undo-a-system-update) |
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

On a computer with Btrfs and Snapper, which the CachyOS installer sets up by
default, Prime takes a system snapshot before it updates the system and records
its number. That is what can be undone, with these limits:

- A snapshot covers the system (`/`), not your home folder.
- Without Btrfs and Snapper, or with snapshots switched off, there is no
  snapshot. Automatic updates then don't install; an update you start yourself
  still does, and can't be undone this way.
- `prime-update --prime`, which updates only Prime's own files in your home
  folder, takes no snapshot. A problem there is fixed by
  [a newer signed release](#recover-forward-with-a-signed-release).

Open **Settings → Updates → Undo the last update**, or run
`prime-update --undo` in a terminal. Both show the steps for this computer.
They depend on the boot menu:

| Boot menu | Snapshots in the boot menu | How to go back |
| --- | --- | --- |
| **Limine** (CachyOS default) | Yes, through `limine-snapper-sync` | Restart. In the boot menu open **Snapshots** and pick the one marked **Prime: before update** with the recorded number. The computer starts as it was. Check that it works, then ask for help before making that version permanent. Run from the snapshot in a terminal, `prime-update --undo` also offers to make it permanent with `sudo limine-snapper-restore`. |
| **GRUB** | Yes, through `grub-btrfs` and its `grub-btrfsd` service | Restart. Choose **snapshots** in the boot menu and pick **Prime: before update**. To keep it: open Btrfs Assistant → Snapper → select that snapshot → **Restore**, then restart. |
| **systemd-boot**, rEFInd and others | No. These menus can't start snapshots | Undo works from the running desktop. Open Settings → Updates → Undo the last update, follow the steps to restore the verified snapshot, and restart only when the app says the restore is complete. |
| Not Btrfs | No snapshots | An update can't be undone with a snapshot. Your files are never touched by updates. Put desktop settings back with [Restore desktop settings](#restore-desktop-settings). |

Before you restore anything:

- Save your work. Check **Settings → Updates → System snapshots** for
  **Prime: before update** with the recorded number. If it is missing, stop
  and ask for help.
- Check both the number and the full date and time before choosing
  **Restore** in Btrfs Assistant. Select the system target (`@` on a standard
  CachyOS layout). If you are unsure which target is right, stop.
- Prime compares the installed kernels, start-up images and boot files with
  what it recorded before the update. If they differ or can't be read, it
  withholds the restore shortcut.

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
switches on the right one. On systemd-boot it says that undo works from the
desktop instead.

Other repairs the health check can offer: set up system snapshots, take a
snapshot before every package install (`snap-pac`), and install Btrfs
Assistant to restore a snapshot from the desktop.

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
always refused.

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
