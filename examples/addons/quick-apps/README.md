# Quick apps — a portable example add-on

Three menu entries: your files, a terminal, and LibreOffice (or its Flatpak).

Every action is `open` (one of the desktop's own tools) or `launch` (a named
app with an optional Flatpak id), it has no file-manager actions, so no program
ever gets files or options, and the folder holds only `portable.json` and this
README. That makes it a **portable** add-on, the first of the three kinds in
[ADDON-DEVELOPMENT.md](../../../docs/ADDON-DEVELOPMENT.md#trust-what-you-see-before-installing):
it carries no commands or code of its own, so it installs with the ordinary
confirmation and no extra flag.

```sh
prime-core test examples/addons/quick-apps        # Kind: portable add-on
prime-core pack examples/addons/quick-apps -o /tmp/addons
prime-core addon install /tmp/addons/quick-apps-1.0.0.tar.gz
prime-core addon enable quick-apps
prime-core run quick-apps files --preview
prime-core addon disable quick-apps
prime-core addon remove quick-apps
```

Add an `exec` action and it becomes an add-on that *runs commands*: the summary
shows each command in full and installing it needs `--allow-commands`.
