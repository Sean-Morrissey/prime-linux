# Changelog

What changed in each release, in the words a person using Prime would use.
Versions are calendar-based (`YEAR.MONTH.N`); see [docs/RELEASE.md](docs/RELEASE.md).

## v2026.12.3-rc.9 — 2027-01-02

This candidate fixes the first login on Arch Linux and uses the same release key as rc.8. Back up your files before testing. If you already use rc.7 or rc.8, follow the bundle upgrade steps in the install guide.

### First login, where your computer asks for a password

- **Signing in no longer locks your account.** On Arch, rc.8 tried to build the window title bars without your password, at login and again every ten minutes. Three failed tries locked the account for ten minutes, and every password box refused the right password. Prime no longer makes those tries.
- **Title bars now ask you first.** When Welcome closes, a window explains what Prime is building and asks for your password once. If you cancel, **Check and fix** keeps a **Set up title bars** button.
- **A new install on plain Arch starts with a real keyboard layout.** rc.8 could write "(unset)" as the layout, and Hyprland showed an error at every login. Updating repairs computers that have it.

### Desktop and apps

- Save desktop profiles, preview them for 20 seconds and share themes that use a bundled wallpaper. Choose adaptive colours and one of three top bar layouts.
- Active windows have a wider outline that follows your theme. Neutral themes stay neutral. The dock has smaller icons, quicker dismissal and a short delay to keep it open when you move back.
- Desktop icons leave room for the panel. On Hyprland 0.57, **Super+Home** brings covered floating windows back into view.
- Files open with the desktop's chosen applications. Press **Tab** on a file in search to choose another app or show the file in its folder. Settings adds defaults for more file types.
- Media controls share a single player subscription. The offline app planner and single-file Core preview let you try Prime tools on an existing Linux desktop.

### Known limitations

- Building the title bars takes one to two minutes on a slow computer.
- After a Hyprland update on a computer where `sudo` asks for a password, title bars are missing until you choose **Set up title bars**.
- Cancelling a Prime password box counts as one failed attempt. On Arch, three quick cancels can still lock your account for ten minutes.
- Accounts without administrator rights are offered the title-bar build but can't complete it.
- Keyboard variants, such as Dvorak, are not carried over when Prime is installed.

## v2026.12.3-rc.8 — 2027-01-01

This candidate builds on rc.7 and uses the same release key. Back up your files before testing. If you already use rc.7, follow the bundle upgrade steps in the install guide.

### Desktop and File History

- New windows keep keyboard focus by default. You can still turn on **Focus follows mouse** in Appearance.
- On Hyprland 0.57, drag a window by its title bar onto a workspace number to move there. Super+Shift+number works from the keyboard.
- The hidden dock meets the screen edge and closes after the pointer leaves.
- New File History setups keep fewer snapshots. Existing schedules stay in place unless you choose **Keep fewer** in Storage & Backup. Scheduled cleanup can then permanently remove older versions for all accounts. Prime skips consecutive identical desktop backups before updates and keeps five recent automatic copies.

## v2026.12.3-rc.7 — 2026-12-23

Release candidate, for testers. This one is about trust and recovery: Prime installs only signed releases, says exactly what an update did, never overwrites a settings file it can't read, and gives the assistant fewer powers. It has no new apps or pages.

### The release key has changed

- **This release and later ones are signed with a new key.** The passphrase of the previous key was lost on December 22, 2026. Nobody can sign with that key while the passphrase stays lost. The locked key file still exists on the maintainer's computer, so this release no longer trusts it.
- **Each computer that already has Prime must be moved to the new key by hand, once.** Computers on v2026.12.2, v2026.12.3-rc.6 or earlier trust only the previous key and refuse this release until then. You compare the new key's fingerprint with the published one and run one command. Your files and settings stay. The steps are in the install guide, under "Moving a computer to the new release key".
- When an installed Prime refuses a release because of its key, the message now says where those steps are.
- A setting in the terminal (`PRIME_RELEASE_KEYS`) can no longer replace the key an installed Prime trusts when you run the installer over it.

### Installing and signing

