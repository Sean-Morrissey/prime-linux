# Phase 2 independent re-audit

**Baseline:** `c86c31f` (signed rc.6)  
**Reviewed HEAD:** `320467b`  
**Verdict: GATE OPEN — withhold sign-off.**

I reviewed the 18 commits in `c86c31f..HEAD`, the implementation diff, regression assertions, installation and upgrade paths, and gate documentation. This was a strictly read-only static review. I ran no tests, installations, uninstallations, pack operations or checkups, and accessed no personal files or keys.

## 1. Reassessment of the original 13 findings

| # | Original finding | Verdict | Does the regression test prove it? |
|---|---|---|---|
| 1 | Failed Wi-Fi join deletes unrelated profiles | **Fixed** | Yes, for the original failure |
| 2 | Firewall off exposes SSH | **Partial** | Normal path only |
| 3 | Interrupted single-copy backup damages existing backup | **Open** | No |
| 4 | Microphone continues recording after leaving Sound | **Fixed** | Yes |
| 5 | SSH home-network restriction is unreliable | **Partial** | No |
| 6 | Backup ignores synchronization failures | **Partial** | First flush only |
| 7 | Appearance reset cannot be undone | **Partial** | Common case only |
| 8 | Backup drive inherits another drive's history | **Partial** | Fresh drive selection only |
| 9 | Test sound falsely reports playback | **Partial** | Failure notification only |
| 10 | Empty audio devices retain unusable controls | **Fixed** | Yes |
| 11 | Stop acknowledges an unfinished backup | **Partial** | No |
| 12 | Signed-build evidence incomplete | **Open** | No |
| 13 | Hardware identification committed | **Unchanged** | No |

**Totals: 3 fixed, 7 partial, 2 open, 1 unchanged.**

### 1. Failed Wi-Fi join deletes unrelated saved networks

**Fixed — Critical — BLOCKS-GATE: NO**

`layer/bin/prime-system-settings:1167–1182,1207–1210`

The dangerous snapshot subtraction is gone. Cleanup uses the UUID reported by the specific connection creation operation. An unreadable UUID results in no deletion.

`tests/check-settings-wifi.sh:79–80,102–106,306–312` establishes that the previous saved profiles survive and the failed profile disappears. The injected UUID-list failure is no longer consumed by the replacement implementation, but it would expose the original algorithm.

The remaining dependence on human-readable `nmcli` output can leave unwanted profiles behind. It no longer creates the original mass-deletion risk.

### 2. Disabling the firewall exposes SSH

**Partial — Critical — BLOCKS-GATE: YES**

`layer/bin/prime-security:142–143,221–225,240–246`  
`layer/bin/prime-system-settings:5853–5859`

The normal sequence is correct. Prime stops and disables SSH, checks its state, then disables UFW.

However, failures to query systemd are indistinguishable from confirmed inactive units. The helper also lacks serialization against simultaneous remote sign-in changes. Both paths can defeat the safety condition.

`tests/check-settings-security.sh:215–224` and `tests/vm/pages/security-drive.py:133–137` verify the final service and firewall states. Neither establishes operation ordering, failure handling when SSH cannot be stopped, or concurrent changes.

### 3. Interrupted single-copy backup damages the only backup

**Open — Critical — BLOCKS-GATE: YES**

`layer/bin/prime-backup:233–239,250–273,287–288`

`--delay-updates --delete-after` substantially improves cancellation during file transfer. It does not make replacement transactional.

Rsync still installs completed files and performs deletions individually inside `Latest`. Prime's cancellation handler remains active throughout that process. It can interrupt replacement after some old files have already been removed or overwritten.

The cancellation message still promises that existing backups are untouched.

`tests/check-backup.sh:235–266` deliberately stops while temporary files are accumulating. It verifies one early interruption window on tmpfs masquerading as exFAT. It checks file contents but excludes directory structure, metadata, late replacement, deletion, exhaustion and actual exFAT behavior.

**The test proves an improvement, not the commit's stated guarantee.**

### 4. Microphone capture continues after leaving Sound

**Fixed — High — BLOCKS-GATE: NO**

`layer/bin/prime-system-settings:1224–1239,1260–1266,3285–3294`

The page now terminates its recorders on `unmap` as well as destruction. Initializing `_running` before starting the worker also addresses navigation before process creation completes.

