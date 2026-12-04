# Prime Linux — the user guide

For people who have never used Linux. You need about 45 minutes, a USB stick
(8 GB or bigger) and an internet connection. Nothing here needs you to
understand Linux; where you type something, the exact text is given.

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
     default (btrfs) — it's what lets you undo a bad update from the boot menu.
   - **Encryption** (on the disk step, tick **Encrypt system**): strongly
     recommended for a laptop. Without your password, a lost or stolen laptop
     gives nobody your files. You type the password when the computer starts.
     Choose one you won't forget: without it nobody, not even you, can read the
     disk. It can only be chosen now, while installing.
   - Create your user and password. Remember the password: Prime asks for it once.
5. Restart, take the USB stick out, and log in.

## 2. Add Prime Linux

First open a **terminal**: press the Windows/Super key, type `terminal`, press
Enter (in KDE it's called *Konsole*). Every grey box below is one thing to copy:
select it, copy it, paste it into the terminal with **Ctrl+Shift+V** (or
right-click → Paste) and press **Enter**. When the terminal asks for your
password, type it and press Enter. Nothing appears while you type: that's normal.

Ask the person who gave you Prime Linux which of these two applies.

### If the project is private (you were invited on GitHub)

You need a free GitHub account, and an invitation from the owner.

1. **Accept the invitation.** Open the email from GitHub that says you were
   invited to collaborate on *Sean-Morrissey/prime-linux* and click
   **View invitation**, then **Accept invitation**. (No email? Sign in at
   <https://github.com/notifications>.)
2. **Install GitHub's sign-in tool:**

   ```
   sudo pacman -Syu --needed --noconfirm github-cli git
   ```

3. **Sign this computer in to GitHub:**

   ```
   gh auth login
   ```

   It asks four questions. Move with the arrow keys, press Enter to choose:

   | Question | Choose |
   |---|---|
   | Where do you use GitHub? | **GitHub.com** |
   | Preferred protocol for Git operations? | **HTTPS** |
   | Authenticate Git with your GitHub credentials? | **Yes** |
   | How would you like to authenticate? | **Login with a web browser** |

   It shows a code like `ABCD-1234`. Press Enter: a browser opens. Sign in to
   GitHub, type the code, click **Authorize**. Back in the terminal it says
   **Logged in as …**.
4. **Download Prime Linux:**

   ```
   gh repo clone Sean-Morrissey/prime-linux ~/prime-linux
   ```

5. **Install it:**

   ```
   bash ~/prime-linux/install.sh
   ```

If step 5 stops half-way, paste the step 5 line again: it carries on from where
it stopped. Once it has finished, updates come from **Update everything**, not
from step 5: the `~/prime-linux` copy doesn't update itself, so the installer
there won't put its older version over a newer one. Updates later use the same GitHub sign-in, so don't sign out
(`gh auth logout`) on this computer.

### If the project is public

Paste this one line:

```
curl -fsSL https://raw.githubusercontent.com/sean-morrissey/prime-linux/main/boot.sh | bash
```

If it stops half-way, paste the same line again.

### While it installs

Watch the numbered steps `[1/8] … [8/8]`. It takes 5–15 minutes, mostly
downloading. When it says **Prime Linux is installed**, you're done.

If something goes wrong, the message says what to do (usually "connect to the
internet and run it again"). A full log is kept in `~/.local/state/prime/logs/`.

Want to see what it will do first? Add `--dry-run`: `bash ~/prime-linux/install.sh --dry-run`
(private) or `curl -fsSL …/boot.sh | bash -s -- --dry-run` (public). It shows every
step and changes nothing.

**Already had your own Hyprland setup?** At the end the installer offers to bring
your shortcuts, screens, bar items and background services along as your own
add-on — everything is saved first and `prime-import --undo` reverses it. Details:
[MIGRATING.md](MIGRATING.md).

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

Everything in this guide is also in Settings or Spotlight, so you never *need* a terminal.

## 4. Everyday things

### Apps
- **Open an app**: click the **P** logo (or Super+X) for the Start menu — pinned apps, All apps, recent files. Or Super+Space, type its name, Enter. Right-click an app in Start to pin or unpin it.
- **Install an app**: Settings → Apps → **App Store**. Click Install.
- **A website as an app** (WhatsApp, YouTube, Gmail…): Settings → Apps
  → **Make a website into an app**. It gets its own window and icon.
- **Close a window**: Super+Q, or the red dot on the window's title bar.
- **The dock**: move the pointer to the bottom edge of the screen. Click an app to open or
  switch to it; right-click to pin or unpin it; the grid button opens Start.

### Quick Settings

Click the Quick Settings icon in the top bar or press **Super+Shift+A**. Check or change Wi-Fi, Bluetooth, microphone mute, Do not disturb, sound volume, and power mode. Use the arrow next to a control for its full Settings page. **Esc** closes the panel.

### Settings
- **Super+I** (or Start → **Settings**) opens Settings Home. The Home cards take you to common controls for the desktop, connections, apps and maintenance. Press **Ctrl+F** to find a setting by what you want to change, such as **refresh rate**, **touchpad** or **firewall**, then press **Enter** to open the best match. Start and Spotlight also find these Settings pages, so **refresh rate** takes you straight to Displays from any of the three search boxes.
- **Settings → Appearance** previews a wallpaper, accent and text size together on a sample desktop. Choose a built-in preset or use **Browse** for your own picture. **Apply** saves all three choices, and **Cancel** resets the draft. **Restore previous** brings back the last look. The **Original look** preset keeps your starting wallpaper, accent and text size available after later changes.
- **Just say it**: Super+Space, then type what you want — "wifi off", "louder", "mute", "do not disturb", "bigger text", "accent blue", "mouse settings", "take a screenshot", "something's wrong", "get a file back" — and press Enter. Prime does it straight away; no AI needed.
- Mouse, keyboard, look and the other saved settings can be undone: About & Help → **Undo the last change made here**.

### The desktop
- **Icons on the desktop**: anything in your **Desktop** folder shows up there —
  files, folders, and shortcuts to apps. Drag a file onto it like you would on
  Windows or a Mac.
- **Right-click the desktop** for New folder, Paste, and Desktop Preferences
  (icon size, sorting, the wallpaper).
- **Deleted a file by mistake?** It went to the **Trash** — Start → Trash, or type
  "trash" into Super+Space. Put it back from there, or empty it when you're sure.

### Plugging things in
- **A USB stick or external drive** mounts by itself when you plug it in, and a
  notification says so. Start → **Removable drives** lists everything plugged in.
  Eject it from the file manager before pulling it out.
- **A printer**: Settings → **Printers**. Printers on your Wi-Fi are found for you
  and need no driver — true of nearly every printer made in the last ten years.
  Adding one asks for your password.

### Your week
- **Timetable** (Start → Timetable) holds your classes and your reminders, and
  tells you before each one. Add a reminder by typing it into Super+Space the way
  you'd say it: *"remind me to call mum at 5pm"*, *"remind me in 20 minutes to
  take the pizza out"*, *"remind me at 9 to bring my PE kit"*.
- It is kept on this computer, in your own account, and nowhere else. No AI reads it.

### Windows and workspaces
- New windows float and open in the middle of the screen, like on a Mac or Windows.
  Drag one by its title bar; **Super+F** makes it fill the screen.
- **Snap a window to half the screen**: drag it against the left or right edge and
  let go. Drag it to the top edge to fill the screen. (Hold Super while dragging.)
- Prefer them side by side? Settings → Appearance → **Window layout → Tidy** (or type
  "tidy windows" in Super+Space). **Super+Shift+V** flips one window either way.
- **Super+1 … Super+9** switch between workspaces (separate desktops).
  **Super+Shift+1…9** moves the current window there.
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
  It updates everything — system, apps and Prime — and takes a snapshot first.
- **If an update breaks something**: restart and, in the boot menu, choose the
  snapshot entry from before the update. Your desktop settings can also be put
  back separately: Settings → About & Help → **Restore desktop settings**.
- **Lost or overwrote a file?** Settings → Storage → **Get a file back**: pick a moment (an hour, a day, a week ago) and your home folder opens as it was then — copy the file back. Prime keeps these automatically on CachyOS's standard disk layout.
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

Open a terminal (Super+Enter) and type `prime-uninstall`. (In another desktop's
terminal, such as KDE's Konsole, type `~/.local/share/prime-linux/layer/bin/prime-uninstall`.)
Your old settings, theme and
services come back; Prime's settings are kept in `~/.config-backups` in case you
return. `prime-uninstall --packages` also removes the programs Prime added.
On the login screen, choose your previous desktop again.

## Help

- Super+/ — every shortcut.
- Settings → **About & Help** — details to share when asking for help.
- The install log: `~/.local/state/prime/logs/`.
