# Changelog

What changed in each release, in the words a person using Prime would use.
Versions are calendar-based (`YEAR.MONTH.N`); see [docs/RELEASE.md](docs/RELEASE.md).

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

First signed public release under the MIT License (`Copyright (c) 2026 Sean Morrissey`), verified end-to-end on stock CachyOS hardware.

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
