# Open in Prime Studio — an example add-on

Right-click a 3D file in the file manager and choose **Open in Prime Studio**.
The add-on passes the selected files to Prime Studio when a `prime-studio`
command is installed, and to Blender otherwise.

It is one `portable.json`: no scripts, no services, no Prime Desktop files.
Its Blender fallback is an `exec` action: it runs Blender with a line of
Python (`--python-expr`). So Prime Core labels it honestly as an add-on that
**runs commands**, shows that command in full in the install summary, and
installs it only with `--allow-commands`. Its `studio` action is listed as a
command too, `"prime-studio" + the selected files`: any program that receives
your files is one.
Everything it can run is in the `actions` below.

| File | What it is |
|---|---|
| `portable.json` | The manifest: actions, the file-manager action, a menu entry and the Blender dependency |
| `README.md` | This file |

## How it works

```json
"actions": {
  "studio":  ["launch", "prime-studio"],
  "blender": ["exec", "blender", "--python-expr", "<import script>", "--"],
  "open":    ["first", "studio", "blender"]
}
```

- `open` is a `first` action: Core runs the first of `studio` and `blender`
  whose program is installed, and appends the selected files to it.
- `studio` starts `prime-studio FILE…`.
- `blender` starts Blender with a one-line Python expression that imports each
  file after `--`: STL, OBJ, PLY, FBX and glTF are imported into a new scene;
  a `.blend` file is opened. Blender has no built-in importer for 3MF or STEP,
  so for those it prints a note and opens an empty scene; Prime Studio handles
  them when it is installed.
- `file_actions` makes the right-click entry for `.stl .obj .3mf .step .stp
  .blend .ply .fbx .glb .gltf`, and an "Open with" entry for their MIME types.

Prime Studio isn't part of the Prime repository; any program installed as
`prime-studio` that accepts file paths is used. Blender from Flathub isn't used
for the import fallback, because the sandbox needs its own file access setup.

## Try it

```sh
prime-core validate examples/addons/open-in-studio
prime-core test examples/addons/open-in-studio
prime-core pack examples/addons/open-in-studio -o /tmp/addons
prime-core addon install /tmp/addons/open-in-studio-1.0.0.tar.gz --allow-commands
prime-core addon enable open-in-studio
prime-core run open-in-studio open ~/Models/part.stl --preview
prime-core addon disable open-in-studio
prime-core addon remove open-in-studio
```

`enable` writes `~/.local/share/nemo/actions/prime-addon-open-in-studio--open.nemo_action`
when Nemo is installed, and `~/.local/share/applications/prime-addon-open-in-studio--open-open.desktop`
(an "Open with" entry, hidden from app menus). `disable` removes both.
On desktops other than Prime Desktop, `enable` also adds a "Prime Studio" entry
to the app menu.
