# Installing Prime

Prime comes in three parts. Install only the parts you want.

| Part | What it is | Where it runs |
| --- | --- | --- |
| **Prime Core** | A small command, `prime-core`, that opens your desktop's own tools, translates app requests for your package manager, and runs add-on actions | Any Linux desktop with Python 3.10 or newer |
| **Official add-ons** | Gaming, Coding, Creator, Student and Ask Prime | Beside Core, or already inside the complete desktop |
| **Complete Prime desktop** | Hyprland, Waybar, SwayNC, Kitty, Fish, Nemo and Prime's own Settings, Welcome, updates and recovery, set up together | CachyOS and Arch Linux only |

What was tested on each distribution is in [Compatibility](COMPATIBILITY.md).
What is not covered yet is in [Known limitations](KNOWN-LIMITATIONS.md).

The examples use version `2026.12.3-rc.9`. Use the version you downloaded.

## Release files

Every release on the [GitHub releases page](https://github.com/sean-morrissey/prime-linux/releases)
has these files:

| File | What it is |
| --- | --- |
| `prime-core-VERSION.tar.gz` | Prime Core: the `prime-core` command, its documentation, the manifest schema and the example add-ons |
| `prime-addons-VERSION.tar.gz` | The official add-on collection, installed beside Core |
| `prime-addon-toolkit-VERSION.tar.gz` | Material for writing add-ons |
| `prime-desktop-VERSION.tar.gz` | The complete desktop's source at the release tag |
| `prime-desktop-VERSION.bundle` | The same source as a git bundle, with the signed release tag. Use it to install or upgrade the complete desktop without GitHub |
| `prime-linux-VERSION-source.tar.gz` | The whole repository at the release tag |
| `SHA256SUMS-uncompressed` | The SHA-256 checksum of each `.tar.gz` after decompressing it, listed under its `.tar` name. Use it to compare a rebuilt archive (see below) |
| `SHA256SUMS` | The SHA-256 checksum of every file above |
| `SHA256SUMS.asc` | The release key's signature on `SHA256SUMS` |

Builds that offer the [portable preview](CORE.md#try-prime-without-installing) also include **prime-core-VERSION.pyz**, **prime-planner-VERSION.html** and a small copy of the public key named **prime-release-keys.asc**. Earlier releases use the archives.

## Check what you downloaded

A checksum only shows that a file arrived intact. The signature on
`SHA256SUMS` shows that the checksums are the ones the Prime release key
signed. From v2026.12.3-rc.7 on, Prime releases are signed with the new Prime
release key. Its fingerprint is:

```text
0AE7 A676 C46F 21B8 7249  6E1C 16B2 F32C 7FC8 B7F5
```

v2026.12.3-rc.6 and earlier were signed with the previous key,
`9E04 CC6D CD67 F5DC 95FE  CB86 54BB D887 7226 7D63`.

Put the files in one folder. Check the signature in a throwaway keyring, so no
other key on your computer can vouch for it, then check each file against
`SHA256SUMS`. The key is inside the desktop archive (the bundle and the source
archive carry the same file):

```sh
cd ~/Downloads
bash -e -o pipefail -c '
  K="$(mktemp -d)"
  cleanup() { rm -rf -- "${K:?}"; }
  trap cleanup EXIT
  export GNUPGHOME="$K"
  tar -xzOf prime-desktop-2026.12.3-rc.9.tar.gz prime-linux/layer/system/release/release-keys.asc | gpg --batch --no-autostart --quiet --import
  gpg --no-autostart --fingerprint
  gpg --no-autostart --verify SHA256SUMS.asc SHA256SUMS
  sha256sum --check --ignore-missing SHA256SUMS
'
```

For the portable files, when the release offers the separate public key, you can replace the tar extraction line above with

~~~sh
gpg --batch --no-autostart --quiet --import prime-release-keys.asc
~~~

Use a fresh keyring as shown above. Compare the signer fingerprint with the release fingerprint obtained independently from a trusted Prime checkout or maintainer before opening any download. A key and checksum supplied by the same download site alone cannot establish trust. Confirm the exact file name you intend to open appears in the successful checks.

The fingerprint must match the one above, `gpg --verify` must say
`Good signature`, and each file you downloaded must say `OK`. If the signature
is bad, don't use any of the files. If one file says `FAILED`, delete it and
download it again. Don't use a file that fails.

### Check the signed tag

The desktop bundle also carries the signed release tag. Use the checked desktop archive to load the same public key in a fresh temporary folder.

```sh
export V=v2026.12.3-rc.9
git clone --quiet --branch "$V" prime-desktop-2026.12.3-rc.9.bundle prime-check
bash -e -o pipefail -c '
  K="$(mktemp -d)"
  cleanup() { rm -rf -- "${K:?}"; }
  trap cleanup EXIT
  export GNUPGHOME="$K"
  tar -xzOf prime-desktop-2026.12.3-rc.9.tar.gz prime-linux/layer/system/release/release-keys.asc | gpg --batch --no-autostart --quiet --import
  git -C prime-check verify-tag "refs/tags/$V"
' && git -C prime-check checkout --quiet "refs/tags/$V"    # must say "Good signature"
```

The last line also switches `prime-check` to exactly the tag it checked. If it
doesn't say `Good signature`, don't use anything in that folder.

### Optional: rebuild the archives from the tag

The Core and add-on archives are built from that tag with `git archive`. The
uncompressed `.tar` it writes comes from the commit alone. The compressed bytes
are the same only with the same git and the same zlib: zlib and zlib-ng
compress differently, so a rebuilt `.tar.gz` can differ from the download even
when nothing is wrong. Compare the uncompressed archives instead:

```sh
out="$(mktemp -d)"
bash prime-check/tools/package-core.sh "$out"
for f in "$out"/prime-*.tar.gz prime-core-2026.12.3-rc.9.tar.gz prime-addons-2026.12.3-rc.9.tar.gz; do
    printf '%s  %s\n' "$(gzip -dc "$f" | sha256sum | cut -d' ' -f1)" "${f##*/}"
done
```

The loop above needs bash: in fish, type `bash` first. The sums pair up: the rebuilt Core archive has the same sum as the downloaded
Core archive, and the same for the add-ons. They also match the
`prime-core-…tar` and `prime-addons-…tar` lines in `SHA256SUMS-uncompressed`,
which `SHA256SUMS` covers. The rebuilt file names differ from the release
names; the sums don't.

Remove the check folder when you are done: `rm -rf prime-check`.

## Prime Core on your current desktop

Core runs in its own folder. It installs no packages, starts nothing in the
background, and doesn't change your desktop.

```sh
mkdir -p ~/Apps && cd ~/Apps
tar -xzf ~/Downloads/prime-core-2026.12.3-rc.9.tar.gz
cd prime-*/
./layer/bin/prime-core status
```

The archive makes one folder whose name starts with `prime-`. Run Core from
inside it. Keep it outside the complete desktop's own folder
(`~/.local/share/prime-linux`).

First things to try:

```sh
./layer/bin/prime-core status                       # your distribution and package manager
./layer/bin/prime-core open files ~/Documents       # your file manager
./layer/bin/prime-core open terminal --preview      # print the command, open nothing
./layer/bin/prime-core plan blender libreoffice     # the install command, without running it
./layer/bin/prime-core install ripgrep              # run your package manager (it asks)
```

On a CachyOS computer without the Prime desktop, `status` and `plan` print:

```text
$ ./layer/bin/prime-core status
cachyos · unknown · pacman
$ ./layer/bin/prime-core plan blender libreoffice
sudo pacman -S --needed -- blender libreoffice-fresh
```

`status` shows the distribution, the desktop (`unknown` outside a desktop
session) and the package manager. `install` runs that manager with its own
questions and uses sudo when it needs to. Without a terminal it stops unless
you add `--yes`. [Prime Core](CORE.md) explains every command and exit code.

### Notes for each distribution

| Distribution | Package manager Core uses | Notes |
| --- | --- | --- |
| Arch Linux, CachyOS and other Arch derivatives | pacman | Python is part of a normal desktop install. If the package lists were never downloaded, Core says to run `sudo pacman -Syu` first. |
| Debian, Ubuntu and their derivatives | apt-get | Minimal installs may lack Python: `sudo apt-get install python3`. If the lists are missing, Core says to run `sudo apt-get update`. |
| Fedora | dnf | Minimal installs may lack Python: `sudo dnf install python3`. RHEL-compatible systems often need EPEL or a Flatpak for desktop apps. |
| openSUSE Leap and Tumbleweed | zypper | Minimal installs may lack Python: `sudo zypper install python3`. |
| Fedora Silverblue, Kinoite, openSUSE MicroOS and other image-based systems | Flatpak | Core installs apps as Flatpaks for your account and never changes the system image. An app with no Flatpak is refused with an explanation. |
| Anything else | none | Desktop actions (`open`, add-on actions) work. Package requests explain that this system has no adapter and exit with code 22. Install apps with the system's own tool. |

Core finds the distribution from `ID` and `ID_LIKE` in `/etc/os-release`.
Apps without a native package come from Flathub; install Flatpak first with
`prime-core install flatpak`.

Desktop integration (opening windows on GNOME, KDE Plasma and Xfce) has been
checked only as the planned command, in containers without a graphical
session. Image-based and RHEL-compatible systems are covered by unit tests,
not by real installs.

## Add the official add-ons

Download `prime-addons-VERSION.tar.gz` from the same release, keep
`SHA256SUMS` beside it, and let Core check and install it:

```sh
cd ~/Apps/prime-*/
./layer/bin/prime-core addon install-collection ~/Downloads/prime-addons-2026.12.3-rc.9.tar.gz
./layer/bin/prime-core addon status
```

Core checks the archive against the `SHA256SUMS` file next to it, or the
checksum you pass with `--sha256`. Without either it refuses. It shows the
collection and its add-ons, says that it contains code, and asks. Without a
terminal it changes nothing unless you add `--yes`. Installing enables
nothing:

```text
$ ./layer/bin/prime-core addon status
  [off] ai               2026.12.3    shipped   runs its own code Ask Prime
  [off] coding           2026.12.3    shipped   runs its own code Coding
  [off] creator          2026.12.3    shipped   runs its own code Creator
  [off] gaming           2026.12.3    shipped   runs its own code Gaming
  [off] student          2026.12.3    shipped   runs its own code Student
```

Switch one on with `prime-core addon enable NAME`. [Add-ons](ADDONS.md)
describes each one.

## The add-on toolkit

`prime-addon-toolkit-VERSION.tar.gz` is for people who write add-ons. Core
itself already has everything needed to create, check, test and pack an
add-on (`prime-core create`, `validate`, `test`, `pack`). Start with
[Making Prime add-ons](ADDON-DEVELOPMENT.md).

## The complete Prime desktop (CachyOS and Arch)

The complete desktop turns a CachyOS or Arch Linux install into Prime. It
needs pacman; on any other distribution the installer stops. CachyOS is what
Prime is tested on. Arch works, and the installer says so.

If you have never installed Linux, follow the [user guide](USER-GUIDE.md)
instead: it covers installing CachyOS first.

### What you need

- A computer that runs CachyOS or Arch, with an internet connection. The
  installer checks for about 4 GB free on the system drive and 300 MB in your
  home folder.
- Btrfs as the file system (the CachyOS default). Without it updates still
  work, but a system update can't be undone with a snapshot.
- A boot menu that can list snapshots, if you want to undo an update from the
  boot menu: Limine (the CachyOS default) or GRUB. On systemd-boot, undo works
  only from a desktop that still starts, and not after every update. See [Recovery](RECOVERY.md#undo-a-system-update).
- Disk encryption is chosen when CachyOS is installed. Prime can't add it later.
- For the Gaming pack, a graphics card of its own. For Ask Prime, a local
  model server that you run yourself.

### What it changes

The installer runs as your normal user and asks for your password once, for
packages. Everything it replaces is copied to `~/.config-backups/` first, and
everything it does is recorded so `prime-uninstall` can put it back.

1. **Packages.** Installs the desktop's packages from the official repositories
   (the list is `os/arch/packages.txt`).
2. **Prime itself** goes in `~/.local/share/prime-linux`, a git checkout that
   `prime-update` moves forward.
3. **Your config files** for Hyprland, Waybar, Kitty and the rest are seeded
   once. Existing files are backed up first. The bottom part of
   `~/.config/hypr/hyprland.conf` and files such as `~/.config/waybar/user.css`
   are yours; updates never overwrite them.
4. **Theme**: GTK theme, icons, fonts and colours.
5. **Commands and services** for your account: links in `~/.local/bin`, user
   services for the bar, dock and notifications, and app-list entries.
6. **System pieces** (with sudo): the update timer and its snapshot before each
   update, a pacman hook that saves your desktop settings before package
   updates, the firewall (ufw) and safe network settings, a **Prime** entry on
   the login screen, and Bluetooth, printing and power-mode services. The
   service that adds snapshots to the boot menu is switched on only for the
   boot menu in use: `grub-btrfsd` on GRUB, `limine-snapper-sync` on Limine,
   neither on systemd-boot.
7. **Window title bars**: the hyprbars plugin is built for your Hyprland at your
   first login. If `sudo` needs your password, Prime asks once as Welcome closes.
   If you cancel, Check and fix keeps a **Set up title bars** button. After a
   Hyprland update that needs a rebuild, the same button appears.

Your previous desktop stays on the login screen. No pack is switched on;
Welcome offers the suggested ones at your first login.

### Optional parts

- **Packs and add-ons**: Gaming, Coding, Creator, Student and Ask Prime. Off
  until you choose them in Welcome or Settings → Apps → Packs and add-ons.
- **Automatic updates**: on by default. Settings → Updates offers Automatic,
  Ask me first, Only security fixes and Off.
- **Backups to a drive** and **File History** (earlier copies of your home
  folder on Btrfs) are in Settings → Storage & Backup.

### Install the release

For rc.9, use [the candidate bundle](#a-release-candidate-from-its-bundle).
The stable instructions below will stop at the signature check while
`stable` still points to v2026.12.2, which used the older key.

The commands below work in fish, the terminal shell CachyOS starts with, and in
bash. They need `git`; if it isn't found, run `sudo pacman -Syu --needed git`
first. This gets the newest signed release from the `stable` branch, checks its
tag against the [published fingerprint](#check-what-you-downloaded), and starts
the installer only if the check passed:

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

A good release prints one line with `VALIDSIG`. If it doesn't, the installer
didn't start: don't install that copy. The last line switches to exactly the tag it
checked before it runs anything from the download, so run it whole. To see what
the installer would do
without changing anything, run `bash install.sh --dry-run` after the check.
Sign out when it is done, choose **Prime** on the login screen and sign in. You
can delete `~/prime-linux` afterwards.

The installer copies itself into `~/.local/share/prime-linux` and stays on the
`stable` channel: later updates to Prime are checked against the release key
before they are installed.

**Signed releases only.** In releases after v2026.12.3-rc.6 the installer makes
this check itself. It refuses `main`, feature branches, untagged commits and
extracted archives. `main` is unsigned development code; testers who want it
anyway put `PRIME_ALLOW_DEVELOPMENT=1` in front of `bash install.sh`. A computer
that already follows `main` keeps getting unsigned updates, and `prime-update`
says so. To move it to signed releases, install a stable release that is newer
than its copy with the commands above. An older one is not installed over it.

#### A release candidate, from its bundle

A release candidate is not on the `stable` channel. After you have
[checked the downloads](#check-what-you-downloaded):

```sh
export V=v2026.12.3-rc.9
git clone --quiet --branch "$V" ~/Downloads/prime-desktop-2026.12.3-rc.9.bundle ~/prime-linux-$V
cd ~/prime-linux-$V
git remote set-url origin https://github.com/sean-morrissey/prime-linux.git
bash -e -o pipefail -c '
  K="$(mktemp -d)"
  cleanup() { rm -rf -- "${K:?}"; }
  trap cleanup EXIT
  export GNUPGHOME="$K"
  gpg --batch --no-autostart --quiet --import layer/system/release/release-keys.asc
  git verify-tag --raw "refs/tags/$V" 2>&1 | grep "^\[GNUPG:\] VALIDSIG 0AE7A676C46F21B872496E1C16B2F32C7FC8B7F5 "
' && git checkout --quiet "refs/tags/$V" && bash install.sh
```

If the install is interrupted, run `bash install.sh` again from the same
folder. It picks up where it stopped; `--fresh` redoes every step. The log is
in `~/.local/state/prime/logs/`. See [Recovery](RECOVERY.md#a-failed-or-interrupted-install).

If you already use Hyprland with your own setup, read the
[migration guide](MIGRATING.md) first.

## Upgrade from a previous Prime release

The complete desktop updates itself through **Settings → Updates → Update
everything**, or `prime-update` in a terminal. On the `stable` channel it
installs a new Prime version only when it is a release tag signed by the key
already on your computer. Anything else is refused and nothing changes.
`prime-update --check` shows what is waiting without changing anything.

**On v2026.12.3-rc.6 or earlier, start with
[Moving a computer to the new release key](#moving-a-computer-to-the-new-release-key)
instead.** Those versions trust only the previous key, so the commands below
refuse rc.9 there. The move installs rc.9 itself. If you use rc.7 or rc.8, you already
trust the key that rc.9 uses.

A release candidate is not on the `stable` channel. To install one on a computer
that already trusts the new key, let the installed updater fetch it from the
bundle, with the same signature check. Use the downloaded version in both places. They work in fish and in bash. Don't
stop before the last one:

```sh
export V=v2026.12.3-rc.9
export P="$HOME/.local/share/prime-linux"
export BUNDLE="$HOME/Downloads/prime-desktop-2026.12.3-rc.9.bundle"
git -C "$P" bundle verify "$BUNDLE"
export S="$(mktemp -d)/prime-source.git"
git clone --bare --quiet "$BUNDLE" "$S"
git -C "$S" branch -f "$(git -C "$P" symbolic-ref --short HEAD)" "$V^{commit}"
export OLD="$(git -C "$P" remote get-url origin)"
git -C "$P" remote set-url origin "$S"
prime-update --prime          # checks the signed tag with your installed key, then updates Prime
git -C "$P" remote set-url origin "$OLD"
prime-update                  # the system, and the packages the new version needs
```

The two updates do different things:

1. `prime-update --prime` updates only Prime itself, runs its one-time upgrade
   steps and refreshes the desktop. It prints only **updated**: an unsigned or
   wrongly signed version would have stopped with "Prime couldn't verify this
   release". It installs no packages, so a part that needs a new one can't work
   yet.
2. `prime-update` (the same as **Update everything**) then finds no newer Prime
   to install and says this computer is **ahead of its update channel** (rc.6 and
   earlier said **already up to date**). It updates the system and installs the
   packages the new version adds. Since rc.6 that includes `inotify-tools`, which
   the snapshot list in the GRUB boot menu needs. If this step is interrupted, run
   it again.

Restart the computer afterwards. On a computer that starts with GRUB, the
snapshot list service may have failed before its package arrived, and it starts
again only then.

Your settings, add-ons and update policy stay as they are. Packages that Prime
no longer needs stay installed.

To see the signature check yourself first, run
`PRIME_RELEASE_KEYS="$P/layer/system/release/release-keys.asc" "$P/layer/bin/prime-release-verify" "$S" "$V^{commit}" "$V"`
before `prime-update --prime`; it must print `verified:`.

A smaller `prime-desktop-VERSION-from-TAG.bundle` holds only the history since
that tag. It works only on a computer that already has TAG; on any other,
`bundle verify` says it lacks commits, and you need the full bundle. Set
`BUNDLE` to its name. `git clone --bare` of it fails because the older history
isn't in it, so replace that one line with these two, which start from your
installed copy:

```sh
git clone --bare --quiet "$P" "$S"
git -C "$S" fetch --quiet "$BUNDLE" 'refs/tags/*:refs/tags/*'
```

Before any upgrade, check that a recent system snapshot exists (Settings →
Updates → System snapshots). Don't go back to an older Prime version after an
upgrade: on Hyprland 0.57 the migrated configuration needs the newer code. See
[Recovery](RECOVERY.md#recover-forward-with-a-signed-release).

Prime Core and the add-on collection have no updater. To upgrade them, extract
the new Core archive into a new folder, install the new collection there, and
remove the old folder with its own `remove-core`. Installing a newer
collection into an existing Core folder keeps the previous one in
`layer/.addons-previous/`.

## Moving a computer to the new release key

The passphrase of Prime's previous release key was lost on December 22, 2026.
Nobody can sign with that key while the passphrase stays lost. The locked key file
still exists on the maintainer's computer, so newer releases no longer trust it. But
a computer with v2026.12.3-rc.6 or earlier trusts only that key. It refuses every
newer release ("Prime couldn't verify this release") and stays on the version it
has. No update can change that, so each computer is moved by hand, once. Your
files, settings, add-ons and update channel stay.

**The fingerprint check is what keeps you safe.** Whoever controls a download can
put any key in it. So take the fingerprint from the published places, not from
the files you downloaded.

1. Back up your files. Check that a recent system snapshot exists (Settings →
   Updates → System snapshots).
2. Find the new key's fingerprint in these places. Type the addresses yourself:
   - the README on [Prime's GitHub page](https://github.com/sean-morrissey/prime-linux)
   - the notice about the key in its
     [security advisories](https://github.com/sean-morrissey/prime-linux/security/advisories)
   - newageorg.dev

   They must all show the same 40 characters. If one is different or missing,
   stop, and [report it](../SECURITY.md).
3. Open a terminal and copy these commands into it, in fish or bash. Before you
   press Enter, put the fingerprint in place of `PASTE THE FINGERPRINT HERE` and
   keep the quotes. Spaces in it are fine.

```sh
export V=v2026.12.3-rc.9
export FPR="$(echo 'PASTE THE FINGERPRINT HERE' | tr -d ' ')"
git clone --quiet --branch "$V" https://github.com/sean-morrissey/prime-linux.git ~/prime-linux-$V
cd ~/prime-linux-$V
bash -e -o pipefail -c '
  K="$(mktemp -d)"
  cleanup() { rm -rf -- "${K:?}"; }
  trap cleanup EXIT
  export GNUPGHOME="$K"
  gpg --batch --no-autostart --quiet --import layer/system/release/release-keys.asc
  git verify-tag --raw "refs/tags/$V" 2>&1 | grep "^\[GNUPG:\] VALIDSIG $FPR "
' && git checkout --quiet "refs/tags/$V" && bash install.sh --trust-new-key="$FPR"
```

   The last line checks the release against your fingerprint. Only if that is right
   does it install the release over the copy you have, which is what makes the
   computer trust the new key. You should see a line with `VALIDSIG`, then "This
   computer now trusts the new release key". If there is no `VALIDSIG` line,
   nothing was changed: check the fingerprint again, and don't use that copy if it
   still fails.
4. Update the system, which also brings the packages the new version needs, then
   restart the computer:

   ```sh
   prime-update
   ```

If step 3 is interrupted, run its last line again in the same terminal. You can
delete the `prime-linux-v…` folder in your home folder afterwards. To see which key
a computer trusts, run
`gpg --show-keys ~/.local/share/prime-linux/layer/system/release/release-keys.asc`.

The installer checks everything again by itself, and changes nothing when:

- the fingerprint is missing or incomplete, belongs to a key that isn't in the
  release, or isn't that of the exact key that signed it (a subkey doesn't count);
- the release is older than the Prime on the computer, is development code, or
  has no release tag;
- Prime's own files were edited on this computer. `prime-update --set-aside` puts
  those edits aside first;
- an update is waiting for you to finish a recovery.

A computer on the test channel (`main`) has no release key to change.
[Install the release](#install-the-release) over it instead.

## Remove Prime

Each part comes off on its own.

| Part | How | What stays |
| --- | --- | --- |
| One add-on | `prime-core addon disable NAME`, then `prime-core addon remove NAME` for one you installed. On the complete desktop: `prime-addon disable NAME` | Its settings and data, unless you add `--purge`. Apps it installed |
| The official add-ons | Switch each off. They can't be removed one by one; they go with Core's folder | Apps they installed |
| Prime Core | `./layer/bin/prime-core remove-core --preview`, then `./layer/bin/prime-core remove-core` | Your personal add-ons (add `--personal-addons` to move them to a backup), apps you installed |
| The complete desktop | Sign in to your previous desktop, then `~/.local/share/prime-linux/layer/bin/prime-uninstall --dry-run`, then without `--dry-run` | Installed packages, unless you add `--packages` (only those nothing else needs). Your Prime settings are moved to `~/.config-backups` |

`remove-core` lists everything first and asks. Without a terminal it removes
nothing unless you add `--yes`. It refuses to delete a folder that holds files
Core didn't ship, a source checkout, or the complete desktop's own copy (use
`prime-uninstall` there). It also removes the app-menu entries and file
actions that this Core added for enabled add-ons.

`prime-uninstall` puts back the config files it replaced, the theme, icons
and fonts, switches off the system services Prime switched on, and removes
Prime's services, commands, app-list entries and update hook. Your
desktop-settings backups stay where they are.
