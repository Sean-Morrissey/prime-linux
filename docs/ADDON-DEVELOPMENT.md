# Making Prime add-ons

An add-on gives Prime new actions: open an app, run a program with your files,
or run a few steps in order. You can make one, test it, pack it and share it
without changing Prime itself. This page is the tutorial and the reference.

Everything here works with the `prime-core` command, on Prime Desktop and on
other Linux desktops. In the examples, `prime-core` means `layer/bin/prime-core`
in an unpacked Core archive, or the same command on Prime Desktop.

## Tutorial: your first add-on in five minutes

### 1. Make it from a template

```sh
prime-core create my-viewer --template file-action --command xdg-open
```

This makes `~/.config/prime/addons.d/my-viewer/` with:

| File | What it is |
|---|---|
| `portable.json` | The manifest: what the add-on is and what it can run |
| `addon.conf` | Its title and description for Prime Desktop (data only) |
| `menu.json` | Its Prime Desktop menu section (launcher and workflow templates) |
| `README.md` | Notes for you and the people you share it with |

There are three templates:

| Template | Starts with |
|---|---|
| `launcher` (default) | One `start` action and a menu entry. `--command PROGRAM ARGS…` or `--role ROLE` choose what it opens. |
| `file-action` | An `open` action that receives the files you right-click in the file manager. `--command PROGRAM` chooses the program. |
| `workflow` | Two actions run in order by `start`, and a setting the first one uses. |

A new add-on is **off**. Nothing appears in menus until you enable it.

### 2. Edit the manifest

Open `portable.json`. A file action for text files looks like this:

```json
{
  "version": 2,
  "name": "my-viewer",
  "title": "My Viewer",
  "description": "Personal Prime action",
  "addon_version": "0.1.0",
  "core_api": 1,
  "min_core": "2026.12.3",
  "actions": {
    "open": ["exec", "xdg-open"]
  },
  "file_actions": [
    {"action": "open", "label": "Open with My Viewer",
     "extensions": ["txt", "md"], "mime_types": ["text/plain"], "selection": "single"}
  ]
}
```

### 3. Check it, then try it without running anything

```sh
prime-core validate my-viewer           # every problem, with what to change
prime-core test my-viewer               # dry run: what it can do, each action's command
prime-core run my-viewer open notes.txt --preview
```

`validate` lists every problem at once, for example:

```
my-viewer/portable.json has 2 problems:
  - action "open": "/usr/bin/xdg-open" must be a program name found on PATH (no paths, no spaces); each argument is its own list item
  - file_actions[0]: give "extensions", "mime_types" or both
```

`test` prints the same summary people see before they install it, the
command each action would run on this computer, and the files enabling it
would write. It runs nothing and changes nothing.

### 4. Use it

```sh
prime-core addon enable my-viewer
```

In Nemo, right-click a `.txt` file: **Open with My Viewer**. Turn it off again
with `prime-core addon disable my-viewer`.

### 5. Share it

```sh
prime-core pack my-viewer -o ~/Desktop
```

This writes `my-viewer-0.1.0.tar.gz` and `my-viewer-0.1.0.tar.gz.sha256`.
Packing the same files gives the same bytes with the same Python and zlib, so
the checksum identifies the add-on. Share both files. The other person installs it with:

```sh
prime-core addon install my-viewer-0.1.0.tar.gz
```

### The complete example

[`examples/addons/open-in-studio`](../examples/addons/open-in-studio/) opens 3D
files (`.stl .obj .3mf .step .blend …`) from Nemo in Prime Studio, or in Blender
when Prime Studio isn't installed. Its README explains each part. Its Blender
action runs Blender with a line of Python, so the summary labels it *runs
commands*, shows that command in full, and installing it needs
`--allow-commands`. [`examples/addons/quick-apps`](../examples/addons/quick-apps/)
is a *portable* add-on: it only opens desktop tools and starts LibreOffice, so
it installs with the ordinary confirmation.

## Managing add-ons