- **The installer accepts only signed Prime releases.** It refuses development code, untagged copies and extracted archives, and says how to get the signed release. Testers can still ask for development code on purpose.
- **The install guides use one route**: get the signed release, check it against the published fingerprint, then install. No guide tells you to run a script straight from the internet.
- **Signing is done by the maintainer, in person.** The signing tool refuses when it isn't run in a terminal or when it can tell that an AI agent started it. It wants a typed sentence and the key's passphrase each time. The documents now say plainly that v2026.12.3-rc.6 was signed by an AI agent, once, on the maintainer's instruction, and what happens if the key is lost or stolen.

### Updates

- **Each update is reported part by part**: what was installed, the health checks, the safety snapshot, startup recovery, whether to restart, and when your own files were last backed up. If the snapshot or startup recovery was missing, the result is "needs attention", never "all done".
- **Automatic updates wait when a new kernel can't be undone.** The kernel is the core of the system. If a new one is waiting and Prime has no way to start the old one, the automatic update installs nothing and tells you. You then back up your files and run **Update everything** yourself. See the known limitations below.
- **"Ahead of its update channel".** A computer with a newer Prime than its channel offers, such as one running this candidate, now says so instead of "already up to date". Prime never goes back to the older version by itself.
- **The upgrade guide finishes the job.** Its commands now include the last update, which installs the packages a new version needs, and they work in fish as well as bash.

### Your settings

- **A damaged settings file is kept, never overwritten.** This covers your desktop settings, notifications, shortcut apps, backup settings and timetable. Settings asks whether to keep the file and fix it later, or start fresh. Starting fresh moves the old file to `~/.config-backups/damaged`.

### Ask Prime and Get help

- **The assistant can do only what is on a short list.** It can look at settings, and change everyday ones such as colours, wallpaper and shortcuts after you say yes, every time. It can't update, install, repair, undo, reset or restore. Prime's own code enforces that, whatever the model answers.
- **Updates, repairs, undo and emptying the Trash no longer start from the Ask box.** Typing them there opens the right Settings page.
- **Get help shows you the report first.** It hides names, addresses, passwords and keys where it recognises them, no longer includes logs, and copies nothing until you choose to. Before, it copied the report straight away.

### Recovery

- **The recovery page says what each computer can really do**, by boot menu, and which parts have never been tested.
- **New steps for a desktop or computer that won't start**, including repair from a USB stick. They have not been rehearsed on a broken computer.

### Tests

- The release gate has three new suites, for the install rules, for signing and for moving to a new release key. It also gives the same result when it is started in the background.

### Known limitations

- **Computers on v2026.12.2, v2026.12.3-rc.6 or earlier refuse this release** until they are moved to the new release key by hand, once.
- **On a computer that starts with GRUB and has a separate `/boot` partition, or with Limine without snapshots in its menu, Prime can't offer startup recovery.** Automatic updates wait whenever a new kernel is waiting. **Update everything** still installs, but ends as "needs attention". Back up your files, then update by hand.
- The three permission levels for Ask Prime currently behave the same: Prime always asks before the assistant changes something.
- The Get help filter works by recognising patterns and can miss something private. Read the report before you share it.
- Not tested: any physical computer, starting a snapshot from Limine's or GRUB's boot menu, and the USB rescue steps.
- The limitations listed for v2026.12.3-rc.6 below still apply.

## v2026.12.3-rc.6 — 2026-12-21

Release candidate. Prime Core runs on other Linux distributions, add-ons can be made, shared and installed safely, and every release now comes as a set of separate, checkable downloads.

### Core and distribution support

