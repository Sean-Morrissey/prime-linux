# Prime Linux v2026.12.5-managed

Spotlight ranks an exact filename ahead of partial recent matches. A bare wallpaper search opens Appearance even if the desktop menu also offers a Wallpaper command. Application launching still works when both file discovery and the project catalog are unavailable.

On a computer running the local Prime Command Hub, run `prime-spotlight --rebuild-projects` to populate the optional workstation catalog. Run `prime-spotlight --provider-health` to inspect availability. The catalog contains project IDs and asset basenames from the existing local inventory. Results open the matching project through Prime Command. Typing a query never sends it across the network.

For automatic refresh, a Hub host enables the user timer `prime-studio-catalog.timer`. It is not part of Prime itself (it needs the Hub's own `~/.local/bin/prime-command`): the Hub host's personal add-on provides it. It refreshes every 15 minutes. Failed refreshes preserve the last good data for at most 24 hours from its creation. Disable and stop the timer to stop refreshing. The private, rebuildable file lives at `$XDG_CACHE_HOME/prime/studio-v1.json`, normally under `~/.cache`. Removing this file after disabling refresh removes the saved names.

In Settings → Appearance, Light appearance changes the Settings window independently. Existing accounts retain the dark default and their desktop accent when they switch back. The preference is stored in `~/.config/prime/settings-appearance`.

For recovery, disable the optional timer and revert the release through the signed channel. The earlier version ignores both new files. Neither project contents nor existing theme settings need migration.
