# Prime Core preview

Use Prime tools on your existing Linux desktop. Core translates common requests into commands for the tools your desktop and distribution already provide. It runs on demand and needs Python 3.10 or newer.

## Try Core

Extract the Core archive in an empty folder. Open the resulting `prime-…` folder and run these commands there.

```sh
./layer/bin/prime-core status
./layer/bin/prime-core open files
./layer/bin/prime-core open terminal --preview
./layer/bin/prime-core open display --preview
./layer/bin/prime-core plan blender libreoffice
```

`plan` prints a proposed command. `install` runs it with the native package manager's prompts and uses sudo when needed. Package availability depends on enabled repositories. See `prime-core plan --help` for supported apps. Unsupported distributions can still use desktop actions.

| Request | How Core handles it |
| --- | --- |
| Applications | pacman on CachyOS and Arch, apt-get on Ubuntu and Debian, dnf on Fedora, zypper on openSUSE Leap and Tumbleweed |
| Files | Open your home folder with xdg-open |
| Terminal | Try xdg-terminal-exec, x-terminal-emulator, then installed emulators |
| Displays | Prime Settings or nwg-displays on Hyprland, the desktop's display panel on GNOME, KDE and Xfce |
| Music, notes, mail, chat, calculator | Reuse the app choices from Prime Settings, then local desktop entries and gtk-launch |

These are adapter targets. The full Prime desktop installer, updates, recovery and pack setup still target CachyOS and Arch. The portable archives run in their own folder. Keep them outside the desktop's managed checkout.

## Add the main collection

The official add-ons (Gaming, Coding, Creator, Student and Ask Prime) come in their own archive, `prime-addons-VERSION-REVISION.tar.gz`, built from the same revision as the Core archive. Let Core check and install it:

```sh
./layer/bin/prime-core addon install-collection ../prime-addons-2026.12.3-….tar.gz
./layer/bin/prime-core addon status
./layer/bin/prime-core addon info gaming
./layer/bin/prime-core run coding files
./layer/bin/prime-core run creator blender --preview
```

Core verifies the archive against the `SHA256SUMS-…` file beside it (or the checksum you pass with `--sha256`; without either it refuses), accepts only the official add-ons, their shared `_lib` shell helpers and `docs/PACKS.md` in it, shows the collection's version and add-ons, says that it contains code, and asks before installing. If it can't put the new add-ons in place, the previous ones are restored. Installing enables nothing. Installing a newer collection keeps the previous one in `layer/.addons-previous`. Extracting the archive by hand in the same parent folder still works.

`info` shows what each add-on does, its dependencies and whether they are installed, whether it is suggested for this computer (Gaming is, with a graphics card of its own), and its settings. `prime-core addon enable gaming` adds its actions to the app menu and shows how to install the apps it uses. Ask Prime and Tutor open desktop entries that Prime Desktop installs. Full desktop packs, with GPU-specific packages, setup, shortcuts and bar items, use Settings → Apps → Packs and add-ons on Prime Desktop. Each pack is optional.

## Make an add-on

```sh
./layer/bin/prime-core create studio --command blender
./layer/bin/prime-core validate studio
./layer/bin/prime-core run studio start --preview
./layer/bin/prime-core addon enable studio
```

This creates `~/.config/prime/addons.d/studio/`. Use `--role files` in place of `--command blender` to open the host's file manager, or `--template file-action` / `--template workflow` for an add-on that opens the files you right-click, or runs several steps. Existing folders and shipped names are protected.

`prime-core test studio` is a dry run, `prime-core pack studio` makes a shareable archive with a checksum, and `prime-core addon install` shows what an archive can run before installing it; one that runs its own code also needs `--allow-code`. [ADDON-DEVELOPMENT.md](ADDON-DEVELOPMENT.md) is the tutorial and the full manifest reference; [examples/addons/open-in-studio](../examples/addons/open-in-studio/) is a complete example.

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

To remove an add-on, run `prime-core addon remove NAME`; its settings stay unless you add `--purge`. To remove the portable preview, disable your add-ons, then move its extracted folder to Trash. Apps installed with your package manager are separate.

## Build

From the repository root run `bash tools/package-core.sh /path/to/output`. The two archives and checksums come from the committed revision, and the same commit always gives the same bytes. Test the portable actions with `python3 tests/check-core.py` and the add-on toolkit with `python3 tests/check-addon-kit.py`, each in an isolated home; `bash tests/addons-in-container.sh` runs the whole lifecycle from the built archives in Arch and Debian containers.