- **Prime Core works beyond CachyOS and Arch.** It recognises Arch, CachyOS, Debian, Ubuntu, Fedora and openSUSE (Leap and Tumbleweed) and their relatives, and turns "install Blender" into that system's own package command, or a Flatpak when there is no package. On Fedora Silverblue, Kinoite and openSUSE MicroOS it uses Flatpaks and leaves the system image alone. Anywhere else it explains what to do.
- **Linux Mint, Pop!_OS and other Ubuntu relatives get Ubuntu's package names**, not Debian's: Firefox comes from Flathub rather than the Debian-only firefox-esr, and Steam and Lutris come from the package repositories.
- **On Fedora and openSUSE, Core says before it asks for your password.** Checking the enabled repositories runs as administrator there, so Core first prints one line saying it is about to check them and that this needs your password.
- **Opening files, a terminal or display settings uses the desktop you have**: Hyprland, GNOME, KDE Plasma or Xfce.
- **Clear reasons when Core can't do something**, each with its own exit code: the app isn't in its list, no package manager it knows, not in the enabled repositories, a tool missing, no administrator rights, offline, or no terminal to confirm. Core never answers the package manager's questions for you unless you add `--yes`.
- **Remove Core** deletes its folder and the menu entries it made, after listing them and asking. Your own add-ons stay (or move to a backup with `--personal-addons`), and installed apps stay.
- **A compatibility page** (docs/COMPATIBILITY.md) shows what was tested on each distribution, generated from a run in fresh containers.

### Add-ons and the developer toolkit

- **Make your own add-on** with `prime-core create`, from three templates (a launcher, a right-click file action, a workflow of several steps), then check it with `validate` and `test` and share it with `pack`. The same files always pack the same bytes with the same Python and zlib.
- **Installing an add-on shows what it can do before anything happens.** Core sorts add-ons into three kinds by what they contain: *portable* add-ons only open desktop tools and start named apps, and install with the ordinary confirmation; one that *runs commands* also needs `--allow-commands`; one that *runs its own code* needs `--allow-code`. Every file and command is listed, and text in an add-on can't disguise or hide those lines.
- **Archives are checked before they are unpacked**: links, `..`, hidden files, oversized or deeply nested archives, unprintable names and code hidden in settings files are refused, and nothing is left behind when an install is refused or interrupted.
- **The official add-ons come as their own download**, and `prime-core addon install-collection` checks it against the release checksums before installing. Installing enables nothing.
- **A developer guide, a manifest schema and two worked examples** (Open in Prime Studio and Quick apps) come in the add-on toolkit download.

### Welcome

- **Welcome fits a half-screen window.** Tiled beside another window on a 1280 × 800 screen, or with the display scaled, every step fits and Back, Skip and Continue stay in view.
- **Escape goes back one step**, like the Back button. It does nothing on the first step, never closes Welcome and never marks first-run setup as skipped.

### Installer and boot menu

- **inotify-tools is installed with grub-btrfs**, so the GRUB snapshot watcher can start.
- **The snapshot watcher is switched on only for the boot menu the computer really uses**: GRUB's on a computer that starts with GRUB, Limine's on one that starts with Limine, and only on a first install with snapshots set up. On systemd-boot it stays off. A watcher you switched off stays off.
- **One-time fix on update:** a GRUB watcher that an earlier Prime switched on beside systemd-boot, Limine or rEFInd, where it could only fail, is switched off once and its failed state cleared.
- **Boot entries numbered 000A and above are read**, so the boot menu in use is recognised from the firmware on computers with ten or more boot entries. An update that can't tell the boot menu no longer uses up the one-time fix above.
- **Check and fix** reports a GRUB watcher that is on without the tool it needs, and now also checks for edits to Prime's own files in a git worktree.
- **Removing Prime leaves no failed services.** `prime-uninstall` now stops and switches off each of its timers one at a time, so one missing unit can no longer leave the rest running and failed until the next restart.

### Tests and release process

- **The release gate runs every suite**, including the twelve that existed but were never part of it, the new add-on and Core container tests, and a check that no new test can be left out. It writes a summary table and prints how many suites ran, failed and printed a SKIP line, so a skipped test is never read as a pass. The three v2026.10.0 recovery scenarios run when the archived history is available, and the summary says whether they did.
- **Separate release downloads**, built from the committed revision only: Core, the official add-ons, the add-on toolkit, the desktop tree, the desktop as a git bundle for signed updates, the complete source, SHA256SUMS with its signature, and SHA256SUMS-uncompressed. The archives' uncompressed contents are the same for the same commit; the compressed bytes only with the same git and zlib. docs/RELEASE.md lists them and the owner's signing steps.
- **Checking a download starts with the signature**: docs/INSTALL.md now checks `SHA256SUMS.asc` first, then each file, and compares a rebuilt Core or add-on archive by its uncompressed contents, which do not depend on the computer's zlib.
- **The release gate refuses a tree with uncommitted changes** and records the commit it ran on in its summary, so a passing run always describes one exact commit. The signed tag keeps the changelog's section headings.
- **The people named in commit and tag details are checked**, not only file contents: every author, committer, tagger and co-author after rc.5 must be an approved identity. New commits use the project's own no-reply address.
- **The desktop tests no longer write into the installed copy** and treat a switched-off optional add-on as off rather than broken.
- shellcheck 0.12 warnings fixed: checks that read a command's output through `grep -q` could report "no match" by mistake.

