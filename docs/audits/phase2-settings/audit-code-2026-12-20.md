# Prime Linux Phase 2 — Independent gate audit

**Candidate:** `v2026.12.2-rc.6` — `c86c31f`  
**Result: GATE OPEN**

I verified the tag target and reviewed the rc.5 → rc.6 diff, subsequent evidence commits, implementation, test assertions and audit documentation. I also checked the screenshot manifest and sampled screenshots. The review was read-only. No tests, installations, GUI sessions or signing operations were performed.

## Critical

### 1. Failed Wi-Fi joins can delete unrelated saved networks

**Severity: Critical · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:89–97,1053–1055,1167,1205–1206`

`wifi_join()` records all existing Wi-Fi UUIDs before attempting a connection. On failure, it deletes every UUID absent from that initial snapshot.

The snapshot helper returns an empty set when its underlying command times out.

**Failure scenario:** NetworkManager temporarily fails to answer the initial query. The user enters an incorrect password. NetworkManager recovers before cleanup, and Settings deletes every previously saved Wi-Fi profile, including their saved credentials.

Cleanup must target exclusively the profile created by that join attempt.

### 2. Disabling the firewall exposes an existing SSH service

**Severity: Critical · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:5771–5780`  
`tests/vm/pages/security-drive.py:133–136`  
`docs/audits/phase2-settings/BACKLOG.md:62`

The firewall switch directly executes `ufw --force disable` while leaving SSH running.

**Failure scenario:** A laptop has remote sign-in restricted to the home network. Its owner turns off the firewall while troubleshooting a connection. SSH becomes reachable from other networks wherever routing permits.

The VM test explicitly accepts the resulting **Any network** state as a passing outcome. This contradicts decision D47's assurance that Settings cannot open SSH to the internet.

### 3. A stopped or failed FAT/exFAT backup can damage the only backup

**Severity: Critical · BLOCKS-GATE: YES**

`layer/bin/prime-backup:232–234,252–265,270–276`  
`tests/vm/backup/steps.sh:90–96`

Single-copy drives receive `rsync --delete --delete-excluded` directly into `Latest`. The cancellation cleanup deliberately skips that destination.

**Failure scenario:** A user backs up to an ordinary exFAT stick, deletes some original documents, then starts another backup. Rsync deletes the older documents from `Latest` before the user stops the operation. Prime reports that existing backups are untouched.

The only backup has already changed. The exFAT VM test verifies successful copying without exercising interrupted replacement.

## High

### 4. Microphone capture can continue after leaving Sound

**Severity: High · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:1747,1882–1886,3218–3225`  
`tests/check-settings-sound.sh:162,290–297`

Settings retains previously built pages in `self.built`. Audio capture stops through the page's `destroy` signal. Navigating elsewhere replaces the visible content while retaining the Sound page reference.

The test searches process command lines for `parec` followed by `XDG_RUNTIME_DIR`. The actual recording command at lines 1226–1228 contains no runtime-directory argument.

**Failure scenario:** A user opens Sound, then navigates to another page. The retained Sound page can continue capturing microphone samples. The existing test passes even with the recording process still running.

This is both a privacy defect and a false-positive regression test.

### 5. Remote sign-in can report home-network protection without enforcing it

**Severity: High · BLOCKS-GATE: YES**

`layer/bin/prime-security:63,77–79,164–172,194–224,261–265`  
`tests/vm/pages/security-drive.py:143–146,161–163`

The SSH safety check examines configured UFW enablement and selected explicit port-22 rules. It does not establish that the effective incoming policy denies other traffic. Firewall-rule modification failures are also ignored.

**Failure scenario:** UFW is enabled with an incoming ACCEPT policy. The user selects **From my home network**. The helper can start SSH and report success despite the permissive policy.

The separate firewall report recognizes this policy as unsafe, but the SSH activation path does not enforce that determination. The VM's SSH re-enable assertion checks service state and the selected label without establishing effective network isolation.

### 6. Backup completion ignores storage synchronization failures

**Severity: High · BLOCKS-GATE: YES**

`layer/bin/prime-backup:187–193,287–290,316–319`

`flush()` ignores a nonzero `sync -f` exit status and suppresses synchronization exceptions and timeouts. Completion subsequently checks only whether the destination directory exists.

**Failure scenario:** A failing USB drive accepts buffered writes but reports an I/O error during synchronization. The mount remains visible. Prime reports **Backed up** and records a successful backup timestamp.

The user can safely assume their files are recoverable based on an assurance the implementation has not established.

### 7. Appearance reset promises an undo that cannot restore the previous appearance

**Severity: High · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:2278–2279,3955–3956`  
`layer/bin/prime-settings:1845–1851,1985–1986,2005–2022`  
`layer/bin/prime-theme:36`  
`tests/check-settings-appearance.sh:401–409`