`tests/check-settings-sound.sh:119–129,300–313` is a meaningful regression test. It records the actual fake recorder PIDs, requires at least two, navigates away and checks that none remains alive.

Physical microphone behavior remains part of the hardware evidence requirement.

### 5. SSH home-network protection is unreliable

**Partial — High — BLOCKS-GATE: YES**

`layer/bin/prime-security:65–74,169–177,193–216,226–231`

Rejecting incoming `ACCEPT` is correct. Checking for at least one successfully submitted LAN rule also improves the previous implementation.

Remaining defects include:

- Configured UFW enablement is accepted without establishing effective filtering.
- A missing or unreadable incoming policy defaults to `DROP`.
- Broad rules covering port 22 through ranges or unrestricted ports evade the exact-port comparison.
- Successful submission of one LAN rule is sufficient even if the remaining required rules fail.
- `firewall_apply()` ignores the failure return from `ssh_limit_to_lan()` at lines 126–129.

`tests/check-settings-security.sh:264–274` proves rejection of the explicit `ACCEPT` fixture.

`tests/vm/pages/security-drive.py:148–157` checks real service state and selected UFW text. Its separate substring checks do not establish that the private subnet belongs to the SSH rule, and its `startswith("22")` filter misses broader rules.

Effective isolation remains unproven.

### 6. Backup ignores synchronization failures

**Partial — High — BLOCKS-GATE: YES**

`layer/bin/prime-backup:187–194,291–310,341–356,385`

The helper now checks `sync -f` return codes and exceptions. A first synchronization failure on a versioned drive correctly prevents publication.

However, publication and thinning occur before the second synchronization. If that fails, the new directory remains visible and older backups may already have been removed. Single-copy backups update `Latest` before their synchronization succeeds.

Status can subsequently derive a successful-looking timestamp from those directories. Drive selection also ignores the result of `flush(p)`.

`tests/check-backup.sh:222–233` forces every synchronization to fail. Consequently it exercises only the first failure on the versioned path. It never reaches the second synchronization and never tests single-copy synchronization failure.

### 7. Appearance reset cannot be undone

**Partial — High — BLOCKS-GATE: YES**

`layer/bin/prime-settings:1845–1853,1867,1978–2002,2015–2018,2054–2055`

Capturing the six theme properties and replaying them during Undo addresses the principal omission.

Restoration nevertheless ignores every theme subprocess return code. An unavailable wallpaper silently becomes Tide. A wallpaper previously accepted through `--set-wall` can also be rejected by the stricter `--studio-apply` path.

See `layer/bin/prime-theme:194–195,258–268,289–296`.

`tests/check-settings-appearance.sh:401–423` genuinely verifies the stored accent, packaged wallpaper and light mode after Undo. It does not exercise custom wallpaper names, failed restoration, nondefault density, text size or reduced motion.

The ordinary case works. The unconditional Undo assurance remains too strong.

### 8. Backup drives inherit another drive's history

**Partial — High — BLOCKS-GATE: YES**

`layer/bin/prime-backup:330–334,347–358,389–394,411–417`

Choosing a new drive after upgrading now clears the previous timestamp, and scheduling checks the recorded drive identifier.

The migration assumes that every untagged legacy success belongs to the currently selected drive. That is exactly the assumption invalidated by the original defect.

An existing rc.6 installation that completed a backup to A and subsequently selected empty B can retain A's timestamp and scheduling delay after upgrading.

`tests/check-backup.sh:155–161` verifies a fresh selection under the new implementation. It does not load legacy untagged state or establish that automatic backup immediately runs on the newly selected drive.

### 9. Test output falsely reports playback