### Known limitations

- Commits and tags up to and including v2026.12.3-rc.5 name the maintainer's personal identity in their metadata. That history is published and signed, so it is left unchanged; everything after rc.5 uses the project identity.
- Package installation on Debian, Ubuntu, Fedora and openSUSE was tested in containers only, with no graphical session. Opening windows on GNOME, KDE Plasma and Xfce, and the image-based systems on real images, are untested. The full Prime desktop still supports only CachyOS and Arch.
- Booting with Limine, and BIOS computers, were not tested in a virtual machine.
- Welcome's new sizes and keys were tested in a virtual display, not yet in a real session.
- A portable add-on can start any installed program by name, not only apps with a desktop entry. The install summary says which program each menu entry starts.

## v2026.12.3-rc.5 — 2026-12-21

- Timetable reminders, automatic backups, night light and quiet hours can be switched back on after an upgrade or a change in Settings. Turning them off keeps their timer files available.
- Check and fix now finds the keyboard layout file in your home folder when checking the top bar.

## v2026.12.3-rc.4 — 2026-12-21

- Previewing setup and checking for Steam now leave an empty home folder empty, even when Flatpak is installed.

- Desktop setup can finish offline when the required packages are already installed. Prime reuses an existing Flathub remote and explains how to retry if Flathub is unavailable.

## v2026.12.3-rc.3 — 2026-12-21

Release candidate. Base Prime for any computer: it looks at the hardware and suggests what fits, and it stops installing or running things most people never use.

### New

- **Prime looks at your computer and suggests what fits.** It detects whether this is a laptop or a desktop, the graphics card, Bluetooth, a camera and more. Welcome says what it found and ticks the packs that suit it, each with the reason; you can untick any of them. The installer lists the same suggestions, and Settings → Apps has a "Suggested for this computer" list. Nothing is switched on by itself.
- **A web browser when there is none.** If the computer has no browser, the installer adds Firefox and Welcome offers it ticked.

### Changed

- **Graphics card fans and power moved to the Gaming pack.** The fan and power tool (LACT) and the processor speed tool now come with the Gaming pack instead of every install. LACT's background service starts the first time you open "Graphics card fans and power", after one password prompt. On computers updated from earlier versions, the update switches that service off once if nobody uses the Gaming pack; the app stays installed.
- **Timers run only for what you use.** The timetable, backup, night light and quiet hours checks now run only while you use them, so a computer that uses none of them no longer wakes up every minute. Check and fix puts one back if it has stopped.
- **The bar is quieter.** The clock updates once a minute (every second only when it shows seconds), and Quick Settings updates the moment something changes instead of every five seconds.
- **The Steam and Proton report** moved from the main menu into the Gaming menu.

### Fixed

- **One Bluetooth icon.** Blueman's own tray icon is hidden; it still answers pairing requests. If you switched its icon on yourself, it stays.

### Removed

- The reverse-engineering tools and their menu.
- Four old commands nothing opened, and the separate "Default Apps" entry (default apps are in Settings → Apps).
- btop is no longer installed with Prime; Activity is Prime's task manager. Computers that already have it keep it.

## v2026.12.3-rc.2 — 2026-12-21

Release candidate. Everything from rc.1, plus the things the owner's desktop had that a fresh Prime did not: every computer now gets the same desktop, sized to its hardware.

### New

