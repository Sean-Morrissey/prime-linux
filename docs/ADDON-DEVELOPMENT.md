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
Packing the same files always gives the same bytes, so the checksum identifies
the add-on. Share both files. The other person installs it with:

```sh
prime-core addon install my-viewer-0.1.0.tar.gz
```

### The complete example

[`examples/addons/open-in-studio`](../examples/addons/open-in-studio/) opens 3D
files (`.stl .obj .3mf .step .blend …`) from Nemo in Prime Studio, or in Blender
when Prime Studio isn't installed. Its README explains each part.

## Managing add-ons

| Command | What it does |
|---|---|
| `prime-core list` | Add-ons and their actions |
| `prime-core addon status [--json]` | Every add-on: on or off, version, where it came from, portable or not |
| `prime-core addon info NAME [--json]` | Everything about one: actions, commands, hooks, services, file actions, dependencies and whether they are installed, hardware hint, settings |
| `prime-core addon install ARCHIVE [--yes] [--sha256 HEX]` | Shows what the add-on can do, asks, then installs it into `~/.config/prime/addons.d/NAME/`. It stays off. |
| `prime-core addon update ARCHIVE [--yes]` | Replaces an installed add-on. Shows the old and new version, keeps settings and data, turns it off and on again if it was on. The old version goes to `~/.local/share/prime/addon-backups/`. |
| `prime-core addon enable NAME [--yes] [--install-deps]` | Shows the dependency plan, then switches it on |
| `prime-core addon disable NAME` | Switches it off: its menu entries, file actions, shortcuts and services go |
| `prime-core addon config NAME [KEY [VALUE]] [--reset [KEY]]` | Shows or changes its settings |
| `prime-core addon remove NAME [--yes] [--purge]` | Removes it. Keeps its settings and data unless `--purge`. |
| `prime-core addon install-collection ARCHIVE [--yes]` | Installs the official add-ons archive beside an unpacked Core |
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

Before installing an archive, Core shows plainly:

- **Kind.** *Portable add-on* — only declarative actions, nothing of its own
  that can run. Or *RUNS ITS OWN CODE* — it carries scripts or shell commands.
- every action and the exact command it runs
- every shell command it carries, file by file: setup hooks in `addon.conf`,
  `Exec=` lines in `systemd/` units and `.desktop` files, `exec` shortcuts and
  `exec-once` lines in `hypr.conf`, menu, right-click and bar commands
- its program files (anything executable)
- background services, keyboard shortcuts, file-manager actions
- its dependencies, and packages its Prime Desktop setup installs
- the archive's sha256, and whether it matches the `.sha256` file beside it

The summary is computed from the files, never taken from the manifest's own
claims. Then Core asks. Without a person to answer, it installs only with
`--yes`.

Core refuses an archive that:

- has a path outside its one top folder (`..`, absolute paths)
- contains a link of any kind, a device or a pipe
- contains hidden files or folders
- has more than one top folder, or a top folder that isn't the manifest's name
- uses the name of a shipped add-on (`ai`, `coding`, `creator`, `gaming`,
  `student`, and the reserved `core`, `prime`, `addon`, `addons`)
- has an `addon.conf` with anything other than `KEY="value"` lines (no `$`,
  backticks or commands — Prime Desktop reads that file as shell)
- doesn't match its checksum file, or the `--sha256` you gave
- needs a newer Core API or Core version
- has more than 500 files or 20 MB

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
| exec | `["exec", "program", "arg", …]` | The program with these arguments. `{setting:KEY}` is replaced by a setting's value, `{home}` by your home folder. |
| steps | `["steps", "action", …]` | Other actions in order, stopping at the first failure |
| first | `["first", "action", …]` | The first of these actions whose program is installed |

`steps` and `first` refer to `open`, `launch` or `exec` actions (one level).
A program is a name found on `PATH`: no slashes, no spaces.

Files passed to `run` (and from the file manager) are added at the end, as
absolute paths. `launch`, `exec` and `first` take files; `open` and `steps`
don't. A Flatpak gets them through `flatpak run --file-forwarding`.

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

On enable, Core writes:

- **Nemo** (Prime Desktop's file manager, also Cinnamon's): a right-click
  action, `~/.local/share/nemo/actions/prime-addon-NAME--ACTION.nemo_action`,
  shown for the extensions and MIME types listed. It is written only when Nemo
  is installed; enable again after installing Nemo.
- **Every file manager**, when `mime_types` are given: an "Open with" entry,
  `~/.local/share/applications/prime-addon-NAME--open-ACTION.desktop`, hidden
  from app menus.

On disable, Core removes exactly the files it wrote (it keeps a record in
`~/.local/state/prime/addon-integrations/NAME.json`).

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
Those make it an add-on that *runs its own code*, and the install summary lists
every command in them. A menu row of the form `exec prime-core run NAME ACTION`
only runs one of the add-on's own actions, so it doesn't count as code.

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