**Partial — Medium — BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:1271–1296,3255–3263`

Missing sound files, process-launch exceptions, timeouts and nonzero playback exits now have failure feedback.

The helper still returns `True` immediately after starting its worker thread. Settings announces playback before the worker has established that `paplay` even started.

`tests/check-settings-sound.sh:282–291` proves invocation and eventual failure reporting. It does not check that failed playback avoids an erroneous success indication, or that output reaches a real device.

### 10. Empty audio devices retain unusable controls

**Fixed — Medium — BLOCKS-GATE: NO**

`layer/bin/prime-system-settings:3238–3287`

The output and input controls are independently conditional, empty-state explanations are present, and the named dummy output is filtered.

`tests/check-settings-sound.sh:318–326` now checks both explanations and the absence of the previously exposed controls. This directly addresses the original false-positive test.

### 11. Stop acknowledges an unfinished backup

**Partial — Medium — BLOCKS-GATE: YES**

`layer/bin/prime-backup:287–288,341–344,418–434`

The ten-second timeout now returns failure if the backup process remains identifiable. That fixes the most dangerous ordinary timeout behavior.

A finalizing backup that completes during those ten seconds still produces a successful `Stopped` response, even if its actual result was `ok` or `failed`. The command checks process disappearance without checking the operation's terminal result.

`tests/check-backup.sh:124–137,253–262` covers cancellation during copying. Neither test forces finalization, waits through a slow synchronization, or checks the Stop command's own response against a completed backup.

### 12. Signed-build evidence incomplete

**Open — Medium — BLOCKS-GATE: YES**

`HANDOFF-PHASE2.md:103`  
`docs/audits/phase2-settings/gate-2026-12-20.md:5–31`  
`docs/audits/phase2-settings/BACKLOG.md:120–189,202–211`

The new evidence improves coverage of signed rc.6 upgrades and installation. The reviewed fixes postdate that candidate.

The rc.7 upgrade and clean-install requirement is explicitly unchecked at backlog line 209. Numerous physical-control checks remain unchecked as well.

The backlog's assertion that the findings are fixed with tests is premature.

### 13. Hardware identification committed

**Unchanged — Low — BLOCKS-GATE: NO**

`HANDOFF-PHASE2.md:36`  
`docs/audits/phase2-settings/BACKLOG.md:211`

The handoff remains unchanged. The backlog acknowledges an intentional deferral. That is a disposition, not remediation.

I found no new confirmed credential disclosure in the textual changes. This review does not provide exhaustive visual privacy clearance for the added binary screenshots.

---

## 2. New findings and regressions

Ranked by severity. These include newly introduced failure paths and additional defects exposed by the replacement implementations.

### N1. Single-copy cleanup can delete legitimate backup directories

**Critical — BLOCKS-GATE: YES**

`layer/bin/prime-backup:257–262,271–285`

Cancellation and failure cleanup recursively finds every directory named `.~tmp~` anywhere inside `Latest` and removes it with `rm -rf`.

There is no ownership check establishing that the current rsync invocation created the directory.

**Failure scenario:** An existing backup contains a legitimate application or user directory with that name. The next backup is cancelled or encounters an error. Prime removes the pre-existing directory along with rsync's temporary folders.

This introduces an independent destructive cleanup path. The existing test assumes every such directory is disposable.

### N2. Concurrent firewall and SSH actions bypass the new protection

**Critical — BLOCKS-GATE: YES**

`layer/bin/prime-security:226–231,240–246`  
`layer/bin/prime-system-settings:2036–2054,5853–5860,5871–5882`

Both security operations run independently in background threads. The privileged helper has no shared lock protecting their combined state transitions.

**Failure scenario:** A remote sign-in enable request passes the firewall check. A concurrent firewall-off operation observes SSH as inactive and disables UFW. The first operation then starts SSH.

The resulting state is precisely what D47b intends to prevent.

Serialization must cover the privileged operations themselves, including verification and mutation. Disabling one GUI control during an operation would provide only partial protection.

### N3. Firewall-off fails open when service state cannot be established

**High — BLOCKS-GATE: YES**

`layer/bin/prime-security:142–143,221–225,240–245`

`ssh_on()` uses a chain of successful systemctl queries. If all queries fail because the service manager is unavailable, the function returns the same result as confirmed inactive SSH.

The SSH disable operations also suppress command failures.

**Failure scenario:** The system manager temporarily fails to answer while SSH is running. Prime concludes that SSH is off and proceeds to disable the firewall.

The new helper needs to distinguish inactive, absent and unknown states. Unknown must prevent firewall removal.

### N4. A Prime-only upgrade leaves the new Settings UI using the old privileged helper

**High — BLOCKS-GATE: YES**

`layer/bin/prime-update:184–189,254–259,275–276,301–305,375–395`  
`layer/bin/prime-system-settings:5825–5827,5855–5856,5877–5879`  
`c86c31f:layer/bin/prime-security:220–225`

The supported `prime-update --prime` path updates the desktop layer but skips installation of the system components.

Settings reads state through the updated user-layer helper and executes privileged changes through `/usr/local/lib/prime-linux/prime-security`.

**Failure scenario:** An rc.6 user performs a Prime-only update. The new firewall-off command is unknown to the installed helper. More seriously, the old privileged SSH activation implementation still accepts configured UFW enablement without the new incoming-policy protection.

The same version mismatch can occur if a complete update stops after refreshing the repository but before installing system pieces.

The UI needs a compatible privileged helper or an explicit refusal until the system component is upgraded.

### N5. Failed backups can appear in recovery history as complete

**High — BLOCKS-GATE: YES**

`layer/bin/prime-backup:141–158,297–307,347–359`

The backup enumerator accepts a timestamp-shaped directory or any `Latest` directory as a completed backup.

The final synchronization failure path leaves those directories in place.

**Failure scenario:** A first backup reaches publication, then synchronization fails. The command reports failure. A subsequent status query reports a nonzero backup count and derives a recent backup time from the unverified directory. The recovery picker can offer that backup.

The implementation needs a durable distinction between verified completed backups and failed or incomplete publication.

### N6. Choosing a drive can report success after its identity failed to synchronize

**High — BLOCKS-GATE: YES**

`layer/bin/prime-backup:380–394`

The newly meaningful Boolean result from `flush(p)` is discarded during drive setup.

**Failure scenario:** The drive accepts the identity file into buffered storage, but synchronization reports an I/O error. Prime saves the new configuration, clears the previous history and announces successful setup. After reconnection the drive may have no readable identifier, leaving automatic backups unable to locate it.

The configuration change should depend on successful identity publication and verification.

### N7. The new login screen prevents some existing accounts from signing in

**High — BLOCKS-GATE: YES**

`layer/system/login/sddm-prime/Main.qml:20,29–32,174–193`  
`layer/system/install-system.sh:62–66`

The greeter only accepts usernames supplied by `userModel`. There is no manual username entry. It also unconditionally rejects empty passwords before asking SDDM to authenticate.

**Failure scenario:** An existing installation uses an account excluded from the greeter's displayed user list, a directory-backed account, or an authentication configuration that permits passwordless submission. Installing the Prime theme removes the available graphical sign-in path.

The reported single-account VM login does not establish compatibility with those configurations.

### N8. Account switching retains another person's entered password

**High — BLOCKS-GATE: YES**

`layer/system/login/sddm-prime/Main.qml:135–158,174–193`

The account selector changes `userIndex` and restores focus without clearing `password.text`.

**Failure scenario:** A person types their password, realizes the wrong account is selected and switches accounts. A subsequent submission sends the retained secret for a different username. An unattended partially filled greeter also retains that person's input across account changes.

The password field and failure state should be cleared on every account change. This is a credential-handling defect even though the field is visually masked.

### N9. Login theme installation overwrites existing administrator-owned files without restoration

**High — BLOCKS-GATE: YES**

`layer/system/install-system.sh:62–66,98–115,202–211`  
`layer/system/login/sddm-prime.conf:1–4`  
`layer/bin/prime-update:301–315`

The new theme directory and configuration become unconditional managed destinations. Existing differing files are overwritten. Existing identical files are still claimed in the manifest.

Uninstallation removes the claimed files without restoring preceding contents.

**Failure scenario:** A machine already has a locally maintained theme named `prime`, or an administrator-created `prime-theme.conf`. The first update replaces it. A later uninstall deletes the replacement and cannot recover the previous configuration.

The update also installs these files before the system updater's safety snapshot step. The documented expectation that uninstall restores the previous login appearance is only reliable when the managed destinations were previously unused.

### N10. The account picker is inaccessible without a pointing device

**High — BLOCKS-GATE: YES**

`layer/system/login/sddm-prime/Main.qml:174–185`

Alternate accounts are represented by an eight-pixel rectangle and `MouseArea`. The delegates provide no focusable control, accessible account name or keyboard selection handler.

**Failure scenario:** A second user on a shared computer has only a keyboard, uses assistive technology, or has a temporarily unavailable touchpad. They cannot choose their account from this greeter.

The selected account's password field is keyboard-accessible, but that does not make account selection accessible.

### N11. Appearance Undo may silently replace a personal wallpaper or discard a failed restoration

**Medium — BLOCKS-GATE: YES**

`layer/bin/prime-settings:1852–1853,1867,1992–2002`  
`layer/bin/prime-theme:194–195,258–260`

The new restore helper silently substitutes Tide when the recorded wallpaper is unavailable. It also ignores a rejected studio application.

**Failure scenario:** A valid personal wallpaper is on an unplugged volume, or its filename contains a character permitted by the original wallpaper setter but rejected by Studio. Undo reports completion without restoring the previous appearance.

This is a new failure mode within the attempted repair of finding 7.

### N12. Welcome can conceal the actual retained assistant permission level

**Medium — BLOCKS-GATE: YES**

`layer/bin/prime-welcome:358–361,613–632,694–695,706–714,248–250`

Preserving the existing autonomy setting when a user skips that step is a reasonable improvement. The displayed selector, however, always initializes to **Always ask**.

The existing permission level is neither loaded into the selector nor included in the summary when skipped.

**Failure scenario:** A returning user previously enabled automatic changes. They reopen Welcome, see Always ask selected and skip the step. Their existing automatic permission remains active with no confirmation of that fact.

The wizard should display the actual existing permission level and make retention explicit.

### N13. Welcome's new failure summary can hide the recovery instruction

**Medium — BLOCKS-GATE: NO**

`layer/bin/prime-welcome:251–254,653–668`

The new summary puts values in an end-ellipsized label capped at 34 characters. Its failure introduction promises that each warning explains what to do.

**Failure scenario:** Update configuration fails. The explanatory string is truncated before the instruction to check Settings → Updates. Other failed operations display only the requested accent, wallpaper or permission name with a warning icon.

Exception handling can also produce the misleading statement that everything else was set up when application stopped partway through.

The new test in `tests/check-timetable.sh:89` checks encryption advice headings. It does not verify summary failure behavior.

### N14. Multi-user login controls can extend beyond the available screen

**Medium — BLOCKS-GATE: NO**

`layer/system/login/sddm-prime/Main.qml:85–89,97–99,132–138,168–185,206–234`

The account card starts at 52% of screen height and uses fixed-size controls and spacing. The user picker is a single unbounded horizontal row. The bottom controls occupy separate fixed margins.

**Failure scenario:** On a short effective display, particularly with scaling or multiple accounts, the account selector can overlap bottom controls or fall outside the available area. There is no compact layout or scrolling fallback.

This warrants a small-screen, scaled-display and multi-account greeter test before release.

---

## 3. Additional test-quality observations

Several changes improve coverage, but some reported successes exceed what their assertions establish.

| Test | Assessment |
|---|---|
| `tests/check-settings-apps.sh:293–296` | Checks the button label. Never activates it or verifies that the App Store opened. |
| `tests/check-settings-bluetooth.sh:205–210` | Checks that Try again exists. Does not exercise a second pairing attempt. |
| `tests/check-settings-sound.sh:303–313` | Strong improvement. Checks actual recorder processes after navigation. |
| `tests/check-settings-appearance.sh:401–423` | Meaningful reset-and-undo coverage for three theme properties. |
| `tests/check-backup.sh:222–266` | Useful failure injection and early cancellation coverage. Missing the dangerous publication windows. |
| `tests/vm/pages/security-drive.py:133–157` | Improved real backend coverage. Insufficient evidence of ordering and effective network isolation. |
| `tests/check-titlebars.sh:31–38` | Meaningful checks for notification suppression and removal of `reload -n`. |
| SDDM login theme | The commit records a successful real VM login and wrong-password check. No automated greeter regression test was added for account switching, keyboard access, existing configurations or uninstall restoration. |

## 4. Gate verdict

**GATE OPEN.** The branch makes meaningful progress, particularly on Wi-Fi profile preservation, microphone lifecycle management, empty audio states and ordinary appearance restoration. I would withhold Phase 2 sign-off because the single-copy backup implementation can still damage existing data, the firewall and SSH transitions can still produce unintended exposure, legacy installations can retain unsafe privileged behavior and incorrect backup history, and the new system-wide greeter introduces authentication and accessibility regressions. These are substantive release risks. The signed rc.7 installation, upgrade and outstanding hardware evidence also remain incomplete. Correcting the blocking paths and demonstrating their actual failure-mode behavior is necessary before closing row 17.