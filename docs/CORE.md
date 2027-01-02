# Prime Core

Use Prime tools on your existing Linux desktop. Core translates common requests into commands for the tools your desktop and distribution already provide. It runs on demand and needs Python 3.10 or newer.

[Install](INSTALL.md) explains how to download and check the release archives, and [Known limitations](KNOWN-LIMITATIONS.md) what hasn't been tested yet.

## Try Prime without installing

The rc.9 build includes both previews. Earlier versions use the archives. [Verify the download first](INSTALL.md#check-what-you-downloaded). Replace VERSION with the file's version.

- Open **prime-planner-VERSION.html** in a modern browser with JavaScript enabled. Choose your system and apps. Copy the commands or save a plain text plan. The page runs offline without Python, external scripts or automatic host detection. It never runs a command. Missing routes block copying and saving until you change the selection.
- Use **prime-core-VERSION.pyz** for a local check with Python 3.10 or newer. Run it directly from Downloads as your normal user. It needs no extraction, pip, background service or desktop changes.

~~~sh
python3 -I prime-core-VERSION.pyz
python3 -I prime-core-VERSION.pyz check --json
python3 -I prime-core-VERSION.pyz open files --preview
python3 -I prime-core-VERSION.pyz plan blender libreoffice
python3 -I prime-core-VERSION.pyz plan --flatpak krita
~~~

The check reports candidate file, terminal and display tools, whether a graphical display variable is present and which packages the catalogue maps. A tool on the search path does not guarantee a working window. No repository query occurs. Only an explicit **open** without **--preview** starts an application. The single file has no install, removal or add-on commands.

**Any Linux with Flatpak** shows per-user Flathub commands. The first would add the remote if absent. Check your existing remotes and the source before using a plan. Availability depends on your machine, architecture and repositories. If there is no matching route, use your distribution's own software tools. Only the separate desktop installer can set up a full Prime desktop on Arch Linux or CachyOS.

To remove a preview, delete its downloaded file. If you separately ran commands from a plan, your package manager or Flatpak owns those apps. The Core archive below includes the same check and planning commands along with add-on management.

## Try Core

Extract the Core archive in an empty folder. Open the resulting `prime-…` folder and run these commands there.

```sh
./layer/bin/prime-core status
./layer/bin/prime-core open files ~/Documents
./layer/bin/prime-core open terminal --preview
./layer/bin/prime-core open display --preview
./layer/bin/prime-core plan blender libreoffice
```

`plan` prints the proposed commands. `install` checks the enabled repositories, then runs the native package manager with its own prompts and uses sudo when needed. On Fedora and openSUSE that repository check itself runs as administrator (so the package lists stay in the system cache), so Core first prints a line saying it is about to check the enabled repositories and that this needs your password. Without a terminal, add `--yes` to let the package manager proceed without asking; Core never answers for you otherwise. `prime-core plan --help` lists the supported apps. [Compatibility](COMPATIBILITY.md) shows what was tested on each distribution.

| Request | How Core handles it |
| --- | --- |
| Applications | pacman on Arch, CachyOS and other Arch derivatives; apt-get on Debian, Ubuntu and their derivatives; dnf on Fedora (RHEL-compatible systems often need EPEL or a Flatpak); zypper on openSUSE Leap and Tumbleweed. Core reads `ID` and `ID_LIKE` from os-release; package names come from the distribution's own entry, then each `ID_LIKE` in order, then the family, so Linux Mint and Pop!_OS get Ubuntu's names. |
| Apps without a native package | The Flatpak from Flathub, installed for your account. Install Flatpak first with `prime-core install flatpak` |
| Image-based systems | Core plans per-user Flatpaks on recognised images, including Fedora Silverblue and Kinoite, openSUSE MicroOS, SteamOS, Bazzite, Bluefin and systems with ABRoot configuration. Check the detected route on derivatives. Use `plan --flatpak` if the base must stay untouched. |
| Other distributions | Desktop actions work. Package requests explain what to do |
| Files | Open a document with xdg-open or gio. Folders, including your home folder by default, can also open in the desktop file manager |
| Terminal | xdg-terminal-exec, then the desktop's terminal (kitty on Hyprland, Ptyxis or Console on GNOME, Konsole on KDE, the Xfce terminal), then other installed emulators |
| Displays | Prime Settings or nwg-displays on Hyprland, the desktop's display panel on GNOME, KDE, Xfce, Cinnamon, MATE and LXQt, or wdisplays and nwg-displays on Sway when available |
| Music, notes, mail, chat, calculator | Use the shortcut selected in Prime Settings, then matching personal defaults and installed apps. Launch with gtk-launch or gio |

These are adapter targets. The full Prime desktop installer, updates, recovery and pack setup still target CachyOS and Arch. The portable archives run in their own folder. Keep them outside the desktop's managed checkout. Core runs only when you call it and starts nothing in the background.

When Core can't do something it says why and exits with its own code:

| Code | Meaning |
| --- | --- |
| 20 | The app name is not in Core's list |
| 22 | No package adapter for this distribution |
| 23 | The package is not in the enabled repositories |
| 24 | A program Core needs is missing (the role's tool, the package manager, Flatpak) |
| 25 | No administrator rights: no sudo, or sudo needs a password and there is no terminal |
| 26 | Image-based system and the app has no Flatpak |
| 27 | Package lists unreadable: offline, or never downloaded |
| 28 | No terminal to confirm and `--yes` not given |

Other non-zero codes come from the package manager itself.

## Add the main collection

The official add-ons (Gaming, Coding, Creator, Student and Ask Prime) come in their own archive, `prime-addons-VERSION.tar.gz`, built from the same revision as the Core archive. [Add-ons](ADDONS.md) describes each one. Let Core check and install it:

```sh
./layer/bin/prime-core addon install-collection ../prime-addons-2026.12.3-rc.7.tar.gz
./layer/bin/prime-core addon status
./layer/bin/prime-core addon info gaming
./layer/bin/prime-core run coding files
./layer/bin/prime-core run creator blender --preview
```

Core verifies the archive against the release's `SHA256SUMS` file beside it (or the checksum you pass with `--sha256`; without either it refuses), accepts only the official add-ons, their shared `_lib` shell helpers and `docs/PACKS.md` in it, shows the collection's version and add-ons, says that it contains code, and asks before installing. If it can't put the new add-ons in place, the previous ones are restored. Installing enables nothing. Installing a newer collection keeps the previous one in `layer/.addons-previous`. Extracting the archive by hand in the same parent folder still works.

`info` shows what each add-on does, its dependencies and whether they are installed, whether it is suggested for this computer (Gaming is, with a graphics card of its own), and its settings. `prime-core addon enable gaming` adds its actions to the app menu and shows how to install the apps it uses. Ask Prime and Tutor open desktop entries that Prime Desktop installs. Full desktop packs, with GPU-specific packages, setup, shortcuts and bar items, use Settings → Apps → Packs and add-ons on Prime Desktop. Each pack is optional.

## Make an add-on

```sh
./layer/bin/prime-core create studio --command blender
./layer/bin/prime-core validate studio
./layer/bin/prime-core run studio start --preview
./layer/bin/prime-core addon enable studio
```

This creates `~/.config/prime/addons.d/studio/`. Use `--role files` in place of `--command blender` to open the host's file manager, or `--template file-action` / `--template workflow` for an add-on that opens the files you right-click, or runs several steps. Existing folders and shipped names are protected.

`prime-core test studio` is a dry run, `prime-core pack studio` makes a shareable archive with a checksum, and `prime-core addon install` shows what an archive can run before installing it. Core sorts add-ons into three kinds by what they contain: *portable* (only opens desktop tools and starts named apps, never with files or options) installs with the ordinary confirmation, one that *runs commands* also needs `--allow-commands`, and one that *runs its own code* needs `--allow-code`. [ADDON-DEVELOPMENT.md](ADDON-DEVELOPMENT.md) is the tutorial and the full manifest reference; [examples/addons/open-in-studio](../examples/addons/open-in-studio/) is a complete example that runs commands, and [examples/addons/quick-apps](../examples/addons/quick-apps/) a portable one.

```json
{
  "version": 2,
  "name": "studio",
  "title": "Studio",
  "description": "Personal Prime action",
  "addon_version": "0.1.0",
  "core_api": 1,
  "actions": {
    "start": ["launch", "blender", "org.blender.Blender"],
    "folder": ["open", "files"],
    "version": ["exec", "blender", "--version"]
  },
  "menu": [{"action": "start", "label": "Studio"}]
}
```

`open` uses a desktop role. `launch` names a native executable and its optional Flatpak fallback. `exec` takes a program name followed by individual arguments. `steps` and `first` run other actions in order, or the first one that is installed. Core passes the arguments literally, never through a shell. Validation checks the format without executing anything. Desktop packs can also carry Prime Desktop files that run code (hooks, `hypr.conf`, `.desktop` entries, bar and menu commands, `bin/`, `systemd/`, packages); the install summary names each file and shows its lines, and Core keeps only its own rewritten, data-only copy of `addon.conf`.

On a Prime Desktop build that includes Core, `prime-addon create` and `prime-addon validate` use the same commands, and `prime-core addon enable` and `disable` go through `prime-addon`. Explicit `prime-core run` works independently of menu visibility. See [desktop pack fields](PACKS.md) for shortcuts, bar items, setup and teardown.

## Remove Core

To remove one add-on, run `prime-core addon remove NAME`; its settings stay unless you add `--purge`. [Recovery](RECOVERY.md) covers removing a misbehaving add-on and the complete desktop.

The Core archive contains `LICENSE`, `docs/CORE.md`, `docs/COMPATIBILITY.md`, `docs/ADDON-DEVELOPMENT.md`, `docs/schemas/`, `examples/addons/`, `layer/bin/prime-core` and the `layer/lib/prime_*` files; the add-ons archive adds `docs/PACKS.md` and `layer/addons/`, and installing a newer collection keeps the previous one in `layer/.addons-previous/`. Both lists live in `layer/lib/prime_core_files.py`, which the build and `remove-core` share. Outside its folder Core writes only what you ask for: personal add-ons and their settings in `~/.config/prime/addons.d/`, their data in `~/.local/share/prime/`, the menu entries and file actions of add-ons you enable (with a record in `~/.local/state/prime/addon-integrations/`), and apps, which belong to your package manager or Flatpak.

```sh
./layer/bin/prime-core remove-core --preview
./layer/bin/prime-core remove-core          # lists everything, then asks
./layer/bin/prime-core remove-core --yes    # for scripts
```

This lists, then after you agree deletes, the extracted folder, and the menu entries and file actions this Core wrote for enabled add-ons (they would point at the deleted folder). It only acts on entries named in Core's records that sit in `~/.local/share/applications/prime-addon-…` or `~/.local/share/nemo/actions/prime-addon-…` and still carry Core's marker. Without a person to answer it removes nothing unless you pass `--yes`. It refuses if the folder holds files Core didn't ship, or if it is a source checkout or the Prime desktop's own copy (use `prime-uninstall` there). Personal add-ons stay unless you add `--personal-addons`, which moves each to `~/.local/share/prime/addon-backups/NAME--removed-DATE` rather than deleting it. Installed apps always stay; remove them with your package manager. Disable a personal menu entry on Prime Desktop before removing its add-on.

## Build

The same build also creates the offline HTML planner and the single-file Python preview. Both use the committed Core catalogue. The preview contains plain Python modules, the catalogue and the licence. Distribution examples for the HTML file are generated without probing the build host.

From the repository root run `bash tools/package-core.sh /path/to/output`. The two archives and checksums come from the committed revision. The same commit gives the same uncompressed `.tar` on any computer, and the same `.tar.gz` bytes with the same git and zlib (zlib and zlib-ng compress differently), so compare a rebuild with `gzip -dc FILE | sha256sum` ([Installing Prime](INSTALL.md)). Test the portable actions with `python3 tests/check-core.py` and `python3 tests/check-core-adapters.py`, and the add-on toolkit with `python3 tests/check-addon-kit.py`, each in an isolated home. `bash tests/addons-in-container.sh` runs the add-on lifecycle from the built archives in containers, and `tests/core-matrix-in-container.sh` runs the packaged archives in a container per distribution (both need Docker); `WRITE_DOCS=1` regenerates [Compatibility](COMPATIBILITY.md).