Reset saves the previous `settings.json` state, then separately replaces wallpaper, accent and other theme properties. Its undo record contains only the settings state. Theme properties live separately in `theme.conf`.

**Failure scenario:** A user has a personal wallpaper and custom accent. They reset Appearance after reading the explicit undo assurance, then invoke Undo. Their former wallpaper and accent are not restored through the recorded operation.

The regression test establishes that reset reaches the defaults without checking the promised reverse operation.

### 8. Changing backup drives inherits another drive's success history

**Severity: High · BLOCKS-GATE: YES**

`layer/bin/prime-backup:322–332,362–369,382–387`  
`layer/bin/prime-system-settings:5340–5356`

Backup history and the hourly scheduling timestamp are global. Choosing another drive updates the configuration without resetting or associating that state with the drive identity.

**Failure scenario:** A user completes a backup to drive A and immediately chooses an empty drive B. Settings can show A's recent successful backup time alongside B's name. The automatic backup job also skips B until the previous backup interval expires.

The newly selected drive contains zero backups despite the reassuring recent timestamp.

## Medium

### 9. Test output reports playback even when playback cannot start

**Severity: Medium · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:1265–1282,3198–3199`  
`tests/check-settings-sound.sh:277–281`

The button announces **Playing…** before checking playback. The helper suppresses process-launch errors, returns success after a failed launch, and never examines the playback process's exit status.

**Failure scenario:** `paplay` is unavailable, the sound files are absent, or playback fails because the audio server is unavailable. The button gives no actionable failure indication.

The fixture verifies invocation of a fake executable only. This leaves a silent no-op in a core Settings control.

### 10. The empty-audio test passes with unusable controls still displayed

**Severity: Medium · BLOCKS-GATE: YES**

`layer/bin/prime-system-settings:3184–3220`  
`tests/check-settings-sound.sh:299–308`  
`docs/audits/phase2-settings/sound-2026-12-19.md:30`

The output and input device selectors are conditional, but the volume, mute, microphone-level and microphone-off controls are constructed even when their respective device lists are empty.

**Failure scenario:** A desktop with no microphone displays microphone controls that cannot operate on an available source.

The empty-state test only asserts that Firefox is absent. It does not verify the absence or disabled state of the unusable controls. The page report specifically claims microphone controls are absent in this situation.

### 11. Stop Backup can acknowledge an operation that is still running

**Severity: Medium · BLOCKS-GATE: YES**

`layer/bin/prime-backup:279,388–399`

The backup process ignores termination during finalization. The Stop command waits up to ten seconds and then returns success regardless of whether the process stopped.

**Failure scenario:** A slow USB drive is still synchronizing. The user presses Stop, receives **Stopped**, and removes the drive while the backup process remains active.

The command must distinguish cancellation, finalization and failure to stop.

### 12. The signed-build evidence does not complete row 17

**Severity: Medium · BLOCKS-GATE: YES**

`HANDOFF-PHASE2.md:103`  
`docs/audits/phase2-settings/gate-2026-12-20.md:9–16,20–24,28–31`  
`docs/audits/phase2-settings/BACKLOG.md:106–183,199–202`

The signed evidence establishes upgrades from rc.2 and rc.3 and a clean VM installation. It does not establish an upgrade from the immediately preceding signed rc.5 release.

The physical checklist also retains unchecked sound, Bluetooth, display, notification, backup, accessibility and other controls. Rendering all 27 pages and running self-tests do not establish their backend effects.

**Failure scenario:** An rc.5-specific migration defect or hardware-dependent control failure reaches the first users despite every recorded suite exiting successfully.

The evidence is useful, but the stated gate requirements remain incomplete.

## Low

### 13. The handoff commits actual laptop hardware identification

**Severity: Low · BLOCKS-GATE: NO**

`HANDOFF-PHASE2.md:36`

The newly committed handoff identifies the physical laptop's exact model, touchpad vendor and driver version.

**Failure scenario:** Publishing the branch also publishes identifiable details of the owner's hardware configuration, despite the stated machine-data exclusion.

I found no confirmed personal credentials or real network names in the reviewed material. The sampled About, Wi-Fi and Accounts screenshots use fixture identities. Screenshot privacy inspection was sampled, so this is not an exhaustive visual clearance.

## Verdict

**GATE OPEN.** The rc.6 candidate has substantive implementation work and useful regression coverage, but it contains independently verified paths to saved-network deletion, unintended SSH exposure, damage to the only backup, misleading backup success and continued microphone capture. Several passing tests fail to establish their advertised effects. The incomplete signed-upgrade and physical-control evidence is an additional gate issue. I would withhold Phase 2 sign-off until the blocking defects are corrected, regression tests demonstrate the actual backend outcomes, and row 17's outstanding evidence is completed or explicitly dispositioned.