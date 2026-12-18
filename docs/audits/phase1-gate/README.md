# Prime Linux Phase 1 · hold for accelerated graphics and signed hardware proof

December 18, 2026 · Local branch `foundation/phase-1` · VM times in UTC

The local candidate is `d95ed16d1ba4989237ec9838400f557931d19c73`. A graphical test-channel upgrade to that revision finished, the dock restarted and the same session returned after sleep. The accelerated guest lost its display on a second kernel. No live installation, second physical suspend, signing, push or publication occurred. Phase 2 stays on hold.

[Initial audit and previous signed transition](../phase1/README.md) · [Rollback, forward recovery and hardware baseline](../phase1-recovery/README.md) · [Earlier VirtIO tests](../phase1-virtio/README.md) · [Exact paths since v2026.12.1](files.txt) · [22 console image checksums](SHA256SUMS)

## Findings ranked by impact

| Priority | What the user would see | Decision |
| --- | --- | --- |
| Blocker | No usable display after sleep with accelerated VirtIO | Reproduced on CachyOS LTS as well as the earlier primary kernel. Keep this graphics configuration open. |
| Blocker | No trusted upgrade to the local candidate | The signed v2026.12.0 → v2026.12.1 test stands. The new builds were local test branches. A signed managed candidate and a successful isolated upgrade from v2026.12.1 are still needed. |
| Blocker | Unverified desktop startup, Wi-Fi, graphics, lock and recovery | The one approved physical test ran the installed release on wired Ethernet. Candidate hardware checks require a supervised test after the signed path succeeds. |
| High | The result window vanished during a dock refresh or stayed busy after completion | Reproduced both faults and tested the fixes. The graphical test-channel upgrade showed the completed result at the first capture after a four-second wait. |
| High | The first login offered a different session by default | Verified Prime as the first choice on new ReGreet and SDDM setups. Both still require authentication. Existing selections are preserved in fixture tests. |

## What ran

All new captures came from disposable QEMU guests based on a cached minimal Arch installation with CachyOS repositories. These runs do not establish stock ISO or KDE installation coverage. No desktop account data was copied. The VM used virtual Ethernet.

### Shipped overnight timer

On the earlier clean `8c59496` guest, the [locked desktop](timerlock.png) remained idle with the installed timer, default 03:00–06:00 window and unmodified clock. The timer fired at 05:34:04. Prime created snapshot 4 at 05:34:05. Pacman upgraded xorg-server-common from 26.1.0-2 to 26.1.0-4 at 05:34:08. Package consistency, startup images and failed-service checks passed at 05:34:12. The nightly result recorded one update, zero failures and no restart required. The recovery verifier accepted snapshot 4 before and after a deliberate [guest reboot](nightlyboot.png). The display manager and timer were active and networking was full. This exercises an ordinary package update. Prime release delivery has its own verification gate.

### First session, navigation and updates

1. The ReGreet fallback on `3dcf64d` showed [Prime preselected](firstlogin.png). The session started with the fixture password. [Spotlight](spot.png) opened Updates directly. Settings opened [What’s waiting](waiting.png), [Undo with no recovery point](undo.png) and the [snapshot list](list.png). The snapshots shown there included package-manager snapshots. None was the last installed Prime update at the time of the Undo check.
2. From the dock, Settings opened the [manual update panel](manual.png). After the package transaction succeeded, the dock service restarted at 06:17:22. Settings and the updater [disappeared](complete.png), leaving an older check window behind. The test VM’s temporary Git bundle also disappeared on reboot. The generic fetch error incorrectly claimed a private GitHub repository.
3. A persistent guest-local mirror let the actual updater advance `3dcf64d` to `a06b36a` on a test branch. The new Settings and updater shared a separate systemd scope. Both survived the 06:28:52 dock restart and showed [the result](rerun.png). The engine recorded five updates, snapshot 7 and no restart needed. Regression tests distinguish missing sources from login errors. The private-source case used a fixture.
4. The newly available SDDM package initially [selected Hyprland](sddm-before.png). A clean unattended installation of `c84a39d` booted into [SDDM with Prime selected](sddm.png). The firewall, display manager and timer were active. After first login [the title bar and dock appeared](dock.png). The dock’s Settings icon, sidebar search and Updates row reached [the update controls](updates.png).
5. On a check with zero packages, the engine saved a safety snapshot but left the last-install recovery pointer empty. The UI could stay busy while a privilege refresh subprocess retained its output pipe. The regression test with a three-second sleep exceeded its two-second deadline before the fix and passed after the refresh worker’s streams were detached.
6. From this same clean installation, Update everything advanced the local branch to `d95ed16`. [First capture](advancing.png) and [settled result](finalresult.png) show the final message. The dock restarted at 06:39:37. Git reported a clean checkout, no migrations pending, no Hyprland configuration errors and loaded hyprbars. No system packages or AUR upgrades were pending in this last run. The AUR install, cancellation and failure tests used simulated providers. A real AUR transaction, all schedule and pause controls, and exhaustive desktop click-through remain open.

