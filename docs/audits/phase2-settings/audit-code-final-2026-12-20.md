# Prime Linux Phase 2 independent code audit · 2026-12-20

| Prior item | Verdict | Implementation at HEAD | What the named test proves |
|---|---|---|---|
| 2 · Firewall off exposes SSH | PARTIAL | prime-security:169–180,271–279,294–301,474–480 serializes changes and requires a stop when activity is unknown. Enablement can still go unknown without blocking. | check-settings-security.sh:319–342 proves refusal during total loss of systemd replies and waiting on a held lock. It misses a failed enablement query on an inactive service. |
| 3 · Only backup damaged | PARTIAL | prime-backup:279–319,333–335,374–419 stages changed files safely through cancellation. The merge still mutates the sole copy and deletes against a second scan. | check-backup.sh:310–335 compares file bytes and names after early Stop and full drive. tests/vm/backup/run.sh:28–38,52–59 unplugs ext4 mid-copy. The exFAT step at tests/vm/backup/steps.sh:90–96 checks normal updates. Neither interrupts the merge. |
| 5 · Home-only SSH | PARTIAL | prime-security:66–89,145–157,206–214,239–285 checks active UFW, policy, ranges, lists and every expected source. It infers reachability from unordered allow tuples and ignores read errors. | check-settings-security.sh:274–317 covers missing policy, refused subnet and wide rules. tests/vm/pages/security-drive.py:148–186 matches real ALLOW sources and refuses a range. It ignores DENY and LIMIT, and never makes a connection. |
| 6 · Sync failure | PARTIAL | prime-backup:339–369,374–418 checks three flushes. Single-copy publication survives a failed third flush. | check-backup.sh:241–248 injects failures 2 and 3 on Disk2. Lines 358–370 exercise only failure 2 on Stick and a successful retry. |
| 7 · Appearance reset Undo | PARTIAL | prime-settings:1852–1855,1980–2025 restores six saved values and reports mismatches. Final regeneration and live reload results are discarded. | check-settings-appearance.sh:402–449 proves stored values including a custom path, plus the missing-file warning. Live application failure is untested. |
| 8 · Legacy drive history | FIXED | prime-backup:439–444,456–466,524–530 requires a matching ID for history and scheduling. | Yes. check-backup.sh:281–292 removes the ID, seeds a recent time, checks status and requires a new automatic backup. |
| 9 · Test sound | PARTIAL | prime-system-settings:1289–1308,3272–3276 delays the toast. A process surviving 400 ms still counts as playback. | check-settings-sound.sh:133,290–302 excludes both messages only on instant failure. Its one-second failure stub triggers both callbacks and the assertion checks only the second. |
| 11 · Late Stop | FIXED | prime-backup:450–452,531–555 and prime-system-settings:5474–5478 distinguish recorded success, failure and cancellation. | check-backup.sh:265–280 waits for finishing and compares both outcomes on successful completion. It slows all syncs, with no failing finalization case. |
| N1 · User-owned .~tmp~ | FIXED | prime-backup:263–265,282–290,301–315 limits staging cleanup to .in-progress. | Yes. check-backup.sh:337–357 reads the saved sentinel after Stop. |
| N2 · Concurrent security changes | FIXED | prime-security:474–490 takes one exclusive lock before each relevant dispatch. | check-settings-security.sh:330–342 proves firewall-off waits and subsequent SSH-on fails. Shared coverage of all four commands follows from inspection. |
| N3 · Unanswered systemd | PARTIAL | prime-security:169–180,273–278,336–341 handles empty is-active output but ignores empty is-enabled output. | check-settings-security.sh:39–40,319–328 proves the full outage and unknown UI state. It misses selective failure. |
| N4 · Old installed helper | PARTIAL | prime-system-settings:5840–5849,5875–5917,5931–5936 gates main controls conditionally. Repair actions bypass the check. | check-settings-security.sh:346–368 exercises the switch, menu and Update launch with a populated report. It skips repair buttons and a timed-out report. |
| N5 · Failed backups offered | PARTIAL | prime-backup:152–195,266–273,374–418 filters ordinary unlisted folders. Invalid metadata and some failed runs still admit incomplete copies. | check-backup.sh:250–263,358–370 proves ordinary exclusion, legacy acceptance and one sync failure. No corrupt record or two consecutive failures. |
| N6 · Drive selection | FIXED | prime-backup:489–507 requires a successful flush and matching read before changing the selection. | check-backup.sh:293–298 proves failure and retention of the old label. It does not simulate a mismatched readback. |
| N7 · Manual login | FIXED | Main.qml:29,41–55,210–224,282–289 supports typed names and passes empty passwords to SDDM. | check-login-theme.py:217–244 proves dispatch and the empty-list path. Actual authentication remains up to SDDM and PAM. |
| N8 · Password retained across accounts | PARTIAL | Main.qml:43–49 clears on selection and mode changes. Editing a manual username at Main.qml:215–223 clears only the error. | check-login-theme.py:198–215 proves keyboard switching clears and sends the new password. No manual name change after password entry. |
| N9 · Admin file restoration | PARTIAL | install-system.sh:101–124,217–238 saves and restores ordinary files. A failed save can leave a partial copy trusted on retry. | check-system-files.sh:12–42 exercises install, repeat, uninstall and clean state under --root. Lines 30,33,41 use chained tests whose nonfinal failures can escape set -e. No interrupted save. |
| N10 · Keyboard picker | FIXED | Main.qml:113–132,262–290,294–305 provides named buttons and scrolls focused delegates into view. | check-login-theme.py:202–219,264–267 exercises two accounts and Restart. Lines 247–258 inspect geometry only. The mapping's claim that Tab reaches account twelve is unsupported. |
| N11 · Wallpaper substitution | PARTIAL | prime-settings:2002–2025 uses --set-wall and names missing files. prime-theme:179–195 can mask failed live wallpaper commands. | check-settings-appearance.sh:422–450 proves a comma in the saved path and an explicit missing-file warning. It never establishes which image the desktop displays. |
| N12 · Retained permissions | PARTIAL | prime-welcome:234–238,261–263,376–378,646–647,745–747 reads the level once and substitutes Always ask if the query fails. | check-welcome.py:20–21,35–40,67–72 proves slider initialization and Skip arguments. Both the reader and application are mocked. |
| N13 · Recovery instructions | FIXED | prime-welcome:246–267,279–281,682–699,749–755 uses unrestricted subtitles for failures and distinguishes a stopped setup. | check-welcome.py:55–62 checks exact subtitle, wrapping configuration and failure title with synthetic rows. It does not trigger a real setup exception. |
| N14 · Short screens | FIXED | Main.qml:87–99,141–152,262–280 adapts spacing and bounds the account list. | check-login-theme.py:247–260 measures card clearance and list bounds at all three claimed sizes. It does not exercise every scaling factor or manual mode. |

