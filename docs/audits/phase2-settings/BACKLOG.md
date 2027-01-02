# Phase 2 Settings · backlog, decisions and the one at-the-screen session

Everything here is non-blocking for the build sweep. Work continues on the recommended default for
each decision until Sean says otherwise.

**Finish line (Sean, 19 Dec 2026):** first-10-users ready — Settings complete, shell and daily use
(Control Center, notifications, capture, snapping and workspaces, Spotlight, quick pop-ups), Files
basics, app store basics, first run, accessibility basics, a visual premium pass, demo-ready.
**Deferred past that line:** cloud sync and continuity, the marketplace, deep accessibility,
sunset/location scheduling.

## Decisions taken on a default (Sean can overturn any of them)

| # | Decision | Default being used | Why |
|---|---|---|---|
| D1 | Bar icons for Wi-Fi/Bluetooth open full Settings, not a Mac-style quick pop-up | Accept for Settings; build the quick pop-ups in the shell sweep ("quick pop-ups" is in scope) | Sean called the full window clunky on 18 Dec |
| D2 | App Store, "Edit the window & keyboard settings file", notification-centre launchers | Keep as launchers; App Store basics come in the app-store sweep | Storefront itself is past the finish line |
| D3 | Night light and quiet hours follow sunset/sunrise | Whole hours only | Needs location — deferred by Sean |
| D4 | Blueman package | Stays installed until the real Bluetooth run passes, then removed so Settings is the only pairing agent | One agent, no surprises |
| D5 | Prime's own notifications (failed update, low battery) in the per-app list | **Not listed and can't be switched off**; they still obey do not disturb and Focus | Turning them off one by one would only hide the warnings that matter |
| D6 | Quiet hours vs. do not disturb set by hand | The schedule acts only when its own answer changes: a hand-off during quiet hours stays off, a hand-on outside them is left alone, and turning quiet hours off ends only the quiet it started | Never fight the person at the keyboard |
| D7 | Do not disturb when the notification service is down | The switch is hidden and the page says notifications aren't running, with a **Start** button; Focus, quiet hours and per-app choices stay editable because they are config | No dead switches |
| D8 | Schedule granularity | Whole hours, as the update window already uses | Consistency; half-hours on request |
| D9 | Standard accounts on Users & Accounts | Controls stay usable; polkit asks for an administrator's password (macOS-style), rather than greying everything out | Lets a family member's account fix things with a parent present |
| D10 | Removing a person | Ask each time: keep their files or delete them | Mac asks too; no silent data loss |
| D11 | Uninstalling apps | Not on the Apps page; it belongs to the app-store sweep | One place to install and remove |
| D12 | The lock screen's clock | Follows **24-hour time** like the bar. 12-hour shows **1:23**, no leading zero or AM/PM, like a Mac lock screen (it used to be 24-hour while the bar was 12-hour) | One clock style everywhere; the big lock clock reads cleaner without AM/PM |
| D13 | Setting the time zone by location | Not offered; the zone is picked by city or country | Needs location, deferred like D3 |
| D15 | Whose language | **Per person**, in `~/.config/locale.conf`, read at sign-in; the computer's own language (`/etc/locale.conf`, the login screen) is left alone | Mac's language is per user; no password needed for languages already installed |
| D16 | A language that isn't installed | Offered in the same list, marked "Adding it asks for a password"; a root helper (`prime-locale-gen`, installed by the system installer) enables it in `/etc/locale.gen` and runs `locale-gen` | One list, no terminal; until the next Prime system update installs the helper, Settings says so |
| D14 | Date & Time reset | No reset button on the page — its only Prime setting is the 24-hour switch, which is its own undo. "Reset everything" and `reset_settings datetime` still cover it | No button that does what one switch does |
| D17 | How backups are made | **rsync snapshots with hard links**, by `prime-backup` (no password, no new daemon): each backup is an ordinary dated folder under `Prime Backups/` on the drive, written into `.in-progress` and renamed only when complete | Time Machine model: open it in Files to get a file back; a stopped, unplugged or full backup never harms the earlier ones |
| D18 | FAT/exFAT drives | Accepted, but they keep **one copy** ("Latest"), brought up to date each time, and the drive list says so ("keeps one copy") | Those formats can't hold hard links; refusing most store-bought sticks would be worse |
| D19 | When backups run | **Every hour while the drive is plugged in, on by default** once a drive is chosen (timer checks every 15 min, idle I/O priority). Keeps every backup from the last day, one a day for a month, one a week after; the oldest go when the drive is full | Mac defaults |
| D20 | Page name | "Storage" becomes **Storage & Backup**. File History (snapshots on the same disk) stays on the page, worded as "not a backup"; system snapshots link to Updates | One place for "where is my stuff safe" |
| D21 | Encrypted backups, network drives | Not offered | Scope cut (first-10-users) |
| D22 | Timers on battery vs plugged in | **One set of timers** for both | Scope cut; Battery saver and the lid choice already differ by power source |
| D23 | Keep awake | An **idle inhibitor** for the session (`systemd-inhibit --what=idle`, ends at sign-out), not stopping the idle daemon. Timers pause; **Sleep and closing the lid still lock first** | The old way stopped hypridle, so a laptop slept unlocked with Keep awake on |
| D24 | Closing the lid | Laptops only: **Sleep / Lock the screen / Keep running**, separately on battery and plugged in; logind's own setting via the root helper `prime-lid` (password). With a second screen it keeps running (logind default, left alone). Default: sleep both ways | Windows-style choice, applies at the login screen too |
| D25 | Dimming | Shown only with a built-in screen (backlight). Never after the lock: a dim later than the lock happens a minute before it, and the row says so | A desktop monitor can't be dimmed; dimming a locked screen is pointless |
| D26 | Power modes | Only the modes the machine offers (Performance needs CPU support); "Power saver" on a desktop, "Battery saver" with a battery. Group named **Energy** | No choice that fails; words that fit the machine |
| D27 | Shortcuts that must always exist | **Spotlight (Super+Space), Start menu (Super+X), Settings (Super+I), Lock screen (Super+L), Close window (Super+Q), the shortcut list (Super+/)**: they can move to other keys but can't be turned off, and nothing else can take their keys | Nobody can lock themselves out of the desktop |
| D28 | Keys a shortcut can't use | A key on its own (except Print, Menu, F13–F24); Shift + a key; **Ctrl + a key and Ctrl+Shift + a key** (copy, paste, new tab belong to the app) unless with Esc or Print. Super or Alt makes anything fine | The desktop never steals an app's keys |
| D29 | When the new keys are taken | The recorder says what has them; **Replace** (red) gives them over and the other shortcut is left **Off**, listed as "Off · usually …" with Reset. Reset won't put a shortcut back on keys something else has now; **Reset all** keeps any change whose usual keys you gave to your own shortcut, and says which | Nothing silently disappears; no two things on one key |
| D30 | What can't be re-keyed | Volume/brightness/media keys, mouse bindings and the lock screen's own keys | Hardware keys mean one thing; scope cut |
| D31 | Keyboard layouts | Up to **four** (XKB's limit), the first is the default ("Make default" moves one up). Variants (Dvorak, Colemak…) aren't offered in the page; hand-written `kb_variant` lines in keyboard.conf are kept | Scope cut (first-10-users); four is the hard limit anyway |
| D32 | Dialogs under Hyprland | hyprbars draws its title bar **on top of a dialog's own header** too, so every Prime dialog shows its title twice (seen in the Keyboard VM frame; same for every app's dialogs). Recommended: no hyprbars on modal dialogs — a window rule, proven in the VM — in the visual premium pass | Cross-app; one rule fixes all of them |
| D33 | Reset on Accessibility | Puts text size, pointer, contrast, motion and zoom back — **never the screen reader** | Whoever relies on it would be left without a way to turn it back on |
| D34 | Pointer size and high contrast | Your own pointer size wins; high contrast only raises the default (24 → 32) when you never chose one. High contrast also makes the focused window's border solid and 2 px | A choice made on purpose isn't overridden by another switch |
| D35 | Zoom | − / + on the page (100–500 %, steps of 50) besides Super+Alt+= / - / 0; not kept across sign-in | Hyprland's own magnifier; a persistent zoom level is Phase 8 |
| D36 | Keyboard in Settings | Tab leaves the sidebar for the page (arrows move within the sidebar; Shift+Tab goes back to Find a setting) | One key to the controls instead of one per section |
| D37 | Top Bar: what can't be hidden | Start, the clock, Quick Settings, screen recording, notifications and power always stay (refused by the toolbox too; the page lists them in one row) | They are how the bar, and the computer, are reached |
| D38 | Top Bar: order | Items stay in Prime's order (left to right as listed); no drag-to-reorder | Scope cut (first-10-users); one layout to support |
| D39 | 24-hour time | One setting, shown on both Date & Time and Top Bar; Reset on Top Bar leaves it (Date & Time's Reset owns it, and it also drives the lock screen) | One switch, one owner |
| D40 | Usage meters | Processor, memory and graphics are off by default; when on they sit right after the status icons. Battery's switch only shows on a computer with a battery | Calm bar by default; the item was built but never placed |
| D41 | A bar config of your own | With `~/.config/waybar/config.jsonc`, a clock format you wrote is left exactly as written (the page says so); the item switches still apply. The side bar isn't changed by this page | Never overwrite what someone wrote by hand |
| D42 | Appearance applies at once | Mode, accent and wallpaper apply the moment they're picked, with Undo in the toast (one step back); the Preview / Apply studio is gone. Text size lives only in Accessibility | Mac behaviour; fewer steps; one owner per setting |
| D43 | Mouse wheel vs touchpad scrolling | Two settings: "Natural scrolling" (the wheel) and "Natural touchpad scrolling". The old single setting still steers the wheel until the wheel has its own | Mice and touchpads usually want opposite directions |
| D44 | Gestures | Described as configured (three fingers: workspaces / minimised; four: move / full screen), not configurable | Scope cut (first-10-users) |
| D45 | Rules for one app | Matched by the app's desktop id or its StartupWMClass; or a window class typed in. Open (as the layout says / floating / side by side), centred, every workspace, a workspace, opacity | Covers the asks without exposing Hyprland rule syntax |
| D46 | Reset Appearance | Back to Tide and Sapphire, dark, the standard style — Prime's own look, not just the toolbox keys | "Reset" should look like a fresh install |
| D47 | Firewall switch and remote sign-in | Read from `prime-security state`, not report text. On = `prime-security apply` (Prime's protection, also enables ufw's service); off = `ufw disable`. firewalld in charge: a note, no switch. Remote sign-in is a choice — Off / From my home network (Any network only shows when it's already so, and can't be chosen); home network needs the firewall on | One source of truth; no way to open SSH to the internet from Settings |
| D48 | Finding network printers | `prime-security discovery` (and `apply`): installs avahi + nss-mdns, adds `mdns_minimal [NOTFOUND=return]` before `resolve` in nsswitch.conf (the Arch wiki way) and starts Avahi. Settings › Printers offers Switch on when it's off. Not systemd-resolved's mDNS (it isn't running on CachyOS) | Without it a fresh install found no printers and couldn't add one it found |
| D49 | Hardware names | Graphics, processor, computer and memory shown as sold ("NVIDIA GeForce RTX 4060", "Intel Core i7-13700K", "Lenovo ThinkPad T14 Gen 3", "32 GB"), not as lspci/cpuinfo/DMI spell them; a virtual machine says so | Mac-like About; the raw strings meant nothing to people |
| D50 | Window title | The Settings window is titled with the page ("Bluetooth"), "Settings" at Home | The window switcher and Overview say where it is |
| D47b | Firewall off (supersedes part of D47) | Off = `prime-security firewall off`: remote sign-in is switched off first, and the firewall stays on if that fails. Remote sign-in also needs an incoming policy that isn't ACCEPT | Codex audit: switching the firewall off left SSH open to any network |
| D51 | Login screen | Prime ships its own SDDM theme, set through `/etc/sddm.conf.d/prime-theme.conf`. That file sorts after KDE's `kde_settings.conf`, so on a CachyOS KDE install Prime's login wins over Breeze. Uninstall removes it and Breeze comes back. A CachyOS install that signs in through plasmalogin instead of SDDM doesn't show it: a follow-up decides whether Prime switches the display manager or themes plasmalogin too (default: leave plasmalogin alone) | The login screen is the first thing seen; the audit scored the stock one 3/10 |
| D52 | Prime identity, Phase 3 (Sean, 20 Dec) | Sean's direction: "premium, sleek, efficient, luxury, power users, prestigious, highly customizable, as much original Prime as it can be". Recommended: one opinionated, polished default, with depth for power users underneath (advanced panels, themes, a config file), not dozens of visible knobs. First deliverable is a short brand and design spec for Sean to approve: tone, type scale, colour, one icon family, motion, sounds, terminal look, and a sample of each surface (login, lock, Welcome, bar, dock, Settings, terminal, notifications). Then build to it | Luxury comes from opinionated defaults. Customisation belongs a layer down |
| D53 | Processor, Graphics, Gaming pages (visual audit #20) | Kept as pages for now. Folding Processor and Graphics into About › Hardware details is part of D52 | A navigation change best made with the identity spec, not as a quick fix |
| D54 | Sidebar icon family (visual audit #16) | Papirus symbolic icons stay until D52 picks one family. The selected row's icon now takes the accent | One family, chosen once |
| D55 | Title bars appear during Welcome | On a first login the title-bar plugin finishes about a minute in, so Welcome gains a title bar mid-flow. Its notices are now silent during Welcome and on success. A fixed decoration policy for Welcome is part of D52 | Low impact; a proper fix needs the window-rule work |
| D56 | Welcome assistant permission (final visual audit MUST 6) | Keep the step; three selectable rows with a one-line scope each, default Always ask, note it applies once an assistant is set up | Cheaper than moving it into assistant setup; Sean can choose the move |
| D57 | Published history (withdrawn desktop screenshot in `d889a32`, under signed rc.6/rc.7) | Rewrite the branch to drop it right before signing rc.8; rc.6/rc.7 tags stay local | Sean's call: accept, rewrite, or squash the PR |
| D58 | rc.6/rc.7 copies can't reach rc.8 (found in the rc.8 VM upgrade) | After the D57 rewrite, rc.8 shares history with rc.7 up to rc.3, so rc.7's updater never takes its "history restarted" path. It wrongly says the computer "has changes to Prime that GitHub hasn't been sent" and stays put. No rc.6/rc.7 copy was ever published. The only ones are Sean's laptop and desktop, plus throwaway VMs. Fix: a one-time move on each (verify rc.8's signature, `git reset --keep` to it, then Update everything), done in the VM and proven | Sean's OK per machine. Teaching the updater to recognise a rewritten signed release is optional future work |
| D59 | A VPN-only firewall rule read as "every network" (found on real machines after rc.8) | rc.7's rule reader ignored a rule's connection ("in on tailscale0"), so Settings warned and the update's firewall check failed, stopping Update everything before the system step. Fixed in `71e4fc8`: a rule for a VPN connection (Tailscale, WireGuard, ZeroTier) counts as a private network; any other one-connection rule counts as "can't tell". Test fails on rc.8, passes now; real-ufw VM check done | Ships in rc.9 |
| D60 | Fable rc.9 SHOULD/NICE items not fixed for rc.10 | Security wording (one name for remote sign-in; the disk row's "Without it"), Updates jargon and the non-clickable policy row, single-row jargon (600 ms, 4500 K, virtio-pci, threads), Printers mentions Wi-Fi on a wired computer, Welcome margins and intro styles, small dim text on the login screen, mixed spelling, the unheaded Notifications group, and checking that real installs set the time automatically | Polish for the next round; none is a dead control or a false claim |
| D61 | Fable rc.11 SHOULD/NICE items | Uplink judged by the current default route only (a wlan0 rule made while on Ethernet counts as one connection); Arch's `SSH` ufw app profile is seen but not removed (fails closed); exFAT folding of ς/σ and ſ/s; stale mic button reference after leaving the page | Next round; none ships a false claim or loses data |
| D62 | Top bar polls instead of listening | Prime's own bar items re-run a program every 1–2 s (four music controls, graphics card, recording, toggles, keyboard): about 11% of one core on Sean's desktop, measured 2026-12-20. Update them on events (playerctl --follow, sysfs/udev, Hyprland socket) and slow the rest | Power and fan noise on every install; no wrong output |
| D63 | Drag-and-drop bar copy drifts from the system bar | `~/.local/lib/waybar-dnd/waybar` is built from `layer/patches/waybar-dnd-0.16.0.patch` (0.16.0-1) while the system bar is 0.16.0-3.1, so fixes in the distro package never reach the patched copy. Rebuild on a system bar update, or warn when the versions differ | Falls back to the system bar if the copy breaks, so not blocking |
| D64 | `prime-studio-catalog` depends on a personal tool | The shipped timer refreshes Spotlight's project list from `~/.local/bin/prime-command`, which only exists on Sean's machine. Move it into the personal add-on, or give the product a public source for that list | Dormant on other machines (skips when the file is missing) |
| D65 | `tests/check-packs.sh` writes the developer's real git identity | It runs in the current account's `$HOME`. Turning on the coding pack runs `git config --global` with the test identity (`PRIME_GIT_NAME`/`PRIME_GIT_EMAIL`, "Alex Example"), which overwrote the owner's `~/.gitconfig` on 2026-12-17 and made the v2026.12.1 and v2026.12.2 tags show Unverified. Fix: run the suite against a throwaway `HOME` (and `XDG_CONFIG_HOME`), or refuse to start outside a container or throwaway account. **Fixed in Phase A (2026-12-20):** check-packs.sh refuses to start outside a container unless `PRIME_TEST_THROWAWAY_ACCOUNT=1`, and sends every `git config --global` to a temp file with inherited git overrides scrubbed. `tests/check-test-isolation.sh` (in Desktop layer tests) proves a sentinel config is unchanged on refusal, success, error and interruption. packs-in-container.sh was also failing since the Phase 2 firewall work (no NET_ADMIN, no systemctl stand-in); it passes again (104 checks). RELEASE.md's pre-signing identity check stays | A test must never change the developer's real config |
| D66 | Drag-and-drop bar turns off at the next Waybar package update, with no one-step rebuild (Fable Phase A S4) | `prime-bar` falls back to the system bar when the system package is newer than `~/.local/lib/waybar-dnd` (D63). The notice says "rebuild", but the repo only has `layer/patches/waybar-dnd-0.16.0.patch`. Ship a rebuild command (or have the notice offer it), or fall back only on a version change, not a pkgrel bump | The bar keeps working; only drag-and-drop goes away |
| D67 | Bar watchers not checked under a real Waybar (Fable Phase A S5) | Seven items run `prime-bar-watch` in Waybar's continuous mode. Verified standalone and by reading Waybar's behaviour. Still to see on hardware: every item redraws, and `prime-bar reload` (SIGUSR2) leaves no orphan watcher/`playerctl`/`pactl` | Part of the Phase A hardware journey (needs a signed candidate on the machines) |
| D68 | Bar watchers' memory (Fable Phase A N1) | Each watcher is a Python process of ~15 MB RSS (~7 MB private): seven per top bar plus four `playerctl` and one `pactl`, on each screen with a top bar. One shared watcher per bar could serve them all | CPU fell 92–93%; memory not yet measured on a small machine |
| D69 | Small Phase A follow-ups (Fable N4–N8) | Pruning a dropped unit doesn't stop a timer that is still loaded (it fails until logout). Some bar-watch timing checks could flake on a loaded CI runner. The dnd notice marker isn't cleared when drift is fixed. The recovery rehearsal uses a dock-size change and an unsigned commit, not a broken setup or a wrongly-keyed tag. The `signal` keys and `pkill -RTMIN+N` calls for the converted items now do nothing | Polish |
| D70 | Free window layout opens windows at the app's own (often tiny) size | Found on a fresh laptop install. Tidy is the default since rc.2, so this only affects people who choose Free. Free should open new windows at a sensible share of the screen | Polish |
| D71 | The sound panel follows changes by polling while open | It re-reads `pactl` once a second, and only while the panel is open. A `pactl subscribe` watch, like the bar's, would be instant and do no work when idle | Polish |
| D72 | Add-on key precedence edge cases (Fable rc.2 re-check S1–S3) | `prime-addon relink` writes the add-on's spelling of the key, not Prime's, so a reordered spelling like `CTRL SUPER` may not unbind. It also unbinds Prime's key for a pass-through `bindn` bind, and misses `$mod`, `SUPER+SHIFT` and `WIN` spellings. Fix: print Prime's own mods and key, skip `n`-flag binds, normalise modifiers | Should |
| D73 | Shortcut-app picking edge cases (S4, S7, NICE) | Notes can pick a terminal-only editor (`Terminal=true`), so Super+N opens nothing. Settings shows "Choose…" when the chosen app is no longer in the list. A browser as the mailto default beats an installed email app. `gtk-launch` failures are silent | Should |
| D74 | Test gaps found by the re-check (S5, S6, NICE) | `check-window` stale-pid case never holds the lock; addons.conf `unbind` isn't fed through prime.lua; the Settings Shortcut apps group has no GUI check; the "nothing opens" case no longer covers the timeout; `prime-browser` matches argument basenames | Should |
| D75 | One shared media watcher (GATE S4, extends D68) | The four media items each run their own `prime-bar-watch --on mpris` and `playerctl` follower. One watcher could feed all four | Should; memory only, CPU is already event-driven |
| D76 | Retire Prime Control (GATE S5) | `layer/bin/prime-control` is a second, older settings window with Super+Ctrl+P and two menu rows. Move its unique controls to the Gaming pack and Settings | Should |
| D77 | Gaming and AI pages only when the add-on is on (GATE S6) | Both pages are always in the Settings sidebar; show them only when that add-on is enabled, with one row under Apps otherwise | Should |
| D78 | Search providers from add-ons (GATE S7) | Spotlight still looks for a personal `~/.local/bin/prime-command`. Move it behind an add-on search-provider file | Should; dormant on other machines |
| D79 | Add-on settings pages in Prime Settings (GATE S8) | Add-ons declare settings in `portable.json` and `prime-core addon config` edits them, but Settings draws no page for them | Should |
| D80 | Encrypted backup and one-step restore (GATE S9) | Backups are unencrypted copies with no restore command; restic design in the release audit's BACKUP.md | Should |
| D81 | Printing as a suggested add-on (GATE S10) | Network discovery (Avahi, mDNS in nsswitch) is switched on for everyone by the security apply step. Move it with printing into an add-on; discovery off until then | Should |
| D82 | btrfs and GRUB packages only where they apply (GATE S11) | `snapper`, `snap-pac`, `grub-btrfs` (which pulls in `grub`) and now `inotify-tools` are in the base list for every computer. rc.6 enables the watchers only for the boot menu in use; installing the packages by detected disk and boot menu is still to do | Should |
| D83 | Prebuilt title-bar plugin (GATE S14) | The compiler toolchain is installed everywhere to build hyprbars, which fetches code at update time. Ship a prebuilt plugin per Hyprland version, build as fallback | Nice (large) |
| D84 | Unused side bar (GATE N2) | `sidebar.jsonc`/`sidebar.css` and `prime-bar@side` are never started. Delete or document | Nice |
| D85 | Old ISO package list and legacy `files/` tree (GATE N3, N8) | `os/cachyos/archiso` still lists docker, nodejs, npm, uv, nm-applet; `files/system/etc/prime/busy.conf` names 3D-printer services | Nice |
| D86 | Second screen recorder (GATE N5) | `wf-recorder` is installed beside `gpu-screen-recorder`; drop it if the fallback is never used (btop went in rc.3) | Nice |
| D87 | `prime-theme` without imagemagick (GATE N6) | ImageMagick (23 MiB) is used only by `prime-theme`; python-pillow would do | Nice |
| D88 | Screen reader as an add-on with an installer preselect | After the add-on suggestions (done in rc.3) | Nice |
| D89 | Switch and Import as add-ons offered by Welcome and the installer | After the add-on suggestions (done in rc.3) | Nice |
| D90 | `addon info` silent about a setting pointing at a protected place (add-on audits 3, 4) | `run` and `enable` refuse, `info` shows the command without a warning. Print the same refusal as an info line | Nice |
| D91 | Right-to-left letters in add-on text (audit 3) | Bidi controls are escaped, but Hebrew or Arabic letters in an argument can reorder neighbouring text in terminals that do bidi. Isolate or mark them in the install summary | Nice |
| D92 | `{home}` from a setting value is not labelled (audit 3) | It is expanded, but the summary doesn't repeat "in your home folder" as it does for the manifest's own `{home}` | Nice |
| D93 | remove-core: files the user added inside Core's folders (audit 3 §6) | Files under `examples/addons/`, `docs/schemas/` or `layer/addons/` that Core didn't ship are deleted without being named. Name them, or refuse like other unexpected files | Nice; no data-loss path found |
| D94 | Add-on backup rotation (audit 3 §6) | A `NAME--removed-…` backup is deleted by the next `addon update` or `remove` of the same name, and backups have no count or age limit. Keep the last few per name | Nice |
| D95 | Duplicate row ids in Core's `menu.json` (audit 4 N-4) | Several rows for one action all get `NAME.ACTION` (`notes2.start` three times). Harmless today (same command); number them | Nice |
| D96 | `changes()` leaves `menu.json` out (audit 4 N-7) | When an update swaps Core's generated menu for the archive's own, "New file" doesn't list it; the Kind change and the full listing still show it | Nice |
| D97 | Nemo quoting test (audit 1) | `Quote=double` with `%F` relies on Nemo escaping `"` in file names. Add a container test with a file named `a" --preview "b.txt`; worst case is extra `prime-core run` arguments, not a shell | Nice |
| D98 | Archive bytes depend on zlib (audit 1) | `git archive` tarballs are byte-identical only with the same zlib; zlib-ng compresses differently. Checksums of a download are unaffected (docs/RELEASE.md says so). Pin the compressor, or publish checksums of the uncompressed tar too. rc.6: releases carry `SHA256SUMS-uncompressed` and INSTALL.md compares a rebuild by its uncompressed tar | Nice |
| D99 | Signed add-on archives | Downloaded add-ons are checked against a checksum or `--sha256`, never a signature. Sign the collection (and let authors sign theirs) with the release-key tooling | Should, before a public add-on catalogue |
| D100 | Dolphin and Nautilus file actions | File actions are written for Nemo (and Open with) only. Add KDE service menus and Nautilus scripts | Nice |
| D101 | Image-based distributions untested on real images | Silverblue, Kinoite and MicroOS paths (Flatpak only, image untouched) are covered by unit tests and planning, not by a real image | Should, before claiming support |
| D102 | Limine and BIOS boot not tested in a VM | The boot-menu detection and the Limine snapshot service are tested with stand-in firmware variables and files only; the VM tests boot UEFI (OVMF) and have not run Limine or a BIOS computer | Should |
| D103 | Welcome in a real session | Narrow, scaled and Escape-as-Back are tested in Xvfb with real key presses, not on a real Hyprland session at 1280 × 800 | Should, part of the next hardware journey |
| D104 | `launch` from archives only for programs with a desktop entry (audit 3 S-4) | A portable add-on can start any installed program by bare name; the summary says which. Accepting only programs that have a desktop entry would make "portable" mean "opens an app" | Nice |
| D105 | Personal details in shipped text (owner decision) | `tests/check-release-artifacts.sh` finds the maintainer's full name in README.md (the "Direction" line) and LICENSE (the MIT copyright holder, reported as a note), and SECURITY.md gives a first-name contact address. The owner's rule is first name only. Decide the copyright holder wording and the security contact | Owner; README is being rewritten for rc.6 |
| D106 | e2e `visual.bar-strip` expects an opaque bar | Seen in the rc.6 virtual-machine run (2026-12-21) | the bar is translucent over the wallpaper, so the check fails on rc.5 and rc.6 alike. Fix the check (compare against the bar's own colour with its alpha). |
| D107 | e2e journey `whiteboard-live` is flaky: the window appears but its geometry can come back empty, giving a blank crop | Seen in the rc.6 virtual-machine run (2026-12-21) | Wait for a non-empty geometry before cropping. |
| D108 | Four duplicate `prime-bar-watch --on mpris` / `playerctl --follow` helpers run in a session (also D68) | Seen in the rc.6 virtual-machine run (2026-12-21) | One watcher should feed all four bar items. |
| D109 | The lock screen's animated screensaver costs about 10% of a core and 80 wake-ups a second while locked (measured in a VM). Measure on real graphics cards | Seen in the rc.6 virtual-machine run (2026-12-21) | consider a still image on battery. |
| D110 | No automated test for uninstall under a real user manager (final audit S8) | `prime-uninstall` stopping each timer and path unit one at a time, and `reset-failed 'prime-*'`, is backed by one manual VM run ("no failed user units"). Nothing in the gate runs timers under a real `systemd --user`, so a regression would pass. Add a container or VM test that installs, enables the timers, uninstalls and asserts no failed user units | Should |
| D111 | Direct UKI/EFISTUB boot reported as GRUB (final audit N1) | With a leftover `/boot/grub` and the grub package, a computer that boots a UKI straight from the firmware is detected as `grub`, so a first install would switch on a watcher that feeds a menu nobody sees. Treat "StubInfo present, LoaderInfo absent" as unknown | Nice |
| D112 | GRUB chain-loaded from systemd-boot or rEFInd (final audit N2) | Detection names the outer menu, so the one-time correction in `install-system.sh` would switch a working GRUB watcher off once. Announced, once, reversible | Nice |
| D113 | Failed GRUB watcher after an rc.5 upgrade stays failed until restart (final audit N4) | `prime-update` runs the system installer before the missing packages (inotify-tools) are installed, and nothing restarts `grub-btrfsd` afterwards. Restart it (or reset-failed) after the missing-packages step on GRUB computers | Nice |
| D114 | Read-only Arch and image-based Debian derivatives (final audit N6) | SteamOS-style (read-only Arch) and Vanilla OS-style systems are detected as ordinary pacman/apt systems; the user gets the package manager's own error. Detect them and offer Flatpak, like the other image-based systems | Nice |
| D115 | ~~Held night still syncs the package list and takes a snapshot (P0 gate S1)~~ **Done 2026-12-22** | On boot menus with no startup recovery (anything but systemd-boot), `cmd_cycle` now holds from the `checkupdates` list before the snapshot and before `pacman -Sy`. On systemd-boot the hold is still decided after the snapshot, because the verified copy needs it. |  |
| D116 | Kernel hold on GRUB with a separate /boot (P0 gate S2) | Startup recovery is correctly unavailable there, so unattended updates are held whenever a kernel waits and manual ones end as needs attention. Say so in the release notes and Welcome, and tailor the hold message per boot menu. |  |
| D117 | Limine startup recovery asserted from the package alone (P0 gate S4) | `boot_menu_recovery` only checks `limine-snapper-sync` is installed; also require its service enabled. |  |
| D118 | First-install 'Release verified' overstates (P0 gate S5) | With no installed copy the tag is checked against the key inside the same download. Word it as the key in this download and print the fingerprint to compare; `boot.sh` on a fresh clone has no fingerprint check. |  |
| D119 | OS-image first login may be refused by the signed-release check (P0 gate S6, unverified) | `prime-first-login` runs `install.sh --no-packages` from `/usr/share/prime-linux`; stage a signed tag there or verify at image build. |  |
| D120 | ~~Lost/stolen key steps do not name the new key (P0 gate S7)~~ **Done 2026-12-22** | Both sections of `docs/RELEASE.md` name the replacement key with `PRIME_RELEASE_UID` and send you to a new step, "Test a new key, and record where it is kept", which also shows that the key has a passphrase. |  |
| D121 | Assistant can switch the automatic screen lock off; toolbox auto level still applies without asking (P0 gate S8) | Refuse `idle_lock`/`idle_suspend` 0 or longer for the assistant, and always confirm an assistant write in `run_tool` (today only `prime-ask` forces the question). The Settings page still shows three permission levels that behave the same. |  |
| D122 | USB rollback fails when fstab carries subvolid (P0 gate S9) | Add a `grep subvolid` stop check and the `mv /mnt/@broken /mnt/@` recovery line to `docs/RECOVERY.md`. |  |
| D123 | P0 gate NICE items | Community note hides 'needs attention' in the window summary; leftover unconditional snapshot wording (`prime-system-update:1087`, `prime-update:339`, `INSTALL.md:221`, `prime-import:1062`); help filter over- and under-redaction cases and the About text; `boot.sh` verifies before its no-rewind check; upgrade block can leave `origin` on a temp folder; old-libadwaita `save_monitor` path. |  |
| D124 | ~~`check-settings-devices.sh` fails inside the gate, passes alone (P0 gate, 2026-12-22)~~ **Done 2026-12-22** | Not a suite or product fault: the gate had been started in the background, which hands every suite an ignored interrupt signal, and the microphone test stops its stand-in recorder with that signal. `tools/run-gate.sh` now gives each suite the default signal. The real `pw-record` sets its own handler.
| D125 | The dock can take 90 seconds to stop when restarted twice quickly (rc.7 upgrade VM, 2026-12-22) | Seen on rc.6 while switching on a second add-on straight after the first: `prime-dock.service` ignored the stop request until systemd killed it, and `prime-addon enable` waited. The unit is unchanged in rc.7 and sets no stop timeout; a short `TimeoutStopSec` would limit it. Not seen during any upgrade.
| D126 | "Installed: yes, 0 system update(s)" after an update that only added a needed package (rc.7 upgrade VM, 2026-12-22) | From v2026.12.2 the last `prime-update` installed `inotify-tools` and the result row counted 0 updates. Count the packages the new version needed, or say so.
| D127 | An unmoved computer never says the release key changed (key-move VM, 2026-12-22) | v2026.12.2 and rc.6 only say "Prime couldn't verify this release … Try again later" when offered a release signed by the new key. Their text can't be changed any more. Say it where they will look: the GitHub release page, the README and the advisory.
| D128 | The documented move prints alarming git text on success (key-move VM, 2026-12-22) | Checking out the verified tag prints "warning: refs/tags/… is not a commit!" and git's long "detached HEAD" advice. Quiet it, or say in the steps that it is expected.
| D129 | Pasting the move steps a second time prints "fatal: destination path … already exists" (key-move VM, 2026-12-22) | It then works. This is the normal path after a mistyped fingerprint. Make the clone step safe to repeat.
| D130 | "No restart needed" after the move, while the steps say to restart (key-move VM, 2026-12-22) | The move and the `prime-update` after it both print it. Make the two agree.
| D131 | A restart can lose `~/.local/bin` from the session's service PATH (key-move VMs, 2026-12-22 and 23) | Seen twice, both after a restart of the virtual machine that began on v2026.12.2; a terminal then said "Unknown command: prime-update". Six more restarts of the same disk were fine. Cause unknown; evidence is kept outside the repo with the runs' logs. Find out whether Prime's own terminal still finds the commands on a bad start, then fix the cause.
| D132 | `PRIME_ALLOW_DEVELOPMENT=1` replaces the trusted key of an installed stable computer (key review, 2026-12-23) | From a `stable` clone it installs over a copy on a signed channel with no fingerprint check. Refuse it there, and add a test. `PRIME_RELEASE_KEYS=…` in front of `prime-update` does the same, and `boot.sh` accepts both; decide what stays for tests only.
| D133 | `check-beta.sh --lost-key` does not pin the candidate's key (key review, 2026-12-23) | It checks the candidate with whatever key file the candidate carries. Require exactly one key there, and take or print its fingerprint so the person compares it.
| D134 | The documented check passes for an expired or revoked key (key review, 2026-12-23) | GnuPG still prints `VALIDSIG` then, so the `grep` matches. Using it needs the real key's secret. Look at the exit status or the `GOODSIG` line as well.
| D135 | "Check the signed tag" relies on comparing by eye (key review, 2026-12-23) | In `docs/INSTALL.md` and the release notes' Verify block the person reads "Good signature" and compares the fingerprint, and `package-core.sh` then runs from that folder. Pin the fingerprint in the command, as the install steps do.
| D136 | The changelog says "run one command" for the key move (key review, 2026-12-23) | The steps are a block of seven lines pasted together. Say "paste one block of commands".
| D137 | The README doesn't say that its install commands stop for now (key review, 2026-12-23) | They check for the new key, and `stable` has no release signed with it yet. Only Known limitations and the rc.7 notes say so. Goes away when `stable` is promoted.
| D138 | Building the title bars takes one to two minutes on a slow computer (plain Arch laptop, 2027-01-02) | 1 min 52 s on a two-core i5-6200U: about 40 s fetching Hyprland's headers, then 67 s compiling every plugin in the hyprland-plugins collection. Build only hyprbars, or ship it ready-made. The window now says it can take a couple of minutes; the notices in `prime-titlebars`, `prime-doctor` and `prime-update` still say "about a minute".
| D139 | After a Hyprland update, title bars are missing until the person presses the button (rc.9 fixes, 2027-01-02) | Only where `sudo` needs a password: nothing in the background may ask for it. Offer the rebuild as part of the update, which already has the password.
| D140 | Cancelling a Prime password box counts as one failed attempt (rc.9 fixes, 2027-01-02) | Three quick cancels can still lock an Arch account for ten minutes (`pam_faillock`). Find a way to cancel that sudo doesn't count, or say so in the box.
| D141 | Accounts without administrator rights are offered the title-bar build but can't complete it (rc.9 fixes, 2027-01-02) | Check for the right first, and say that an administrator has to do it.
| D142 | Keyboard variants are not carried over at install (rc.9 fixes, 2027-01-02) | `prime-keyboard detect` takes the layout only, so a Dvorak or Colemak user starts with the plain layout. Read the variant as well and write `kb_variant`.

## Clean-up

- **ShellCheck 0.12:** 23 warnings in 11 files that predate Phase 2. The worst is
  `layer/system/updates/prime-system-update` with 8. Twelve come from the checks new in 0.12
  (SC2336/SC2337). `tests/check-shellcheck.sh` fails until they are fixed or justified.
- **Background `swaync-client` calls without a timeout.** `prime-gaming` and `prime-student` call
  `swaync-client -D` unbounded; with no notification daemon on the bus it waits forever (found in
  task 6, where test runs left 30 such processes behind). Settings and `prime-toggle` are fixed;
  these two addons want the same `timeout 3`.
- **`tests/check-lock-clock.sh` failed at gates.** The cause found in task 14: from 10:00 to 12:59
  the 24- and 12-hour clocks print the same digits. It now runs its lock screens in a time zone
  where it is 3 pm, with animations off. Watch it.
- **The Windows · macOS · Prime parity table** on the Keyboard page lists Prime's usual keys, not
  ones you changed. Fine for a "what's the default" table; revisit if people rely on it.
- **Not live until a signed, approved update** (system copies under `/usr/local/lib/prime-linux/`):
  `prime-security` `state`, `discovery` and the remote-sign-in-off fix (it stopped nothing where
  openssh ships no `sshd.socket`); until then Settings' Switch on for printer finding and Remote
  sign-in Off fail on installed machines with "Couldn't…". Plus prime-backup, prime-lid and
  prime-locale-gen from earlier tasks.
- **Existing installs have no avahi/nss-mdns** (this desktop and the laptop included). The signed
  update's `apply` sets it up; until then Printers › Look finds nothing on them.
- **`tests/check-settings-bar.sh` flaked once** ("the preview doesn't tick") during a busy run; it
  passed on rerun. Watch it.
- **"Reset to defaults" button repeats its row title** on every page (shared helper). The button
  could just say "Reset". Cosmetic; do it in the visual premium pass.

- **Automatic time off + `systemd-time-wait-sync`.** If that unit is enabled, turning automatic time
  off makes it wait forever at boot, holding back anything ordered after `time-sync.target`. Found in
  the Arch cloud test image, where it also held back sshd. CachyOS ships it disabled, and this
  desktop has it disabled. Worth a line in the doctor if anyone enables it.

## The one at-the-screen session (≈ 30–45 min, Sean present)

Everything else is proven in fixtures, the Wi-Fi VM, virtual displays or against the real daemon on a
private headless screen. These are the only things that need a person, real hardware or eyes. Run
Settings from the branch without installing it: `layer/bin/prime-system-settings --page <page>`.
Tick each line; anything that fails becomes a fix before the gate.

### A. Visual approval (5 min)
- [ ] Skim every page in Settings at normal size. Anything that looks mid, cramped or cut off → note the page.
- [ ] Light mode once: same pages, still readable.

### B. Sound (5 min) — `--page sound`
- [ ] Press **Test**: a sound plays through the current output.
- [ ] Play music: the output meter moves while it plays and settles when it stops.
- [ ] Switch **Play sound through** to another device while music plays: the sound follows.
- [ ] Attach a microphone or headset and speak: the input meter moves. **Microphone off**: it stops.
- [ ] Leave the page while music plays: nothing is still recording.

### C. Bluetooth with a real device (10 min) — `--page bluetooth`
The existing paired device stays untouched throughout.
- [ ] Spare headphones or a phone in pairing mode: **Look for devices** finds it.
- [ ] **Pair…**, confirm the code if one is shown: it shows Connected and audio/input works.
- [ ] Disconnect, then Connect.
- [ ] On a phone, reject the request: Settings says it refused to pair.
- [ ] Start pairing a phone and ignore it: Settings reports it didn't answer.
- [ ] Bluetooth off, then on (briefly drops connected devices).
- [ ] Forget the test device.
- **After it passes:** remove `blueman` from `os/arch/packages.txt`,
  `os/cachyos/archiso/packages_prime.x86_64` and its window rule in `layer/default/hypr/windows.conf` (D4).

### D. Second monitor (10 min) — `--page display`
- [ ] Plug it in: it appears with its own name, resolution and refresh rate.
- [ ] Position on each of the four sides: the mouse crosses where the picture says.
- [ ] Rotate it 90°: the picture turns and the main screen doesn't overlap it.
- [ ] Change its resolution, press **Go back**: the old mode returns at once.
- [ ] Change its resolution and wait: the countdown returns the old mode.
- [ ] Change its resolution and **pull the cable during the countdown**: it reverts at once and
      `~/.config/hypr/monitors.conf` is not written.
- [ ] Sign out and in: the kept arrangement is still there.

### E. Notifications on the real desktop (3 min) — `--page notifications`
- [ ] **Send a test notification**: it pops up in Prime's own style.
- [ ] Focus on, one app set to **Even in Focus**: only that app pops up.

### F. Laptop Wi-Fi (when unpacked, 10 min) — `--page network`, on the home network
- [x] Nearby networks listed, home network first once connected.
- [x] Forget home, join with a wrong password: "didn't accept" within about 5 s, dialog stays open.
- [x] Right password: connects; the page shows the network and an address.
- [x] Disconnect, then Connect: no password asked.
- [x] Hotspot on: a phone joins with the name and password shown and loads a page. Hotspot off: back on home.
- [x] Reboot: it rejoins by itself.
- [x] Wi-Fi hardware key (if fitted): the page explains it, no dead switch. Press again to restore.
- [x] The bar's network icon opens Settings at Wi-Fi & Network.

### G. Date & Time on the real desktop (2 min) — `--page datetime`
- [ ] **24-hour time** on: the top bar's clock changes within a second or two. Lock the screen (Super+L): the big clock is 24-hour too. Switch it back off.
- [ ] The time zone row names your city, and the clock at the top of the page matches the bar.

### H. A second language on the real desktop (optional, 5 min) — `--page region`
- [ ] Only after the Prime system update that installs `prime-locale-gen`. Formats › British English: it asks your password once, then says "New formats from your next sign-in".
- [ ] Sign out and in: dates in Files read day/month (19/12/2026). Then Formats › Same as language, and sign out and in again.

### I. A real USB stick (optional, 5 min) — `--page storage`
- [ ] Plug in any USB stick. Backup drive › Choose…: it is listed with its free space (exFAT/FAT ones say "keeps one copy"). Pick it.
- [ ] Back up now: the bar fills, you can keep working. When it is done, Open a backup › the newest one opens in Files.
- [ ] Pull the stick out mid-backup once: the page says it isn't plugged in, and nothing breaks. Plug it back in, Back up now finishes. Then Stop using this drive (the backups stay on the stick).

### J. Sleep, wake and the lid on real hardware (10 min) — `--page power`
- [ ] Desktop: power menu › Sleep. Wake it with the keyboard: the lock screen is up, the password unlocks, Wi-Fi/Ethernet is back by itself.
- [ ] Keep awake on, then Sleep again: it still wakes to the lock screen. Switch Keep awake off.
- [x] Laptop (when unpacked): close the lid on battery — it sleeps; open it — locked. Set "When plugged in" › Keep running (asks your password), plug in, close the lid: it keeps running. Put it back to Sleep.

### K. Shortcuts on the real desktop (5 min) — `--page keyboard`
- [ ] Keyboard shortcuts › Change… › Files: press Super+Y, Set. Press Super+Y — Files opens; Super+E does nothing.
- [ ] Open Files again in the list and press Super+L: it is recorded (and refused) — the screen does not lock. Esc. Now Super+L locks; unlock.
- [ ] Reset all: Super+E opens Files again. Add a layout (any), Super+Ctrl+Space switches (the bar shows it), then Remove it.

### L. Accessibility on the real desktop (5 min) — `--page accessibility`
- [ ] Pointer size › Extra large: the pointer grows at once, over the desktop and in apps opened afterwards. Back to Normal.
- [ ] Turn on the screen reader: Orca speaks. Press Tab through the page — it reads each control once, in order. Super+Alt+Escape turns it off.
- [ ] Text size › Larger, then High contrast: readable and nothing clipped on the bar, a menu and Settings. Back to Default and off.

### M. Top Bar on the real desktop (3 min) — `--page bar`
- [ ] Show seconds: the clock ticks; turn off Show the date and Show the weekday — just the time, centred. Put them back.
- [ ] Turn off App icons and Sound: they leave the bar at once, nothing else moves oddly. Turn them back on.
- [ ] Turn on Processor, memory and graphics use: the meters read sensibly on this machine. Off again (or keep, your call).

### N. Task 16 pages on the real desktop (8 min)
- [x] `--page appearance`: Light, then Dark — the bar, menus, a window and Settings itself follow at once. Pick another accent: window borders and Settings' switches change. Undo in the toast puts it back.
- [x] Wallpaper › a different one, then Tide again; "Add a picture…" with a photo of your own (then back to Tide).
- [x] `--page mouse`: Pointer speed a little faster, Natural scrolling on — the wheel reverses at once. Put both back.
- [x] `--page dock`: Left, then Bottom; Large, then Medium — the dock moves and resizes each time.
- [x] `--page security`: the card is green, Firewall on, Remote sign-in reads what you expect (home network if you SSH in). Don't change anything here.
- [x] `--page printers`: Switch on "Finding printers" (needs the signed update, D48) then Look — your printer is found by name; Test page prints.
- [x] `--page camera`: your webcam listed; Test the microphone — you hear yourself back.
- [x] `--page about`: the card and the names read right for this computer (graphics, processor, memory).
- [x] Super+I opens Settings; Spotlight "bluetooth" ↵ lands on Bluetooth; the dock's Settings icon opens it.

Sean ran F, the laptop lid line of J, and N on the laptop after the signed rc.6 upgrade on 2026-12-20: "all works". N was run on the laptop, not the desktop.

## Gate finish (task 17)

- [x] Sean's desktop: signed upgrade to rc.6 (03:18 UTC, 57 updates, snapshot 283).
- [x] Codex: independent final audit (gate open: 12 findings, all fixed; see above).
- [x] Codex re-audit of the fixes (gate open: 7 partial, 2 open, 14 new). All addressed except #12, #13 and the N9 ordering note — see [reaudit-fixes](reaudit-fixes-2026-12-20.md).
- [x] Astra: overall visual and UI audit (6/10; MUST items fixed; see above). Re-run both audits on rc.7.
- [ ] Sean signs rc.7; laptop and desktop upgrade rc.6 → rc.7; VM: rc.5 → rc.7 upgrade and a clean rc.7 install.

The re-audit ([report](audit-code-reaudit-2026-12-20.md), [what was done](reaudit-fixes-2026-12-20.md)) found the first fixes partial in 7 places and 14 new problems, mostly failure windows: backups interrupted while saving, an unanswered systemd, a firewall rule wider than port 22, an old privileged helper after a partial update, and the new login screen's keyboard and multi-account gaps. Each fix has a test that fails on the code before it.

Both audits ran on 2026-12-20 as Codex (gpt-6.3-astra), read-only, because Fable was refused by the AWS account. Reports: [code](audit-code-2026-12-20.md), [visual](audit-visual-2026-12-20.md). All 12 code findings and the 8 MUST visual items are fixed with tests, except #12 (evidence: done with rc.7) and #13 (the HANDOFF hardware line, Sean's own document; not blocking). Visual SHOULD/NICE fixed: #9, #10, #11, #14, #15, #17, #18, #19, #21, #22, #23. Deferred to D52–D55: #16, #20, and the Welcome title-bar timing.

Notes for the visual audit, from the clean-install VM:
- The login screen is SDDM's stock theme, not Prime-styled.
- Welcome's summary shows the accent as a hex code ("#60a5fa") rather than its name.
- Welcome's last screen cuts the "Good to know" list at the bottom edge.
- Safety check says "10 rule(s)".
- Graphics › Hardware video decoding has "default" as its subtitle.

Final audits on signed rc.7 (2026-12-20, Codex, read-only): [code](audit-code-final-2026-12-20.md) GATE OPEN with 9 blockers; [visual](audit-visual-final-2026-12-20.md) premium bar NOT MET, 6 MUST. Fix round: [plan](fixround-plan-2026-12-20.md).