- **Windows open side by side.** Tidy is now the default window layout, so a new window snaps into place instead of opening at the app's own size. This includes existing installs that never chose a layout. Free is still in Settings → Appearance.
- **A sound panel under the volume icon.** Click the volume icon for every speaker, pair of headphones, screen and Bluetooth device as a button, with volume, mute and a test sound, and the microphone with its level. Choosing an output moves what is already playing. A headset or Bluetooth device appears as soon as it connects.
- **Choose where the next window opens.** Press Super+Shift+=, then open an app any way you like. Prime asks which desktop it goes on. Enter takes you there with it, and Alt+Enter sends it while you stay.
- **Five desktops, always there.** Desktops 1–5 show on the bar from the start. Before, a new install showed a single dot until you used the others.
- **App shortcuts that open your own apps.** Super+M opens your music app, Super+N your notes, Super+Shift+D your chat app, Super+Ctrl+M your email and Super+Ctrl+C the calculator. Prime picks the best one you have installed, and Settings → Apps → Shortcut apps lets you choose. With none installed, the shortcut offers the App Store.
- **Your add-ons' shortcuts win.** If an add-on puts its own shortcut on a key Prime also uses, only the add-on's runs. Before, one press did both.
- **Private browser window.** Super+Ctrl+B opens a private window in your default browser, whether it is Firefox, Chrome, Chromium, Brave, Edge, Opera or another of their family.

## v2026.12.3-rc.1 — 2026-12-21

Release candidate. A quieter, sturdier desktop: the top bar stops waking the processor every second, and Prime's own tests can no longer change the account they run in.

### Fixed

- **The top bar uses far less power.** The music controls, volume, recording dot and keyboard layout now update when something changes instead of re-checking every second or two. Measured on two computers, the bar's helpers use about 92–93% less processor time. A media control also disappears within a few seconds of its player closing.
- **The drag-and-drop bar can't fall behind.** If the optional drag-and-drop bar was built for an older Waybar than the one installed, Prime uses the standard bar and says so once, instead of running an outdated copy.
- **Workspace clicks on Hyprland 0.57.** Prime read Waybar's version wrongly (it took the time stamp of Waybar's first message), so the fix for workspace clicks on Hyprland 0.57 could never switch on. Fixed.
- **Updates tidy up after themselves.** A background service that Prime no longer ships is removed from your account on the next update, instead of leaving a broken link behind.
- **Tests never touch the real account.** The pack tests refuse to run outside a throwaway account, and git settings always go to a temporary file. They once replaced the owner's git name and email.

## v2026.12.2 — 2026-12-20

The Settings release. Everything you would look for in a computer's settings is now in one app, and each page was tested against the real thing it controls.

### New

- **Settings is complete.** A Home page, a grouped sidebar and a search that takes you to the exact row. Pages for Wi-Fi & Network, Bluetooth, Printers, Sound, Displays, Mouse & Touchpad, Keyboard, Camera & Microphone, Power & Battery, Appearance, Dock, Top Bar, Notifications, Accessibility, Apps, Users & Accounts, Date & Time, Language & Region, Storage & Backup, Privacy & Security, Updates and About.
- **Wi-Fi and Bluetooth inside Settings.** Choose, join and forget networks, start a hotspot, and pair, connect and forget Bluetooth devices without leaving the window.
- **Sound and displays.** A test sound, live level meters and a microphone test. Arrange and rotate screens, and give night light a schedule.
- **Back up to a drive.** Pick an external drive and Prime keeps hourly dated copies you can open in Files. FAT and exFAT drives keep one copy.
- **Keyboard.** Add layouts and change any desktop shortcut by pressing the new keys. Prime says what already uses them.
- **Power & Battery.** Keep awake, lid choices on battery and plugged in, and power modes the computer actually offers.
- **Privacy & Security.** One page shows whether the computer is protected and offers one button to put it right. The firewall and remote sign-in are read from the system itself.
- **Appearance applies at once**, with Undo. Dark, light and high contrast, with a choice of accent colour and wallpaper.
- **A Prime login screen**, with other accounts by name and by keyboard.
- **A calmer Welcome.** Six plain steps, and a summary that says only what really happened.