## New findings

### 1. A rename during backup can erase the only saved version
**Critical · BLOCKS-GATE yes** — prime-backup:282–290,386–419

A document is unchanged when staging scans its directory, so compare-dest omits it. While other files copy, the user renames the document in that directory. The later deletion pass sees the old name gone and refuses to create the new name because it uses --existing. Neither name remains in Latest. Prime can report success. Derive deletions from the same captured inventory as staging. Check both names after a rename between passes.

### 2. A failed directory read can publish an incomplete backup
**High · BLOCKS-GATE yes** — prime-backup:385–402,411–419

If a staged subdirectory cannot be enumerated, os.walk silently skips it by default. A transient read error can clear before drop_work removes its contents. The cleanup pass cannot add missing files. A successful sync then certifies a copy missing an entire directory. Abort on traversal errors and retain the incomplete state.

### 3. Failed saves can promote an invalid Latest
**High · BLOCKS-GATE yes** — prime-backup:374–383,407–418,456–468,559–562

After a merge fails halfway, Latest exists but is unlisted. If the next attempt fails its first flush, line 379 unconditionally adds Latest back. Independently, the third flush can fail after Latest is listed, and the cleanup rsync result is checked only after publication. The recovery picker can offer a backup the command just rejected. Preserve prior membership, verify cleanup before publication and test list and status after each failure and retry.

