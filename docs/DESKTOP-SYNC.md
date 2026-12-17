# Review desktop changes

Edit the desktop first. Run these commands in the development checkout,
separate from the installed desktop. With no options the tool prints all
eligible differences in memory. It writes no files.

```bash
python3 tools/sync-desktop.py --list
python3 tools/sync-desktop.py --only layer/default/waybar/sidebar.jsonc
```

Read the entire patch. Each minus line belongs to the development checkout.
Each plus line comes from the desktop. A managed desktop may differ from
development for reasons unrelated to a recent edit. Check the source path
and any removed behavior before approving.

## What gets compared

| Development file | Desktop source |
|---|---|
| Tracked `layer/bin/prime-*` commands | A matching regular file in `~/.local/bin`, otherwise the installed layer |
| Tracked Prime user units | A matching regular override in `~/.config/systemd/user`, otherwise the installed layer |
| Hyprland and Kitty seed files | Corresponding files in `~/.config` |
| Waybar JSONC and Hyprlock | A matching local override when present, otherwise the installed default |
| Other allowed Hyprland, Waybar, Rofi, Kitty, SwayNC and menu defaults | Corresponding files in `~/.local/share/prime-linux/layer/default` |

Unmapped commands and the personal Waybar `user.css` overlay stay local.
Files with staged or unstaged repository edits are protected. Missing
sources never request deletion. The tool excludes private agent payloads,
artwork, credentials, machine-specific values and generated settings. If a
privacy check matches either side, it withholds the **whole file**. Review
cannot override a block. It honors the local `author-patterns.json` rules
in `~/.config/prime`. Pattern matching cannot identify every private detail.
Read the preview locally before sharing any part of it.

## Applying one approved file

After the owner approves the exact patch, use the file path and full review
ID printed at the end of that preview. Inventory mode supplies no IDs.

```bash
python3 tools/sync-desktop.py --apply REPO_FILE --approve REVIEW_ID
```

The ID covers the source and target paths, both file contents and the
destination mode. A change invalidates the approval. The tool checks again
immediately before replacing the one working-tree file. Inspect the result
with `git diff -- REPO_FILE` and run its subsystem tests. The tool never
stages, commits, pushes or deploys. An approval for one file covers only that
file. The previous bulk capture command now opens the same preview and
rejects the old export flags.

## Review changes for GitHub

The optional user timer in tools/systemd belongs on the development PC only.
Every five minutes it compares the working desktop with the development
checkout. It stores eligible filenames and review hashes in a private local
queue and sends a desktop notification when the queue changes. It never
uploads automatically. An old installed default can appear as a change.
Check for lost features before approving.

```bash
tools/desktop-review.py --list
tools/desktop-review.py --only layer/default/waybar/sidebar.jsonc
```

Review the full patch, base, proposed branch and publication ID. A publication
approval covers one exact file on the current GitHub main. The command below
creates a new review branch. It preserves the checkout, index and both release
channels. Only run it after approving that publication.

```bash
tools/desktop-review.py --only REPO_FILE --approve-publication PUBLICATION_ID
```

The source and proposed trees must pass distribution checks. A stale approval
or a different public main stops publication. The owner reviews CI and merges
through a pull request. Neither machine installs a review branch. A separately
signed release and existing update verification are required for rollout.
