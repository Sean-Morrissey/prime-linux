# Phase 2 · Task 16 · Remaining pages and integration

19–20 December 2026 (Detroit) · `settings/phase-2`, commits `534d365` … this one · Claude Code (Opus 5.5)

Sean's direction for this task: appearance, function, ease of use and intuitive design must be
premium — "like a Mac upgrade, visually". Every page in the handoff row was used for real, and the
ones that looked or worked mid were redesigned, not just tested.

## What changed, page by page

**Appearance** (redesigned, D42, D46)
- One page that applies at once, with Undo in the toast. The Preview / Apply studio is gone.
- Picture tiles for the mode (Dark, Light, High contrast — each a small desktop in that mode), an
  accent row of swatches with a colour picker, the seven wallpapers plus "Add a picture…".
- Window layout (Free / Side by side) and Window style (Standard, Compact, Sharp, Spacious) as
  drawn tiles; Fine-tune (five sliders) folded away; Effects; **Rules for one app** — pick an app
  from a searchable list (or type a window class), then how its windows open, centred, every
  workspace, a workspace and opacity (D45).
- The page follows changes made elsewhere (the bar's menu, another window) within half a second.

**Mouse & Touchpad** (D43, D44)
- The mouse wheel and the touchpad each have their own natural-scrolling switch.
- Pointer speed reads "Usual" / "20% faster" instead of "+0.20".
- Gestures are described as they're configured.

**Privacy & Security** (redesigned, D47)
- A status card: green "This computer is protected · All 10 checks passed", or red "1 thing needs
  you", or amber when the check can't run.
- **Protection:** the firewall switch (or "run by firewalld" with no switch, or **Turn on** when
  there is no firewall), **Remote sign-in** as a choice — Off / From my home network — and
  Recommended protection.
- **Safety check:** problems first, each with its fix button; passed checks folded into "8 more
  checks passed"; green ticks, amber and red icons; no "OK" repeated on every row.
- The controls are read from a new `prime-security state`, not guessed from report text.

**Printers** (D48)
- Your printers, the default, a test page, the queue with Cancel, printers found on the network with
  Add; **Finding printers is switched off · Switch on** when the system can't find any.

**Camera & Microphone:** "in use right now" names the app, only when there is a camera; the
microphone is chosen, switched back on, and tested (record five seconds, play back).

**About & Help** (redesigned, D49): a card with the Prime mark, "Prime", "Version 2026.12.1
(e96d65d) · CachyOS Linux"; the computer, processor, graphics, memory, storage and computer name as
they're sold ("Intel Core i7-13700K · 24 threads", "NVIDIA GeForce RTX 4060", "32 GB"); every help
and repair tool.

**Graphics / Processor / Gaming:** the same names; Graphics says so in words when lspci is missing
or reports nothing; Gaming links to Graphics instead of repeating it.

**AI Assistant:** the permission row always showed "Choose…" (it parsed `suggest:` as the value) —
it now shows "Ask me first", Prime's default, and saves a new choice.

**Dock:** edge and icon size as picture tiles; "Hide the dock until you need it" as a switch; Undo.

**Home:** your card first (the name from Welcome, avatar initials, this computer) → Users &
Accounts.

**Sound:** the output and input level rows are titled and drawn as thin meters (they were an
untitled grey pill).

**Everywhere:** the window title names the page ("Bluetooth"; "Settings" at Home) (D50); picture
tiles no longer stretch tall on a short page.

## Found and fixed

1. **Remote sign-in Off did nothing** on current openssh. `systemctl disable --now sshd.service
   sshd.socket` refuses the whole list when one unit doesn't exist, and openssh 10 ships no
   `sshd.socket` — so sshd kept running and the page said it was still on. Now one unit at a time.
   Found by the VM proof; the fixture's `systemctl` now refuses the same way.
2. **Network printers could never be found or added on a fresh install.** Avahi is off, and
   `printer.local` names don't resolve without nss-mdns, so Look found nothing and Add failed with
   "Temporary failure in name resolution". `prime-security discovery` (also part of `apply`, which
   the installer and updates run) installs avahi and nss-mdns, adds `mdns_minimal [NOTFOUND=return]`
   to nsswitch.conf and starts Avahi; both packages are in the install lists.
3. AI Assistant permission "Choose…" (above).
4. Security search words took "updates" and "AUR" from the Updates page.
5. The rule picker listed this desktop's own apps in a test run (only printed to the transcript,
   never saved). Tests now see only fixture apps.
6. Test-suite bugs the gate turned up: `check-settings-display.sh` failed every evening from 20:00
   to 20:59 (the night-light start it picks was already the default, so nothing changed);
   `check-settings-datetime.sh` used the Dock's old "Show the dock" menu; and the fixture suites
   could exit 1 after passing when the document portal's mount outlived the session. All fixed.

## Evidence