### 4. A metadata read error can lead to deletion of valid history
**Critical · BLOCKS-GATE yes** — prime-backup:152–162,172–177,191–195,266–273

A drive without a completion list encounters a transient directory listing error during migration. candidates returns an empty list, which becomes the saved inventory. On the next successful scan every old dated backup is considered disposable and removed before copying starts. Separately, malformed or unreadable records are treated as legacy and expose unfinished folders. Distinguish absence, empty history and failed reads. Stop before migration or pruning on uncertainty.

### 5. The privileged helper version check has alternate entry points
**High · BLOCKS-GATE yes** — prime-system-settings:89–97,5840–5849,5887–5891,5931–5936, prime-security:224–225,365–366, prime-fix:34–40,47–50

After a Prime-only update, a keys-only SSH installation with a broad rule can offer the Home network only repair. It invokes the old executable through sudo even while the page says changes must wait. Also, a slow arch-audit has a 30-second allowance inside a 20-second report timeout. An empty report makes stale false even if state succeeds and the helper is old. Check the installed API independently of report contents at every mutation entry point.

### 6. Firewall-off can leave SSH enabled for the next boot
**High · BLOCKS-GATE yes** — prime-security:169–180,271–279,294–301

An enabled but currently stopped sshd returns inactive. Its enablement query fails without output while the socket is inactive. The helper infers off, skips disable and switches UFW off. SSH can start unprotected after reboot. Distinguish a known absent unit from an unanswered enablement check and require confirmed safe states.

### 7. A LAN promise can contradict the active rules
**High · BLOCKS-GATE yes** — prime-security:66–71,85–89,206–214,262–285,332–341

An existing deny before the new allows can still block home clients while Settings announces success. Conversely, with saved DROP policy and an inactive firewall, state can report home-only for running SSH because it never checks active filtering there. A failed rule-file read also looks like no broad rules. Report uncertainty when effective protection cannot be established. Include an earlier deny and a stopped firewall in coverage.

### 8. Editing a manual login name retains the previous password
**High · BLOCKS-GATE yes** — Main.qml:41–55,215–223,231–238

One person leaves a password entered under Other account. Someone edits the username and submits. The greeter sends the retained password with the new name. Clear the password whenever the manual identity changes and assert the submitted pair.

### 9. An interrupted administrator-file save is trusted on retry
**High · BLOCKS-GATE yes** — install-system.sh:110–124,218–238

A full filesystem or interrupted copy leaves a truncated file at the final saved path. The next install sees it exists, skips preservation and replaces the intact original. Uninstall restores the truncated copy and compares it only to itself via the restored destination. Stage and verify each save before renaming it. Propagate restoration errors instead of ending with a success message.

### 10. Playback and restoration can be announced prematurely
**Medium · BLOCKS-GATE no** — prime-system-settings:1291–1308, prime-settings:2010–2025, prime-theme:179–192

A player waiting a second for an unavailable server produces both Playing and Couldn't play. A failed compositor reload can likewise leave the desktop unchanged while Undo reports restored configuration. Use neutral playback progress and surface failed live application separately.

### 11. Welcome can confirm the wrong retained permission
**Medium · BLOCKS-GATE no** — prime-welcome:234–238,261–263,376–378,745–747

A returning user changes permissions in Settings while Welcome is open, then skips that step. The summary repeats the launch-time value as confirmed. A failed initial query also looks like Always ask. Re-read on Skip and distinguish unknown from a verified setting.

## Review basis

Static review of 320467b..21d6f42 on settings/phase-2. The local rc.7 tag resolves to 94eb754. The layer diff from that commit is empty. Later changes include tests/e2e/contracts.sh:26 removing a HOME fallback alongside documentation. The signed upgrade and clean-install evidence in docs/audits/phase2-settings/gate-2026-12-20.md supports normal installation and login. No tests were run or signatures independently reverified. File references use layer/bin and tests unless specified. Main.qml is layer/system/login/sddm-prime/Main.qml and install-system.sh is layer/system/install-system.sh.

GATE OPEN