### Display recovery

The clean 2D VirtIO guest on 7.3.9-1-cachyos woke to a [visible lock](wake.png) and [unlocked](unlocked.png) at 06:34 UTC. After the graphical update it again [required a password](afterupdate.png) and [returned to the result window](back.png) at 06:41–42. Both deep sleeps kept the same boot and Hyprland PID 1016. The lock processes exited on fixture unlock. The bar, dock and Prime session were active. Display mode returned at 1280×800 and 74.994 Hz with full connectivity. The driver still emitted 0x1203.

An independent overlay of the overnight guest booted 6.18.68-1-cachyos-lts with VirGL enabled. The [initial display](ltsstart.png) became [inactive after deep sleep](ltswake.png) at 06:13:49–50. The compositor, locker and network returned, but keyboard input and temporary mode requests did not recover visible output. A kernel worker subsequently reported a stall. The guest stopped responding during reboot and had to be stopped via QEMU. The failure occurred without the same observed 0x1203 signal. Reading DPMS alone cannot certify an unlockable desktop. All test VMs are off. No host or VM graphics defaults changed.

### Recovery and remaining proof

Earlier trials verified one-boot rollback, Keep, cancellation, rejection of changed boot files and a subsequent forward package update on a supported systemd-boot Type 1 layout. Those tests used matching boot assets, a separate home and an accelerated timer. The overnight run above was separate. No trial has established rollback across a kernel replacement, a Secure Boot machine with multiple kernels or power loss. The physical baseline established a 31-second sleep, returning graphics and Ethernet only. The timed alarm expired after resume. Physical lock enforcement, alarm wake and wireless reconnection remain unverified.

## Verification on d95ed16

441 passing checks across 15 suites. The syntax suite separately checked 253 files. The Xvfb run emitted a Mesa DRI3 warning and returned success.

| Suite | Pass |
| --- | ---: |
| backends/arch/test-system-update.sh | 238 |
| tests/check-foundation-ui.sh | 15 |
| tests/check-installer-exit.sh | 8 |
| tests/check-menus.sh | 18 |
| tests/check-no-rewind.sh | 10 |
| tests/check-settings-app.sh | 36 |
| tests/check-static.sh | 40 |
| tests/check-titlebars.sh | 5 |
| tests/check-update-aur-panel.sh | 7 |
| tests/check-update-private.sh | 4 |
| tests/check-update-rewritten.sh | 4 |
| tests/check-waybar-updates.sh | 17 |
| tests/check-first-session.py | 12 |
| tests/check-recovery.py | 10 |
| tests/check-wake.sh | 17 |

## Changes since 6fa164e and handoff

- `install.sh` and `layer/system/login/seed-session.py` select Prime only for newly installed greeters. The state file is created exclusively as its service user. A failed write leaves a manual session choice.
- `layer/bin/prime-system-settings` and `layer/bin/prime-update` isolate graphical launches from the dock and bar. The updater also reports an unreachable source accurately and releases its output pipe.
- `tests/check-first-session.py`, `tests/check-installer-exit.sh`, `tests/check-update-private.sh` and `tests/check-waybar-updates.sh` cover these paths.
- This directory holds the report, file list and checksummed captures. The workstation log is separate at `/home/sean/Prime-Workspace.md`. Ignored VM artifacts remain under `tests/vm/.work/{wake-clean,gate,lts,signoff,firstboot}`. The LTS overlay depends on the powered-off wake-clean disk.
- To back out this batch in an isolated build, restore the eight runtime and test paths to their state at `6fa164e`. That would reintroduce the login and panel defects. No desktop rollback is needed.

The local unsigned test bundle is `tests/vm/.work/firstboot/candidate.bundle`. Git verified its complete history and both refs at the candidate commit. Its SHA-256 is `5bf1fce6a2c7ecde26f62e8553ccd1aaedf8696cc521abdf1c111f5c66be3e79`. Keep the daily desktop on v2026.12.1. Resolve accelerated wake before promotion. A release owner can provide an authenticated managed test build for isolated testing by sharing the signed checkout or bundle path and tag. Keep keys private and stable channels unchanged. After isolated verification, arrange the authorized hardware checks. Reassess Phase 1 before beginning Settings completeness.
