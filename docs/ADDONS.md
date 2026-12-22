# Add-ons

Add-ons give Prime extra actions for one kind of use. They are optional: none
is switched on until you choose it, and switching one off leaves your files
and the apps it installed in place.

This page lists the five official add-ons and the two examples that come with
Prime. To write your own, see [Making Prime add-ons](ADDON-DEVELOPMENT.md).
For the full desktop features of each pack (bar items, window rules, setup
steps), see [Packs](PACKS.md).

The **Facts** blocks below are not written by hand. They were produced from
each add-on's manifest with `prime-core addon info NAME --json` on
v2026.12.3-rc.6, so they say exactly what Core reads. Fields that depend on
the computer, such as whether a dependency is installed or whether an add-on
is suggested here, are left out. Run `prime-core addon info NAME` on your own
computer to see those.

## Where add-ons come from

| You use | The official add-ons |
| --- | --- |
| The complete Prime desktop (CachyOS or Arch) | Already installed. Use **Settings → Apps → Packs and add-ons**, Welcome at first login, or `prime-addon` in a terminal. |
| Prime Core on another desktop | Install the collection archive `prime-addons-VERSION.tar.gz` beside Core with `prime-core addon install-collection`. See [Install](INSTALL.md#add-the-official-add-ons). |

Core sorts every add-on into one of three kinds by what it contains:

| Kind | What it means | Installing it from an archive needs |
| --- | --- | --- |
| portable | It only opens your desktop's own tools or starts named apps, never with files or options. | the ordinary confirmation |
| runs commands | It runs the commands it lists, with your user rights. Core shows every command in full first. | `--allow-commands` |
| runs its own code | It carries programs, desktop settings, bar items, packages or setup steps. Core shows every file first. | `--allow-code` |

All five official add-ons are *runs its own code*, because on the Prime
desktop they carry setup scripts, shortcuts and bar items. On other desktops
Core uses only their portable actions and says so: "On this desktop Core adds
its actions only. Its setup hooks, shortcuts, bar items and services are for
Prime Desktop and are not run here."

## Switching an add-on on and off

On the complete desktop:

```sh
prime-addon info gaming      # what it would install and add
prime-addon enable gaming    # install, set up and switch on (asks for your password once)
prime-addon check gaming     # health check
prime-addon disable gaming   # menu, shortcuts and bar items go; apps stay
```

With Prime Core on another desktop:

```sh
prime-core addon status              # every add-on, on or off, and its kind
prime-core addon info gaming         # everything about one add-on
prime-core addon enable gaming       # shows the dependency plan, then adds its app-menu entries
prime-core run gaming steam          # run one action (add --preview to only print the command)
prime-core addon disable gaming      # removes the menu entries it added
```

On another desktop, enabling an add-on adds an app-menu entry for each of its
menu items whose app is installed, and any file-manager actions. It installs
nothing unless a required app is missing and you add `--install-deps`.
Optional apps are listed with the command that installs them; Core never
installs those for you.

The five official add-ons can't be removed, only switched off. An add-on you
installed from an archive is removed with `prime-core addon remove NAME`; its
settings stay unless you add `--purge`. One you made yourself is moved to
`~/.local/share/prime/addon-backups/` instead of being deleted.

## The official add-ons

### Gaming

For playing games: game launchers, GameMode, an FPS overlay and a Performance
mode switch. It is the only add-on Prime suggests by itself, on a computer
with a graphics card of its own or with Steam installed.

- **On the complete desktop**, enabling it may switch on 32-bit packages
  (after asking, with a backup of `/etc/pacman.conf`), installs the Vulkan
  driver for your graphics card, GameMode, MangoHud and LACT, and Lutris and
  Heroic from Flathub. It adds the Gaming menu, a Performance mode bar item and
  game window rules. LACT's system service stays off until you open
  **Graphics card fans and power** from the menu.
- **Shortcuts** (complete desktop): Super+Alt+G Gaming menu, Super+Alt+P
  Performance mode, Super+Alt+H FPS overlay.
- **Hardware suggestion**: a graphics card of its own, or Steam installed.

#### Facts: `gaming`

| | |
| --- | --- |
| Title | Gaming |
| Description | Lutris and Heroic, GameMode, an FPS overlay and a Performance mode switch |
| Version | 2026.12.3 (Core API 1, needs Core 2026.12.3) |
| Kind | runs its own code |
| Hardware hint | suggested when `gpu:discrete\|app:steam\|app:com.valvesoftware.Steam`: This computer has a graphics card for games (or Steam): game launchers, an FPS overlay and a performance mode |
| Dependencies | lutris (optional), heroic (optional), steam (optional), gamemode (optional), mangohud (optional) |
| Settings | none |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | setup: `bin/prime-gaming setup`, teardown: `bin/prime-gaming teardown`, check: `bin/prime-gaming check` |
| Background services | none |
| Keyboard shortcuts | 3 (Prime Desktop) |
| System packages it can install (Prime Desktop) | gamemode lib32-gamemode mangohud lib32-mangohud gamescope vulkan-tools cpupower proton-cachyos-slr protonup-qt vulkan-radeon lib32-vulkan-radeon lact vulkan-intel lib32-vulkan-intel vulkan-nouveau lib32-vulkan-nouveau vulkan-swrast lib32-vulkan-swrast |
| Flathub apps (Prime Desktop) | net.lutris.Lutris com.heroicgameslauncher.hgl |
| 32-bit packages | may switch on multilib (edits `/etc/pacman.conf`, runs a full system update) |

Actions (`prime-core run gaming ACTION`):

- `lutris`: starts lutris, or the Flatpak net.lutris.Lutris, with no files or options
- `heroic`: starts heroic, or the Flatpak com.heroicgameslauncher.hgl, with no files or options
- `steam`: starts steam, or the Flatpak com.valvesoftware.Steam, with no files or options

Menu entries: "Lutris" → `lutris`, "Heroic" → `heroic`, "Steam" → `steam`

What the add-on says enabling it does:

- Prime Desktop: may switch on 32-bit packages (multilib) after asking, with a backup of /etc/pacman.conf
- Prime Desktop: installs the Vulkan driver for this graphics card, GameMode, MangoHud and LACT; Lutris and Heroic from Flathub
- Prime Desktop: adds you to the gamemode group (no admin rights) and writes ~/.config/MangoHud/MangoHud.conf once
- Prime Desktop: Gaming menu, Super+Alt+G/P/H shortcuts, a Performance mode bar item and game window rules
- LACT's system service stays off until you open it from the menu

### Coding

For programming: the Code - OSS editor, git with a friendly first setup,
languages on request through mise, rootless Podman containers and a Projects
folder.

- **On the complete desktop**, enabling it installs the editor, git, GitHub
  CLI, mise, Podman and terminal tools; sets git defaults you haven't chosen
  and asks your name and email once; adds one marked line to your shell
  start-up file (removed when switched off); and makes `~/Projects` with a
  file-manager bookmark. Docker only on request.
- **Shortcuts** (complete desktop): Super+Alt+C Coding menu, Super+Alt+E Code
  in your Projects folder.
- **Hardware suggestion**: none. Prime never suggests it.

#### Facts: `coding`

| | |
| --- | --- |
| Title | Coding |
| Description | Code - OSS editor, git with a friendly setup, any language on request (mise), containers (Podman), a Projects folder |
| Version | 2026.12.3 (Core API 1, needs Core 2026.12.3) |
| Kind | runs its own code |
| Hardware hint | none: never suggested |
| Dependencies | git (optional), github-cli (optional), podman (optional), ripgrep (optional), code (optional) |
| Settings | none |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | setup: `bin/prime-coding setup`, teardown: `bin/prime-coding teardown`, check: `bin/prime-coding check` |
| Background services | none |
| Keyboard shortcuts | 2 (Prime Desktop) |
| System packages it can install (Prime Desktop) | code git github-cli mise podman podman-compose lazygit git-delta starship zoxide eza bat fzf ripgrep |

Actions (`prime-core run coding ACTION`):

- `terminal`: opens this desktop's terminal tool
- `editor`: starts code, or the Flatpak com.visualstudio.code, with no files or options
- `files`: opens this desktop's files tool

Menu entries: "Code editor" → `editor`, "Terminal" → `terminal`

What the add-on says enabling it does:

- Prime Desktop: installs Code - OSS, git, GitHub CLI, mise, Podman and terminal tools
- Prime Desktop: sets git defaults you haven't chosen (main branch, merge on pull, delta) and asks your name and email once
- Prime Desktop: one marked line in ~/.bashrc and ~/.zshrc (or a fish conf.d file), removed when switched off
- Prime Desktop: makes ~/Projects with a file-manager bookmark; Docker only on request

### Creator

For video, 3D, drawing and recording: Kdenlive, Blender, Krita, GIMP, OBS
Studio and Audacity, with your graphics card doing the video encoding.

- **On the complete desktop**, enabling it installs those apps and the
  video-encoding drivers for your graphics card, and adds the Creator menu.
  GPU rendering for Blender is a separate menu row that shows its download size
  first.
- **Shortcuts** (complete desktop): Super+Alt+V Creator menu,
  Super+Alt+Shift+R OBS Studio.
- **Hardware suggestion**: none. Prime never suggests it.

#### Facts: `creator`

| | |
| --- | --- |
| Title | Creator |
| Description | Kdenlive, Blender, Krita, GIMP, OBS and Audacity — with your graphics card doing the video encoding |
| Version | 2026.12.3 (Core API 1, needs Core 2026.12.3) |
| Kind | runs its own code |
| Hardware hint | none: never suggested |
| Dependencies | blender (optional), krita (optional), kdenlive (optional), gimp (optional), audacity (optional), obs (optional) |
| Settings | none |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | setup: `bin/prime-creator setup`, check: `bin/prime-creator check` |
| Background services | none |
| Keyboard shortcuts | 2 (Prime Desktop) |
| System packages it can install (Prime Desktop) | kdenlive blender krita gimp obs-studio audacity ffmpeg libva-utils mediainfo kimageformats qt6-imageformats noise-suppression-for-voice intel-media-driver vpl-gpu-rt libva-nvidia-driver |

Actions (`prime-core run creator ACTION`):

- `blender`: starts blender, or the Flatpak org.blender.Blender, with no files or options
- `krita`: starts krita, or the Flatpak org.kde.krita, with no files or options
- `kdenlive`: starts kdenlive, or the Flatpak org.kde.kdenlive, with no files or options
- `obs`: starts obs, or the Flatpak com.obsproject.Studio, with no files or options

Menu entries: "Blender" → `blender`, "Krita" → `krita`, "Kdenlive" → `kdenlive`, "OBS Studio" → `obs`

What the add-on says enabling it does:

- Prime Desktop: installs Kdenlive, Blender, Krita, GIMP, OBS Studio, Audacity and the video-encoding drivers for this graphics card
- Prime Desktop: Creator menu and shortcuts; GPU rendering for Blender is a separate menu row that shows its size first

### Student

For studying: Markdown notes, citations with Zotero, LibreOffice, PDF
annotation, a Focus mode and a Study folder.

- **On the complete desktop**, enabling it installs LibreOffice, Xournal++,
  PDF Arranger and Zotero (from Flathub), makes `~/Study` with Notes, Classes,
  Reading and Assignments and a file-manager bookmark, and adds Focus mode with
  a countdown on the bar.
- **Shortcuts** (complete desktop): Super+Alt+S Study menu, Super+Alt+F Focus
  mode, Super+Alt+N your notes, Super+Alt+T the study tutor.
- **Settings**: the Focus mode length. Change it with
  `prime-core addon config student focus_minutes 45`, and put it back with
  `prime-core addon config student --reset`.
- **Hardware suggestion**: none. Prime never suggests it.

#### Facts: `student`

| | |
| --- | --- |
| Title | Student |
| Description | Local Markdown notes, citations (Zotero), LibreOffice, PDF annotation, a Focus mode and a Study folder |
| Version | 2026.12.3 (Core API 1, needs Core 2026.12.3) |
| Kind | runs its own code |
| Hardware hint | none: never suggested |
| Dependencies | libreoffice (optional), xournalpp (optional), zotero (optional) |
| Settings | `focus_minutes`: Focus mode length (minutes), number, default 25, 5–180 |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | setup: `bin/prime-student setup`, teardown: `bin/prime-student teardown`, check: `bin/prime-student check` |
| Background services | none |
| Keyboard shortcuts | 4 (Prime Desktop) |
| System packages it can install (Prime Desktop) | libreoffice-fresh hunspell-en_us hyphen-en xournalpp gnome-text-editor pdfarranger |
| Flathub apps (Prime Desktop) | org.zotero.Zotero |

Actions (`prime-core run student ACTION`):

- `notes`: opens this desktop's notes tool
- `writer`: starts libreoffice, or the Flatpak org.libreoffice.LibreOffice, with no files or options
- `zotero`: starts zotero, or the Flatpak org.zotero.Zotero, with no files or options
- `calculator`: opens this desktop's calculator tool

Menu entries: "Notes" → `notes`, "LibreOffice" → `writer`, "Zotero" → `zotero`

What the add-on says enabling it does:

- Prime Desktop: installs LibreOffice, Xournal++, PDF Arranger and Zotero (Flathub)
- Prime Desktop: makes ~/Study (Notes, Classes, Reading, Assignments) with a file-manager bookmark
- Prime Desktop: Focus mode (Super+Alt+F) with a bar countdown, and the AI tutor shortcut

### Ask Prime

An AI assistant in Prime Search, right-click menus and screenshots. It uses a
local model server that is already running on this computer and talks to it on
localhost only. It downloads nothing and has no cloud account.

- **On the complete desktop**, enabling it adds Ask Prime to Prime Search, the
  right-click rows and the screenshot actions. **Change the model** in its menu
  finds models on this computer.
- **Shortcuts** (complete desktop): Super+Shift+Space Ask Prime, Super+Alt+A
  snip a region and ask, Super+Alt+L Prime's last answer.
- **On other desktops** its two actions open the `prime-ask` and `prime-tutor`
  desktop entries, which only the complete desktop installs. Without them the
  actions have nothing to open.
- **Hardware suggestion**: none in the manifest. You need a local model server
  and a computer that can run the model you choose.

#### Facts: `ai`

| | |
| --- | --- |
| Title | Ask Prime |
| Description | Ask Prime — an AI assistant in Spotlight, right-click menus and screenshots (local model only) |
| Version | 2026.12.3 (Core API 1, needs Core 2026.12.3) |
| Kind | runs its own code |
| Hardware hint | none: never suggested |
| Dependencies | none |
| Settings | none |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | setup: `bin/prime-ai-setup`, check: `bin/prime-ask --test` |
| Background services | none |
| Keyboard shortcuts | 3 (Prime Desktop) |

Actions (`prime-core run ai ACTION`):

- `ask`: runs command [1]
- `tutor`: runs command [2]

Commands, as Core shows them:

- `[1] ask: "gtk-launch" "prime-ask.desktop"`
- `[2] tutor: "gtk-launch" "prime-tutor.desktop"`

Menu entries: "Ask Prime" → `ask`

What the add-on says enabling it does:

- Connects to a local model server that is already running (localhost only); nothing is downloaded
- Prime Desktop: Ask Prime in Spotlight, right-click rows and screenshot actions

## Examples

Two example add-ons come in `examples/addons/` in the Core archive and the
source. Each folder has a README that explains every part.

### Quick apps (portable)

Three menu entries: your files, a terminal, and LibreOffice or its Flatpak.
It shows what a portable add-on looks like: it installs with the ordinary
confirmation.

```sh
prime-core test examples/addons/quick-apps
prime-core pack examples/addons/quick-apps -o ~/addons
prime-core addon install ~/addons/quick-apps-1.0.0.tar.gz
prime-core addon enable quick-apps
```

#### Facts: `quick-apps`

| | |
| --- | --- |
| Title | Quick apps |
| Description | Open your files, a terminal or the office suite from one menu |
| Version | 1.0.0 (Core API 1, needs Core 2026.12.3) |
| Kind | portable |
| Hardware hint | none: never suggested |
| Dependencies | libreoffice (optional) |
| Settings | none |
| File-manager actions | none |
| Setup hooks (Prime Desktop) | none |
| Background services | none |

Actions (`prime-core run quick-apps ACTION`):

- `files`: opens this desktop's files tool
- `terminal`: opens this desktop's terminal tool
- `office`: starts libreoffice, or the Flatpak org.libreoffice.LibreOffice, with no files or options

Menu entries: "Files" → `files`, "Terminal" → `terminal`, "Office" → `office`

### Open in Prime Studio (runs commands)

Right-click a 3D file in the file manager and choose **Open in Prime Studio**.
It passes the files to a `prime-studio` program when one is installed, and to
Blender otherwise. Its Blender action runs Blender with a line of Python, so
Core labels it *runs commands* and installing it needs `--allow-commands`.

```sh
prime-core test examples/addons/open-in-studio
prime-core pack examples/addons/open-in-studio -o ~/addons
prime-core addon install ~/addons/open-in-studio-1.0.0.tar.gz --allow-commands
prime-core addon enable open-in-studio
```

#### Facts: `open-in-studio`

| | |
| --- | --- |
| Title | Open in Prime Studio |
| Description | Open 3D files from the file manager in Prime Studio, or in Blender when Prime Studio isn't installed |
| Version | 1.0.0 (Core API 1, needs Core 2026.12.3) |
| Kind | runs commands |
| Hardware hint | none: never suggested |
| Dependencies | blender (optional) |
| Settings | none |
| File-manager actions | "Open in Prime Studio" for .stl .obj .3mf .step .stp .blend .ply .fbx .glb .gltf |
| Setup hooks (Prime Desktop) | none |
| Background services | none |

Actions (`prime-core run open-in-studio ACTION`):

- `studio`: runs command [1] + the selected files
- `blender`: runs command [2] + the selected files
- `open`: runs the first one available of: studio, blender + the selected files

Commands, as Core shows them:

- `[1] studio: "prime-studio" + the selected files`
- `[2] blender: "blender" "--python-expr" "import bpy,sys,os;a=sys.argv;fs=a[a.index('--')+1:] if '--' in a else [];o=bpy.ops;m={'.blend':o.wm.open_mainfile,'.stl':o.wm.stl_import,'.obj':o.wm.obj_import, …`

Menu entries: "Prime Studio" → `open`

## What installing each kind looks like

These summaries were captured in a throwaway account, from archives made with
`prime-core pack`. Paths are shortened to `~`. The third add-on,
`tidy-downloads`, was made for this page with `prime-core create` plus one
small script in `bin/`; it is not shipped.

A portable add-on:

```text
$ prime-core addon install quick-apps-1.0.0.tar.gz
Kind: portable add-on — its menu entries open this desktop's own tools or start the installed programs listed below, with no files or options. It carries no commands or code of its own.
  From an archive, it installs with the ordinary confirmation.
Quick apps 1.0.0 (quick-apps) — Open your files, a terminal or the office suite from one menu
  Archive: quick-apps-1.0.0.tar.gz  sha256 e6a553ee64ca707a85a19cbdf88f9c6cd3cc3aa8fa5e074d81749bb4e3169662
  Checksum: matches quick-apps-1.0.0.tar.gz.sha256
  Needs Prime Core API 1 (this Core: 1)
  Files: 2 (1 KB), every one of them:
    README.md — text to read (Prime doesn't run it)
    portable.json — the manifest
  Actions (Core runs each exactly as shown, with today's setting values, never through a shell):
    files: opens this desktop's files tool
    terminal: opens this desktop's terminal tool
    office: starts libreoffice, or the Flatpak org.libreoffice.LibreOffice, with no files or optio
      ↳ ns
  Menu entries, each label with the action it runs:
    "Files" → files: opens this desktop's files tool
    "Terminal" → terminal: opens this desktop's terminal tool
    "Office" (hint "LibreOffice") → office: starts libreoffice, or the Flatpak org.libreoffice.Lib
      ↳ reOffice, with no files or options
  Setup hooks: none
  Background services: none
  File-manager actions: none
  Dependencies: libreoffice (optional)
  It goes in ~/.config/prime/addons.d/quick-apps and stays off until you enable it.
```

In a terminal Core then asks. Without a terminal it stops with "Nothing was
changed. Read the summary above, then run again with --yes to agree."

An add-on that runs commands (shortened where marked):

```text
$ prime-core addon install open-in-studio-1.0.0.tar.gz
Kind: RUNS COMMANDS — This add-on runs the commands listed below with your own user rights. Prime shows them but cannot judge what they do. Only install it if you trust who made it.
  From an archive, installing it needs --allow-commands.
Open in Prime Studio 1.0.0 (open-in-studio) — Open 3D files from the file manager in Prime Studi
    ↳ o, or in Blender when Prime Studio isn't installed
  …
  Commands it runs, each argument in quotes:
    [1] studio: "prime-studio" + the selected files
    [2] blender: "blender" "--python-expr" "import bpy,sys,os;… for f in fs]" "--" + the selected files
        ! an argument hands the program code to run
  …
  File-manager action: "Open in Prime Studio" → open: runs the first one available of: studio, ble
      ↳ nder + the selected files — extensions: .stl .obj .3mf .step .stp .blend .ply .fbx .glb .g
      ↳ ltf
  …
Prime Core — This add-on runs commands (listed above). Nothing was installed. If you trust who made it and have read every command, run again with --allow-commands.
```

An add-on that runs its own code:

```text
$ prime-core addon install tidy-downloads-0.1.0.tar.gz
Kind: RUNS ITS OWN CODE / CHANGES YOUR SYSTEM — read every item below.
  From an archive, installing it needs --allow-code.
Tidy Downloads 0.1.0 (tidy-downloads) — Personal Prime action
  …
  Files: 5 (1 KB), every one of them:
    README.md — text to read (Prime doesn't run it)
    addon.conf — titles and settings for Prime Desktop (data only; Core keeps its own copy)
    bin/tidy — a program (counts as code)
    menu.json — Prime Desktop menu rows that run this add-on's own actions
    portable.json — the manifest
  …
  Code and system changes it carries, file by file:
    [bin/tidy] a program Prime Desktop can run (executable)
        | #!/bin/sh
        | # move week-old files in Downloads into Downloads/Older
        | mkdir -p "$HOME/Downloads/Older"
        | find "$HOME/Downloads" -maxdepth 1 -type f -mtime +7 -exec mv -n -t "$HOME/Downloads/Old
      ↳ er" {} +
  …
Prime Core — This add-on runs its own code or changes your system (see above). Nothing was installed. If you trust its author and have read every item, run again with --allow-code.
```

The flags are a safety net against mistakes and tricks, not a sandbox. An
add-on that runs commands or its own code can do anything you can. Add-on
archives are checked against their checksum, not signed. See
[Known limitations](KNOWN-LIMITATIONS.md).

## Making your own

[Making Prime add-ons](ADDON-DEVELOPMENT.md) is the tutorial and the full
reference: templates, the manifest, settings, file-manager actions, testing
and packing.
