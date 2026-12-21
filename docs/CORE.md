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

To remove the portable preview, move its extracted folder to Trash. Personal add-ons and apps installed with your package manager are separate. Disable a personal menu entry before moving its folder to Trash.

## Build

From the repository root run `bash tools/package-core.sh /path/to/output`. The two archives and checksums come from the committed revision. Test the portable actions with `python3 tests/check-core.py` in an isolated home.