### Fixed

- A switch or button reports success only once the change is real. This covers sound, backup, security, Undo and Welcome.
- Remote sign-in limited to the home network stays limited when the firewall has logged rules or rules for a VPN.
- Uninstalling Prime puts back any file that was there before Prime.
- Keep awake no longer lets a laptop sleep unlocked.

### Upgrading

Open Settings › Updates and choose **Update everything**. Prime takes a snapshot first, so the update can be undone. For a new install, follow the [README](README.md).

### Known issues

- With stock systemd-boot set to remember the last entry, Prime won't offer to try an older snapshot once. Recover with Btrfs Assistant instead.
- On an HP ProBook 450 G3 touchpad, tap to click is left off because of a driver fault.
- A firewall rule made with `ufw allow SSH` is noticed but not removed, so turning on home-only remote sign-in is refused until you delete that rule.
- Dialogs show their title twice under the title-bar plugin.

## v2026.12.1 — 2026-12-17

Fixes graphical updates launched from the top bar so the update window survives desktop reloads, community apps install cleanly without a terminal, and the bar counter refreshes immediately after an update.

### Fixed

- **Top-bar update window & counter refresh.** Launching *Update everything* from the top bar now runs in its own user scope so restarting the desktop session no longer closes the update window before it finishes and shows restart advice; the bar's cached update count is invalidated immediately when an update run completes, and its tooltip breaks down System, Community, and Flatpak counts.
- **Community (AUR) updates from the Prime window.** Approving community app updates in the graphical updater now passes confirmation and Prime's graphical password prompt (`sudo -A`) to `paru`, preventing silent EOF aborts when no terminal is attached (while preserving interactive prompts in a terminal), and dismissing the picker declines optional community updates cleanly.

## v2026.12.0 — 2026-12-16

First signed public release under the MIT License, verified end-to-end on stock CachyOS hardware.

### New & Fixed

- **Graphical setup and safer updates.** Install from a graphical launcher, verify signed releases before switching versions, back up desktop preferences before package updates, and review Snapper recovery snapshots before restoring.
- **Clean distribution.** Excluded personal helper payloads from distribution, added offline search/settings suggestions with optional local-only AI connection, and preserved user customizations across desktop upgrades.
- **Hardware & lock screen polish.** Verified cold boot, SDDM → Prime login, Wi-Fi, PipeWire audio, Intel iHD/Vulkan GPU acceleration, S3 sleep/wake, title bars (`hyprbars`), and PAM lock/unlock; removed the deprecated `general:grace` option for `hyprlock` 0.9.8 compatibility.

## v2026.10.0 — 2026-10-03

The first release. Everything below is new because there is nothing before it.

### New

- **The desktop.** Hyprland with a top bar, a dock that appears when the pointer
  touches the bottom edge, a side bar that hides until the pointer reaches the left
  edge, five workspaces that keep their apps, and title bars with minimise, maximise
  and close. Super+Space searches, Super+I opens Settings, Super+/ lists every
  shortcut, Super+arrows snap a window to half the screen.
- **Settings, in plain words.** Display, Sound, Wi-Fi & Network, Printers, Graphics,
  Processor, Dock, Top Bar, Windows & Workspaces, Lock & Sleep, Startup Apps,
  Accessibility, Privacy & Security, Updates, Troubleshooting, About & Help.
- **Updates that can be undone.** Nightly updates in a window you choose, a snapshot
  before every update on a btrfs disk, the snapshots listed in the boot menu, and
  Undo an update when something goes wrong.
- **A health check** (Super+H) that reports in sentences and offers a button for each
  repair rather than a command to type.
- **File History** — snapshots of your home disk, and Get a file back.
- **Packs** you turn on and off: gaming, coding, creator, student, AI.
- **The assistant**, with a permission level you set, a toolbox it is allowed to use,
  and a tutor mode that teaches rather than does.
- **Remove Prime** from Settings → Troubleshooting: puts the computer back as it was,
  restores the files it replaced, and keeps your Prime settings in `~/.config-backups`.

### Upgrading

Nothing to do — this is the first release. Installing is one line in the
[README](README.md).
