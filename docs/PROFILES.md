# Desktop profiles and shared themes

Open **Settings → Appearance**. Turn on **Adaptive colours** to follow your wallpaper, or pick a colour to switch back to a fixed accent. If the image has no useful colour, Prime keeps your own accent. High contrast keeps its own palette. Reduced motion and other accessibility controls are independent of profile previews.

## Save, try and restore a desktop

1. Next to **Desktop profiles**, choose **Save** and give your current setup a name. It remembers the wallpaper, fixed colour, adaptive preference, appearance mode, text size, window style, custom spacing and top bar layout.
2. Choose **Browse** and then **Preview**. You have 20 seconds to keep the changes. Revert, Escape, closing Settings and letting the timer expire all restore the previous desktop.
3. After keeping a change, choose **Restore** next to **Previous desktop** to return to the last setup. The same control is available after an interrupted preview. A missing personal picture must be restored before a profile that needs it can be applied.

For the bar alone, go to **Settings → Top Bar → Bar layout**. Centre the clock, workspaces or media controls. An alternate layout moves the clock to the right. A group you have hidden stays hidden. A full Waybar replacement in your own configuration takes precedence. Super+Alt+B still opens the keyboard menu.

## Share a theme

Select **Browse → Export** on a profile that uses a Prime wallpaper. Share the JSON file with another Prime user. They can choose **Browse → Import**, review the summary and add the profile. Importing creates a local entry and leaves their desktop untouched. Choose a different file name for a new export. A second import with the same profile name is refused.

A personal picture stays on your computer. To share a look that uses one, choose a supplied wallpaper first and save under a new name. A profile stores a reference to the picture. It does not back up the picture itself.

## Community collection

Contributors can submit one exported file under [examples/themes](../examples/themes) in a pull request. Use a distinct name and include a brief description of the look and how you checked it. Reviewers can try a file locally, check the bar at different widths, check contrast, try reverting and confirm the wallpaper is bundled. The maintainer controls what ships.

Build a self-contained offline gallery from those contributions with the following command from the repository root. Use a new output file.

```sh
python3 -B tools/build-theme-gallery.py gallery.html
```

The builder also accepts `--source DIRECTORY`. It validates all JSON files before writing, rejects duplicate names, creates thumbnails from Prime's bundled artwork and embeds the theme downloads directly. The gallery works from a local file. Publishing the HTML is a separate maintainer action. An exported JSON file has no publisher signature. Import only files you intended to receive.

## Format 1

Each file is a UTF-8 JSON object of at most 16 KiB. See [Northern Lights](../examples/themes/northern-lights.prime-theme.json). Extra or duplicate fields, links, archive files and external wallpaper paths are refused. The format has no shell commands, templates, CSS, remote URLs or image payloads.

| Field | Allowed values |
| --- | --- |
| version | Integer 1 |
| name | 1–48 letters, digits, underscores, spaces and hyphens. Start with a letter, digit or underscore. |
| wallpaper | The file name of a bundled Prime JPG |
| accent | Six lowercase hexadecimal digits |
| adaptive | Boolean |
| mode | dark, light, high-contrast |
| text | small, default, large, larger |
| density | standard, compact, sharp, spacious |
| layout | classic, workspaces, media |
| geometry | Optional object with integer gaps (0–40), gaps_in (0–24), gaps_out (0–32), rounding (0–30) and border_size (0–4) |

## Command line and recovery

```sh
prime-settings profile list
prime-settings profile current
prime-settings profile save "My desktop"
prime-settings profile inspect theme.json
prime-settings profile import theme.json
prime-settings profile export "My desktop" shared.json
prime-settings profile preview Dusk
prime-settings profile preview-layout workspaces
prime-settings profile undo
prime-settings profile remove "My desktop"
```

For a preview in the terminal, type `keep` and press Enter within 20 seconds. Any other reply or closed input reverts it. The explicit `apply NAME` and `layout NAME` commands commit immediately. Settings uses the timed path. Profile changes are user actions, outside the assistant tool catalogue.

Saved profiles live in `~/.config/prime/profiles/`. Prime backs up the desktop before a switch, saves a pending recovery point, then promotes it to the previous profile only after confirmation. A cancelled preview keeps the older recovery point. If the session is interrupted, run `prime-settings profile undo` before starting another preview. End any preview and restore your previous look before returning to an older release.