| Command | What it does |
|---|---|
| `prime-core list` | Add-ons and their actions |
| `prime-core addon status [--json]` | Every add-on: on or off, version, where it came from, and its kind (portable, runs commands, runs its own code) |
| `prime-core addon info NAME [--json]` | Everything about one: actions, commands, hooks, services, file actions, dependencies and whether they are installed, hardware hint, settings |
| `prime-core addon install ARCHIVE [--yes] [--sha256 HEX] [--allow-commands] [--allow-code]` | Shows what the add-on can do, asks, then installs it into `~/.config/prime/addons.d/NAME/`. It stays off. An add-on that runs commands also needs `--allow-commands`; one that runs its own code needs `--allow-code` (which includes `--allow-commands`). |
| `prime-core addon update ARCHIVE [--yes] [--sha256 HEX] [--allow-commands] [--allow-code]` | Replaces an installed add-on. Shows the old and new version and what changes (its kind, each new or dropped command, each new or removed file), keeps settings and data, turns it off and on again if it was on. A new version that runs commands or its own code needs the flag again. The old version goes to `~/.local/share/prime/addon-backups/`. |
| `prime-core addon enable NAME [--yes] [--install-deps]` | Shows the dependency plan, then switches it on |
| `prime-core addon disable NAME` | Switches it off: its menu entries, file actions, shortcuts and services go |
| `prime-core addon config NAME [KEY [VALUE]] [--reset [KEY]]` | Shows or changes its settings |
| `prime-core addon remove NAME [--yes] [--purge]` | Removes it. Keeps its settings and data unless `--purge`. |
| `prime-core addon install-collection ARCHIVE [--yes] [--sha256 HEX]` | Installs the official add-ons archive beside an unpacked Core. Needs the release's `SHA256SUMS` beside it, or `--sha256`. |
| `prime-core run NAME ACTION [FILE…] [--preview]` | Runs one action. `--preview` prints the command. |

The authoring commands also work under `addon`: `prime-core addon create`,
`validate`, `test`, `pack`, `list`, `run`.

`prime-core install` (without `addon`) installs apps with your package
manager; it is not for add-ons.

### Enabling on Prime Desktop and elsewhere

On Prime Desktop, `prime-core addon enable` and `disable` go through
`prime-addon`, the same as **Settings → Apps → Packs and add-ons**. The add-on's
menu section, shortcuts, bar items, services and setup all work, and its file
actions are added and removed with it.

On other desktops, Core adds only what it can add safely:

- an app-menu entry for each `menu` item (`~/.local/share/applications/prime-addon-NAME--menu-ACTION.desktop`)
- the file-manager actions (below)

It never runs an add-on's setup hooks, shortcuts, bar items or services there,
and says so when an add-on has them.

### Dependencies

Add-ons name the apps they use with portable names (`blender`, `libreoffice`,
`github-cli`). Core translates them into your distribution's package names
(`prime-core plan blender` shows the command). On enable, Core shows each
dependency, whether it is installed and how to install it.

- A missing **required** dependency stops `enable`. Install it yourself, or add
  `--install-deps`: Core shows the package command, asks, and runs it with your
  package manager.
- **Optional** dependencies are listed with their install command. Core never
  installs them.
- A name Core has no translation for is shown as a manual step.

### What is kept

Your settings live in `~/.config/prime/addons.d/NAME.settings.json`. Add-ons
that keep files should put them in `~/.local/share/prime/addon-data/NAME/`.
`remove` and `update` never touch either. `remove --purge` deletes both.

`remove` deletes an add-on you installed from an archive. An add-on you made
yourself is moved to `~/.local/share/prime/addon-backups/` instead.

The shipped add-ons can't be removed, only disabled.

## Trust: what you see before installing

Core sorts every add-on into one of three kinds by what it contains, never by
a list of program names, and shows the kind in `install`, `update`, `enable`,
`run`, `config`, `test`, `info`, `status` and `pack`:

| Kind | What makes it this kind | Installing it needs |
|---|---|---|
| *portable add-on* | Every action is `open` (a desktop tool), `launch` (a bare program name, optionally a Flathub id) or `steps`/`first` of those, and no program ever receives files or options: a portable add-on has no file-manager actions (a file action always passes the selected files to a program, so it makes the add-on one that runs commands). The only files are `portable.json`, text to read at the top level (`README`, `LICENSE`, `LICENCE`, `COPYING`, `NOTICE`, `AUTHORS`, `CHANGELOG`, `CHANGES`, optionally `.md`, `.txt` or `.rst`), icons (`NAME.png`/`.svg`, also in `icons/`) and a `menu.json` that only runs the add-on's own actions. | the ordinary confirmation |
| *RUNS COMMANDS* | Any `exec` action, directly or through `steps` or `first`, and any `launch` that receives files (the target of a file-manager action, directly or through `first`): its program is listed as a command, `"PROGRAM" + the selected files`. | `--allow-commands` |
| *RUNS ITS OWN CODE / CHANGES YOUR SYSTEM* | Anything else: `bin/` or any executable file, `hypr.conf`, `.desktop` entries, bar items, `elements.json`, `do.json`, a `menu.json` with other rows or fields, `systemd/` units, packages, Flathub apps, multilib, setup hooks, or any file Core doesn't recognise (a program could use it). | `--allow-code` (includes `--allow-commands`) |

A portable add-on is described as: "its menu entries open this desktop's own
tools or start the installed programs listed below, with no files or options.
It carries no commands or code of its own." `prime-core run` holds it to that:
in an add-on installed from an archive, only the targets of file actions accept
files. For one that runs commands the
summary says: "This add-on runs the commands listed
below with your own user rights. Prime shows them but cannot judge what they
do. Only install it if you trust who made it."

Before installing an archive, Core shows:

- **Kind**, as above, and the flag it needs, first, before any text the add-on
  supplies.
- **Every file** in the archive, each with what it is. Nothing is left out.
- every action and what it does, every menu entry and file-manager action as
  `"LABEL" → ACTION: what it does`, so a label can't hide its action; the
  `launch` program of a shell or
  interpreter (`sh`, `python…`, `node`, `env`, `sudo` and similar) carries a
  warning
- **every command in full**, numbered, each argument in double quotes with
  `\` and `"` escaped and runs of spaces written as `{N spaces}`, with
  today's setting values filled in. Arguments built from
  `{home}` are repeated as "in your home folder". A program that runs what
  it is given, or an argument such as `-c`, `-e` or `--python-expr`, carries
  an extra warning; it doesn't change the kind.
- every Prime Desktop file that can run commands, with its lines: `hypr.conf`,
  `.desktop` entries, `waybar-*.json` bar items, `elements.json`, `do.json`,
  `menu.json`, `systemd/` units, `bin/` and any executable file. From an
  archive every line is shown, comment lines too.
- what `addon.conf` changes: setup hooks, system packages (installed with
  administrator rights), Flathub apps, and switching on 32-bit packages
  (multilib: edits `/etc/pacman.conf` and runs a full system update)
- background services, keyboard shortcuts
- every file-manager action with all its extensions and MIME types, and the
  MIME types it registers as an "Open with" handler for
- its dependencies
- the archive's sha256, and whether it matches the `.sha256` file beside it

Anything printed from an add-on has control characters, and characters that
draw nothing (such as U+2800, U+3164, U+115F, U+1160, U+FFA0, zero-width and
bidi controls and odd spaces), shown as `\xNN` or `\uNNNN`, so an add-on can't
redraw the summary; `prime-addon info` and `list` replace control characters
with `?`. Labels, hints, setting labels and what the add-on says enabling does
are shown in quotes after Core's own words, runs of two or more spaces in any
add-on text are written as `{N spaces}`, and Core wraps every line itself to
the terminal's width, with continuation lines indented and starting with `↳`.
That makes forged lines hard to pass off as Core's, but read the summary as
what it is: text an add-on author chose, in Core's frame. The summary is computed from the files, never taken from the
manifest's own claims. Then Core asks. Without a person to answer, it
installs only with `--yes`, and only with the flag its kind needs, after you
have read every item. Add-ons that ship with Prime and ones you made yourself
are labelled by the same rules but don't need a flag.

Core never keeps the `addon.conf` from an archive: it reads it as data and
writes its own copy with each value in single quotes, which Prime Desktop can
read as shell without running anything.

Core refuses an archive that:

