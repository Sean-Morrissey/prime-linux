# Prime Core preview

Use Prime tools on your existing Linux desktop. Core translates common requests into commands for the tools your desktop and distribution already provide. It runs on demand and needs Python 3.10 or newer.

## Try Core

Extract the Core archive in an empty folder. Open the resulting `prime-…` folder and run these commands there.

```sh
./layer/bin/prime-core status
./layer/bin/prime-core open files ~/Documents
./layer/bin/prime-core open terminal --preview
./layer/bin/prime-core open display --preview
./layer/bin/prime-core plan blender libreoffice
```

`plan` prints the proposed commands. `install` checks the enabled repositories, then runs the native package manager with its own prompts and uses sudo when needed. Without a terminal, add `--yes` to let the package manager proceed without asking; Core never answers for you otherwise. `prime-core plan --help` lists the supported apps. [Compatibility](COMPATIBILITY.md) shows what was tested on each distribution.

| Request | How Core handles it |
| --- | --- |
| Applications | pacman on Arch, CachyOS and other Arch derivatives; apt-get on Debian, Ubuntu and their derivatives; dnf on Fedora (RHEL-compatible systems often need EPEL or a Flatpak); zypper on openSUSE Leap and Tumbleweed. Core reads `ID` and `ID_LIKE` from os-release. |
| Apps without a native package | The Flatpak from Flathub, installed for your account. Install Flatpak first with `prime-core install flatpak` |
| Image-based systems | Fedora Silverblue, Kinoite and openSUSE MicroOS get Flatpaks. Core does not change the system image |
| Other distributions | Desktop actions work. Package requests explain what to do |
| Files | Open a folder (your home folder by default) with xdg-open, gio or the desktop's file manager |
| Terminal | xdg-terminal-exec, then the desktop's terminal (kitty on Hyprland, Ptyxis or Console on GNOME, Konsole on KDE, the Xfce terminal), then other installed emulators |
| Displays | Prime Settings or nwg-displays on Hyprland, the desktop's display panel on GNOME, KDE and Xfce. Elsewhere Core says it has none |
| Music, notes, mail, chat, calculator | Reuse the app choices from Prime Settings, then local desktop entries, opened with gtk-launch or gio |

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

Extract the matching add-ons archive in the same parent folder. Both archives have the same revision in their filename and expand into one folder. Check them with `sha256sum -c SHA256SUMS-…` using the matching checksum filename.

```sh
./layer/bin/prime-core list
./layer/bin/prime-core run coding files
./layer/bin/prime-core run creator blender --preview
```

Gaming, Coding, Creator and Student can launch installed applications. Actions with a Flatpak alternative try the native program first. Ask Prime and Tutor open the existing desktop entries and require Ask Prime to be enabled and configured on Prime Desktop. Extracting the collection runs no setup hooks. Full desktop packs use Settings → Apps → Packs and add-ons, including GPU-specific packages and setup. Each pack is optional.

## Make an add-on

```sh
./layer/bin/prime-core create studio --command blender
./layer/bin/prime-core validate studio
./layer/bin/prime-core run studio start --preview
./layer/bin/prime-core run studio start
```

This creates `~/.config/prime/addons.d/studio/`. Use `--role files` in place of `--command blender` to open the host's file manager. Existing folders and shipped names are protected. Edit `portable.json` to add actions. Keep the `start` action for the generated menu item.

```json
{
  "version": 1,
  "title": "Studio",
  "actions": {
    "start": ["launch", "blender", "org.blender.Blender"],
    "folder": ["open", "files"],
    "version": ["exec", "blender", "--version"]
  }
}
```

`open` uses a desktop role. `launch` names a native executable and its Flatpak fallback. `exec` takes a program name followed by individual arguments. Core passes the arguments literally. Validation checks the format without executing anything. Review commands before running them. Desktop packs can also contain executable shell code in `addon.conf`.

On a Prime Desktop build that includes Core, `prime-addon create` and `prime-addon validate` use the same commands. Use `prime-addon enable studio` to add the menu entry and `prime-addon disable studio` to hide it. Explicit `prime-core run` works independently of menu visibility. See [desktop pack fields](PACKS.md) for shortcuts, bar items, setup and teardown.

## Remove Core

The Core archive contains `LICENSE`, `docs/CORE.md`, `docs/COMPATIBILITY.md`, `layer/bin/prime-core` and the `layer/lib/prime_*` files; the add-ons archive adds `docs/PACKS.md` and `layer/addons/`. Core writes nothing else unless you ask: personal add-ons go in `~/.config/prime/addons.d/`, and apps belong to your package manager or Flatpak.

```sh
./layer/bin/prime-core remove-core --preview
./layer/bin/prime-core remove-core
```

This deletes the extracted folder. It refuses if the folder holds files Core didn't ship, or if it is a source checkout or the Prime desktop's own copy (use `prime-uninstall` there). Personal add-ons stay unless you add `--personal-addons`. Installed apps always stay; remove them with your package manager. Disable a personal menu entry on Prime Desktop before removing its add-on.

## Build

From the repository root run `bash tools/package-core.sh /path/to/output`. The two archives and checksums come from the committed revision. Test the portable actions with `python3 tests/check-core.py` and `python3 tests/check-core-adapters.py` in an isolated home. `tests/core-matrix-in-container.sh` runs the packaged archives in a container per distribution (needs Docker) and `WRITE_DOCS=1` regenerates [Compatibility](COMPATIBILITY.md).
