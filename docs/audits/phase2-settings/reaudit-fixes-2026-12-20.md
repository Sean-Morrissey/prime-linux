# Codex re-audit: what was done about each finding

The re-audit (`audit-code-reaudit-2026-12-20.md`, Codex gpt-6.3-astra, read-only, baseline signed rc.6 `c86c31f`, reviewed `320467b`) said **GATE OPEN**. This file maps each finding to the commit that fixes it and the test that proves it. Every new test was run against the code before its fix and failed there.

## Original findings it rated partial or open

| # | Finding | Fix | Proof |
|---|---|---|---|
| 2 | Firewall off can expose SSH (unknown state, concurrency) | `b2fa344`: sshd state is on/off/**unknown**. Unknown counts as on, so firewall off refuses. Every change holds one lock (`flock`). | `check-settings-security.sh`: "systemd doesn't answer…" and "security changes take turns…" (the lock is held while firewall off waits ≥1.8 s, then SSH can't come back on). |
| 3 | An interrupted single-copy backup can damage the only copy | `ebd11e3`: FAT/exFAT copies only what changed into a hidden folder (`--compare-dest`). Stop, a full drive or an error leave the copy byte-identical. The move into place can't be stopped. If that move is cut off, the copy stops counting until the next backup completes it. | `check-backup.sh`: Stop and full drive leave the tree identical; an error after the move means no backup is offered; the next backup restores it. Real exFAT + ext4 USB with hot-unplug: `tests/vm/backup/run.sh`, all PASS. |
| 5 | SSH home-network rule unreliable | `b2fa344`: port 22 reached through a range, a port list or every port counts as open. Every home network's rule must be present in what ufw wrote. ufw must be filtering now (`ufw status`), with a readable DROP/REJECT policy (missing no longer means DROP). Turning the firewall on reports when SSH couldn't be limited. | Fixture: range / any / list rules, one refused LAN rule, unreadable policy. Real ufw in the VM (`tests/vm/pages/security.sh`, 9/9): parses `ufw status`, every home network and nothing else reaches 22; a real `20:30/tcp` rule shows "Any network" and home-only is refused. |
| 6 | Sync failures after publish / single copy | `ebd11e3`: three flushes (copy, rename, completion record). A failure at any of them removes the new backup from what's offered. Old backups are let go only after the new one is recorded. | `check-backup.sh`: failure injected at the 2nd and 3rd sync, and in the single-copy move. |
| 7 | Appearance undo partial | `f2f2972`: see N11. | `check-settings-appearance.sh`: custom wallpaper with a comma, compact, large text and reduced motion all come back. |
| 8 | Legacy untagged history trusted | `ebd11e3`: untagged history is never shown as this drive's; the timer backs up. | `check-backup.sh`: "history from before drives were told apart isn't trusted". |
| 9 | Test sound announced before playback | `cd4aa25`: announces only once paplay is really playing; never both messages. | `check-settings-sound.sh`: an instant failure gives only "Couldn't play"; a late failure gives "Couldn't play". |
| 11 | Stop reports "Stopped" for a backup that finished | `ebd11e3`: Stop reads the backup's own result. | `check-backup.sh`: Stop during a slow final sync says "this backup is complete". |
| 12 | Signed-build evidence | Pending: rc.7 needs Sean's signature, then upgrade, clean install and audits. | — |
| 13 | Hardware identification in HANDOFF | Unchanged: that line is in Sean's handoff. Listed as an exception. | — |

## New findings

| # | Finding | Fix | Proof |
|---|---|---|---|
| N1 | `.~tmp~` cleanup can delete your folders | `ebd11e3`: rsync's hidden folders are gone (no `--delay-updates`); nothing searches for or removes them. | `check-backup.sh`: your own `App/.~tmp~/keep.txt` survives a Stop. |
| N2 | Concurrent firewall/SSH | `b2fa344`: lock in `prime-security` for apply/ssh/firewall/discovery. | see #2 |
| N3 | Unknown ssh state fails open | `b2fa344`; Settings shows "Can't tell right now". | see #2 |
| N4 | Prime-only update leaves the old privileged helper | `b2fa344`: `prime-security version` (api=2). Settings checks the installed copy. Until the system pieces are updated, changes wait, and an "Finish installing the update" row opens Update. | `check-settings-security.sh`: an old helper; switch and menu refuse, nothing is asked for; screenshot `security-finish-update.png`. |
| N5 | Failed backups appear complete | `ebd11e3`: `.prime-complete` on the drive lists the backups that reached it. Anything else is never offered and is cleared. A drive from before the list keeps all its backups. | `check-backup.sh`: an unlisted folder; a drive without the list. |
| N6 | Choose ignores flush | `ebd11e3`: the drive's id must save and read back, or choosing fails and the old drive stays. | `check-backup.sh`. |
| N7 | Greeter: no manual username; empty passwords refused | `2b81cb2`: "Other account…" (and no list → starts there); an empty password is passed to SDDM. | `tests/check-login-theme.py` (Qt Quick with stand-in SDDM objects); real SDDM in the VM: signed in by typed name (`login-vm-other-account.png`). |
| N8 | Switching account keeps the typed password | `2b81cb2`: every switch clears password and error. | harness; real SDDM: typed, switched with the keyboard, field empty (`login-vm-switched.png`), and the second account's real session started. |
| N9 | Theme install overwrites admin files | `7e19c30`: a file that was there before Prime is kept once (with permissions) and put back by uninstall. | `tests/check-system-files.sh` (`--root`). **Not changed:** prime-update still installs system pieces before its safety snapshot (exception below). |
| N10 | Account picker mouse-only | `2b81cb2`: named buttons, Tab/Enter/Space; off-screen ones scroll into view. Corner buttons too. | harness: 12 accounts, Tab reaches the last; real SDDM: switched by keyboard. |
| N11 | Undo substitutes Tide / ignores failures | `f2f2972`: the wallpaper goes back through `--set-wall`. The result is checked; anything not restored is named. | `check-settings-appearance.sh`: a missing wallpaper is named in the Undo message. |
| N12 | Welcome hides the current autonomy | `39679a1`: the slider loads the current level; skipping shows "… (as before)". | `check-welcome.py`. |
| N13 | Summary truncates recovery text | `39679a1`: problems show their instructions wrapped, under the row. A crash says "Setup didn't finish". | `check-welcome.py`. |
| N14 | Greeter small-screen layout | `2b81cb2`: the card sits between the clock and the corners; accounts scroll. | harness at 1024×600, 1280×720 and 1920×1080 with 12 accounts. |

## Exceptions still open

- **#12:** rc.7 signed-build evidence: Sean signs, then the upgrades, clean install and final audits.
- **#13:** the hardware line in `HANDOFF-PHASE2.md` (Sean's document).
- **N9 (ordering):** `prime-update` installs system pieces before the system updater's snapshot. Rollback of a login-theme change is by uninstall restore, not snapshot.
- Unchecked items on the hardware checklist (BACKLOG): desktop A–E, G–M.
- `grub-btrfsd` failing on the desktop: pre-existing, inotify-tools missing, left alone.