- has a command argument (with setting defaults filled in) that uses `..`,
  points inside the add-on's own folder (an archive may not run or pass on
  its own files), or points at a start-up, shell or Prime location:
  `~/.config/autostart`, `/etc/xdg/autostart`, `~/.bashrc`, `~/.bash_profile`,
  `~/.bash_login`, `~/.bash_logout`, `~/.profile`, `~/.zshrc`, `~/.zprofile`,
  `~/.zshenv`, `~/.zlogin`, `~/.zlogout`, `~/.config/fish`, `~/.xprofile`,
  `~/.xinitrc`, `~/.xsession`, `~/.pam_environment`, `~/.config/environment.d`,
  `~/.local/bin`, `~/.config/systemd`, `~/.local/share/systemd`,
  `~/.local/share/applications`, `~/.config/hypr`, `~/.config/plasma-workspace`,
  `~/.ssh`, `~/.gnupg` or `~/.config/prime`. Each argument is checked as written and as it may be
  read: `file://` removed, percent-escapes decoded, repeated slashes and
  `/./` collapsed, `..` resolved, and the real path where it exists, also
  after an `=`. `prime-core run` checks this again with the values of the day.
  This is a safety net against obvious mistakes and tricks, not a boundary:
  an add-on that runs commands can do anything you can, for example through
  `sh -c`, which is why it needs `--allow-commands` and your trust.
- has a file Core must show that contains a control character (including
  NUL; this also refuses compiled programs in `bin/`), isn't UTF-8 text, or
  has more than 1000 lines
- has a `source =` line in `hypr.conf` or an `include` in a bar file, which
  would pull in lines Core can't show
- has a `menu.json` whose sections don't all have the add-on's name as their
  `id`, whose section `icon` isn't a plain icon name (letters, digits, `.`,
  `_`, `-`), or whose labels, hints or ids aren't one line of printable text
  (at most 120 characters). Core writes its own copy of a menu that only runs
  the add-on's own actions, with only the known fields, the section id set to
  the add-on's name and every row id set to `NAME.ACTION`.
- has JSON nested too deeply to read