| Kind | What was proven |
|---|---|
| **Fixture GUI** — `check-settings-appearance.sh` (31), `check-settings-mouse.sh` (18), `check-settings-security.sh` (13), `check-settings-pages.sh` (14), `check-settings-devices.sh` (14) | Real Settings in Xvfb against stand-ins that keep real state: the Prime block in hyprland.conf and the theme files; a ufw.conf, user.rules and sshd_config read by the real `prime-security`; a CUPS whose printers, default and queue are files; a made-up /sys with a camera held open; PipeWire. Every effect is read back. **Native authorization:** pkexec said yes, then **cancelled** — the page says so and the switch goes back. **Missing helpers and empty states:** no firewall, firewalld in charge, prime-security missing, no lspci, no card reported, no printers, none found, CUPS missing, no camera. Search lands on the new rows. Nothing on this machine was asked to change, and no password reaches a log. |
| **Real Hyprland 0.57 in a disposable Prime VM** — `tests/vm/pages/hyprland.sh` (**39/39**) | Mouse options in Hyprland's live input options; light mode measured in frames; the accent in the window border; the wallpaper's colour; Free vs Side by side with real windows; style, rounding, blur, animations, follow mouse; a rule for one app on a real terminal (floating though tidy, workspace 3, centred, 85% opacity, then removed); Reset. |
| `tests/vm/pages/security.sh` (**6/6**) | Real ufw, sshd and pkexec (a polkit rule answers): refused → nothing changes; firewall off → ufw inactive and remote sign-in reads "Any network", red card; on → Prime's protection with SSH from home networks only; remote sign-in Off → sshd stopped and disabled; home network → back on. [Firewall off](security-vm-firewall-off.png). |
| `tests/vm/pages/printers.sh` (**7/7**) | Real CUPS and Avahi, CUPS's ippeveprinter as the network printer: finding switched on through pkexec (Avahi running and enabled, nss-mdns in nsswitch.conf), the printer found by its name, added, made the default, a test page that arrives in the printer's spool, removed. [Added](printers-vm-added.png). |
| `tests/vm/pages/dock.sh` (**6/6**) | The real nwg-dock restarted with each choice; its surface (or, while hidden, its hotspot) on that edge; large icons; always showing; Reset. |
| `tests/vm/pages/reach.sh` (**6/6**) | Real keys and a real click through QEMU: **Super+I** and Super+Alt+Space open Settings at Home, and pressing again keeps one window; **Spotlight** "bluetooth" ↵ opens it on Bluetooth and "sound" ↵ moves the open window to Sound; the **dock's Settings icon** opens it. Read from Hyprland: the window's class and title. [After Spotlight](reach-spotlight-sound.png). |
| **Regression** | check-settings-app, check-update-ui, check-settings-accessibility (every control on every page named over AT-SPI), check-settings-sound, check-settings-bar, check-touchpad, check-ssh and the rest of the gate (below). ShellCheck clean on every new script and on prime-security. |

Screenshots (made-up data only):
[Appearance](appearance-page.png) · [changed](appearance-changed.png) · [rule: choose an app](appearance-rule-apps.png) · [rule options](appearance-rule-options.png) ·
[Mouse](mouse-page.png) · [Security, all well](security-all-well.png) · [needs you](security-needs-you.png) · [no firewall](security-no-firewall.png) ·
[Printers](printers.png) · [found](printers-found.png) · [Camera & Microphone](camera.png) · [Sound meters](sound-meters.png) ·
[About](about.png) · [Graphics](graphics.png) · [AI Assistant](assistant.png) · [Dock](dock.png) · [changed](dock-changed.png) · [Home](home.png).

**Gate:** **42/42 phase2-gate + 14 rc5-supplement, 56 in all, every exit 0** (five new suites added
to the manifest, CI and the handoff's expected count). The only skip is the optional author scan.
Two earlier runs found the three test-suite bugs in "Found and fixed" § 6.

## Not live until a signed, approved update

The system copy of `prime-security` (`/usr/local/lib/prime-linux/`) gets `state`, `discovery` and
the remote-sign-in fix only with a signed update. Until then, on installed machines (this desktop,
the ProBook), Switch on for printer finding and Remote sign-in Off fail with "Couldn't…". The VM
proofs installed the new copy into the disposable guest only.

## Not done here, on purpose

- Gesture configuration (D44), drag-to-reorder anything: scope cut.
- Updates: already proven in its own task; re-run here as part of the gate.
- Seeing it on the real desktop: checklist section N in the backlog.

## Spend (Sean's `/cost`, not estimated)

| Work | Cost | Source |
|---|---|---|
| Up to the end of task 15 | $116.01 | Recorded in [bar-2026-12-19.md](bar-2026-12-19.md) |
| Remaining pages and integration (task 16) | $26.37 | Sean's `/cost`: session total $142.38 less $116.01 |
| Gate (task 17) so far: rc.6 upgrades, audits, both rounds of audit fixes | $31.30 | Sean's `/cost`: $173.68 less $142.38 |
| rc.7 signing, VM upgrade + clean install, cleanup, final audits | $11.63 | Opus 5.5 only ($159.38, +$11.64) |
| **Running total** | **$185.31** | 6 h 1 min of API time over 22 h 51 min |

By model, for the whole session: Opus 5.5 $116.44, Opus 5 $22.90, Sonnet 4.6 $3.03, Haiku 4.5 $0.00.
Only Opus 5.5 changed during task 16 (+$26.36); no other model was used.
During the gate so far only Opus 5.5 changed again ($147.74, +$31.30). Codex audits ran on Sean's OpenAI plan and aren't in these figures.
