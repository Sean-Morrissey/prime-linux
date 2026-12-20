# Phase 2 · Task 6 · Notifications

19 December 2026 (Detroit) · `settings/phase-2` after `d5c592c` · Claude Code (Opus 5.5)

## What changed

The handoff asks to extend do not disturb and history with **Focus, quiet hours spanning midnight and
per-app controls**, verified with real test notifications. All of it now lives on one page.

- **Focus** — while it is on, only apps set to **Even in Focus** pop up; every other app still
  arrives and waits in the notification centre.
- **Quiet hours** — do not disturb turns itself on and off at the hours you choose, and the window may
  run past midnight (22:00 to 07:00 by default). `prime-quiet-hours.timer` checks every five
  minutes. It only acts when the schedule's own answer changes, so it never fights you: do not disturb
  turned off by hand during quiet hours stays off, one turned on by hand in the afternoon is left
  alone, and turning quiet hours off ends only the quiet it started.
- **Per app** — every app that has sent a notification is listed, with **Pop up**, **Even in Focus**,
  **Centre only** (waits without popping up) or **Off** (never arrives). Only the app's *name* is
  kept — never what a notification said. Prime's own warnings are not listed and can't be switched
  off (decision D5 in the [backlog](BACKLOG.md)).
- **What's waiting** — the notification centre row shows how many are waiting.
- **Send a test notification** shows what the settings above let through.
- **When notifications aren't running**, the page says so and offers **Start** (a new
  `prime-fix notifications` repair) instead of showing a switch that can't work.

### How it works

The notification daemon (swaync) matches rules in order and uses the first that fits. The new
`layer/bin/prime-notifications` builds its config from the layer's own default plus Prime's rules —
Focus apps first, then per-app choices, then the Focus catch-all — and writes it to
`~/.config/prime/swaync.json`. The swaync unit now starts through `prime-notifications
--exec-daemon`, which falls back to the layer default if that config can't be built, so a bad rule
can never cost you notifications. App names are escaped before they become rules, so "Odd (App)
v1.2+" matches only that app.

### Two real bugs found and fixed along the way

1. **Settings left processes behind.** Its command helpers used a timeout that kills only the direct
   child. When a helper script's own child hung — `swaync-client` waiting for a notification daemon
   that isn't there — it survived, one per page build. This session's earlier test runs left **30**
   of them on this desktop; I stopped those (only the ones my runs created). Commands now run in their
   own process group and the whole group is killed on timeout. Proven: the old code left the hung
   child behind, the new code leaves nothing.
2. **`prime-toggle` could hang forever** on the same call. It is now bounded by `timeout 3`. Two
   addons have the same pattern; logged in the backlog.

**Files changed:** new `layer/bin/prime-notifications`, `layer/systemd/prime-quiet-hours.{service,timer}`;
`layer/systemd/swaync.service.d/prime.conf`, `layer/systemd/prime-session.target`,
`layer/bin/prime-system-settings` (page, search targets, process-group helpers),
`layer/bin/prime-settings` (`focus`, `dnd_schedule`, `dnd_from`, `dnd_to`, a `notifications` reset
section), `layer/default/prime-tools.json`, `layer/bin/prime-toggle`, `layer/bin/prime-fix`,
`layer/bin/prime-uninstall`; tests `tests/check-settings-notifications.sh` (new),
`tests/check-update-ui.sh`, `tests/check-install.sh`; CI, handoff and manifest registration.

## Evidence

| Kind | What was proven |
|---|---|
| **Real daemon** (`tests/check-settings-notifications.sh`, 27 checks) | A private D-Bus session, a headless sway screen and the **real swaync 0.12.7**, started through the new launcher exactly as the session does. Each notification's fate is measured, not assumed: whether it **popped up** is read off the screen pixel by pixel, and whether it **waits in the centre** is read from swaync. Settings is clicked in Xvfb. Proven: delivery; app names remembered but not message text; do not disturb stops pop-ups but keeps the notification; Centre only and Off for one app without affecting others; Focus letting only the chosen app through; quiet hours across midnight starting and ending do not disturb by themselves; hand-off and hand-on respected; turning quiet hours off ending its quiet; the test button; Prime's own warnings protected; bracket-and-dot app names matched literally; and search. |
| **Regression** | Full `phase2-gate`: **26 of 26 suites, all exit 0**, with no stray `swaync-client` left afterwards. `prime-settings check` 26 tools wired. ShellCheck clean on every changed script. `systemd-analyze` accepts the new units. |

`check-install.sh` was updated for the new launcher but **not run here**: install tests touch the real
home and only run in a container.

Screenshots (fixture apps, no real notifications): [the page](notifications-page.png),
[Focus on](notifications-focus.png), [quiet hours](notifications-quiet-hours.png).

## Not done here

- The live desktop keeps its current notification setup until an approved install; nothing was
  installed. The pop-up's look on the real desktop is on the [at-the-screen checklist](BACKLOG.md).
- Per-app sounds and lock-screen previews are not offered — outside the first-10-users line.
