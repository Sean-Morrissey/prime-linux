# Prime Linux — the user guide

For people who have never used Linux. You need about 45 minutes, a USB stick
(8 GB or bigger) and an internet connection. Nothing here needs you to
understand Linux; where you type something, the exact text is given.

Already use Linux? [Install](INSTALL.md) covers every part of Prime in a few
commands, including Prime Core on the desktop you have now.

---

## 1. Install CachyOS (the base)

Prime Linux sits on top of **CachyOS**, a fast, well-maintained Linux. You
install CachyOS first, the normal way.

1. **Back up** anything important on the computer. If you keep Windows too, the
   CachyOS installer can install *next to* it — choose that option when asked.
2. On another computer, download the CachyOS **Desktop** ISO from
   <https://cachyos.org/download/> and write it to the USB stick with
   [balenaEtcher](https://etcher.balena.io/) (Windows/Mac) or
   [Ventoy](https://www.ventoy.net/).
3. Plug the stick into the computer, turn it on and open the boot menu (usually
   **F12**, **F8**, **Esc** or **F2** right after power-on) and pick the USB stick.
4. When CachyOS starts, click **Launch installer** and answer the questions:
   - **Keyboard**: pick yours here — Prime uses the same layout.
   - **Desktop**: **KDE Plasma** is a safe choice. (It stays on the computer as
     a second option on the login screen, in case you ever want it.)
   - **Bootloader**: leave the default (Limine). **File system**: leave the
     default (btrfs). Together they usually let you undo a bad update from the boot menu.
   - On the disk setup screen, tick **Encrypt system** to protect your files
     if the computer is lost or stolen. This is especially useful on a laptop.
     Keep the passphrase somewhere safe, separate from the computer. You'll
     need it to unlock the disk at startup.
   - Create your user and password. Remember the password: Prime asks for it once.
5. Restart, take the USB stick out, and log in.

## 2. Add Prime Linux

1. Save your work and connect to the internet and power.
2. Open a terminal: on KDE Plasma, press the Windows key, type `konsole` and
   press Enter.
3. Copy this line, paste it with **Ctrl+Shift+V** and press Enter. It makes sure
   the download tool is there. Type your password when it asks (nothing shows
   while you type):

   ```sh
   sudo pacman -Syu --needed git
   ```

4. For rc.9, follow the [candidate instructions](releases/v2026.12.3-rc.9.md).
   The commands below are for stable releases signed with the new key.
   While `stable` points to v2026.12.2, they will stop before installation.

   ```sh
   git clone --branch stable https://github.com/sean-morrissey/prime-linux.git ~/prime-linux
   cd ~/prime-linux
   export V="$(git describe --tags --exact-match)"
   bash -e -o pipefail -c '
     K="$(mktemp -d)"
     cleanup() { rm -rf -- "${K:?}"; }
     trap cleanup EXIT
     export GNUPGHOME="$K"
     gpg --batch --no-autostart --quiet --import layer/system/release/release-keys.asc
     git verify-tag --raw "refs/tags/$V" 2>&1 | grep "^\[GNUPG:\] VALIDSIG 0AE7A676C46F21B872496E1C16B2F32C7FC8B7F5 "
   ' && git checkout --quiet "refs/tags/$V" && bash install.sh
   ```

5. You should see a line with `VALIDSIG`, then the installer. If there is no such
   line, nothing was installed. Don't go on with that copy; try again later.
6. Leave the window open while it installs packages. When you see **Prime Linux
   is installed**, follow the sign-out or restart instructions.

Prime looks at your computer while it installs. If there is no web browser yet,
it adds Firefox. At the end it lists the packs **suggested for this computer**
(Gaming, for a computer with a graphics card for games) and why. It switches
none of them on: Welcome offers them at your first login.

If the install is interrupted, run `bash ~/prime-linux/install.sh`: it carries on
from where it stopped. If Prime is already installed, open **Settings →
Updates** instead.

A setup window that does all this without a terminal (**Install Prime Linux**)
is in private preview. It isn't one of the release downloads yet, so only open
one that the release team gave you.

For a customized Hyprland desktop, read the [migration guide](MIGRATING.md)
before installing. Keep a separate copy of important files.

For what the installer changes, or to install a release candidate, see
[Install](INSTALL.md#the-complete-prime-desktop-cachyos-and-arch).

## 3. First login

1. Log out (or restart).
2. On the login screen, open the **session** menu (KDE/SDDM: bottom-left;
   GNOME: the gear icon) and choose **Prime**. It's remembered next time.
3. Log in. You'll see the top bar and your wallpaper. The dock — your apps and everything
   that's open — waits at the bottom: move the pointer to the bottom edge to show it.
   Open a terminal (Super+Enter) and Prime greets you: **P.R.I.M.E — Please
   Relax I'll Manage Everything**.

Three keys to remember — *Super* is the Windows key:

| Press | You get |
|---|---|
| **Super + Space** | Search: apps, files, sums (type `12*7`), the web |
| **Super + I** | Settings: Wi-Fi, sound, display, mouse, gaming, updates, everything |
| **Super + /** | Every keyboard shortcut, searchable |

The first time, **Welcome** opens to set the computer up in about two minutes.
On *What will you use this computer for?* it says what it found in this
computer, and the packs that fit it are already ticked, each with the reason.
Untick anything you don't want: nothing is installed until you finish.
**Back** (or **Esc**) goes to the previous step; Esc never closes Welcome.
[Add-ons](ADDONS.md) says what each pack does.

Everything in this guide is also in Settings or Prime Search, so you never *need* a terminal.

## 4. Everyday things

### Apps
- **Open an app**: click the **P** logo (or Super+X) for the Start menu — pinned apps, All apps, recent files. Or Super+Space, type its name, Enter. Right-click an app in Start to pin or unpin it.
- **Install an app**: Settings → Apps → **App Store**. Click Install.
- **A website as an app** (WhatsApp, YouTube, Gmail…): Settings → Apps
  → **Make a website into an app**. It gets its own window and icon.
- **Close a window**: Super+Q, or the ✕ button at the right of the window's title bar.
- **The dock**: move the pointer to the bottom edge of the screen. Click an app to open or
  switch to it; right-click to pin or unpin it; the launcher button opens Start.

### Settings
- Press **Super+I** to open Settings. Type a few words in the search box to find a setting.
- Open **Dock** to choose when it appears, which edge it uses and the icon size.
  When the dock is hidden, move the pointer to its edge, then onto the icons.
  Moving away hides it again. On multiple displays, aim for the centre of the edge.
  If you see the compact sidebar, you can change when it appears.
- **Just say it**: Super+Space, then type what you want — "wifi off", "louder", "mute", "do not disturb", "bigger text", "accent blue", "mouse settings", "take a screenshot", "something's wrong", "get a file back" — and press Enter. Prime does it straight away; no AI needed.
- To undo a saved preference, open **About & Help** and select **Undo the last change made here**.

### Files
- Press **Super+E** to open your preferred file manager. Choose it in **Settings → Apps → Default apps → Files**.
- With **Super+Space**, select a file and press **Tab**. Choose **Show in Files** to find it or **Open with…** to pick an app for this file. Tick the checkbox only if you want to change the default for that file type.
- For desktop files and folders, use **Super+right-click** on the desktop. Creating a second folder gives it a new name.

### Windows and workspaces
- On Hyprland 0.57, **Super+Home** brings covered floating windows back inside the visible desktop.
- Open a terminal with **Super+T** or **Super+Enter** and start typing.
  To let the pointer change the active window, turn on **Settings → Appearance → Focus follows mouse**.
- Drag a window by its title bar and release on **1–5** in the top bar.
  The window moves with you to that desktop. All the tabs in the window go together.
  This needs the Prime title-bar integration on Hyprland 0.57 and numbered buttons.
  If it is unavailable, **Super+Shift+number** moves the focused window.
- **Settings → Appearance → Window layout** lets you choose how new windows open.
  **Tidy** (the default): the first window fills the screen. **Free** opens floating windows instead.
  When you open another, the first stays on the left and the others share the right.
  **Super+Shift+V** switches one window between floating and tiled.
- **Super+←** and **Super+→** move the current window left or right in the tiled
  layout. **Super+↑** and **Super+↓** move it up or down. **Super+J** makes it the main window.
- To put one window on half the screen even when it's the only one open, press
  **Super+Ctrl+←** or **Super+Ctrl+→**, or drag it to the screen edge.
- **Super+Shift+arrows** move between windows. **Alt+Tab** cycles through them.
- **Super+F** toggles full screen. **Super+Shift+F** maximises a window and keeps the bar.
- **Workspaces** are separate desktops: five of them, numbered on the top bar. Click a
  number (or press **Super+1 … Super+9**) to go there, on the screen you're using.
  Apps stay on the workspace they were opened on — even if you switch away while one
  is still loading — and nothing moves you to another workspace except you. An app
  that wants attention lights up its number instead. **Super+Shift+1…9** sends the
  current window to another workspace.
- **Alt+Tab** switches windows. On a touchpad, swipe sideways with three fingers
  to change workspace.

### Wi-Fi, Bluetooth, sound
Click the icons on the top bar:
- **Wi-Fi icon** → pick a network → type its password once.
- **Bluetooth icon** → pick your headphones/mouse to connect. *Pair a new device…*
  for something new (put the device in pairing mode first).
- **Volume icon** → choose speakers, headphones or microphone. Scroll on it to
  change the volume. The volume and brightness keys show a little popup.

Right-click anything on the bar for more options.

### Screenshots and recordings
| Press | |
|---|---|
| **Print** (or Super+Shift+S) | Screenshot a region — draw a box. It's saved and copied at once; the notification then offers **Edit · Ask Prime · Show in folder · Delete** (ignore it and it goes away). |
| **Super+Alt+A** (AI pack) | Screenshot a region and ask Prime about it, in one step. |
| **Super+Shift+R** | Record a region of the screen. Press again (or click the red ● on the bar) to stop. |
| **Super+Ctrl+Shift+R** | Record the whole screen with sound. |
| **Super+Shift+C** | Pick a colour from anywhere on screen (copies its code). |
| **Super+Ctrl+E** | Emoji 🙂 |
| **Super+V** | Clipboard history — everything you copied recently |

Screenshots go to *Pictures/Screenshots*, recordings to *Videos/Recordings*.
Settings → Displays → **Screenshots** chooses what happens after one: show the
buttons, just save and copy, or always ask Prime.

### Quick switches
The bar's switches icon, or right-click the small icons that appear on the bar:
- **Night light** (Super+Ctrl+N) — warmer colours in the evening.
- **Do not disturb** (Super+Shift+K) — notifications wait silently.
- **Keep awake** (Super+Ctrl+I) — the screen won't dim or lock (watching, presenting).
- **Power mode** — battery saver, balanced or performance.

### Laptops
The battery shows on the bar (desktops don't show it). Click it for the power
mode. Prime warns you at 15% and at 5%. Closing the lid locks and sleeps the computer.

### More than one keyboard language
Settings → **Keyboard** → Add or remove layouts → choose languages to add.
**Super+Ctrl+Space** switches; the bar shows which one is active.

### Printers
Settings → **Printers** → *Add or change a printer*. Most Wi-Fi printers are found on
their own.

### Phones and USB sticks
Plug them in — they appear in the Files app (Super+E). For an Android phone,
choose *File transfer* on the phone.

### Look
**Super+Shift+W** (or the palette icon on the bar): wallpaper and accent colour.

## 5. Keeping it healthy

- **Updates**: when a number appears next to the update icon on the bar, click it.
  It updates everything — system, apps and Prime — and takes a snapshot of the
  system first if your disk supports it (the CachyOS default does).
- **If an update breaks something**: open Settings → Updates → **Undo the last
  update**. It shows the steps for this computer: with the CachyOS default boot
  menu (Limine) or GRUB, you restart and choose the snapshot from before the
  update; with systemd-boot, you restore it from the desktop, if Prime's check
  allows it. It can't undo every update on every computer. Your desktop
  settings can also be put back separately in Settings → About & Help →
  **Restore desktop settings**.
- **If the desktop or the computer won't start**: follow
  [these steps](RECOVERY.md#the-desktop-wont-start) on your phone. Keep the CachyOS
  USB stick; you may need it.
- **Lost or overwrote a file?** Settings → Storage → **Get a file back**: pick a moment (an hour, a day, a week ago) and your home folder opens as it was then — copy the file back. Prime keeps these automatically on CachyOS's standard disk layout.
- **File History** in **Settings → Storage & Backup** offers **Keep fewer** for
  the previous Prime schedule. New setups keep 4 hourly, 3 daily, 2 weekly and
  1 monthly snapshot. **Keep more** restores the previous 12, 7, 4 and 3 limits.
  This affects all accounts. After confirmation, scheduled cleanup can remove
  older versions permanently. Space saved depends on how much data changed.
  Custom schedules, external backups and system recovery snapshots stay as configured.
- **Desktop settings** have a separate history of five recent pre-update copies
  and ten Settings undo copies. Saving the same archive twice in a row before
  updates uses one slot. Manual saves are kept separately.
- **If the desktop misbehaves**: **Super+H** checks it and fixes what it can. Prime also checks by itself — at every login and once a day while you stay logged in — repairs what it safely can, and only tells you about something new: a disk getting full, a background service that stopped, or a desktop part that was updated (Undo an update goes back if it looks wrong).
  **Super+W** restarts the bar.
- **Lock** with Super+L. **Power off / restart** with the ⏻ icon on the bar.

## 6. Making it yours (optional)

Your own settings live in files that updates never overwrite:

| File | For |
|---|---|
| `~/.config/hypr/hyprland.conf` | your own shortcuts and window settings (the bottom part is yours) |
| `~/.config/waybar/user.css` | bar colours and sizes |
| `~/.config/kitty/kitty.conf` | the terminal |

Settings → Appearance → **Edit the window & keyboard settings file** opens the first one.

## 7. Removing Prime

To use Plasma again, sign out, choose **Plasma** and sign in. You can leave
Prime installed.

To remove the preview, save your work and sign in to your previous desktop.
In Konsole, run the following command and read the confirmation prompt.

```bash
~/.local/share/prime-linux/layer/bin/prime-uninstall --dry-run   # what it would do
~/.local/share/prime-linux/layer/bin/prime-uninstall
```

This keeps the installed packages and saves your Prime settings under
`~/.config-backups`. The next time you sign in, choose your previous desktop.

## Help

- Super+/ — every shortcut.
- Settings → **About & Help** — details to share when asking for help.
- The install log: `~/.local/state/prime/logs/`.
- [Recovery](RECOVERY.md) — what to do when something goes wrong.
- [Known limitations](KNOWN-LIMITATIONS.md) — what isn't finished or tested yet.