- has a path outside its one top folder (`..`, absolute paths)
- contains a link of any kind, a device or a pipe
- contains hidden files or folders
- has more than one top folder, or a top folder that isn't the manifest's name
- uses the name of a shipped add-on (`ai`, `coding`, `creator`, `gaming`,
  `student`, and the reserved `core`, `prime`, `addon`, `addons`, and Prime
  Desktop's own menu sections and row prefixes `apps`, `settings`, `toggles`,
  `tools`, `style`, `update`, `power`, `about`, `set`, `tog`, `tool`, `upd`, and
  the official add-ons' row prefixes `code`, `create`, `game`, `study`), or a name
  or action name with `--` in it
- has an `addon.conf` with anything but printable ASCII `KEY="value"` or
  `KEY='value'` lines and comment lines (no `$`, backticks, `\` or `;` in
  double quotes, nothing after the value), an unknown key, or a value that
  isn't valid: package names `[a-z0-9][a-z0-9@._+-]*`, Flathub ids like
  `org.example.App` (starting with a letter or digit), `NEEDS_MULTILIB` 0 or 1, unit names, hook paths
- ships `.desktop` files or `systemd/` units whose names don't start with the
  add-on's name, or not at the top of the folder
- has a file action for `x-scheme-handler/…` or `inode/…`, or a MIME type that
  isn't `application`, `audio`, `font`, `image`, `model`, `text` or `video`
- has an action whose program, or the code after `-c` and similar, is a
  `{setting:…}` value, or a shell or interpreter whose arguments come from
  settings
- doesn't match its checksum file, or the `--sha256` you gave
- needs a newer Core API or Core version
- has more than 500 files, 1000 entries or 20 MB (it stops reading at the
  limit)

Archives are not signed yet. Compare the checksum with the one the author
published.

## Reference: the manifest (`portable.json`)

The JSON Schema is [`docs/schemas/prime-addon-manifest.schema.json`](schemas/prime-addon-manifest.schema.json).
Point your editor at it for completion. `prime-core validate` checks the schema's
rules plus the ones a schema can't express.

| Field | Required | Meaning |
|---|---|---|
| `version` | yes | `2`. (`1` is the older actions-only format: `version`, `title`, `actions`. It still runs, but can't be packed.) |
| `name` | yes | The folder name: lower-case letters, digits, `-`, `_`, up to 41 characters |
| `title` | yes | One line, up to 60 characters |
| `description` | yes | One line, up to 200 characters |
| `addon_version` | yes | Your version: `1.0.0`, `2.1`, `1.0.0-rc.1` |
| `core_api` | yes | The Core API it was written for. This Core has API **1**. |
| `min_core` | no | Oldest Core release it works with, e.g. `2026.12.3` |
| `kind` | no | `addon` (default) or `pack` |
| `license`, `homepage` | no | One line each |
| `actions` | yes | Named actions (below), at most 50 |
| `dependencies` | no | Apps it uses (below) |
| `menu` | no | `[{"action", "label", "hint"?}]`: app-menu entries off Prime Desktop, and the Prime Desktop menu Core writes on install |
| `file_actions` | no | Right-click actions in the file manager (below) |
| `settings` | no | Its settings and their defaults (below) |
| `hardware` | no | `{"suggest_when", "why"}`: when Prime suggests it (never switches it on). Uses the detection tests in [PACKS.md](PACKS.md#detection-tests-suggest_when) |
| `enables` | no | What enabling does on Prime Desktop: `{"hooks": {"setup", "teardown", "check"}, "services": [...], "changes": ["plain sentences"]}`. `hooks` and `services` must match `addon.conf` exactly. |

Unknown fields are errors, so a misspelling never goes unnoticed.

### Core API versions

`core_api` is the contract between an add-on and Core. When it is higher than
the running Core's API, Core refuses to install, enable or run it and says to
update Core. When it is an older API this Core no longer supports, Core warns.
`min_core` works the same way with release versions.

### Actions

Each action is a list. Core runs it directly, never through a shell: every
argument is passed exactly as written.

| Action | Form | Runs |
|---|---|---|
| open | `["open", ROLE]` | The desktop's own tool. Roles: `files`, `terminal`, `display`, `music`, `notes`, `mail`, `chat`, `calculator` |
| launch | `["launch", "program"]` or `["launch", "program", "flatpak.App.Id"]` | The program, or else the Flatpak |
| exec | `["exec", "program", "arg", …]` | The program with these arguments. `{setting:KEY}` is replaced by a setting's value, `{home}` by your home folder. Neither may be the program, follow a code flag such as `-c` or `--python-expr`, or be an argument of a shell or interpreter. |
| steps | `["steps", "action", …]` | Other actions in order, stopping at the first failure |
| first | `["first", "action", …]` | The first of these actions whose program is installed |

`steps` and `first` refer to `open`, `launch` or `exec` actions (one level).
A program is a name found on `PATH`: no slashes, no spaces.

Files passed to `run` (and from the file manager) are added at the end, as
absolute paths. In an add-on installed from an archive, only the targets of
its file actions take files. In one you made yourself (or a shipped one),
`launch`, `exec` and `first` take files. `open` and `steps` never do. A Flatpak gets them through `flatpak run --file-forwarding`.

### Dependencies

```json
"dependencies": [
  {"app": "blender", "flatpak": "org.blender.Blender", "optional": true, "why": "opens the files"},
  {"app": "github-cli", "command": "gh"}
]
```

| Field | Meaning |
|---|---|
| `app` | Portable name, translated per distribution |
| `optional` | `true` or `false` (default: required) |
| `flatpak` | A Flathub id that also counts as installed |
| `command` | The program that shows it is installed (default: `app`) |
| `why` | One line shown to the user |

### Settings

```json
"settings": [
  {"key": "folder", "label": "Folder to work in", "type": "text", "default": "Projects"},
  {"key": "minutes", "label": "Minutes", "type": "number", "default": 25, "min": 5, "max": 180},
  {"key": "dark", "label": "Dark mode", "type": "bool", "default": false},
  {"key": "size", "label": "Size", "type": "choice", "choices": ["small", "large"], "default": "small"}
]
```

Change them with `prime-core addon config NAME KEY VALUE`. Values are checked
against the type, choices and limits. `exec` actions use them as
`{setting:KEY}`. A desktop pack's scripts read them with
`addon_setting NAME KEY DEFAULT` from `layer/addons/_lib/pack.sh` (Student's
Focus length works this way).

### File-manager actions

```json
"file_actions": [
  {"action": "open", "label": "Open in Prime Studio",
   "extensions": ["stl", "obj"], "mime_types": ["model/stl", "model/obj"],
   "selection": "multiple"}
]
```

The action must pass the files to a program: a `launch` or `exec` action, or a
`first` that chooses one. In an add-on installed from an archive, only these
targets accept files, also from `prime-core run NAME ACTION FILE…`. A file action makes the add-on one that
*runs commands*: the program it starts on your files is listed as a command.

On enable, Core writes:

- **Nemo** (Prime Desktop's file manager, also Cinnamon's): a right-click
  action, `~/.local/share/nemo/actions/prime-addon-NAME--ACTION.nemo_action`,
  shown for the extensions and MIME types listed. It is written only when Nemo
  is installed; enable again after installing Nemo.
- **Every file manager**, when `mime_types` are given: an "Open with" entry,
  `~/.local/share/applications/prime-addon-NAME--open-ACTION.desktop`, hidden
  from app menus.

Core never overwrites a file it didn't write for this add-on: if one is in the
way, the add-on stays off and the message names the file. On disable, Core
removes exactly the files it wrote (it keeps a record in
`~/.local/state/prime/addon-integrations/NAME.json`), also when the add-on's
folder is already gone. `update-desktop-database` refreshes
`~/.local/share/applications/mimeinfo.cache` after each change.

Only `application`, `audio`, `font`, `image`, `model`, `text` and `video` MIME
types are accepted; an add-on can't become a link (`x-scheme-handler/…`) or
folder (`inode/…`) handler.

Other file managers:

- **Nautilus (GNOME Files)** has no right-click actions without the
  nautilus-python extension. Core doesn't write one. The "Open with" entry works.
- **Dolphin (KDE)** has service menus, which Core doesn't write yet. The "Open
  with" entry works.
- **Thunar (Xfce)** custom actions live in one shared file that Core doesn't
  edit. The "Open with" entry works.

### Prime Desktop files

An add-on folder can also carry the Prime Desktop parts described in
[PACKS.md](PACKS.md): `addon.conf` hooks, `hypr.conf` shortcuts, `menu.json`,
bar items, right-click rows, `bin/` scripts and `systemd/` user services.
Those make it an add-on that *runs its own code*: the install summary names each
file and shows its lines (every line for an archive; up to 120 for your own),
and installing it needs `--allow-code`. A `menu.json` whose rows are all `exec prime-core run NAME
ACTION` only runs the add-on's own actions, so it doesn't count as code.
`.desktop` files and `systemd/` units must have names starting with the
add-on's name. On Prime Desktop, enabling never replaces an app entry the
add-on doesn't own, and disabling removes only the entries it wrote.

When an archive has a `menu` but no `menu.json`, Core writes the Prime Desktop
menu from it during install. When it has no `addon.conf`, Core writes one with
the title and description.

## Packing rules

`prime-core pack NAME|FOLDER [-o DIR]`:

- validates first and refuses an add-on with problems or links
- leaves out hidden files and folders and `__pycache__`
- stores every file with fixed owner, date and permissions (`0644`, or `0755`
  when executable), sorted by name, so the same files give the same archive
- needs a format 2 manifest

## Testing an add-on

- `prime-core validate` and `prime-core test` run nothing.
- `prime-core run NAME ACTION --preview` prints the command.
- Install it in a throwaway account, or set `HOME` to an empty folder, to try
  enable and disable without touching your own desktop.

Prime's own tests for this toolkit are `tests/check-addon-kit.py` (isolated
home, fake tools) and `tests/addons-in-container.sh` (unpacked archives in
Arch and Debian containers).

Test hooks: `PRIME_CORE_STANDALONE=1` (behave as on a desktop without Prime
Desktop), `PRIME_NO_NEMO=1` (behave as if Nemo isn't installed),
`PRIME_NONINTERACTIVE=1` (never ask; installs need `--yes`).
